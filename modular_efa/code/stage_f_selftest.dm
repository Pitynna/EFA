// Automated headless Stage F verification: squads (max 5, leader leave disbands, mid-prep unready cancels all),
// shared 1-copy group raid, no late-join, personal quest table copies, group objective credit incl. live disconnected body,
// friendly fire, carrying unconscious teammate to extract (no button, no separate report line), paid group exit,
// spectator mode (no inventory UI, blocks shelter until leaving), independent multi-raid overlap,
// cross-player item extraction + crash recovery single-instance ownership, and 7-day offline direct messaging.

/proc/efa_selftest_make_player(ckey_name, display_name)
	var/datum/efa_profile/prof = new /datum/efa_profile(ckey_name, display_name)
	prof.load_from_db()
	var/datum/efa_shelter/sh = new()
	sh.owner_ckey = ckey_name
	sh.profile = prof
	sh.load_room()
	var/mob/living/carbon/human/efa_mercenary/merc = new(sh.spawn_point)
	merc.ckey = null
	merc.real_name = display_name
	merc.efa_profile = prof
	sh.mercenary = merc
	return list("ckey" = ckey_name, "profile" = prof, "shelter" = sh, "merc" = merc)

/proc/efa_selftest_stage_f_full(list/failures)
	var/list/p1 = efa_selftest_make_player("selftest_f_p1", "Альфа-1")
	var/list/p2 = efa_selftest_make_player("selftest_f_p2", "Браво-2")
	var/list/p3 = efa_selftest_make_player("selftest_f_p3", "Чарли-3")
	var/datum/efa_profile/prof1 = p1["profile"]
	var/datum/efa_profile/prof2 = p2["profile"]
	var/datum/efa_profile/prof3 = p3["profile"]
	var/datum/efa_shelter/sh1 = p1["shelter"]
	var/datum/efa_shelter/sh2 = p2["shelter"]
	var/datum/efa_shelter/sh3 = p3["shelter"]
	var/mob/living/carbon/human/efa_mercenary/m1 = p1["merc"]
	var/mob/living/carbon/human/efa_mercenary/m2 = p2["merc"]
	var/mob/living/carbon/human/efa_mercenary/m3 = p3["merc"]
	efa_selftest_assert(prof1.loaded && prof2.loaded && prof3.loaded, "F1: Three distinct profiles loaded with Migration 004", failures)

	var/list/shelters = list(
		"selftest_f_p1" = sh1,
		"selftest_f_p2" = sh2,
		"selftest_f_p3" = sh3,
	)

	// F1: Squad creation, invite, max 5 limit (#83), leader leave disbands (#81).
	var/list/sq_res = SSefa_squads.create_squad("selftest_f_p1", "Альфа-1", "test_raid_neutral", 120)
	var/datum/efa_squad/sq1 = sq_res["squad"]
	efa_selftest_assert(sq_res["ok"] && !isnull(sq1), "F1: Leader creates squad", failures)
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p2")
	SSefa_squads.accept_invite("selftest_f_p2", "Браво-2", sq1.squad_id)
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p3")
	SSefa_squads.accept_invite("selftest_f_p3", "Чарли-3", sq1.squad_id)
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p4")
	SSefa_squads.accept_invite("selftest_f_p4", "Дельта-4", sq1.squad_id)
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p5")
	SSefa_squads.accept_invite("selftest_f_p5", "Эхо-5", sq1.squad_id)
	var/list/inv6 = SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p6")
	efa_selftest_assert(!inv6["ok"] && length(sq1.members) == EFA_MAX_SQUAD_SIZE, "F1: 6th invite rejected at max squad size 5 (answer #83)", failures)

	// Leader leaving before start disbands entire squad (#81).
	var/list/leave_res = SSefa_squads.leave_squad("selftest_f_p1")
	efa_selftest_assert(leave_res["ok"] && leave_res["disbanded"] && isnull(SSefa_squads.get_squad_for("selftest_f_p2")), "F1: Leader leaving before start disbands squad for all members (answer #81)", failures)

	// F1b: Mid-preparation readiness drop cancels launch for whole group (#82).
	var/list/sq2_res = SSefa_squads.create_squad("selftest_f_p1", "Альфа-1", "test_raid_neutral", 120)
	var/datum/efa_squad/sq2 = sq2_res["squad"]
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p2")
	SSefa_squads.accept_invite("selftest_f_p2", "Браво-2", sq2.squad_id)
	var/list/launch_unready = SSefa_squads.try_launch_squad("selftest_f_p1", shelters)
	efa_selftest_assert(!launch_unready["ok"], "F1: Squad cannot launch while member 2 is not ready", failures)
	SSefa_squads.set_ready("selftest_f_p2", TRUE)
	var/list/launch_cancel = SSefa_squads.try_launch_squad("selftest_f_p1", shelters, null, "selftest_f_p2")
	efa_selftest_assert(!launch_cancel["ok"] && launch_cancel["cancelled"] && !sq2.preparing, "F1: Readiness loss during preparation cancels launch for whole squad (answer #82)", failures)

	// F2: Both ready -> launch into ONE shared isolated raid copy; Player 3 cannot late-join (#84).
	SSefa_squads.set_ready("selftest_f_p2", TRUE)
	var/list/grp_res = SSefa_squads.try_launch_squad("selftest_f_p1", shelters)
	var/datum/efa_raid_instance/raid1 = grp_res["raid"]
	efa_selftest_assert(grp_res["ok"] && !isnull(raid1) && length(raid1.participants) == 2, "F2: Group launches into 1 shared raid copy with 2 participants", failures)
	efa_selftest_assert(m1.active_raid_part.raid_id == m2.active_raid_part.raid_id && m1.active_raid_part.participation_id != m2.active_raid_part.participation_id, "F2: Shared raid_id with distinct participation_ids", failures)

	var/list/late_p3 = SSefa_raids.try_late_join(m3, raid1.raid_id)
	efa_selftest_assert(!late_p3["ok"], "F2: Third player cannot late-join active raid (answer #84)", failures)
	var/list/reconn_p1 = SSefa_raids.try_late_join(m1, raid1.raid_id)
	efa_selftest_assert(reconn_p1["ok"] && reconn_p1["reconnected"], "F2: Active live participant can reconnect to own body (answer #8)", failures)

	// F3: Personal quest journal at same table + group objective credit to live disconnected player (#64) without kill credit.
	var/obj/item/efa_raid_quest_item/q_obj = null
	for(var/atom/A in raid1.spawned_objects)
		if(istype(A, /obj/item/efa_raid_quest_item))
			q_obj = A
			break
	efa_selftest_assert(!isnull(q_obj), "F3: Shared raid spawned quest journal on table", failures)
	if(q_obj)
		m1.forceMove(get_turf(q_obj))
		m2.forceMove(get_turf(q_obj))
		efa_selftest_assert(q_obj.attack_hand(m1) && !QDELETED(q_obj), "F3: Player 1 takes personal journal; object remains for Player 2", failures)
		efa_selftest_assert(!q_obj.attack_hand(m1), "F3: Player 1 cannot take duplicate personal journal", failures)
		efa_selftest_assert(q_obj.attack_hand(m2), "F3: Player 2 receives own personal journal from same table", failures)

	// Group objective across map while Player 2 is live & disconnected (client == null, answer #64).
	m2.forceMove(raid1.spawn_turf)
	var/credited = raid1.record_group_objective(m1.active_raid_part, "kill_scav_leader_group", TRUE)
	efa_selftest_assert(credited == 2 && ("kill_scav_leader_group" in m2.active_raid_part.group_objectives_completed), "F3: Group-flagged objective credits live disconnected teammate across map (answer #64)", failures)
	efa_selftest_assert(m1.active_raid_part.kills == 1 && m2.active_raid_part.kills == 0, "F3: Group objective does NOT grant personal kill credit to non-killer", failures)

	// F4: Friendly fire + spectator mode (#38 & #86) + personal death does NOT cancel teammate's quest.
	var/list/ff_hit = m1.efa_apply_friendly_fire(m2, 25, EFA_ZONE_CHEST, "5.45×39 ПС")
	efa_selftest_assert(ff_hit["ok"] && ff_hit["remaining_hp"] < 85, "F4: Friendly fire damages teammate in raid", failures)
	// Kill Player 2 -> Player 2 dies immediately, Player 1 keeps personal quest journal intact.
	var/list/ff_kill = m1.efa_apply_friendly_fire(m2, 200, EFA_ZONE_HEAD, "5.45×39 ПС")
	efa_selftest_assert(ff_kill["ok"] && m2.active_raid_part == null, "F4: Fatal friendly fire commits Player 2 death immediately", failures)
	efa_selftest_assert(length(m1.active_raid_part.raid_quest_item_ids) == 1, "F4: Player 2 personal death does NOT cancel Player 1 quest item", failures)

	// Player 2 enters spectator mode watching live Player 1 (#38 & #86).
	var/list/spec_on = m2.efa_enter_spectate(m1, raid1)
	efa_selftest_assert(spec_on["ok"] && m2.is_efa_spectating() && m2.efa_spectate_target == m1, "F5: Dead Player 2 spectates through live Player 1 eyes", failures)
	efa_selftest_assert(!m2.efa_can_view_spectate_inventory(), "F5: Spectator cannot view teammate inventory/inspect windows (answer #38)", failures)
	// While spectating, Player 2 cannot launch a new squad raid (shelter blocked until leaving spectate, answer #86).
	SSefa_squads.create_squad("selftest_f_p2", "Браво-2", "test_raid_neutral", 120)
	var/list/blocked_launch = SSefa_squads.try_launch_squad("selftest_f_p2", shelters)
	efa_selftest_assert(!blocked_launch["ok"], "F5: Shelter/new raid blocked while spectating (answer #86)", failures)
	SSefa_squads.leave_squad("selftest_f_p2")
	// Leave spectate -> returns to shelter cleanly.
	m2.efa_leave_spectate(sh2)
	efa_selftest_assert(!m2.is_efa_spectating(), "F5: Leaving spectate returns Player 2 to shelter cleanly", failures)

	// Finish Raid 1 by extracting Player 1.
	raid1.finish_participant(m1.active_raid_part, EFA_OUTCOME_EXTRACTED)
	efa_selftest_assert(raid1.closed && !length(SSefa_raids.active_raids), "F5: Raid 1 closes cleanly after last live participant extracts", failures)

	// F6: Carrying live unconscious teammate into extract (#27, #87) + independent multi-raid overlap!
	// Launch Raid 2 with Player 1 + Player 2.
	var/list/sq3_res = SSefa_squads.create_squad("selftest_f_p1", "Альфа-1", "test_raid_neutral", 60)
	var/datum/efa_squad/sq3 = sq3_res["squad"]
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p2")
	SSefa_squads.accept_invite("selftest_f_p2", "Браво-2", sq3.squad_id)
	SSefa_squads.set_ready("selftest_f_p2", TRUE)
	var/list/r2_res = SSefa_squads.try_launch_squad("selftest_f_p1", shelters)
	var/datum/efa_raid_instance/raid2 = r2_res["raid"]
	efa_selftest_assert(r2_res["ok"] && !isnull(raid2), "F6: Raid 2 launched for carry & overlap test", failures)

	// Player 2 is incapacitated (UNCONSCIOUS, still alive) -> Player 1 carries Player 2 into extract zone -> Player 2 extracts without pressing button!
	m2.set_stat(UNCONSCIOUS)
	m2.forceMove(get_turf(m1))
	var/list/carry_res = m1.efa_start_carry_ally(m2)
	efa_selftest_assert(carry_res["ok"], "F4: Player 1 picks up live unconscious teammate", failures)
	var/turf/ext_turf = raid2.extract_turfs[1]
	m1.efa_move_with_carried(ext_turf)
	// Tick extraction countdown for both Player 1 and carried unconscious Player 2.
	var/t_start = world.time + 10
	raid2.tick_raid(t_start)
	raid2.tick_raid(t_start + EFA_RAID_EXTRACT_COUNTDOWN)
	efa_selftest_assert(isnull(m1.active_raid_part) && isnull(m2.active_raid_part) && sh2.last_raid_report["outcome"] == EFA_OUTCOME_EXTRACTED, "F4: Carried unconscious teammate extracted automatically without button (answer #27)", failures)
	efa_selftest_assert(isnull(sh1.last_raid_report["carried_ally_saved"]), "F4: Carrier report has no separate line for carrying teammate (answer #87)", failures)

	// F6b: Independent overlap + Paid group exit (#88):
	// Launch Raid 3 with Player 1 + Player 2 (duration 30s). Player 1 pays & extracts via paid exit, then IMMEDIATELY launches Raid 4 with Player 3 while Player 2 stays in Raid 3 until timer!
	var/list/sq4_res = SSefa_squads.create_squad("selftest_f_p1", "Альфа-1", "test_raid_neutral", 30)
	var/datum/efa_squad/sq4 = sq4_res["squad"]
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p2")
	SSefa_squads.accept_invite("selftest_f_p2", "Браво-2", sq4.squad_id)
	SSefa_squads.set_ready("selftest_f_p2", TRUE)
	var/list/r3_res = SSefa_squads.try_launch_squad("selftest_f_p1", shelters)
	var/datum/efa_raid_instance/raid3 = r3_res["raid"]
	var/turf/paid_t = raid3.spawn_turf
	raid3.paid_extract_turfs = list(paid_t)
	m1.forceMove(paid_t)
	m2.forceMove(paid_t)
	var/list/pay1 = raid3.pay_for_group_exit(m1.active_raid_part, world.time)
	efa_selftest_assert(pay1["ok"], "F6: Player 1 pays for shared paid transport exit (answer #88)", failures)
	// Player 2 does NOT pay -> when shared timer fires, ONLY Player 1 extracts; Player 2 stays behind!
	raid3.tick_raid(raid3.paid_exit_depart_at)
	efa_selftest_assert(isnull(m1.active_raid_part) && !isnull(m2.active_raid_part) && !raid3.closed, "F6: Paid transport extracts only paying Player 1; non-paying Player 2 remains in Raid 3 (answer #88)", failures)

	// Player 1 immediately starts Raid 4 with Player 3 while Player 2 is still in Raid 3!
	var/list/sq5_res = SSefa_squads.create_squad("selftest_f_p1", "Альфа-1", "test_raid_neutral", 120)
	var/datum/efa_squad/sq5 = sq5_res["squad"]
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p3")
	SSefa_squads.accept_invite("selftest_f_p3", "Чарли-3", sq5.squad_id)
	SSefa_squads.set_ready("selftest_f_p3", TRUE)
	var/list/r4_res = SSefa_squads.try_launch_squad("selftest_f_p1", shelters)
	var/datum/efa_raid_instance/raid4 = r4_res["raid"]
	efa_selftest_assert(r4_res["ok"] && !isnull(raid4) && raid4.raid_id != raid3.raid_id, "F6: Extracted Player 1 immediately starts Raid 4 with Player 3 while Player 2 stays in Raid 3", failures)

	// Expire Raid 3 -> Player 2 times out and Raid 3 closes WITHOUT affecting Player 1's Raid 4!
	raid3.tick_raid(raid3.ends_at + 10)
	efa_selftest_assert(raid3.closed && isnull(m2.active_raid_part), "F6: Old Raid 3 expires and closes independently", failures)
	efa_selftest_assert(!raid4.closed && m1.active_raid_part.raid_id == raid4.raid_id && m3.active_raid_part.raid_id == raid4.raid_id, "F6: Closing old Raid 3 does NOT disturb Player 1 & Player 3 in new Raid 4", failures)
	raid4.finish_participant(m1.active_raid_part, EFA_OUTCOME_EXTRACTED)
	raid4.finish_participant(m3.active_raid_part, EFA_OUTCOME_EXTRACTED)

	// F8: 7-day Direct & Offline personal messaging (answer #85).
	var/list/dm_send = prof1.send_direct_message("selftest_f_p2", "Встречаемся у северного рубильника вечером!")
	efa_selftest_assert(dm_send["ok"] && dm_send["message_id"] > 0, "F8: Player 1 sends offline personal message to Player 2", failures)
	var/list/p2_inbox = prof2.fetch_direct_messages(TRUE)
	efa_selftest_assert(length(p2_inbox) == 1 && p2_inbox[1]["body"] == "Встречаемся у северного рубильника вечером!", "F8: Offline Player 2 receives message cleanly on next load", failures)
	// Simulate 8 days passing on that message -> purge removes it cleanly.
	var/datum/efa_db_client/db = get_efa_db()
	db.query_sync("UPDATE efa_direct_messages SET expires_at = DATE_SUB(CURRENT_TIMESTAMP, INTERVAL 1 DAY) WHERE id = ?", list(dm_send["message_id"]))
	var/list/p2_after_exp = prof2.fetch_direct_messages(FALSE)
	efa_selftest_assert(length(p2_after_exp) == 0, "F8: Messages older than 7 days are automatically purged (answer #85)", failures)

	// F7 SETUP: Cross-player item extraction + crash recovery single-instance ownership!
	// Equip a fresh identifiable item on Player 2 (their equipped backpack's IFAK or spare item), enter Raid 5 together:
	// Player 1 takes Player 2's exact item_id and extracts cleanly -> Raid 5 left ACTIVE with Player 2 inside to simulate crash!
	// Next DreamDaemon process (stage_f_crash_verify) runs boot crash recovery and verifies COUNT(id = X) == 1 owned ONLY by Player 1!
	prof2.reload_from_db()
	var/datum/efa_item_instance/p2_back = prof2.get_equipped_item(EFA_SLOT_BACK)
	if(!p2_back)
		// Equip spare backpack from stash if Player 2 lost initial backpack during earlier FF death test!
		for(var/datum/efa_item_instance/st_item in prof2.get_stash_items())
			if(st_item.type_id == "backpack_test_4x4")
				prof2.move_item(st_item.id, EFA_LOC_EQUIPPED, null, EFA_SLOT_BACK, null, null, FALSE)
				p2_back = prof2.get_equipped_item(EFA_SLOT_BACK)
				break
	efa_selftest_assert(!isnull(p2_back), "F7: Player 2 has equipped identifiable backpack for cross-player crash test", failures)
	var/stolen_item_id = p2_back ? p2_back.id : 0

	var/list/sq6_res = SSefa_squads.create_squad("selftest_f_p1", "Альфа-1", "test_raid_neutral", 120)
	var/datum/efa_squad/sq6 = sq6_res["squad"]
	SSefa_squads.invite_player("selftest_f_p1", "selftest_f_p2")
	SSefa_squads.accept_invite("selftest_f_p2", "Браво-2", sq6.squad_id)
	SSefa_squads.set_ready("selftest_f_p2", TRUE)
	var/list/r5_res = SSefa_squads.try_launch_squad("selftest_f_p1", shelters)
	var/datum/efa_raid_instance/raid5 = r5_res["raid"]
	efa_selftest_assert(r5_res["ok"] && !isnull(raid5), "F7: Raid 5 launched for cross-player ownership + crash test", failures)

	// Player 1 strips/takes Player 2's exact backpack instance and extracts!
	var/list/take_res = m1.active_raid_part.take_teammate_item(m2.active_raid_part, stolen_item_id)
	efa_selftest_assert(take_res["ok"], "F7: Player 1 takes Player 2's item_id=[stolen_item_id] in Raid 5", failures)
	raid5.finish_participant(m1.active_raid_part, EFA_OUTCOME_EXTRACTED)
	prof1.reload_from_db()
	efa_selftest_assert(!isnull(prof1.items_by_id["[stolen_item_id]"]), "F7: Extracted Player 1 now owns exact item_id=[stolen_item_id] in stash", failures)
	// Leave Player 2 active in Raid 5 and shutdown without finishing Raid 5 (simulated server crash!).
	efa_selftest_assert(!raid5.closed && !isnull(m2.active_raid_part), "F7: Player 2 left active in Raid 5 to simulate sudden server crash", failures)

