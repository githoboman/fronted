/// Every transfer charges a percentage fee
module fronted_token::fronted_token {
    use std::option;
    use std::unit_test;
    use sui::object::{UID};
    use sui::tx_context::{TxContext, sender};
    use sui::transfer;
    use sui::balance::{Self, Balance};
    use sui::coin::{Self, Coin, TreasuryCap};
    use sui::event;

    // ========== ERROR CODES ==========
    const EInsufficientBalance: u64 = 0;
    const EInvalidFeeRate: u64 = 1;
    const ENotAuthorized: u64 = 2;

    // ========== CONSTANTS ==========
    const DECIMALS: u8 = 9;
    const FEE_PRECISION: u64 = 10000; // Basis points (100 = 1%)
    const DEFAULT_FEE_RATE: u64 = 200; // 2% (200/10000)
    const MAX_FEE_RATE: u64 = 1000; // Max 10% fee

    // ========== ONE-TIME WITNESS (OTW) ==========
    /// One-time witness for token creation
    /// Must be named exactly like the module in uppercase
    public struct FEE_TOKEN has drop {} // FIX: Added 'public'

    // ========== STRUCTS ==========

    /// Treasury capability - controls minting and fees
    public struct TreasuryCapability has key, store { // FIX: Added 'public'
        id: UID,
        treasury_cap: TreasuryCap<FEE_TOKEN>,
        fee_rate: u64,  // Fee rate in basis points (e.g., 200 = 2%)
        fee_collector: address,  // Where fees go
    }

    /// Fee collected balance
    public struct FeeVault has key { // FIX: Added 'public'
        id: UID,
        balance: Balance<FEE_TOKEN>,
    }

    // ========== EVENTS ==========

    public struct TokenMinted has copy, drop { // FIX: Added 'public'
        amount: u64,
        recipient: address,
    }

    public struct TransferWithFee has copy, drop { // FIX: Added 'public'
        from: address,
        to: address,
        amount: u64,
        fee_amount: u64,
    }

    public struct FeeRateUpdated has copy, drop { // FIX: Added 'public'
        old_rate: u64,
        new_rate: u64,
    }

    public struct FeesCollected has copy, drop { // FIX: Added 'public'
        amount: u64,
        collector: address,
    }

    // ========== INIT FUNCTION ==========
    
    /// Called once when module is published
    /// Creates the token and treasury capability
    fun init(witness: FEE_TOKEN, ctx: &mut TxContext) {
        // Create the currency
        let (treasury_cap, metadata) = coin::create_currency(
            witness,
            DECIMALS,
            b"FEE",           // Symbol
            b"Fee Token",     // Name
            b"Token with automatic transfer fees", // Description
            option::none(),   // Icon URL (optional)
            ctx
        );

        // Make metadata immutable (optional, but recommended)
        transfer::public_freeze_object(metadata);

        // Create treasury capability with fee configuration
        let treasury_capability = TreasuryCapability {
            id: object::new(ctx),
            treasury_cap,
            fee_rate: DEFAULT_FEE_RATE,
            fee_collector: sender(ctx),
        };

        // Create fee vault
        let fee_vault = FeeVault {
            id: object::new(ctx),
            balance: balance::zero(),
        };

        // Transfer treasury capability to deployer
        transfer::transfer(treasury_capability, sender(ctx));
        
        // Share fee vault (so anyone can see fees collected)
        transfer::share_object(fee_vault);
    }

    // ========== ADMIN FUNCTIONS ==========

    /// Mint new tokens (only treasury holder can do this)
    public fun mint( // FIX: Removed 'entry'
        treasury: &mut TreasuryCapability,
        amount: u64,
        recipient: address,
        ctx: &mut TxContext
    ) {
        let coin = coin::mint(&mut treasury.treasury_cap, amount, ctx);
        
        event::emit(TokenMinted {
            amount,
            recipient,
        });

        transfer::public_transfer(coin, recipient);
    }

    /// Burn tokens
    public fun burn( // FIX: Removed 'entry'
        treasury: &mut TreasuryCapability,
        coin: Coin<FEE_TOKEN>,
    ) {
        coin::burn(&mut treasury.treasury_cap, coin);
    }

