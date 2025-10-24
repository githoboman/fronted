// filename: sources/fronted.move
module fronted::fronted {
    use sui::object::{Self, UID};
    use sui::tx_context::{Self, TxContext};
    use sui::transfer;
    use sui::balance::{Self, Balance};
    use sui::coin::{Self, Coin, TreasuryCap};
    use std::option;
    use sui::event;

    // --- TYPES ---

    /// A placeholder struct required by Sui for creating a currency.
    public struct FRONTED has drop {}

    /// The central management object, which will be owned by the creator (admin).
    public struct TreasuryCapability has key, store {
        id: UID,
        treasury_cap: TreasuryCap<FRONTED>,
        fee_rate: u64, // A simple variable the admin can update
        admin: address,
    }

    /// A shared object to hold accumulated fees, accessible to the admin.
    public struct FeeVault has key, store {
        id: UID,
        balance: Balance<FRONTED>,
    }

    // --- EVENTS (for front-end subscriptions) ---

    public struct FeeRateUpdated has copy, drop {
        new_rate: u64,
        admin: address,
    }

    // --- ENTRY FUNCTIONS ---

    /// Initializes the module. Called only once on deployment.
    /// Creates the TreasuryCap (owned) and the FeeVault (shared).
    fun init(witness: FRONTED, ctx: &mut TxContext) {
        let (treasury_cap, metadata) = coin::create_currency(
            witness,
            9, // Decimals
            b"FRT",
            b"Fronted Token",
            b"Token for practicing front-end integration",
            option::none(),
            ctx
        );
        transfer::public_freeze_object(metadata); // Freeze the Metadata object

        let treasury_capability = TreasuryCapability {
            id: object::new(ctx),
            treasury_cap,
            fee_rate: 10, // Initial fee rate (e.g., 10 basis points)
            admin: tx_context::sender(ctx),
        };

        let fee_vault = FeeVault {
            id: object::new(ctx),
            balance: balance::zero(),
        };

        // Transfer the capability to the deployer (owner)
        transfer::transfer(treasury_capability, tx_context::sender(ctx));
        // Share the vault so anyone can interact with it
        transfer::share_object(fee_vault);
    }

    /// Mints new tokens and transfers them to a recipient.
    /// Called by the TreasuryCapability owner/admin.
    public entry fun mint(
        treasury: &mut TreasuryCapability,
        amount: u64,
        recipient: address,
        ctx: &mut TxContext
    ) {
        // Simple authorization check for a non-production contract
        assert!(tx_context::sender(ctx) == treasury.admin, 0);

        coin::mint_and_transfer(&mut treasury.treasury_cap, amount, recipient, ctx);
    }

    /// Transfers a coin with a small fee deducted and sent to the FeeVault.
    /// Anyone can call this function.
    public entry fun transfer_with_fee(
        treasury: &TreasuryCapability,
        fee_vault: &mut FeeVault,
        coin_to_transfer: Coin<FRONTED>,
        recipient: address,
        ctx: &mut TxContext
    ) {
        let amount = coin::value(&coin_to_transfer);
        let fee_rate = treasury.fee_rate as u128; // Use the stored rate
        let fee = ((amount as u128 * fee_rate) / 10000) as u64; // Fee calculation (e.g., 10000 basis points)

        let (fee_coin, net_coin) = coin::split(&coin_to_transfer, fee, ctx);

        // 1. Deposit fee into the shared vault
        balance::join(&mut fee_vault.balance, coin::into_balance(fee_coin));

        // 2. Transfer net amount to recipient
        transfer::public_transfer(net_coin, recipient);

        // Emit an event (useful for front-end UI updates)
        event::emit(FeeRateUpdated { new_rate: treasury.fee_rate, admin: treasury.admin });
    }

    /// Allows the admin to update the fee rate.
    public entry fun update_fee_rate(
        treasury: &mut TreasuryCapability,
        new_rate: u64,
        ctx: &TxContext
    ) {
        assert!(tx_context::sender(ctx) == treasury.admin, 0); // Auth check
        treasury.fee_rate = new_rate;
    }

    // --- VIEW FUNCTIONS (for querying object data) ---

    /// Gets the current fee rate.
    public fun get_fee_rate(treasury: &TreasuryCapability): u64 {
        treasury.fee_rate
    }
}