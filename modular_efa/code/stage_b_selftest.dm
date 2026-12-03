// Automated headless Stage B verification runner for DreamDaemon + rust_g + MySQL 8.
// Only runs when DreamDaemon is launched with -params "efa_selftest=<mode>&efa_test_db=efa_test".

#define EFA_SELFTEST_LOG "data/logs/efa_selftest_stage_b.log"

SUBSYSTEM_DEF(efa_selftest)
	name = "EFA Selftest"
	init_order = SS_INIT_TICKER - 1
	flags = SS_NO_FIRE

/datum/controller/subsystem/efa_selftest/Initialize()
	var/mode = world.params ? world.params["efa_selftest"] : null
	if(mode)
		var/test_db = world.params["efa_test_db"] || "efa_test"
		efa_run_selftest_mode(mode, test_db)
	return SS_INIT_SUCCESS

/proc/efa_maybe_run_selftest()
	return

/proc/efa_selftest_log(msg)
	var/line = "\[[time2text(world.realtime, "YYYY-MM-DD hh:mm:ss")]\] [msg]"
	log_world("EFA_SELFTEST: [msg]")
	text2file(line, EFA_SELFTEST_LOG)

/proc/efa_selftest_assert(condition, label, list/failures)
	if(condition)
		efa_selftest_log("PASS: [label]")
		return TRUE
	efa_selftest_log("FAIL: [label]")
	failures += label
	return FALSE

/proc/efa_run_selftest_mode(mode, test_db)
	if(fexists(EFA_SELFTEST_LOG))
		fdel(EFA_SELFTEST_LOG)

	var/datum/efa_db_client/db = get_efa_db()
	db.set_database_override(test_db)

	var/list/failures = list()
	efa_selftest_log("START mode=[mode] db=[test_db]")

	switch(mode)
		if("stage_b_write")
			efa_selftest_stage_b_write(failures)
		if("stage_b_verify_restart")
			efa_selftest_stage_b_verify_restart(failures)
		if("stage_b_offline")
			efa_selftest_stage_b_offline(failures)
		if("stage_c_full")
			efa_selftest_stage_c_full(failures)
		if("stage_c_crash_recover")
			efa_selftest_stage_c_crash_recover(failures)
		if("stage_d_full")
			efa_selftest_stage_d_full(failures)
		if("stage_e_full")
			efa_selftest_stage_e_full(failures)
		if("stage_e_verify_restart")
			efa_selftest_stage_e_verify_restart(failures)
		if("stage_f_full")
			efa_selftest_stage_f_full(failures)
		if("stage_f_crash_verify")
			efa_selftest_stage_f_crash_verify(failures)
		if("stage_g_full")
			efa_selftest_stage_g_full(failures)
		if("stage_h_polish")
			efa_selftest_stage_h_polish(failures)
		else
			failures += "unknown selftest mode: [mode]"

	if(length(failures))
		efa_selftest_log("RESULT=FAIL count=[length(failures)] details=[jointext(failures, "; ")]")
	else
		efa_selftest_log("RESULT=PASS")

	sleep(5)
	shutdown()