    /// Update fee rate (only treasury holder)
    public fun update_fee_rate( // FIX: Removed 'entry'
        treasury: &mut TreasuryCapability,
        new_fee_rate: u64,
        // FIX: Removed 'ctx: &TxContext' as it was unused (W09002)
    ) {
        // Validate fee rate
        assert!(new_fee_rate <= MAX_FEE_RATE, EInvalidFeeRate);
        
        let old_rate = treasury.fee_rate;
        treasury.fee_rate = new_fee_rate;

        event::emit(FeeRateUpdated {
            old_rate,
            new_rate: new_fee_rate,
        });
    }

    /// Update fee collector address
    public fun update_fee_collector( // FIX: Removed 'entry'
        treasury: &mut TreasuryCapability,
        new_collector: address,
    ) {
        treasury.fee_collector = new_collector;
    }

    // ========== TRANSFER WITH FEE ==========

    /// Transfer tokens with automatic fee deduction
    /// This is the main function users will call
    public fun transfer_with_fee( // FIX: Removed 'entry'
        treasury: &TreasuryCapability,
        fee_vault: &mut FeeVault,
        mut coin: Coin<FEE_TOKEN>,
        amount: u64,
        recipient: address,
        ctx: &mut TxContext
    ) {
        let sender = sender(ctx);
        
        // Check sufficient balance
        assert!(coin::value(&coin) >= amount, EInsufficientBalance);

        // Calculate fee
        let fee_amount = calculate_fee(amount, treasury.fee_rate);
        let net_amount = amount - fee_amount;

        // Split the fee
        let fee_coin = coin::split(&mut coin, fee_amount, ctx);
        
        // Add fee to vault
        let fee_balance = coin::into_balance(fee_coin);
        balance::join(&mut fee_vault.balance, fee_balance);

        // Split the net amount to send
        let transfer_coin = coin::split(&mut coin, net_amount, ctx);

        // Emit event
        event::emit(TransferWithFee {
            from: sender,
            to: recipient,
            amount: net_amount,
            fee_amount,
        });

        // Transfer net amount to recipient
        transfer::public_transfer(transfer_coin, recipient);

        // Return remaining balance to sender
        transfer::public_transfer(coin, sender);
    }

    /// Simpler transfer - send entire coin balance with fee
    public fun transfer_entire_balance( // FIX: Removed 'entry'
        treasury: &TreasuryCapability,
        fee_vault: &mut FeeVault,
        coin: Coin<FEE_TOKEN>,
        recipient: address,
        ctx: &mut TxContext
    ) {
        let sender = sender(ctx);
        let total = coin::value(&coin);

        // Calculate fee
        let fee_amount = calculate_fee(total, treasury.fee_rate);
        let net_amount = total - fee_amount;

        // Split fee and net amount
        let mut balance = coin::into_balance(coin);
        let fee_balance = balance::split(&mut balance, fee_amount);
        
        // Add fee to vault
        balance::join(&mut fee_vault.balance, fee_balance);

        // Emit event
        event::emit(TransferWithFee {
            from: sender,
            to: recipient,
            amount: net_amount,
            fee_amount,
        });

        // Convert remaining balance to coin and transfer
        let net_coin = coin::from_balance(balance, ctx);
        transfer::public_transfer(net_coin, recipient);
    }

    // ========== FEE-FREE TRANSFERS (OPTIONAL) ==========

    /// Regular transfer without fees (for special cases)
    /// Only use this if you want to allow fee-free transfers
    public fun transfer_no_fee( // FIX: Removed 'entry'
        coin: Coin<FEE_TOKEN>,
        recipient: address,
    ) {
        transfer::public_transfer(coin, recipient);
    }

    // ========== FEE COLLECTION ==========

    /// Collect accumulated fees (only fee collector can do this)
    public fun collect_fees( // FIX: Removed 'entry'
        treasury: &TreasuryCapability,
        fee_vault: &mut FeeVault,
        ctx: &mut TxContext
    ) {
        let sender = sender(ctx);
        assert!(sender == treasury.fee_collector, ENotAuthorized);

        let fee_amount = balance::value(&fee_vault.balance);
        
        if (fee_amount > 0) {
            let collected_balance = balance::withdraw_all(&mut fee_vault.balance);
            let collected_coin = coin::from_balance(collected_balance, ctx);

            event::emit(FeesCollected {
                amount: fee_amount,
                collector: sender,
            });

            transfer::public_transfer(collected_coin, sender);
        };
    }

