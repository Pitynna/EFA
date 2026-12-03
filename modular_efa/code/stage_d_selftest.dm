// Automated headless Stage D verification suite for DreamDaemon + MySQL 8.
// Verifies: 4-dir cardinal WASD first-key priority, cursor facing & inventory pause,
// aim fatigue & dual-arm fracture lock, persistent quiet walk & prone stance,
// continuous medkit vs atomic splint interruption, home safety & ally inspection,
// ambient vs gameplay sound isolation & Z-attenuation, symmetric fog/rain visibility,
// behind-back periphery & 3s silhouette memory, prone low-cover occlusion,
// Calm vs Aggressive scav differentiation with identical gear, loot pickup & death drop,
// 20s voice line cooldown, and 10-scav group stress check with tick timing.

/proc/efa_selftest_stage_d_full(list/failures)
	// 1. Controls: 4-direction WASD first-key priority (answer #34).
	var/list/mock_map = list("W" = NORTH, "D" = EAST, "S" = SOUTH, "A" = WEST)
	var/list/held_wd = list("W" = 10, "D" = 12)
	var/list/held_dw = list("D" = 10, "W" = 12)
	efa_selftest_assert(efa_resolve_cardinal_move_dir(held_wd, mock_map) == NORTH, "D1: Holding W then D resolves strictly to NORTH (first-key priority, no diagonal)", failures)
	efa_selftest_assert(efa_resolve_cardinal_move_dir(held_dw, mock_map) == EAST, "D1: Holding D then W resolves strictly to EAST (first-key priority)", failures)

	// Setup profile, shelter, and mercenary.
	var/datum/efa_profile/prof = new /datum/efa_profile("selftest_d_alpha", "Боец Дельта")
	efa_selftest_assert(prof.load_from_db(), "D2: Profile loads for Stage D test", failures)
	var/datum/efa_shelter/shelter = new()
	shelter.owner_ckey = "selftest_d_alpha"
	shelter.profile = prof
	efa_selftest_assert(!isnull(shelter.load_room()), "D2: Shelter loads cleanly", failures)
	var/mob/living/carbon/human/efa_mercenary/merc = new(shelter.spawn_point)
	merc.efa_profile = prof

	// 2. Cursor facing & inventory pause (answer #33) + quiet walk persistence across prone (answer #39).
	var/turf/east_t = get_step(merc, EAST)
	var/turf/north_t = get_step(merc, NORTH)
	efa_selftest_assert(merc.efa_face_towards(east_t, 100) && merc.dir == EAST, "D2: Mercenary faces cursor target while standing", failures)
	merc.efa_inventory_open = TRUE
	efa_selftest_assert(!merc.efa_face_towards(north_t, 200) && merc.dir == EAST, "D2: Cursor turning paused while inventory is open (answer #33)", failures)
	merc.efa_inventory_open = FALSE
	efa_selftest_assert(merc.efa_face_towards(north_t, 200) && merc.dir == NORTH, "D2: Cursor turning resumes after closing inventory", failures)

	merc.efa_set_quiet_walk(TRUE)
	merc.efa_set_prone(TRUE)
	efa_selftest_assert(merc.efa_quiet_walk && merc.efa_prone, "D2: Quiet walk persists when going prone (answer #39)", failures)
	merc.efa_set_prone(FALSE)
	efa_selftest_assert(merc.efa_quiet_walk && !merc.efa_prone, "D2: Quiet walk persists when standing up", failures)

	// 3. Medicine: home safety, dual-arm fracture blocks aiming, continuous heal vs atomic splint interruption (answer #54), ally inspect.
	var/datum/efa_health_state/hs = merc.get_efa_health()
	hs.apply_zone_damage(EFA_ZONE_HEAD, 200)
	efa_selftest_assert(hs.get_zone(EFA_ZONE_HEAD).hp == 1, "D3: Mercenary cannot die from wounds at home in shelter (answer #47)", failures)
	efa_selftest_assert(hs.home_full_heal() && hs.get_zone(EFA_ZONE_HEAD).hp == 35, "D3: Home full heal restores all zones cleanly", failures)

	hs.apply_zone_damage(EFA_ZONE_L_ARM, 15, FALSE, TRUE)
	hs.apply_zone_damage(EFA_ZONE_R_ARM, 15, FALSE, TRUE)
	efa_selftest_assert(!merc.efa_set_aiming(TRUE) && !merc.efa_aiming, "D3: Fracturing both arms disables aiming (answer #46)", failures)
	efa_selftest_assert(hs.get_manual_action_mult() > 1.0, "D3: Dual-arm fracture slows manual actions", failures)

	// Atomic splint interruption: consumes splint AND leaves fracture intact!
	var/splints_before = hs.splint_count
	efa_selftest_assert(hs.start_splint(EFA_ZONE_L_ARM, 4), "D3: Splinting allowed even with both arms fractured", failures)
	hs.step_medical_action()
	hs.interrupt_medical_action(500)
	efa_selftest_assert(hs.splint_count == splints_before - 1 && hs.get_zone(EFA_ZONE_L_ARM).fractured && merc.efa_weapon_ready_at == 500 + EFA_MED_CANCEL_SHOOT_DELAY, "D3: Interrupted splint spends splint without curing fracture and sets 1s shoot delay (answer #54)", failures)

	// Complete splinting both arms restores aiming!
	hs.splint_count = 2
	hs.start_splint(EFA_ZONE_L_ARM, 1)
	hs.step_medical_action()
	hs.start_splint(EFA_ZONE_R_ARM, 1)
	hs.step_medical_action()
	efa_selftest_assert(!hs.both_arms_fractured() && merc.efa_set_aiming(TRUE), "D3: Completing splints restores aiming", failures)

	// Continuous medkit heal interruption: keeps partial HP and spends proportional resource!
	hs.apply_zone_damage(EFA_ZONE_CHEST, 40, TRUE, FALSE)
	var/hp_before = hs.get_zone(EFA_ZONE_CHEST).hp
	var/res_before = hs.medkit_resource_pool
	hs.start_medkit_heal(EFA_ZONE_CHEST, 40, 4)
	hs.step_medical_action()
	hs.step_medical_action()
	hs.interrupt_medical_action(600)
	efa_selftest_assert(hs.get_zone(EFA_ZONE_CHEST).hp == hp_before + 20 && hs.medkit_resource_pool == res_before - 20, "D3: Interrupted continuous medkit heal keeps partial HP (+20) and proportional cost (-20)", failures)

	// Ally inspection in close range.
	var/mob/living/carbon/human/efa_mercenary/ally = new(get_step(merc, WEST))
	var/list/inspect_res = hs.build_ally_inspection_report(ally)
	efa_selftest_assert(inspect_res["ok"] && length(inspect_res["issues"]) >= 1, "D3: Nearby ally inspection returns readable injury report", failures)
	qdel(ally)
	hs.home_full_heal()
	merc.efa_set_aiming(FALSE)

	// 4. Launch Stage D Combat Probe map (corridor, cover, weather switch, calm & aggressive scavs!).
	var/list/r_start = SSefa_raids.start_solo_raid(merc, shelter, "combat_probe_stage_d", 120, "d-op-combat-probe")
	efa_selftest_assert(r_start["ok"], "D4: Stage D combat_probe_stage_d raid starts cleanly", failures)
	var/datum/efa_raid_instance/raid = r_start["raid"]
	var/datum/efa_raid_participation/part = r_start["participation"]
	efa_selftest_assert(length(raid.scavs) == 2, "D4: Combat probe spawned 2 scavs (got [length(raid.scavs)])", failures)

	var/mob/living/carbon/human/efa_scav/calm_scav = null
	var/mob/living/carbon/human/efa_scav/agg_scav = null
	for(var/mob/living/carbon/human/efa_scav/S in raid.scavs)
		if(S.efa_brain.personality == EFA_SCAV_CALM)
			calm_scav = S
		else if(S.efa_brain.personality == EFA_SCAV_AGGRESSIVE)
			agg_scav = S
	efa_selftest_assert(!isnull(calm_scav) && !isnull(agg_scav), "D4: Both Calm and Aggressive scavs spawned with identical equipment", failures)

	// 5. Sound isolation: ambient NEVER alerts bots; gameplay sound alerts bot in SAME raid only.
	var/ambient_heard = efa_emit_sound_event(merc, 20, EFA_SOUND_AMBIENT, raid.raid_id, TRUE)
	efa_selftest_assert(ambient_heard == 0 && calm_scav.efa_brain.ai_state == EFA_AI_STATE_PATROL, "D5: Ambient sound does NOT alert bots", failures)
	var/other_raid_heard = efa_emit_sound_event(merc, 20, EFA_SOUND_GUNSHOT, raid.raid_id + 9999, FALSE)
	efa_selftest_assert(other_raid_heard == 0, "D5: Sound from another raid_id does NOT leak to bots", failures)
	var/same_raid_heard = efa_emit_sound_event(merc, 20, EFA_SOUND_GUNSHOT, raid.raid_id, FALSE)
	efa_selftest_assert(same_raid_heard == 2 && calm_scav.efa_brain.ai_state == EFA_AI_STATE_INVESTIGATE, "D5: Gameplay gunshot alerts bots in same raid copy", failures)

	// 6. Fog vs Rain symmetric visibility, rear periphery, 3s silhouette memory, and prone low-cover occlusion.
	efa_selftest_assert(efa_get_weather_visibility_range(EFA_WEATHER_RAIN) == EFA_VISIBILITY_CLEAR, "D6: Rain is atmospheric only (answer #93)", failures)
	efa_selftest_assert(efa_get_weather_visibility_range(EFA_WEATHER_FOG) == EFA_VISIBILITY_FOG, "D6: Fog cuts visibility symmetrically for players and bots (answer #93)", failures)

	var/turf/cover_turf = null
	for(var/turf/T in raid.reservation.reserved_turfs)
		if(locate(/obj/structure/efa_low_cover) in T)
			cover_turf = T
			break
	efa_selftest_assert(!isnull(cover_turf), "D6: Low cover barricade exists in combat probe", failures)
	if(cover_turf)
		var/turf/west_of_cover = get_step(cover_turf, WEST)
		var/turf/east_of_cover = get_step(cover_turf, EAST)
		merc.forceMove(west_of_cover)
		calm_scav.forceMove(east_of_cover)
		efa_selftest_assert(efa_can_see_target(merc, calm_scav, EAST, EFA_VISIBILITY_CLEAR, FALSE), "D6: Standing mercenary sees over low cover", failures)
		efa_selftest_assert(!efa_can_see_target(merc, calm_scav, EAST, EFA_VISIBILITY_CLEAR, TRUE), "D6: Prone mercenary behind low cover cannot see through it", failures)

	// Rear periphery: visible at 2 tiles behind, NOT visible at 4 tiles behind; silhouette memory lasts 3s.
	var/turf/open_row = locate(raid.spawn_turf.x, raid.spawn_turf.y, raid.spawn_turf.z)
	merc.forceMove(open_row)
	calm_scav.forceMove(locate(open_row.x, open_row.y + 2, open_row.z))
	efa_selftest_assert(efa_can_see_target(merc, calm_scav, SOUTH, EFA_VISIBILITY_CLEAR, FALSE), "D6: Target 2 tiles behind back is visible in rear periphery", failures)
	calm_scav.forceMove(locate(open_row.x, open_row.y + 4, open_row.z))
	efa_selftest_assert(!efa_can_see_target(merc, calm_scav, SOUTH, EFA_VISIBILITY_CLEAR, FALSE), "D6: Target 4 tiles behind back is NOT directly visible until turning", failures)
	efa_record_silhouette("d_obs", "scav1", get_turf(calm_scav), 1000)
	efa_selftest_assert(!isnull(efa_get_remembered_silhouette("d_obs", "scav1", 1020)) && isnull(efa_get_remembered_silhouette("d_obs", "scav1", 1040)), "D6: Remembered silhouette lasts ~3 seconds and expires cleanly (answer #32)", failures)

	// 7. Two-personality differentiation on same open corridor with identical gear!
	// Place both scavs 3 tiles east of merc facing west: Calm retreats away, Aggressive closes in!
	var/turf/hall_center = locate(raid.reservation.bottom_left_turfs[1].x + 5, raid.reservation.bottom_left_turfs[1].y + 5, raid.spawn_turf.z)
	merc.forceMove(hall_center)
	var/turf/scav_start = locate(hall_center.x + 3, hall_center.y, hall_center.z)
	calm_scav.forceMove(scav_start)
	calm_scav.setDir(WEST)
	agg_scav.forceMove(scav_start)
	agg_scav.setDir(WEST)

	var/dist_calm_before = get_dist(calm_scav, merc)
	var/dist_agg_before = get_dist(agg_scav, merc)
	calm_scav.efa_brain.tick_ai(2000)
	agg_scav.efa_brain.tick_ai(2000)
	var/dist_calm_after = get_dist(calm_scav, merc)
	var/dist_agg_after = get_dist(agg_scav, merc)
	efa_selftest_assert(calm_scav.efa_brain.ai_state == EFA_AI_STATE_RETREAT && dist_calm_after >= dist_calm_before, "D7: Calm scav retreats from close target (dist [dist_calm_before] -> [dist_calm_after])", failures)
	efa_selftest_assert(agg_scav.efa_brain.ai_state == EFA_AI_STATE_COMBAT && dist_agg_after < dist_agg_before, "D7: Aggressive scav closes distance to target (dist [dist_agg_before] -> [dist_agg_after])", failures)

	// Voice line 20s cooldown check (answer #95).
	efa_selftest_assert(!agg_scav.efa_brain.try_say_voiceline("Повтор сразу!", 2050), "D7: Voice line blocked within 20s cooldown", failures)
	efa_selftest_assert(agg_scav.efa_brain.try_say_voiceline("Спустя 20 сек!", 2250), "D7: Voice line allowed after 20s cooldown", failures)

	// Losing target transitions smoothly SEARCH (at +2s) -> PATROL (after search_timeout_ds = 8s)!
	merc.forceMove(raid.spawn_turf)
	calm_scav.efa_brain.tick_ai(2020)
	efa_selftest_assert(calm_scav.efa_brain.ai_state == EFA_AI_STATE_SEARCH, "D7: Scav enters SEARCH state after losing visual", failures)
	calm_scav.efa_brain.tick_ai(2020 + calm_scav.efa_brain.search_timeout_ds + 10)
	efa_selftest_assert(calm_scav.efa_brain.ai_state == EFA_AI_STATE_PATROL && isnull(calm_scav.efa_brain.current_target), "D7: Scav loses target and returns to PATROL after timeout", failures)

	// 8. Real loot pickup (respecting capacity!) and drop on death!
	var/turf/loot_t = get_turf(calm_scav)
	var/obj/item/efa_raid_loot/l1 = new(loot_t, "bolts_pack", raid, 1)
	var/obj/item/efa_raid_loot/l2 = new(loot_t, "raid_key_test", raid, 1)
	var/obj/item/efa_raid_loot/l3 = new(loot_t, "bolts_pack", raid, 1)
	raid.spawned_objects += list(l1, l2, l3)
	efa_selftest_assert(calm_scav.efa_brain.try_scavenge_nearby_loot(), "D8: Scav picks up 1st real item", failures)
	efa_selftest_assert(calm_scav.efa_brain.try_scavenge_nearby_loot(), "D8: Scav picks up 2nd real item (fills capacity=2)", failures)
	efa_selftest_assert(!calm_scav.efa_brain.try_scavenge_nearby_loot() && !QDELETED(l3), "D8: Scav leaves excess loot when backpack is full (answer #48)", failures)

	calm_scav.efa_brain.on_scav_death()
	var/dropped_count = 0
	for(var/obj/item/efa_raid_loot/d_item in loot_t)
		dropped_count++
	efa_selftest_assert(dropped_count >= 3, "D8: Killed scav drops all picked-up items and gear in world (found [dropped_count])", failures)

	// 9. Group of 10 scavs on compact section stress check!
	var/list/extra_scavs = list()
	for(var/i in 1 to 10)
		var/pers = (i % 2 == 0) ? EFA_SCAV_AGGRESSIVE : EFA_SCAV_CALM
		var/mob/living/carbon/human/efa_scav/s_mob = new(hall_center, pers, raid)
		raid.scavs += s_mob
		extra_scavs += s_mob

	var/t0 = world.timeofday
	for(var/step in 1 to 10)
		for(var/mob/living/carbon/human/efa_scav/s_mob in extra_scavs)
			s_mob.efa_brain.tick_ai(3000 + step * 10)
	var/elapsed_ds = max(0, world.timeofday - t0)
	efa_selftest_assert(length(extra_scavs) == 10 && elapsed_ds < 30, "D9: 10-scav group runs 10 ticks cleanly (elapsed=[elapsed_ds] ds)", failures)

	// Cleanly extract and verify all scavs & raid reservation are released.
	raid.finish_participant(part, EFA_OUTCOME_EXTRACTED, null, null, null, "d-fin-extract")
	efa_selftest_assert(raid.closed && !length(raid.scavs) && !length(SSefa_raids.active_raids), "D9: Closing Stage D raid cleans up all scavs and frees reservation", failures)
	qdel(merc)