/proc/efa_selftest_stage_b_write(list/failures)
	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_alpha", "Тест Альфа")
	efa_selftest_assert(alpha.load_from_db(), "Alpha initial profile load from MySQL", failures)
	var/initial_count = length(alpha.items_by_id)
	efa_selftest_assert(initial_count == 14, "Alpha starter kit has exactly 14 items including 2x2 secure + Stage E hideout starter (got [initial_count])", failures)

	// Re-login must NOT duplicate starter kit.
	var/datum/efa_profile/alpha_relogin = new /datum/efa_profile("selftest_alpha", "Тест Альфа")
	efa_selftest_assert(alpha_relogin.load_from_db(), "Alpha second load succeeds", failures)
	efa_selftest_assert(alpha_relogin.mercenary_id == alpha.mercenary_id, "Alpha keeps same mercenary_id ([alpha.mercenary_id])", failures)
	efa_selftest_assert(length(alpha_relogin.items_by_id) == 14, "Alpha second load does not duplicate starter kit", failures)

	// Find equipped backpack and its nested IFAK medkit (340/400).
	var/datum/efa_item_instance/backpack = alpha.get_equipped_item(EFA_SLOT_BACK)
	efa_selftest_assert(!isnull(backpack) && backpack.type_id == "backpack_test_4x4", "Alpha has equipped backpack_test_4x4", failures)

	var/datum/efa_item_instance/ifak = null
	for(var/datum/efa_item_instance/child in alpha.get_container_children(backpack.id))
		if(child.type_id == "medkit_ifak")
			ifak = child
			break
	efa_selftest_assert(!isnull(ifak) && ifak.durability == 340 && ifak.max_durability == 400, "Backpack contains distinguishable IFAK (340/400)", failures)

	// 1. Move equipped backpack (with IFAK inside!) into stash at (7, 2) rotated=TRUE (free of spare backpack at 3..6,0..3).
	var/op1 = "selftest-op-backpack-to-stash"
	var/list/mv1 = alpha.move_item(backpack.id, EFA_LOC_STASH, null, null, 7, 2, TRUE, op1)
	efa_selftest_assert(mv1["ok"] && !mv1["replayed"], "Move backpack to stash (7,2,rot=1) committed", failures)
	var/ver_after_mv1 = alpha.stash_version

	// 2. Idempotent replay of op1 (lost response simulation).
	var/list/mv1_replay = alpha.move_item(backpack.id, EFA_LOC_STASH, null, null, 7, 2, TRUE, op1)
	efa_selftest_assert(mv1_replay["ok"] && mv1_replay["replayed"] && alpha.stash_version == ver_after_mv1, "Idempotent replay returns committed version without double-apply", failures)

	// 3. Move IFAK inside backpack to (2, 1) rotated=TRUE (horizontal 2x1).
	var/list/mv2 = alpha.move_item(ifak.id, EFA_LOC_CONTAINER, backpack.id, null, 2, 1, TRUE)
	efa_selftest_assert(mv2["ok"], "Move IFAK inside backpack to (2,1,rot=1) committed", failures)

	// 4. Simulated mid-transaction failure must roll back cleanly.
	var/ver_before_fail = alpha.stash_version
	var/list/mv_fail = alpha.move_item(backpack.id, EFA_LOC_STASH, null, null, 0, 10, FALSE, "selftest-op-mid-fail", TRUE)
	efa_selftest_assert(!mv_fail["ok"], "Simulated mid-tx failure returns error", failures)
	efa_selftest_assert(alpha.reload_from_db(), "Reload after mid-tx failure succeeds", failures)
	var/datum/efa_item_instance/bp_after_fail = alpha.get_item(backpack.id)
	efa_selftest_assert(alpha.stash_version == ver_before_fail && bp_after_fail.grid_x == 7 && bp_after_fail.grid_y == 2 && bp_after_fail.rotated, "Mid-tx failure rolled back completely in MySQL", failures)

	// 5. Overlap check: spare backpack is at (3,0) size 4x4 (occupies x=3..6, y=0..3). Moving backpack to (5,1) must fail.
	var/list/mv_overlap = alpha.move_item(backpack.id, EFA_LOC_STASH, null, null, 5, 1, FALSE)
	efa_selftest_assert(!mv_overlap["ok"], "Overlapping placement in stash rejected", failures)

	// 6. Out-of-bounds check (stash width 12 -> backpack 4x4 at x=9 exceeds width 12).
	var/list/mv_oob = alpha.move_item(backpack.id, EFA_LOC_STASH, null, null, 9, 0, FALSE)
	efa_selftest_assert(!mv_oob["ok"], "Out-of-bounds placement rejected", failures)

	// 7. Filled backpack cannot be nested inside another backpack, but empty backpack CAN be nested.
	var/datum/efa_item_instance/spare_bp = null
	for(var/key in alpha.items_by_id)
		var/datum/efa_item_instance/cand = alpha.items_by_id[key]
		if(cand.type_id == "backpack_test_4x4" && cand.id != backpack.id)
			spare_bp = cand
			break
	efa_selftest_assert(!isnull(spare_bp), "Alpha has spare empty backpack", failures)
	var/list/mv_filled_in_bp = alpha.move_item(backpack.id, EFA_LOC_CONTAINER, spare_bp.id, null, 0, 0, FALSE)
	efa_selftest_assert(!mv_filled_in_bp["ok"], "Filled backpack rejected from nesting inside another backpack", failures)

	// 8. Cycle guard: trying to put backpack inside its own child IFAK (or itself).
	var/list/mv_self = alpha.move_item(backpack.id, EFA_LOC_CONTAINER, backpack.id, null, 0, 0, FALSE)
	efa_selftest_assert(!mv_self["ok"], "Container self-nesting rejected", failures)

	// 9. Second profile isolation: Beta gets separate mercenary_id and own items.
	var/datum/efa_profile/beta = new /datum/efa_profile("selftest_beta", "Тест Бета")
	efa_selftest_assert(beta.load_from_db(), "Beta profile loads cleanly", failures)
	efa_selftest_assert(beta.mercenary_id != alpha.mercenary_id, "Beta has separate mercenary_id ([beta.mercenary_id] != [alpha.mercenary_id])", failures)
	efa_selftest_assert(isnull(beta.get_item(backpack.id)), "Beta cannot see Alpha's backpack instance", failures)

	// 10. Shelter physical room + two lockers share one logical stash + floor drop blocked.
	var/datum/efa_shelter/shelter = new()
	shelter.owner_ckey = "selftest_alpha"
	shelter.profile = alpha
	efa_selftest_assert(!isnull(shelter.load_room()), "Shelter map template loads with reservation", failures)
	efa_selftest_assert(length(shelter.lockers) == 2, "Shelter binds 2 lockers to one logical stash (got [length(shelter.lockers)])", failures)
	if(length(shelter.lockers) == 2)
		efa_selftest_assert(shelter.lockers[1].shelter == shelter && shelter.lockers[2].shelter == shelter, "Both lockers share identical shelter/profile reference", failures)

	var/mob/living/carbon/human/efa_mercenary/merc = new(shelter.spawn_point)
	merc.efa_profile = alpha
	var/obj/item/test_drop_item = new /obj/item/storage/backpack/efa_visual(merc)
	merc.equip_to_slot(test_drop_item, WEAR_BACK)
	var/dropped_ground = merc.drop_inv_item_on_ground(test_drop_item)
	var/dropped_turf = merc.drop_inv_item_to_loc(test_drop_item, get_turf(merc))
	efa_selftest_assert(!dropped_ground && !dropped_turf && merc.back == test_drop_item, "Dropping item on shelter floor is blocked and item remains on back", failures)
	qdel(merc)

