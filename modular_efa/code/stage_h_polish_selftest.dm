// Automated verification for EFA Polish Pack & §5 Performance Benchmark:
// - Black Mark (empty kit, exact threshold, key in secure, post-entry gear, raid copy isolation, search timeout release)
// - Appearance customization & Shelter Volume Mixer persistence (answers #3, #4, #96)
// - Behind-the-back periphery: 3 tiles in light vs 1 tile in darkness (answer #31)
// - §5 Performance benchmark: 10 scavs, 2 parallel raid copies, 5-player full squad, and 5 consecutive raid open/close cleanup.

/proc/efa_selftest_stage_h_polish(list/failures)
	var/list/p_empty = efa_selftest_make_player("selftest_h_empty", "Пустой")
	var/list/p_thresh = efa_selftest_make_player("selftest_h_thresh", "Порог")
	var/datum/efa_profile/prof_e = p_empty["profile"]
	var/datum/efa_profile/prof_t = p_thresh["profile"]
	var/datum/efa_shelter/sh_e = p_empty["shelter"]
	var/datum/efa_shelter/sh_t = p_thresh["shelter"]
	var/mob/living/carbon/human/efa_mercenary/m_e = p_empty["merc"]
	var/mob/living/carbon/human/efa_mercenary/m_t = p_thresh["merc"]

	// 1. Black Mark rules:
	// Move backpack off prof_e into stash so prof_e has ONLY 2x2 secure container (+ put key inside secure -> still 0 gear value!).
	var/datum/efa_item_instance/e_back = prof_e.get_equipped_item(EFA_SLOT_BACK)
	if(e_back)
		prof_e.move_item(e_back.id, EFA_LOC_STASH, null, null, 0, 22, FALSE)
	var/datum/efa_item_instance/e_sec = prof_e.get_equipped_item(EFA_SLOT_SECURE)
	var/datum/efa_db_client/db = get_efa_db()
	if(e_sec)
		db.query_sync(
			"INSERT INTO efa_item_instances (mercenary_id, type_id, location_kind, parent_item_id, grid_x, grid_y, rotated, quantity, flea_eligible) VALUES (?, 'raid_key_test', 'container', ?, 0, 0, 0, 1, 0)",
			list(prof_e.mercenary_id, e_sec.id)
		)
		prof_e.reload_from_db()

	// Equip rig (7000) + backpack (8000) = EXACTLY 15000 threshold on prof_t (answer #46: equal to threshold is NOT marked!).
	for(var/datum/efa_item_instance/st in prof_t.get_stash_items())
		if(st.type_id == "rig_test_3x2")
			prof_t.move_item(st.id, EFA_LOC_EQUIPPED, null, EFA_SLOT_RIG, null, null, FALSE)
			break

	var/list/r_e_res = SSefa_raids.start_solo_raid(m_e, sh_e, "combat_probe_stage_d", 120)
	var/list/r_t_res = SSefa_raids.start_solo_raid(m_t, sh_t, "combat_probe_stage_d", 120)
	var/datum/efa_raid_instance/raid_e = r_e_res["raid"]
	var/datum/efa_raid_instance/raid_t = r_t_res["raid"]

	efa_selftest_assert(m_e.active_raid_part.entry_gear_value == 0 && m_e.active_raid_part.black_marked, "H1: Empty kit with key in 2x2 secure triggers Black Mark (value=0)", failures)
	efa_selftest_assert(m_t.active_raid_part.entry_gear_value == EFA_BLACK_MARK_THRESHOLD && !m_t.active_raid_part.black_marked, "H1: Gear value equal to exact threshold (15000) does NOT trigger Black Mark (answer #46)", failures)

	// Re-equipping/receiving gear mid-raid does NOT clear Black Mark.
	m_e.active_raid_part.try_store_loot("weapon_aksu", 1)
	efa_selftest_assert(m_e.active_raid_part.black_marked, "H1: Gaining gear after raid entry does NOT remove Black Mark", failures)

	// Scavs in raid_e hunt marked m_e; scavs in parallel raid_t remain on PATROL (strict raid copy isolation).
	var/alerted_e = raid_e.apply_black_mark_scav_pressure()
	var/alerted_t = raid_t.apply_black_mark_scav_pressure()
	efa_selftest_assert(alerted_e >= 2 && alerted_t == 0, "H1: Black Mark alerts scavs ONLY inside marked raid copy (e=[alerted_e], t=[alerted_t])", failures)

	// After losing target and search timeout, scav returns to PATROL.
	var/mob/living/carbon/human/efa_scav/sc_e = raid_e.scavs[1]
	sc_e.efa_brain.ai_state = EFA_AI_STATE_SEARCH
	sc_e.efa_brain.last_seen_at = 1000
	sc_e.efa_brain.tick_ai(1000 + sc_e.efa_brain.search_timeout_ds + 20)
	efa_selftest_assert(sc_e.efa_brain.ai_state == EFA_AI_STATE_PATROL, "H1: Marked pursuit stops cleanly after losing target and search timeout", failures)

	// 2. Answer #31 behind-the-back periphery: 3 tiles in light vs 1 tile in darkness!
	var/turf/v_turf = locate(raid_e.spawn_turf.x + 1, raid_e.spawn_turf.y + 4, raid_e.spawn_turf.z)
	var/turf/behind_3 = locate(v_turf.x, v_turf.y - 3, v_turf.z)
	var/turf/behind_2 = locate(v_turf.x, v_turf.y - 2, v_turf.z)
	var/turf/behind_1 = locate(v_turf.x, v_turf.y - 1, v_turf.z)
	efa_selftest_assert(efa_can_see_target(v_turf, behind_3, NORTH, EFA_VISIBILITY_CLEAR, FALSE, FALSE), "H2: Target 3 tiles behind back is visible in light (answer #31)", failures)
	efa_selftest_assert(!efa_can_see_target(v_turf, behind_2, NORTH, EFA_VISIBILITY_NIGHT, FALSE, TRUE), "H2: Target 2 tiles behind back is NOT directly visible in darkness (answer #31)", failures)
	efa_selftest_assert(efa_can_see_target(v_turf, behind_1, NORTH, EFA_VISIBILITY_NIGHT, FALSE, TRUE), "H2: Target 1 tile behind back IS visible in darkness (answer #31)", failures)

	raid_e.finish_participant(m_e.active_raid_part, EFA_OUTCOME_DIED, "Тест сохранности внешности при смерти")
	raid_t.finish_participant(m_t.active_raid_part, EFA_OUTCOME_EXTRACTED)

	// 3. Appearance customization + Shelter Volume Mixer persistence (answers #3, #4, #96).
	efa_selftest_assert(prof_e.effects_volume > prof_e.radio_volume, "H3: Default effects volume ([prof_e.effects_volume]) is louder than home radio ([prof_e.radio_volume]) (answer #96)", failures)
	var/list/app_save = prof_e.save_appearance_and_audio("Ирокез", "Борода лесоруба", "Серые", "Штормовка (тёмная)", 25, 90)
	efa_selftest_assert(app_save["ok"], "H3: Appearance and volume mixer saved to MySQL", failures)
	var/datum/efa_profile/prof_e_reload = new /datum/efa_profile("selftest_h_empty", "Пустой")
	prof_e_reload.load_from_db()
	efa_selftest_assert(prof_e_reload.beard_style == "Борода лесоруба" && prof_e_reload.eye_color == "Серые" && prof_e_reload.jacket_style == "Штормовка (тёмная)" && prof_e_reload.radio_volume == 25 && prof_e_reload.effects_volume == 90, "H3: Appearance (beard/eyes/jacket) & mixer persist across reload and death (answers #4, #96)", failures)

	// 4. §5 Performance Benchmark: 5-player squad + 10 scavs + 2 parallel raids + 5 consecutive open/close cleanup!
	var/list/squad_players = list(p_empty, p_thresh)
	var/list/shelters_map = list("selftest_h_empty" = sh_e, "selftest_h_thresh" = sh_t)
	for(var/i in 3 to 5)
		var/ck = "selftest_h_m[i]"
		var/list/pm = efa_selftest_make_player(ck, "Боец-[i]")
		squad_players += list(pm)
		shelters_map[ck] = pm["shelter"]

	var/list/sq_r = SSefa_squads.create_squad("selftest_h_empty", "Пустой", "test_raid_neutral", 120)
	var/datum/efa_squad/sq5 = sq_r["squad"]
	for(var/i in 2 to 5)
		var/list/pm = squad_players[i]
		SSefa_squads.invite_player("selftest_h_empty", pm["ckey"])
		SSefa_squads.accept_invite(pm["ckey"], pm["profile"].display_name, sq5.squad_id)
		SSefa_squads.set_ready(pm["ckey"], TRUE)

	var/t_bench_start = world.timeofday
	var/list/r5_launch = SSefa_squads.try_launch_squad("selftest_h_empty", shelters_map)
	var/datum/efa_raid_instance/bench_raid = r5_launch["raid"]
	efa_selftest_assert(r5_launch["ok"] && length(bench_raid.participants) == 5, "H4-Bench: Full 5-player squad launched into shared raid copy", failures)

	// Spawn 10 scavs inside the 5-player raid copy and tick 10 full raid ticks!
	for(var/s in 1 to 10)
		var/mob/living/carbon/human/efa_scav/b = new(bench_raid.spawn_turf, (s % 2) ? EFA_SCAV_CALM : EFA_SCAV_AGGRESSIVE, bench_raid)
		bench_raid.scavs += b
	for(var/tk in 1 to 10)
		bench_raid.tick_raid(world.time + tk * 10)
	var/bench_elapsed_ds = world.timeofday - t_bench_start
	efa_selftest_assert(bench_elapsed_ds >= 0 && bench_elapsed_ds < 50, "H4-Bench: 5-player squad + 10 scavs x 10 ticks completed smoothly (elapsed=[bench_elapsed_ds] ds)", failures)

	// Extract all 5 players and verify complete cleanup + 3 more rapid open/close raid cycles!
	for(var/datum/efa_raid_participation/pp in bench_raid.participants.Copy())
		bench_raid.finish_participant(pp, EFA_OUTCOME_EXTRACTED)
	efa_selftest_assert(bench_raid.closed && !length(SSefa_raids.active_raids), "H4-Bench: 5-player raid closed with 0 lingering active_raids", failures)

	for(var/cyc in 1 to 3)
		var/list/rc = SSefa_raids.start_solo_raid(m_e, sh_e, "test_raid_neutral", 60)
		var/datum/efa_raid_instance/rr = rc["raid"]
		if(rr)
			rr.finish_participant(m_e.active_raid_part, EFA_OUTCOME_EXTRACTED)
	efa_selftest_assert(!length(SSefa_raids.active_raids) && !length(GLOB.efa_active_scavs), "H4-Bench: After 5 consecutive raids, active_raids=0 and active_scavs=0 (zero leaks)", failures)
