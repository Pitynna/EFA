// Automated headless Stage C verification suite for DreamDaemon + rust_g + MySQL 8.
// Tests: raid entry/lock/double-click/map-fail rollback, extraction countdown & cancel/restart,
// exact timer boundary (extraction wins), death with 2x2 secure container (flea_eligible=0) & quest item loss,
// 2x2 secure container anti-nesting rule (even empty backpack rejected), timeout death,
// terminal idempotency, two isolated raid copies, crash rollback preserving finished participations,
// and complete reservation/world cleanup.

/proc/efa_selftest_stage_c_full(list/failures)
	// 1. Setup Alpha & Beta profiles + shelters.
	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_c_alpha", "Рейдер Альфа")
	var/datum/efa_profile/beta = new /datum/efa_profile("selftest_c_beta", "Рейдер Бета")
	efa_selftest_assert(alpha.load_from_db(), "C1: Alpha profile loads with Stage C schema", failures)
	efa_selftest_assert(beta.load_from_db(), "C1: Beta profile loads with Stage C schema", failures)

	var/datum/efa_item_instance/alpha_secure = alpha.get_equipped_item(EFA_SLOT_SECURE)
	var/datum/efa_item_instance/alpha_bp = alpha.get_equipped_item(EFA_SLOT_BACK)
	efa_selftest_assert(!isnull(alpha_secure) && alpha_secure.type_id == "secure_container_2x2", "C1: Alpha has equipped 2x2 secure container", failures)
	efa_selftest_assert(!isnull(alpha_bp), "C1: Alpha has equipped starter backpack", failures)

	// 2. Secure container 2x2 strict rule (answer #17): empty backpack/rig MUST be rejected!
	var/datum/efa_item_instance/spare_empty_bp = null
	for(var/key in alpha.items_by_id)
		var/datum/efa_item_instance/cand = alpha.items_by_id[key]
		if(cand.type_id == "backpack_test_4x4" && cand.id != alpha_bp.id)
			spare_empty_bp = cand
			break
	var/list/sec_reject_bp = alpha.move_item(spare_empty_bp.id, EFA_LOC_CONTAINER, alpha_secure.id, null, 0, 0, FALSE)
	efa_selftest_assert(!sec_reject_bp["ok"], "C2: Empty backpack rejected from 2x2 secure container", failures)

	var/datum/efa_item_instance/alpha_rig = null
	for(var/key in alpha.items_by_id)
		var/datum/efa_item_instance/cand = alpha.items_by_id[key]
		if(cand.type_id == "rig_test_3x2")
			alpha_rig = cand
			break
	var/list/sec_reject_rig = alpha.move_item(alpha_rig.id, EFA_LOC_CONTAINER, alpha_secure.id, null, 0, 0, FALSE)
	efa_selftest_assert(!sec_reject_rig["ok"], "C2: Rig rejected from 2x2 secure container", failures)

	var/list/sec_unequip = alpha.auto_move_to_stash(alpha_secure.id)
	efa_selftest_assert(!sec_unequip["ok"], "C2: 2x2 secure container cannot be unequipped to stash", failures)

	// Load shelters (verify raid_door binds).
	var/datum/efa_shelter/shelter_a = new()
	shelter_a.owner_ckey = "selftest_c_alpha"
	shelter_a.profile = alpha
	efa_selftest_assert(!isnull(shelter_a.load_room()) && !isnull(shelter_a.raid_door), "C3: Shelter A loads with raid exit door bound", failures)

	var/datum/efa_shelter/shelter_b = new()
	shelter_b.owner_ckey = "selftest_c_beta"
	shelter_b.profile = beta
	efa_selftest_assert(!isnull(shelter_b.load_room()) && !isnull(shelter_b.raid_door), "C3: Shelter B loads with raid exit door bound", failures)

	var/mob/living/carbon/human/efa_mercenary/merc_a = new(shelter_a.spawn_point)
	merc_a.efa_profile = alpha
	var/mob/living/carbon/human/efa_mercenary/merc_b = new(shelter_b.spawn_point)
	merc_b.efa_profile = beta

	// 3. Map load failure restores access to gear cleanly.
	var/list/fail_start = SSefa_raids.start_solo_raid(merc_a, shelter_a, "test_raid_neutral", 120, "c-op-mapfail", TRUE)
	efa_selftest_assert(!fail_start["ok"] && isnull(alpha.active_participation_id) && isnull(alpha.get_equipped_item(EFA_SLOT_BACK).in_raid_participation_id), "C4: Map load failure cleanly unlocks gear and clears active participation", failures)

	// 4. RAID #1 (Alpha) — Extraction + double-click idempotency + locked gear + extract cancel/restart + FIR=1 + quest item + report.
	var/list/r1 = SSefa_raids.start_solo_raid(merc_a, shelter_a, "test_raid_neutral", 120, "c-op-r1")
	efa_selftest_assert(r1["ok"] && !r1["replayed"], "C5: Raid #1 starts cleanly", failures)
	var/datum/efa_raid_instance/raid1 = r1["raid"]
	var/datum/efa_raid_participation/part1 = r1["participation"]

	// Duplicate button click with same start_op_key must NOT create a 2nd participation.
	var/list/r1_dup = alpha.start_raid_in_db("c-op-r1", "test_raid_neutral", 120)
	efa_selftest_assert(r1_dup["ok"] && r1_dup["replayed"] && r1_dup["participation_id"] == part1.participation_id, "C5: Duplicate start_op_key replays same participation", failures)

	// Carried backpack MUST be locked against shelter stash moves while in raid.
	var/list/move_locked = alpha.auto_move_to_stash(alpha_bp.id)
	efa_selftest_assert(!move_locked["ok"], "C5: Carried gear locked against shelter moves while in raid", failures)

	// Pick up loot item into backpack and quest journal into separate quest inventory.
	var/list/loot_res = part1.try_store_loot("raid_key_test", 1, null, null, FALSE)
	efa_selftest_assert(loot_res["ok"], "C6: Looted raid_key_test into backpack during Raid #1", failures)
	part1.add_quest_item("test_quest_journal", "Тестовый квестовый журнал")

	// Enter extract zone -> countdown starts -> leave zone -> countdown cancels -> re-enter -> complete at EXACT raid end boundary (extraction wins!).
	var/turf/extract_t = raid1.extract_turfs[1]
	var/turf/outside_t = raid1.spawn_turf
	merc_a.forceMove(extract_t)
	raid1.tick_raid(raid1.started_at + 10)
	efa_selftest_assert(part1.in_extract_zone && !isnull(part1.extract_complete_at), "C6: Entering extract zone starts countdown", failures)

	merc_a.forceMove(outside_t)
	raid1.tick_raid(raid1.started_at + 20)
	efa_selftest_assert(!part1.in_extract_zone && isnull(part1.extract_complete_at), "C6: Leaving extract zone cancels countdown", failures)

	// Re-enter extract zone right at ends_at - EFA_RAID_EXTRACT_COUNTDOWN so extract_complete_at == ends_at!
	var/boundary_enter = raid1.ends_at - EFA_RAID_EXTRACT_COUNTDOWN
	merc_a.forceMove(extract_t)
	raid1.tick_raid(boundary_enter)
	efa_selftest_assert(part1.extract_complete_at == raid1.ends_at, "C6: Extract boundary aligns exactly with ends_at", failures)

	raid1.tick_raid(raid1.ends_at)
	efa_selftest_assert(part1.finished && part1.committed_outcome == EFA_OUTCOME_EXTRACTED, "C6: Exact boundary tick resolves in favor of extraction (answer #24)", failures)
	efa_selftest_assert(raid1.closed && isnull(raid1.reservation), "C6: Raid #1 closed and reservation freed after last player left", failures)
	efa_selftest_assert(get_turf(merc_a) == shelter_a.spawn_point && isnull(merc_a.active_raid_part), "C6: Alpha returned to shelter spawn point", failures)
	efa_selftest_assert(!isnull(shelter_a.last_raid_report) && shelter_a.last_raid_report["accuracy_text"] == "Выстрелов не было", "C6: Raid report shows meaningful 0-shot accuracy", failures)

	// Verify extracted raid_key_test has flea_eligible = TRUE and quest item saved to home quest stash!
	var/found_fir_key = FALSE
	for(var/key in alpha.items_by_id)
		var/datum/efa_item_instance/inst = alpha.items_by_id[key]
		if(inst.type_id == "raid_key_test" && inst.flea_eligible)
			found_fir_key = TRUE
			break
	efa_selftest_assert(found_fir_key, "C6: Extracted raid_key_test saved in DB with flea_eligible=1", failures)
	efa_selftest_assert(length(alpha.quest_stash_items) == 1 && alpha.quest_stash_items[1]["type_id"] == "test_quest_journal", "C6: Extracted quest journal persisted to home quest stash", failures)

	// 5. Two parallel isolated raid copies (Alpha in Raid #2, Beta in Raid #3) + Death with 2x2 secure container (flea_eligible=0) + quest loss!
	var/list/r2 = SSefa_raids.start_solo_raid(merc_a, shelter_a, "test_raid_neutral", 120, "c-op-r2-alpha")
	var/list/r3 = SSefa_raids.start_solo_raid(merc_b, shelter_b, "test_raid_neutral", 120, "c-op-r3-beta")
	efa_selftest_assert(r2["ok"] && r3["ok"], "C7: Two parallel raid copies start simultaneously", failures)
	var/datum/efa_raid_instance/raid2 = r2["raid"]
	var/datum/efa_raid_instance/raid3 = r3["raid"]
	var/datum/efa_raid_participation/part2 = r2["participation"]
	var/datum/efa_raid_participation/part3 = r3["participation"]
	efa_selftest_assert(raid2.raid_id != raid3.raid_id && raid2.spawn_turf != raid3.spawn_turf && raid2.raid_token != raid3.raid_token, "C7: Two raid copies occupy separate turf blocks and tokens", failures)

	// Alpha puts looted bolts inside 2x2 secure container AND picks up a quest item -> then DIES!
	var/list/sec_loot = part2.try_store_loot("bolts_pack", 5, null, null, TRUE)
	efa_selftest_assert(sec_loot["ok"] && sec_loot["slot"] == EFA_SLOT_SECURE, "C8: Alpha stores looted bolts in 2x2 secure container", failures)
	part2.add_quest_item("test_quest_journal_lost", "Потерянный журнал")
	part2.blood_lost = 350

	var/list/death_res = raid2.finish_participant(part2, EFA_OUTCOME_DIED, "Тестовая гибель", "Дикий тест", "7.62×39 ПС", "c-fin-r2-death")
	efa_selftest_assert(death_res["ok"] && death_res["committed_outcome"] == EFA_OUTCOME_DIED, "C8: Alpha death committed", failures)
	efa_selftest_assert(raid2.closed && !raid3.closed, "C8: Closing Alpha's raid copy does NOT affect Beta's parallel raid copy", failures)

	// Replaying finish (even trying to pass 'extracted'!) MUST NEVER overwrite committed death!
	var/list/replay_death = alpha.finish_participation_in_db("c-fin-r2-overwrite", part2.participation_id, EFA_OUTCOME_EXTRACTED, list(), list(), list())
	efa_selftest_assert(replay_death["ok"] && replay_death["replayed"] && replay_death["committed_outcome"] == EFA_OUTCOME_DIED, "C8: Terminal death outcome cannot be overwritten by repeated/conflicting finish", failures)

	// Verify death consequences: backpack lost, secure container bolts survived with flea_eligible=0, raid quest item NOT added to quest stash!
	efa_selftest_assert(isnull(alpha.get_equipped_item(EFA_SLOT_BACK)), "C8: Equipped backpack lost on death", failures)
	var/datum/efa_item_instance/sec_after_death = alpha.get_equipped_item(EFA_SLOT_SECURE)
	var/list/sec_children = alpha.get_container_children(sec_after_death.id)
	var/saved_non_fir_bolts = FALSE
	for(var/datum/efa_item_instance/ch in sec_children)
		if(ch.type_id == "bolts_pack" && ch.quantity == 5 && !ch.flea_eligible)
			saved_non_fir_bolts = TRUE
			break
	efa_selftest_assert(saved_non_fir_bolts, "C8: Secure container item survived death with flea_eligible=0 (cannot sell on flea)", failures)
	efa_selftest_assert(length(alpha.quest_stash_items) == 1, "C8: Raid quest item lost on death (home quest stash unchanged)", failures)
	efa_selftest_assert(shelter_a.last_raid_report["killer_name"] == "Дикий тест" && shelter_a.last_raid_report["killer_ammo"] == "7.62×39 ПС", "C8: Death report records killer and ammo", failures)

	// 6. Beta experiences TIMEOUT (raid expires 1 tick BEFORE extraction finishes!).
	merc_b.forceMove(raid3.extract_turfs[1])
	raid3.tick_raid(raid3.ends_at - EFA_RAID_EXTRACT_COUNTDOWN + 10)
	raid3.tick_raid(raid3.ends_at)
	efa_selftest_assert(part3.finished && part3.committed_outcome == EFA_OUTCOME_TIMEOUT, "C9: Raid expiring before extraction finishes results in timeout death", failures)
	efa_selftest_assert(raid3.closed && !length(SSefa_raids.active_raids), "C9: All raid copies closed and active_raids empty", failures)

	// 7. Prepare crash recovery test state:
	//    - Beta enters Raid #4 and FINISHES extraction (must stay extracted after crash recovery!).
	//    - Alpha equips spare backpack, enters Raid #5 and leaves it ACTIVE (simulating server crash mid-raid!).
	//    We also manually corrupt one locked item row in MySQL for Alpha's active raid to prove snapshot rollback restores exact pre-raid values!
	var/list/eq_spare = alpha.move_item(spare_empty_bp.id, EFA_LOC_EQUIPPED, null, EFA_SLOT_BACK, null, null, FALSE)
	efa_selftest_assert(eq_spare["ok"], "C10: Alpha equips spare backpack for crash test", failures)

	var/list/r4_beta = SSefa_raids.start_solo_raid(merc_b, shelter_b, "test_raid_neutral", 120, "c-op-r4-beta-extract")
	var/datum/efa_raid_instance/raid4 = r4_beta["raid"]
	var/datum/efa_raid_participation/part4 = r4_beta["participation"]
	part4.try_store_loot("raid_key_test", 1, null, null, TRUE)
	raid4.finish_participant(part4, EFA_OUTCOME_EXTRACTED, null, null, null, "c-fin-r4-beta-ok")
	efa_selftest_assert(part4.committed_outcome == EFA_OUTCOME_EXTRACTED, "C10: Beta completed extraction prior to crash", failures)

	var/list/r5_alpha = SSefa_raids.start_solo_raid(merc_a, shelter_a, "test_raid_neutral", 120, "c-op-r5-alpha-crash")
	efa_selftest_assert(r5_alpha["ok"], "C10: Alpha enters Raid #5 (left active to simulate server crash)", failures)
	// Simulate mid-raid consumption/change of Alpha's bolts inside secure container (quantity 5 -> 1) before crash!
	var/datum/efa_db_client/db = get_efa_db()
	db.query_sync("UPDATE efa_item_instances SET quantity = 1 WHERE mercenary_id = ? AND type_id = 'bolts_pack' AND parent_item_id = ?", list(alpha.mercenary_id, sec_after_death.id))

	// Leave Raid #5 ACTIVE in MySQL (do NOT call close_raid() — simulate hard crash!) so next DreamDaemon boot runs stage_c_crash_recover.
	qdel(merc_a)
	qdel(merc_b)