/proc/efa_selftest_stage_b_verify_restart(list/failures)
	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_alpha", "Тест Альфа")
	efa_selftest_assert(alpha.load_from_db(), "Alpha loads cleanly after DreamDaemon + MySQL restart", failures)
	efa_selftest_assert(length(alpha.items_by_id) == 14, "Alpha still has exactly 14 items after restart (no duplicate starter kit)", failures)

	var/datum/efa_item_instance/backpack = null
	var/datum/efa_item_instance/ifak = null
	var/datum/efa_item_instance/rig = null
	for(var/key in alpha.items_by_id)
		var/datum/efa_item_instance/inst = alpha.items_by_id[key]
		if(inst.type_id == "backpack_test_4x4" && inst.location_kind == EFA_LOC_STASH && inst.grid_x == 7 && inst.grid_y == 2)
			backpack = inst
		if(inst.type_id == "medkit_ifak")
			ifak = inst
		if(inst.type_id == "rig_test_3x2")
			rig = inst

	efa_selftest_assert(!isnull(backpack) && backpack.rotated, "Moved backpack survived restart at stash (7,2) with rotated=1", failures)
	efa_selftest_assert(!isnull(ifak) && !isnull(backpack) && ifak.location_kind == EFA_LOC_CONTAINER && ifak.parent_item_id == backpack.id && ifak.grid_x == 2 && ifak.grid_y == 1 && ifak.rotated && ifak.durability == 340 && ifak.max_durability == 400, "Nested IFAK survived restart inside same backpack at (2,1,rot=1) with 340/400 durability", failures)
	efa_selftest_assert(!isnull(rig) && rig.location_kind == EFA_LOC_STASH && length(alpha.get_container_children(rig.id)) == 1, "Filled tactical rig survived restart in stash with bolts inside", failures)

/proc/efa_selftest_stage_b_offline(list/failures)
	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_alpha", "Тест Альфа")
	var/ok = alpha.load_from_db()
	efa_selftest_assert(!ok && !alpha.loaded && alpha.load_error == "Не удалось открыть схрон", "Offline MySQL returns Russian error 'Не удалось открыть схрон' and does not create empty profile", failures)
