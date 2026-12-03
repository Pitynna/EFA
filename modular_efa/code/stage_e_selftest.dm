// Automated headless Stage E verification suite for DreamDaemon + rust_g + MySQL 8.
// Tests: conditional exit (closed -> switch -> open), gradual per-player loot container search
// (single searcher lock, resume for same player, 0 for 2nd player, instant aim after close),
// swappable armor plate preserving damage, Zavkhoz journal quest (lose -> extract -> turn in -> no double reward -> permanent offer unlock),
// exact field skill death penalty (10+2 -> 9+92, home charisma untouched),
// weapon workbench conflict explanation, preset save/reload across restart, full-stash safe detach check,
// and hideout generator/fuel/upgrade/real-time craft order (pause without fuel, resume with fuel, raid acceleration, claim once).

/proc/efa_selftest_stage_e_full(list/failures)
	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_e_alpha", "Игрок Этапа E")
	var/datum/efa_profile/beta = new /datum/efa_profile("selftest_e_beta", "Второй Игрок E")
	efa_selftest_assert(alpha.load_from_db() && beta.load_from_db(), "E1: Alpha & Beta profiles load with Migration 003", failures)

	// Verify 2 starter fuel canisters exist in stash.
	var/fuel_cans = 0
	for(var/datum/efa_item_instance/it in alpha.get_stash_items())
		if(it.type_id == "fuel_canister")
			fuel_cans++
	efa_selftest_assert(fuel_cans == 2, "E1: Starter hideout kit grants exactly 2 fuel canisters (got [fuel_cans])", failures)

	// Load shelter & verify all 5 Stage E stations bind cleanly.
	var/datum/efa_shelter/sh = new()
	sh.owner_ckey = "selftest_e_alpha"
	sh.profile = alpha
	efa_selftest_assert(!isnull(sh.load_room()) && !isnull(sh.comms_laptop) && !isnull(sh.workbench) && !isnull(sh.generator), "E1: Shelter binds Zavkhoz laptop, workbench, and generator stations", failures)

	var/mob/living/carbon/human/efa_mercenary/merc_a = new(sh.spawn_point)
	merc_a.ckey = "selftest_e_alpha"
	merc_a.efa_profile = alpha
	var/mob/living/carbon/human/efa_mercenary/merc_b = new(sh.spawn_point)
	merc_b.ckey = "selftest_e_beta"
	merc_b.efa_profile = beta

	// 2. Armor vest + swappable plate preserving damage (Stage E #2).
	var/datum/efa_armor_state/armor = merc_a.get_efa_armor()
	var/reduced = armor.absorb_hit(EFA_ZONE_CHEST, 30)
	efa_selftest_assert(reduced < 30 && armor.plate_durability < 50 && armor.vest_durability < 60, "E2: Chest hit damages both plate and vest while reducing HP damage", failures)
	var/damaged_plate_hp = armor.plate_durability
	var/list/old_plate = armor.swap_plate("Свежая плита кл. 4", 50, 50)
	efa_selftest_assert(old_plate["durability"] == damaged_plate_hp && armor.plate_durability == 50, "E2: Swapping armor plate in raid preserves old plate's exact damage ([damaged_plate_hp])", failures)
	efa_selftest_assert(findtext(armor.get_examine_summary(), "грудь и живот"), "E2: Armor examine explicitly states stomach coverage", failures)

	// 3. Zavkhoz quest accept + Raid #1 (conditional exit + gradual per-player container search + extract journal!).
	var/list/q_acc = alpha.accept_quest(EFA_QUEST_JOURNAL_1)
	efa_selftest_assert(q_acc["ok"] && findtext(q_acc["dialogue"], "журнал"), "E3: Zavkhoz quest accepted with full Russian dialogue", failures)
	// Locked offer cannot be bought before completing quest.
	var/list/buy_locked = alpha.buy_trader_offer("offer_aksu_mod")
	efa_selftest_assert(!buy_locked["ok"], "E3: Locked AKSU reward offer rejected before quest completion", failures)

	var/list/r_start = SSefa_raids.start_solo_raid(merc_a, sh, "test_raid_neutral", 120, "e-op-r1")
	efa_selftest_assert(r_start["ok"], "E3: Raid starts cleanly on test_raid_neutral", failures)
	var/datum/efa_raid_instance/raid = r_start["raid"]
	var/datum/efa_raid_participation/part = r_start["participation"]

	// Find searchable loot container and conditional exit switch/zone!
	var/obj/structure/efa_loot_container/loot_box = null
	var/obj/structure/efa_conditional_exit_switch/cond_sw = null
	for(var/turf/T in raid.reservation.reserved_turfs)
		if(!loot_box)
			loot_box = locate(/obj/structure/efa_loot_container) in T
		if(!cond_sw)
			cond_sw = locate(/obj/structure/efa_conditional_exit_switch) in T
	efa_selftest_assert(!isnull(loot_box) && !isnull(cond_sw) && length(raid.conditional_extract_turfs) >= 1, "E3: Test raid has searchable loot container and conditional exit switch + zone", failures)

	// Gradual per-player search: single searcher lock, resume for Alpha, start from 0 for Beta, instant aim on close!
	merc_a.forceMove(get_turf(loot_box))
	merc_b.forceMove(get_turf(loot_box))
	var/list/s1 = loot_box.begin_search(merc_a)
	efa_selftest_assert(s1["ok"] && s1["revealed"] == 0, "E2: Alpha starts searching container from 0 revealed slots", failures)
	var/list/s_block = loot_box.begin_search(merc_b)
	efa_selftest_assert(!s_block["ok"], "E2: Second player blocked while container is being searched by Alpha", failures)
	var/list/r_slot1 = loot_box.reveal_next_slot(merc_a)
	efa_selftest_assert(r_slot1["ok"] && r_slot1["revealed"] == 1, "E2: Alpha reveals slot 1", failures)
	loot_box.close_search(merc_a)
	efa_selftest_assert(merc_a.efa_weapon_ready_at == 0 && merc_a.efa_set_aiming(TRUE), "E2: Closing search allows immediate aiming with 0 delay", failures)
	merc_a.efa_set_aiming(FALSE)
	var/list/s1_resume = loot_box.begin_search(merc_a)
	efa_selftest_assert(s1_resume["ok"] && s1_resume["revealed"] == 1, "E2: Alpha resumes search from already revealed slot 1 (answer #20)", failures)
	loot_box.close_search(merc_a)
	var/list/s2_beta = loot_box.begin_search(merc_b)
	efa_selftest_assert(s2_beta["ok"] && s2_beta["revealed"] == 0, "E2: Beta starts own search from 0 revealed slots", failures)
	loot_box.close_search(merc_b)

	// Conditional exit: closed before switch, opens after switch!
	var/turf/cond_t = raid.conditional_extract_turfs[1]
	efa_selftest_assert(!raid.is_turf_in_extract_zone(cond_t), "E1: Conditional exit is closed before power switch", failures)
	merc_a.forceMove(get_turf(cond_sw))
	cond_sw.attack_hand(merc_a)
	efa_selftest_assert(raid.conditional_exit_open && raid.is_turf_in_extract_zone(cond_t), "E1: Power switch opens conditional exit in current raid copy", failures)

	// Extract with quest journal via conditional exit!
	part.add_quest_item("test_quest_journal", "Тестовый квестовый журнал")
	merc_a.forceMove(cond_t)
	raid.tick_raid(raid.started_at + 10)
	raid.tick_raid(raid.started_at + 10 + EFA_RAID_EXTRACT_COUNTDOWN)
	efa_selftest_assert(part.finished && part.committed_outcome == EFA_OUTCOME_EXTRACTED, "E1: Alpha extracted via conditional exit after powering switch", failures)

	// Turn in Zavkhoz quest from home stash -> reward + permanent AKSU unlock; 2nd turn-in MUST NOT double-reward!
	var/rubles_before_q = alpha.rubles
	var/list/q_done = alpha.complete_quest(EFA_QUEST_JOURNAL_1)
	efa_selftest_assert(q_done["ok"] && alpha.rubles == rubles_before_q + 25000 && ("offer_aksu_mod" in alpha.trader_unlocks), "E3: Turning in journal grants 25000 RUB, reward AKSU, and permanent trader unlock", failures)
	var/list/q_dup = alpha.complete_quest(EFA_QUEST_JOURNAL_1)
	efa_selftest_assert(!q_dup["ok"] && alpha.rubles == rubles_before_q + 25000, "E3: Repeated quest turn-in cannot grant a second reward", failures)
	var/list/buy_unlocked = alpha.buy_trader_offer("offer_aksu_mod")
	efa_selftest_assert(buy_unlocked["ok"], "E3: Permanently unlocked AKSU offer can now be bought from Zavkhoz", failures)

	// 4. Exact author skill death penalty check (Stage E #4): strength 10+2 (cost 100) -> 9+92; home charisma unchanged!
	var/datum/efa_db_client/db = get_efa_db()
	db.query_sync("UPDATE efa_skills SET level = 10, xp = 2, level_cost = 100 WHERE mercenary_id = ? AND skill_id = 'strength'", list(alpha.mercenary_id))
	db.query_sync("UPDATE efa_skills SET level = 4, xp = 50, level_cost = 100 WHERE mercenary_id = ? AND skill_id = 'charisma'", list(alpha.mercenary_id))
	alpha.apply_death_skill_penalty()
	var/list/str_s = alpha.skills["strength"]
	var/list/cha_s = alpha.skills["charisma"]
	efa_selftest_assert(str_s["level"] == 9 && str_s["xp"] == 92, "E4: Field skill death penalty matches author formula (10+2 -> 9+92)", failures)
	efa_selftest_assert(cha_s["level"] == 4 && cha_s["xp"] == 50, "E4: Home skill charisma untouched by death penalty", failures)

	// 5. Weapon workbench: conflict detection + valid preset save to MySQL + safe detach check (Stage E #5).
	var/list/bad_preset = alpha.save_weapon_preset("Конфликт", "weapon_aksu", list("mod_optic_reddot", "mod_optic_acog"))
	efa_selftest_assert(!bad_preset["ok"] && length(bad_preset["conflicts"]) >= 1, "E5: Conflicting optics rejected with explicit Russian reason", failures)
	var/list/good_preset = alpha.save_weapon_preset("Боевой АКСУ", "weapon_aksu", list("mod_optic_reddot", "mod_grip_angled"))
	efa_selftest_assert(good_preset["ok"] && good_preset["stats"]["ergo"] == 64 && good_preset["stats"]["recoil"] == 73, "E5: Valid AKSU preset saved with exact stats (ergo=64, recoil=73)", failures)
	efa_selftest_assert(alpha.can_detach_mod_to_stash("mod_optic_reddot"), "E5: Safe detach check confirms free stash space before removing mod", failures)

	// 6. Hideout: upgrade stash (spends 3 bolts together -> 12x60), generator refuel + toggle, craft order (1 per station, pauses without fuel, raid acceleration completes, claim once with flea_eligible=1).
	var/list/up_res = alpha.upgrade_shelter_stash()
	efa_selftest_assert(up_res["ok"] && alpha.stash_upgrade_level == 2 && alpha.stash_height == 60, "E6: Stash upgraded atomically to level 2 (12x60) spending 3 bolts", failures)
	var/list/gen_no_fuel = alpha.toggle_generator(TRUE)
	efa_selftest_assert(!gen_no_fuel["ok"] && !alpha.generator_running, "E6: Generator cannot start without fuel", failures)

	// Start craft order (consumes remaining 2 bolts from starter 5 bolts).
	var/list/cr_start = alpha.start_workbench_craft(60)
	efa_selftest_assert(cr_start["ok"] && !isnull(alpha.craft_orders[EFA_STATION_WORKBENCH]), "E6: Workbench craft order started (2 bolts consumed)", failures)
	var/list/cr_second = alpha.start_workbench_craft(60)
	efa_selftest_assert(!cr_second["ok"], "E6: Second order on same workbench blocked (strictly 1 order per station)", failures)

	// Without fuel/running generator, raid time does NOT advance generator-dependent craft (paused!).
	alpha.sync_shelter_time(30)
	efa_selftest_assert(alpha.craft_orders[EFA_STATION_WORKBENCH]["progress_seconds"] == 0, "E6: Generator-required craft pauses cleanly with 0 progress when fuel/generator is off", failures)

	// Refuel from 1st canister + start generator + advance 35s raid boost -> progresses to 35/60 (left active to test restart persistence!).
	var/list/ref_res = alpha.refuel_generator()
	efa_selftest_assert(ref_res["ok"] && alpha.fuel_seconds_remaining == EFA_FUEL_CANISTER_SECONDS, "E6: Generator refueled from starter canister (+3600s)", failures)
	var/list/gen_on = alpha.toggle_generator(TRUE)
	efa_selftest_assert(gen_on["ok"] && alpha.generator_running, "E6: Generator started cleanly", failures)
	alpha.sync_shelter_time(35)
	var/prog_35 = alpha.craft_orders[EFA_STATION_WORKBENCH]["progress_seconds"]
	efa_selftest_assert(prog_35 >= 35 && prog_35 < 60 && alpha.craft_orders[EFA_STATION_WORKBENCH]["status"] == "active", "E6: Running generator + 35s raid acceleration advances craft to active 35..59/60s (actual=[prog_35])", failures)

	qdel(merc_a)
	qdel(merc_b)

