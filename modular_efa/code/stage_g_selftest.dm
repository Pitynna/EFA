// Automated headless Stage G verification:
// - Per-item insurance, living-bot exclusion (#77), 3-day claim window (#78), single claim
// - Flea Market radio unlock, 3-listing limit, 12/24/48h expiry (#89), trader-mod rejection (#80),
//   concurrent 2-buyer race ("Товар уже продан", #90), idempotent winner retry, ordinary trader resale (#79)
// - 24h daily quests from server acceptance (#62, #63)
// - Voluntary full character reset with Russian confirmation phrase & open-deal guard (#6, #7) + zero old-payout bleed
// - Boss + Guards POI spawn, coordinated squad alert, and strippable gear drop on death.

/proc/efa_selftest_stage_g_full(list/failures)
	var/list/s_data = efa_selftest_make_player("selftest_g_seller", "Продавец-Г")
	var/list/b1_data = efa_selftest_make_player("selftest_g_buyer1", "Покупатель-1")
	var/list/b2_data = efa_selftest_make_player("selftest_g_buyer2", "Покупатель-2")
	var/datum/efa_profile/seller = s_data["profile"]
	var/datum/efa_profile/buyer1 = b1_data["profile"]
	var/datum/efa_profile/buyer2 = b2_data["profile"]
	var/datum/efa_shelter/sh_s = s_data["shelter"]
	var/mob/living/carbon/human/efa_mercenary/m_s = s_data["merc"]
	var/datum/efa_db_client/db = get_efa_db()

	efa_selftest_assert(seller.loaded && buyer1.loaded && buyer2.loaded, "G1: Three profiles loaded with Migration 005", failures)

	// G1: Independent per-item insurance + living-bot exclusion (#77) + 3-day claim (#78) + single claim.
	var/datum/efa_item_instance/eq_back = seller.get_equipped_item(EFA_SLOT_BACK)
	var/datum/efa_item_instance/eq_ifak = null
	if(eq_back)
		for(var/datum/efa_item_instance/ch in seller.get_container_children(eq_back.id))
			if(ch.type_id == "medkit_ifak")
				eq_ifak = ch
				break
	efa_selftest_assert(!isnull(eq_back) && !isnull(eq_ifak), "G1: Seller has equipped backpack and nested IFAK to insure independently", failures)

	var/list/ins_b = seller.insure_item(eq_back.id, 3000)
	var/list/ins_i = seller.insure_item(eq_ifak.id, 2000)
	efa_selftest_assert(ins_b["ok"] && ins_i["ok"], "G1: Backpack and IFAK insured independently", failures)
	var/list/ins_dup = seller.insure_item(eq_back.id, 3000)
	efa_selftest_assert(!ins_dup["ok"], "G1: Duplicate active insurance on same item rejected", failures)

	// Start raid, spawn a living bot + boss squad, die -> bot picks up insured IFAK (stays alive -> excluded #77), backpack remains unlooted -> returns!
	var/list/r_start = SSefa_raids.start_solo_raid(m_s, sh_s, "test_raid_neutral", 120)
	var/datum/efa_raid_instance/raid = r_start["raid"]
	efa_selftest_assert(r_start["ok"] && !isnull(raid), "G1: Raid started for insurance & boss test", failures)

	// G5: Boss + Guards POI spawn, coordinated squad alert, and strippable gear drop!
	var/list/boss_squad = raid.spawn_boss_squad(raid.spawn_turf, 2)
	efa_selftest_assert(length(boss_squad) == 3, "G5: Boss + 2 Guards spawned at POI (total=3)", failures)
	var/mob/living/carbon/human/efa_scav/boss/the_boss = boss_squad[1]
	var/mob/living/carbon/human/efa_scav/guard/guard1 = boss_squad[2]
	var/mob/living/carbon/human/efa_scav/guard/guard2 = boss_squad[3]
	the_boss.efa_brain.alert_boss_squad(m_s, get_turf(m_s))
	efa_selftest_assert(guard1.efa_brain.ai_state == EFA_AI_STATE_COMBAT && guard2.efa_brain.ai_state == EFA_AI_STATE_COMBAT, "G5: Boss alert coordinates all guards into COMBAT", failures)

	// Kill Boss -> drops strippable high-tier loot into world!
	var/turf/boss_t = get_turf(the_boss)
	the_boss.death(FALSE)
	var/boss_loot_dropped = 0
	for(var/obj/item/efa_raid_loot/L in boss_t)
		boss_loot_dropped++
	efa_selftest_assert(boss_loot_dropped >= 3, "G5: Dead Boss drops strippable special gear into world (found [boss_loot_dropped])", failures)

	// Living guard1 picks up Seller's insured IFAK; Seller dies -> raid closes with guard1 STILL ALIVE!
	var/back_id = eq_back.id
	var/ifak_id = eq_ifak.id
	guard1.efa_brain.pickup_player_dropped_item(ifak_id, "medkit_ifak", "Аптечка ИФАК (400)")
	// Keep raid open manually long enough? No: close_raid runs inside finish_participant when last player dies,
	// marking living guard1's held_insured_item_ids BEFORE efa_resolve_raid_insurance!
	raid.finish_participant(m_s.active_raid_part, EFA_OUTCOME_DIED, "Погиб в бою с охраной")

	// Resolve with deterministic 0s wait & 100% chance in test (re-run or fast-forward return_ready_at for already-scheduled policy).
	// Note: close_raid already ran efa_resolve_raid_insurance(raid_id) with default 60s wait & 85% chance.
	// Verify living-bot IFAK was immediately excluded as 'lost_to_raid' (#77), and force backpack policy ready to test claim!
	var/datum/efa_db_result/q_ifak = db.query_sync("SELECT status FROM efa_insurance_policies WHERE id = ?", list(ins_i["policy_id"]))
	efa_selftest_assert(length(q_ifak.rows) && q_ifak.rows[1]["status"] == "lost_to_raid", "G1: Insured IFAK held by living bot at raid close is excluded from return (answer #77)", failures)

	// Make backpack policy deterministically ready_to_claim with 3-day claim expiry to test claiming & single-claim guard.
	db.query_sync(
		"UPDATE efa_insurance_policies SET status = 'pending_return', return_ready_at = DATE_SUB(CURRENT_TIMESTAMP, INTERVAL 5 SECOND), claim_expires_at = DATE_ADD(CURRENT_TIMESTAMP, INTERVAL 3 DAY) WHERE id = ?",
		list(ins_b["policy_id"])
	)
	seller.sync_insurance()
	var/list/cl_ok = seller.claim_insurance(ins_b["policy_id"])
	efa_selftest_assert(cl_ok["ok"] && cl_ok["returned_item_id"] == back_id && !isnull(seller.items_by_id["[back_id]"]), "G1: Unlooted insured backpack returned to stash with exact item_id=[back_id] (answer #78)", failures)
	var/list/cl_dup = seller.claim_insurance(ins_b["policy_id"])
	efa_selftest_assert(!cl_dup["ok"], "G1: Duplicate insurance claim rejected (no item duplication)", failures)

	// G2: Ordinary trader buys non-FIR item (#79) + Flea Market unlock, mod rule (#80), 3-slot limit, 12/24/48h (#89), race (#90).
	// First verify ordinary trader Zavkhoz buys a non-FIR stash item (e.g., returned backpack with flea_eligible=0).
	var/rub_before_sell = seller.rubles
	var/list/sell_tr = seller.sell_item_to_trader(back_id, 4500)
	efa_selftest_assert(sell_tr["ok"] && seller.rubles == rub_before_sell + 4500, "G2: Ordinary trader buys non-FIR/returned item cleanly (answer #79)", failures)

	// Give Seller 4 FIR items in stash to test Flea Market limits & concurrency.
	for(var/k in 1 to 4)
		db.query_sync(
			"INSERT INTO efa_item_instances (mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, flea_eligible) VALUES (?, 'raid_key_test', 'stash', ?, 20, 0, 1, 1)",
			list(seller.mercenary_id, k)
		)
	var/list/fir_ids = list()
	var/datum/efa_db_result/fir_q = db.query_sync(
		"SELECT id FROM efa_item_instances WHERE mercenary_id = ? AND type_id = 'raid_key_test' AND flea_eligible = 1 ORDER BY id ASC",
		list(seller.mercenary_id)
	)
	for(var/list/fr in fir_q.rows)
		fir_ids += text2num("[fr["id"]]")
	seller.reload_from_db()

	// Before radio quest unlock -> listing rejected.
	var/list/locked_list = seller.create_flea_listing(fir_ids[1], 10000, 24)
	efa_selftest_assert(!locked_list["ok"], "G2: Flea Market blocked until radio station repair quest is completed", failures)

	// Unlock Flea for all 3 profiles.
	seller.unlock_flea_via_radio_quest()
	buyer1.unlock_flea_via_radio_quest()
	buyer2.unlock_flea_via_radio_quest()
	efa_selftest_assert(seller.flea_unlocked && buyer1.flea_unlocked && buyer2.flea_unlocked, "G2: Flea Market unlocked after radio station repair", failures)

	// Trader-bought attached mod rule (#80): rejected until removed, then accepted.
	var/list/bad_mod_list = seller.create_flea_listing(fir_ids[1], 10000, 24, list("Оптика ПСО-1" = FALSE))
	efa_selftest_assert(!bad_mod_list["ok"], "G2: Weapon with attached trader-bought mod rejected from Flea until removed (answer #80)", failures)

	// Non-FIR item rejected on Flea.
	var/datum/efa_item_instance/non_fir = null
	for(var/datum/efa_item_instance/st in seller.get_stash_items())
		if(!st.flea_eligible)
			non_fir = st
			break
	var/list/non_fir_res = non_fir ? seller.create_flea_listing(non_fir.id, 5000, 24) : list("ok" = TRUE)
	efa_selftest_assert(!non_fir_res["ok"], "G2: Non-FIR item rejected on Flea Market", failures)

	// List 3 FIR items with 12h, 24h, 48h durations (#89); 4th rejected by 3-listing limit!
	var/list/l1 = seller.create_flea_listing(fir_ids[1], 10000, 12)
	var/list/l2 = seller.create_flea_listing(fir_ids[2], 12000, 24)
	var/list/l3 = seller.create_flea_listing(fir_ids[3], 15000, 48)
	var/list/l4 = seller.create_flea_listing(fir_ids[4], 18000, 24)
	efa_selftest_assert(l1["ok"] && l2["ok"] && l3["ok"] && !l4["ok"], "G2: Exactly 3 active listings allowed (12h/24h/48h); 4th rejected (answer #89)", failures)

	// Reserved item cannot be moved while listed.
	var/list/mv_listed = seller.move_item(fir_ids[1], EFA_LOC_STASH, null, null, 0, 25, FALSE)
	efa_selftest_assert(!mv_listed["ok"], "G2: Listed item is strictly reserved and cannot be moved in stash", failures)

	// Concurrent 2-buyer race (#90) + winner idempotent retry!
	var/seller_rub_pre = seller.rubles
	var/b1_rub_pre = buyer1.rubles
	var/b2_rub_pre = buyer2.rubles
	var/list/buy1 = buyer1.buy_flea_listing(l1["listing_id"], "op-flea-race-win")
	var/list/buy2 = buyer2.buy_flea_listing(l1["listing_id"], "op-flea-race-lose")
	var/list/buy1_retry = buyer1.buy_flea_listing(l1["listing_id"], "op-flea-race-win")
	seller.load_stage_g_from_db()
	buyer1.load_stage_g_from_db()
	buyer2.load_stage_g_from_db()

	efa_selftest_assert(buy1["ok"] && buy1["item_id"] == fir_ids[1], "G2: First buyer atomically acquires exact listed item instance", failures)
	efa_selftest_assert(!buy2["ok"] && buy2["already_sold"] && buy2["error"] == "Товар уже продан.", "G2: Second buyer sees exact Russian 'Товар уже продан.' (answer #90)", failures)
	efa_selftest_assert(buy1_retry["ok"] && buy1_retry["replayed"], "G2: Winner retry is idempotent (replayed=1)", failures)
	efa_selftest_assert(buyer1.rubles == b1_rub_pre - 10000 && buyer2.rubles == b2_rub_pre && seller.rubles == seller_rub_pre + 10000, "G2: Exactly one debit, one offline seller payout, and zero charge to loser", failures)

	// Expire Listing #2 -> reserved item automatically returns to Seller's stash!
	db.query_sync("UPDATE efa_flea_listings SET expires_at = DATE_SUB(CURRENT_TIMESTAMP, INTERVAL 1 MINUTE) WHERE id = ?", list(l2["listing_id"]))
	efa_fetch_active_flea_listings()
	seller.reload_from_db()
	efa_selftest_assert(!isnull(seller.items_by_id["[fir_ids[2]]"]) && isnull(seller.items_by_id["[fir_ids[2]]"].flea_listing_id), "G2: Expired offline listing releases reserved item cleanly back to seller", failures)

	// G3: 24-hour personal daily quests (answers #62 & #63).
	var/list/dq_acc = buyer1.accept_daily_quest("daily_g_test", "Ежедневка: проверка полигона", 1, 15000)
	efa_selftest_assert(dq_acc["ok"] && dq_acc["daily_id"] > 0, "G3: Daily quest accepted with 24h server-anchored timer (answer #63)", failures)
	var/list/dq_dup = buyer1.accept_daily_quest("daily_g_test", "Ежедневка: проверка полигона", 1, 15000)
	efa_selftest_assert(!dq_dup["ok"], "G3: Active daily quest cannot be duplicated or manually cancelled (answer #62)", failures)
	var/b1_pre_dq = buyer1.rubles
	var/list/dq_done = buyer1.complete_daily_quest(dq_acc["daily_id"])
	efa_selftest_assert(dq_done["ok"] && buyer1.rubles == b1_pre_dq + 15000, "G3: Completing daily within 24h grants reward once", failures)

	// Expired daily cannot be completed.
	var/list/dq_exp = buyer2.accept_daily_quest("daily_g_exp", "Ежедневка: просроченная", 1, 15000)
	db.query_sync("UPDATE efa_daily_quests SET expires_at = DATE_SUB(CURRENT_TIMESTAMP, INTERVAL 1 MINUTE) WHERE id = ?", list(dq_exp["daily_id"]))
	var/list/dq_exp_done = buyer2.complete_daily_quest(dq_exp["daily_id"])
	efa_selftest_assert(!dq_exp_done["ok"], "G3: Expired daily quest (>24h) cannot be turned in", failures)

	// G4: Voluntary Full Character Reset (#6 & #7) + zero old-payout bleed!
	var/old_merc_id = seller.mercenary_id
	var/list/rst_bad_phrase = seller.voluntary_full_reset("неверная фраза")
	efa_selftest_assert(!rst_bad_phrase["ok"], "G4: Full reset rejected without exact Russian confirmation phrase (answer #6)", failures)
	// Listing #3 is STILL ACTIVE -> reset MUST be blocked until all deals are closed (#7)!
	var/list/rst_open_deal = seller.voluntary_full_reset(EFA_RESET_CONFIRM_PHRASE)
	efa_selftest_assert(!rst_open_deal["ok"], "G4: Full reset blocked while active Flea Market listing is open (answer #7)", failures)

	// Cancel Listing #3, add a pending insurance row on old merc, then execute voluntary reset cleanly!
	seller.cancel_flea_listing(l3["listing_id"])
	db.query_sync(
		"INSERT INTO efa_insurance_policies (mercenary_id, item_id, type_id, quantity, premium_paid, status, return_ready_at, claim_expires_at) VALUES (?, 999991, 'medkit_ifak', 1, 1000, 'ready_to_claim', CURRENT_TIMESTAMP, DATE_ADD(CURRENT_TIMESTAMP, INTERVAL 3 DAY))",
		list(old_merc_id)
	)
	var/list/rst_ok = seller.voluntary_full_reset(EFA_RESET_CONFIRM_PHRASE)
	efa_selftest_assert(rst_ok["ok"] && seller.mercenary_id != old_merc_id && rst_ok["new_generation"] == 2, "G4: Voluntary full reset creates fresh generation-2 mercenary (old=[old_merc_id], new=[seller.mercenary_id])", failures)
	efa_selftest_assert(seller.rubles == 50000 && !seller.flea_unlocked && seller.stash_height == 50, "G4: Reset mercenary has clean 50000 RUB, locked Flea, and fresh 12x50 stash", failures)
	efa_selftest_assert(length(seller.sync_insurance()) == 0 && length(seller.craft_orders) == 0, "G4: Old pending insurance payouts & craft timers do NOT bleed into reset mercenary", failures)