    // ========== HELPER FUNCTIONS ==========

    /// Calculate fee amount
    fun calculate_fee(amount: u64, fee_rate: u64): u64 {
        // Fee = amount * fee_rate / FEE_PRECISION
        // Example: 1000 * 200 / 10000 = 20 (2% of 1000)
        (amount * fee_rate) / FEE_PRECISION
    }

    /// Calculate net amount after fee
    public fun calculate_net_amount(amount: u64, fee_rate: u64): u64 {
        amount - calculate_fee(amount, fee_rate)
    }

    // ========== VIEW FUNCTIONS ==========

    /// Get current fee rate
    public fun get_fee_rate(treasury: &TreasuryCapability): u64 {
        treasury.fee_rate
    }

    /// Get fee collector address
    public fun get_fee_collector(treasury: &TreasuryCapability): address {
        treasury.fee_collector
    }

    /// Get accumulated fees in vault
    public fun get_accumulated_fees(fee_vault: &FeeVault): u64 {
        balance::value(&fee_vault.balance)
    }

    /// Calculate fee for a given amount
    public fun preview_fee(treasury: &TreasuryCapability, amount: u64): (u64, u64) {
        let fee = calculate_fee(amount, treasury.fee_rate);
        let net = amount - fee;
        (net, fee)
    }

    // ========== TESTS ==========

    #[test_only]
    use sui::test_scenario;
    // FIX: Removed deprecated 'use sui::test_utils::assert_eq;'
    // New macro is from std::unit_test::assert_eq! (imported above)

    #[test]
    fun test_mint_and_transfer_with_fee() {
        let admin = @0xAD;
        let user1 = @0xA1;
        let user2 = @0xA2;

        let mut scenario = test_scenario::begin(admin);

        // Initialize
        {
            let ctx = test_scenario::ctx(&mut scenario);
            init(FEE_TOKEN {}, ctx);
        };

        // Mint tokens to user1
        test_scenario::next_tx(&mut scenario, admin);
        {
            let mut treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
            let ctx = test_scenario::ctx(&mut scenario);
            
            mint(&mut treasury, 1000, user1, ctx);
            
            test_scenario::return_to_sender(&scenario, treasury);
        };

        // User1 transfers to User2 (with fee)
        test_scenario::next_tx(&mut scenario, user1);
        {
            let treasury = test_scenario::take_shared<TreasuryCapability>(&scenario);
            let mut fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
            let coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario);
            let ctx = test_scenario::ctx(&mut scenario);

            // Transfer 100 tokens (2% fee = 2 tokens)
            transfer_with_fee(&treasury, &mut fee_vault, coin, 100, user2, ctx);

            test_scenario::return_shared(treasury);
            test_scenario::return_shared(fee_vault);
        };

        // Verify user2 received 98 tokens (100 - 2% fee)
        test_scenario::next_tx(&mut scenario, user2);
        {
            let coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario);
            unit_test::assert_eq!(coin::value(&coin), 98); // FIX: Changed to assert_eq! macro
            test_scenario::return_to_sender(&scenario, coin);
        };

        // Verify fee vault has 2 tokens
        test_scenario::next_tx(&mut scenario, admin);
        {
            let fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
            unit_test::assert_eq!(get_accumulated_fees(&fee_vault), 2); // FIX: Changed to assert_eq! macro
            test_scenario::return_shared(fee_vault);
        };

        test_scenario::end(scenario);
    }

    #[test]
    fun test_fee_calculation() {
        // 2% of 1000 = 20
        unit_test::assert_eq!(calculate_fee(1000, 200), 20); // FIX: Changed to assert_eq! macro
        
        // 5% of 1000 = 50
        unit_test::assert_eq!(calculate_fee(1000, 500), 50); // FIX: Changed to assert_eq! macro
        
        // 10% of 1000 = 100
        unit_test::assert_eq!(calculate_fee(1000, 1000), 100); // FIX: Changed to assert_eq! macro
    }
}