/proc/efa_selftest_stage_e_verify_restart(list/failures)
	var/datum/efa_profile/alpha = new /datum/efa_profile("selftest_e_alpha", "Игрок Этапа E")
	efa_selftest_assert(alpha.load_from_db(), "E7: Alpha loads cleanly after DreamDaemon restart", failures)
	efa_selftest_assert(alpha.stash_upgrade_level == 2 && alpha.stash_height == 60, "E7: Stash upgrade 12x60 survived restart", failures)
	efa_selftest_assert(!isnull(alpha.weapon_presets["Боевой АКСУ"]) && length(alpha.weapon_presets["Боевой АКСУ"]["modules"]) == 2, "E7: Saved weapon preset 'Боевой АКСУ' survived restart with 2 modules", failures)
	efa_selftest_assert("offer_aksu_mod" in alpha.trader_unlocks, "E7: Zavkhoz AKSU unlock survived restart", failures)

	// Advance remaining 25s -> order becomes READY -> claim ONCE -> item arrives with flea_eligible=1 and station frees!
	alpha.sync_shelter_time(25)
	var/list/ord = alpha.craft_orders[EFA_STATION_WORKBENCH]
	efa_selftest_assert(!isnull(ord) && ord["status"] == "ready", "E7: Craft order survived restart and reached READY after real-time/raid sync", failures)

	var/list/claim_ok = alpha.claim_workbench_craft()
	efa_selftest_assert(claim_ok["ok"] && isnull(alpha.craft_orders[EFA_STATION_WORKBENCH]), "E7: Ready craft order claimed cleanly into stash and freed workbench", failures)
	var/list/claim_dup = alpha.claim_workbench_craft()
	efa_selftest_assert(!claim_dup["ok"], "E7: Duplicate claim rejected (cannot duplicate crafted item)", failures)

	var/found_crafted_fir_ifak = FALSE
	for(var/datum/efa_item_instance/inst in alpha.get_stash_items())
		if(inst.type_id == "medkit_ifak" && inst.flea_eligible)
			found_crafted_fir_ifak = TRUE
			break
	efa_selftest_assert(found_crafted_fir_ifak, "E7: Crafted IFAK landed in stash with flea_eligible=1", failures)
