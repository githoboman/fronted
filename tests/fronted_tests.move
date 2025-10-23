#[test_only]
module fee_token::fronted_tests { // FIX: Test functions must be inside a module

    // FIX: Must import the module under test and required utilities
    use fee_token::fee_token::{
        FEE_TOKEN, TreasuryCapability, FeeVault, 
        init, mint, transfer_with_fee, collect_fees, 
        update_fee_rate, update_fee_collector, 
        get_accumulated_fees, get_fee_rate, get_fee_collector
    };

    use sui::coin::{Self, Coin};
    use sui::tx_context::TxContext;
    use sui::test_scenario;
    use std::unit_test::assert_eq; // FIX: Use the recommended standard library macro

#[test]
fun test_collect_fees_and_update_rate() {
    let admin = @0xAD; // Initial fee collector
    let user1 = @0xA1;
    let user2 = @0xA2;
    let new_admin = @0xAE; // New fee collector

    let mut scenario = test_scenario::begin(admin);

    // Initialize the module and currency
    {
        let ctx = test_scenario::ctx(&mut scenario);
        init(FEE_TOKEN {}, ctx);
    };

    // Mint tokens to user1 (Admin action)
    test_scenario::next_tx(&mut scenario, admin);
    {
        let mut treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
        let ctx = test_scenario::ctx(&mut scenario);
        
        // Mint 2000 tokens to user1
        mint(&mut treasury, 2000, user1, ctx);
        
        test_scenario::return_to_sender(&scenario, treasury);
    };

    // User1 transfers 1000 tokens to User2 (Default 2% fee = 20 tokens)
    test_scenario::next_tx(&mut scenario, user1);
    {
        let treasury = test_scenario::take_shared<TreasuryCapability>(&scenario);
        let mut fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        let coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario); // coin value is 2000
        let ctx = test_scenario::ctx(&mut scenario);

        // Send 1000 tokens. Fee: 1000 * 200 / 10000 = 20. Net: 980
        transfer_with_fee(&treasury, &mut fee_vault, coin, 1000, user2, ctx);

        // Remaining coin value for user1 should be 2000 - 1000 = 1000
        let remaining_coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario);
        assert_eq!(coin::value(&remaining_coin), 1000); // FIX: Changed to assert_eq! macro
        test_scenario::return_to_sender(&scenario, remaining_coin);

        test_scenario::return_shared(treasury);
        test_scenario::return_shared(fee_vault);
    };

    // Verify FeeVault has 20 tokens
    test_scenario::next_tx(&mut scenario, user1); // Arbitrary sender for shared object access
    {
        let fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        assert_eq!(get_accumulated_fees(&fee_vault), 20); // FIX: Changed to assert_eq! macro
        test_scenario::return_shared(fee_vault);
    };

    // Admin collects the fees (Admin is the fee_collector initially)
    test_scenario::next_tx(&mut scenario, admin);
    {
        let treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
        let mut fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        let ctx = test_scenario::ctx(&mut scenario);

        collect_fees(&treasury, &mut fee_vault, ctx);

        test_scenario::return_to_sender(&scenario, treasury);
        test_scenario::return_shared(fee_vault);
    };

    // Verify FeeVault is now empty
    test_scenario::next_tx(&mut scenario, user1);
    {
        let fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        assert_eq!(get_accumulated_fees(&fee_vault), 0); // FIX: Changed to assert_eq! macro
        test_scenario::return_shared(fee_vault);
    };

    // Verify Admin received the 20 fee tokens
    test_scenario::next_tx(&mut scenario, admin);
    {
        let coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario);
        assert_eq!(coin::value(&coin), 20); // FIX: Changed to assert_eq! macro
        test_scenario::return_to_sender(&scenario, coin);
    };

    // Admin updates the fee rate to 5% (500 basis points)
    test_scenario::next_tx(&mut scenario, admin);
    {
        let mut treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
        let ctx = test_scenario::ctx(&mut scenario);
        
        update_fee_rate(&mut treasury, 500); // FIX: Removed unused 'ctx' argument
        assert_eq!(get_fee_rate(&treasury), 500); // FIX: Changed to assert_eq! macro

        test_scenario::return_to_sender(&scenario, treasury);
    };

    // User1 transfers remaining 1000 tokens to User2 (New 5% fee = 50 tokens)
    test_scenario::next_tx(&mut scenario, user1);
    {
        let treasury = test_scenario::take_shared<TreasuryCapability>(&scenario);
        let mut fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        let coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario); // coin value is 1000
        let ctx = test_scenario::ctx(&mut scenario);

        // Send 1000 tokens. Fee: 1000 * 500 / 10000 = 50. Net: 950
        transfer_with_fee(&treasury, &mut fee_vault, coin, 1000, user2, ctx);

        // Remaining coin is 0, no remaining coin object is returned to sender
        
        test_scenario::return_shared(treasury);
        test_scenario::return_shared(fee_vault);
    };

    // Verify user2 received 98 + 950 = 1048 tokens
    test_scenario::next_tx(&mut scenario, user2);
    {
        let coin1 = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario); // First transfer: 98
        let coin2 = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario); // Second transfer: 950

        let total_received = coin::value(&coin1) + coin::value(&coin2);
        assert_eq!(total_received, 1048); // 98 + 950. FIX: Changed to assert_eq! macro
        
        coin::destroy_zero(coin1);
        coin::destroy_zero(coin2);
    };

    // Verify FeeVault has the new fee: 50 tokens
    test_scenario::next_tx(&mut scenario, user1);
    {
        let fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        assert_eq!(get_accumulated_fees(&fee_vault), 50); // FIX: Changed to assert_eq! macro
        test_scenario::return_shared(fee_vault);
    };

    // Admin updates the fee collector to new_admin
    test_scenario::next_tx(&mut scenario, admin);
    {
        let mut treasury = test_scenario::take_from_sender<TreasuryCapability>(&scenario);
        update_fee_collector(&mut treasury, new_admin);
        assert_eq!(get_fee_collector(&treasury), new_admin); // FIX: Changed to assert_eq! macro
        test_scenario::return_to_sender(&scenario, treasury);
    };

    // Attempt to collect fees with old admin (should fail, but we can't assert a failure in test_scenario like this)
    // We'll just have the new_admin collect them to ensure the update worked.

    // New admin collects the fees
    test_scenario::next_tx(&mut scenario, new_admin);
    {
        let treasury = test_scenario::take_shared<TreasuryCapability>(&scenario);
        let mut fee_vault = test_scenario::take_shared<FeeVault>(&scenario);
        let ctx = test_scenario::ctx(&mut scenario);

        collect_fees(&treasury, &mut fee_vault, ctx);

        test_scenario::return_shared(treasury);
        test_scenario::return_shared(fee_vault);
    };

    // Verify New Admin received the 50 fee tokens
    test_scenario::next_tx(&mut scenario, new_admin);
    {
        let coin = test_scenario::take_from_sender<Coin<FEE_TOKEN>>(&scenario);
        assert_eq!(coin::value(&coin), 50); // FIX: Changed to assert_eq! macro
        test_scenario::return_to_sender(&scenario, coin);
    };


    test_scenario::end(scenario);
}
}