/proc/efa_selftest_stage_c_crash_recover(list/failures)
	// Run boot crash recovery on efa_test (simulating fresh DreamDaemon startup after crash).
	var/recovered = SSefa_raids.recover_crashed_raids()
	efa_selftest_assert(recovered == 1, "C11: Boot crash recovery rolled back exactly 1 unfinished participation (got [recovered])", failures)

	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_c_alpha", "Рейдер Альфа")
	var/datum/efa_profile/beta = new /datum/efa_profile("selftest_c_beta", "Рейдер Бета")
	efa_selftest_assert(alpha.load_from_db() && beta.load_from_db(), "C11: Alpha & Beta reload cleanly after crash recovery", failures)

	// Alpha must be back home, no active participation, pending_crash_notice = TRUE, spare backpack intact, AND secure container bolts restored from 1 -> 5!
	efa_selftest_assert(isnull(alpha.active_participation_id) && alpha.pending_crash_notice, "C11: Alpha cleared active participation and has pending crash notice", failures)
	efa_selftest_assert(!isnull(alpha.get_equipped_item(EFA_SLOT_BACK)), "C11: Alpha pre-raid backpack restored by snapshot", failures)

	var/datum/efa_item_instance/sec = alpha.get_equipped_item(EFA_SLOT_SECURE)
	var/bolts_restored_5 = FALSE
	for(var/datum/efa_item_instance/ch in alpha.get_container_children(sec.id))
		if(ch.type_id == "bolts_pack" && ch.quantity == 5)
			bolts_restored_5 = TRUE
			break
	efa_selftest_assert(bolts_restored_5, "C11: Alpha secure container contents rolled back to exact pre-raid snapshot (qty 1 -> 5)", failures)

	// Ack crash notice works cleanly.
	efa_selftest_assert(alpha.ack_crash_notice() && !alpha.pending_crash_notice, "C11: Crash notice acknowledged cleanly", failures)

	// Beta's ALREADY-COMMITTED extraction prior to crash MUST remain intact (still has extracted raid_key_test with flea_eligible=1 and pending_crash_notice=FALSE!).
	efa_selftest_assert(!beta.pending_crash_notice, "C11: Beta finished before crash so has no crash rollback notice", failures)
	var/beta_has_key = FALSE
	for(var/key in beta.items_by_id)
		var/datum/efa_item_instance/inst = beta.items_by_id[key]
		if(inst.type_id == "raid_key_test" && inst.flea_eligible)
			beta_has_key = TRUE
			break
	efa_selftest_assert(beta_has_key, "C11: Beta's already-committed extraction loot preserved untouched by crash recovery", failures)

	// Re-running crash recovery must be idempotent (0 recovered).
	var/recovered_again = SSefa_raids.recover_crashed_raids()
	efa_selftest_assert(recovered_again == 0, "C11: Second crash recovery pass is idempotent (0 recovered)", failures)
