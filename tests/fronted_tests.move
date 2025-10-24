#[test_only]
module fronted::fronted_tests {
    use sui::test_scenario::{Self, Scenario};
    use sui::tx_context::TxContext;
    use sui::coin::Coin;
    use std::unit_test::assert_eq;

    // Import all necessary types and functions from the contract
    use fronted::fronted::{
        FRONTED, TreasuryCapability, FeeVault,
        init, mint, transfer_with_fee, update_fee_rate, get_fee_rate,
    };

    // --- Account Addresses for Testing ---
    const ADMIN: address = @0xAD;
    const USER1: address = @0xA1;
    const USER2: address = @0xA2;

    // =======================================================
    // TEST 1: Initialization and Admin Access
    // =======================================================

    #[test]
    fun test_init_and_update_rate() {
        let mut scenario = test_scenario::begin(ADMIN);

        // 1. Initialization Block
        test_scenario::next_tx(&mut scenario, ADMIN);
        {
            let ctx = test_scenario::ctx(&mut scenario);
            // Call the init function
            init(FRONTED {}, ctx);
        };

        // 2. Check the initial fee rate set in init()
        test_scenario::next_tx(&mut scenario, ADMIN);
        {
            let treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
            assert_eq(get_fee_rate(&treasury), 10); // Initial rate set to 10 in the contract

            test_scenario::return_to_sender(&scenario, treasury);
        };

        // 3. Update the fee rate (Auth check is handled inside the contract)
        test_scenario::next_tx(&mut scenario, ADMIN);
        {
            let mut treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
            let ctx = test_scenario::ctx(&mut scenario);

            update_fee_rate(&mut treasury, 50, ctx);
            assert_eq(get_fee_rate(&treasury), 50);

            test_scenario::return_to_sender(&scenario, treasury);
        };

        test_scenario::end(scenario);
    }

    // =======================================================
    // TEST 2: Minting and Transfer with Shared Object Interaction
    // =======================================================

    #[test]
    fun test_mint_and_transfer() {
        let mut scenario = test_scenario::begin(ADMIN);

        // 1. Initialize (same as before)
        test_scenario::next_tx(&mut scenario, ADMIN);
        {
            init(FRONTED {}, test_scenario::ctx(&mut scenario));
        };

        // 2. Mint Tokens to USER1
        test_scenario::next_tx(&mut scenario, ADMIN);
        {
            let mut treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
            let ctx = test_scenario::ctx(&mut scenario);

            mint(&mut treasury, 1000, USER1, ctx);

            test_scenario::return_to_sender(&scenario, treasury);
        };

        // 3. USER1 transfers a Coin to USER2 (calling the shared object function)
        test_scenario::next_tx(&mut scenario, USER1);
        {
            // Objects needed:
            let treasury = test_scenario::take_shared<TreasuryCapability>(&scenario);
            let mut fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
            let ctx = test_scenario::ctx(&mut scenario);

            // Get the minted Coin from the sender's (USER1's) mock account
            let coin_from_sender = test_scenario::take_from_sender<Coin<FRONTED>>(&scenario);

            // Perform the transfer
            transfer_with_fee(
                &treasury,
                &mut fee_vault,
                coin_from_sender,
                USER2,
                ctx
            );

            test_scenario::return_shared(fee_vault);
        };

        // 4. Verification
        test_scenario::next_tx(&mut scenario, USER2);
        {
            // Check that USER2 received the correct amount (1000 - fee)
            let received_coin = test_scenario::take_from_sender<Coin<FRONTED>>(&scenario);
            // Fee calculation: 1000 * (10 / 10000) = 1 (since default rate is 10)
            assert_eq(sui::coin::value(&received_coin), 999);

            test_scenario::return_to_sender(&scenario, received_coin);
        };

        test_scenario::end(scenario);
    }
}