/proc/efa_selftest_stage_f_crash_verify(list/failures)
	var/recovered = SSefa_raids.recover_crashed_raids()
	efa_selftest_assert(recovered == 1, "F7-Crash: Boot crash recovery rolled back exactly 1 unfinished participant (got [recovered])", failures)

	var/datum/efa_profile/prof1 = new /datum/efa_profile("selftest_f_p1", "Альфа-1")
	var/datum/efa_profile/prof2 = new /datum/efa_profile("selftest_f_p2", "Браво-2")
	efa_selftest_assert(prof1.load_from_db() && prof2.load_from_db(), "F7-Crash: Both profiles reload cleanly after crash recovery", failures)

	// Find the transferred backpack in Player 1's stash (flea_eligible=0, backpack_test_4x4) and verify Player 2 does NOT also have a duplicate!
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/q = db.query_sync(
		"SELECT id, mercenary_id FROM efa_item_instances WHERE type_id = 'backpack_test_4x4' AND mercenary_id IN (?, ?) ORDER BY id ASC",
		list(prof1.mercenary_id, prof2.mercenary_id)
	)
	var/p1_backpacks = 0
	var/p2_backpacks = 0
	var/list/seen_ids = list()
	var/dup_id = FALSE
	for(var/list/row in q.rows)
		var/iid = "[row["id"]]"
		if(iid in seen_ids)
			dup_id = TRUE
		seen_ids += iid
		if(text2num("[row["mercenary_id"]]") == prof1.mercenary_id)
			p1_backpacks++
		else
			p2_backpacks++
	efa_selftest_assert(!dup_id && p1_backpacks >= 3 && p2_backpacks == 0, "F7-Crash: Single-instance ownership preserved (p1_backpacks=[p1_backpacks], p2_backpacks=[p2_backpacks], no duplication after crash rollback)", failures)
	efa_selftest_assert(prof2.pending_crash_notice && isnull(prof2.active_participation_id), "F7-Crash: Player 2 cleared active raid and received crash rollback notice while keeping secure container intact", failures)
	efa_selftest_assert(!isnull(prof2.get_equipped_item(EFA_SLOT_SECURE)), "F7-Crash: Player 2 still has intact 2x2 secure container", failures)
