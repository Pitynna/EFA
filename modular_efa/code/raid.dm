// EFA Stage C: Temporary raid instances, timers, guaranteed extraction, death/timeout,
// 2x2 secure container & quest inventory rules, combat report, and crash recovery.

#define EFA_RAID_DEFAULT_DURATION_SEC 3600
#define EFA_RAID_TEST_DURATION_SEC 120
#define EFA_RAID_EXTRACT_COUNTDOWN 5 SECONDS
#define EFA_RAID_WARN_15_MIN 15 MINUTES
#define EFA_RAID_WARN_10_MIN 10 MINUTES

SUBSYSTEM_DEF(efa_raids)
	name = "EFA Raids"
	wait = 1 SECONDS
	init_order = SS_INIT_TICKER - 2
	var/list/datum/efa_raid_instance/active_raids = list()
	var/raid_token_seq = 0
	var/recovered_on_boot = 0

/datum/controller/subsystem/efa_raids/Initialize()
	if(efa_shelter_enabled() && !(world.params && world.params["efa_selftest"]))
		recovered_on_boot = recover_crashed_raids()
	return SS_INIT_SUCCESS

/datum/controller/subsystem/efa_raids/fire(resumed = FALSE)
	if(!length(active_raids))
		return
	var/now = world.time
	var/list/snapshot = active_raids.Copy()
	for(var/datum/efa_raid_instance/raid in snapshot)
		if(QDELETED(raid) || raid.closed)
			active_raids -= raid
			continue
		raid.tick_raid(now)
		if(raid.closed)
			active_raids -= raid

/datum/controller/subsystem/efa_raids/proc/recover_crashed_raids()
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_recover_crashed_raids()", list())
	if(!res.ok || !length(res.rows))
		log_world("EFA crash recovery skipped/failed: [res.error]")
		return 0
	var/count = text2num("[res.rows[1]["recovered_participations"]]") || 0
	if(count > 0)
		log_world("EFA recovered [count] unfinished raid participation(s) after server crash.")
	return count

/datum/controller/subsystem/efa_raids/proc/next_raid_token()
	raid_token_seq++
	return "raid-[world.realtime]-[raid_token_seq]-[rand(1000, 9999)]"

/datum/controller/subsystem/efa_raids/proc/start_solo_raid(mob/living/carbon/human/efa_mercenary/merc, datum/efa_shelter/shelter, map_id = "test_raid_neutral", duration_seconds = EFA_RAID_DEFAULT_DURATION_SEC, op_key = null, simulate_map_fail = FALSE)
	if(QDELETED(merc) || !shelter || !shelter.profile || !shelter.profile.loaded)
		return list("ok" = FALSE, "error" = "Профиль или убежище не готовы для выхода в рейд.")
	if(merc.active_raid_part)
		return list("ok" = FALSE, "error" = "Наёмник уже находится в рейде.")

	var/datum/efa_profile/profile = shelter.profile
	var/list/db_res = profile.start_raid_in_db(op_key, map_id, duration_seconds)
	if(!db_res["ok"])
		return db_res

	var/raid_id = db_res["raid_id"]
	var/part_id = db_res["participation_id"]
	if(db_res["replayed"])
		for(var/datum/efa_raid_instance/existing in active_raids)
			if(existing.raid_id == raid_id)
				return list("ok" = TRUE, "raid" = existing, "participation" = existing.get_participation(part_id), "replayed" = TRUE)

	var/datum/efa_raid_instance/raid = new(raid_id, map_id, duration_seconds, next_raid_token())
	var/loaded_ok = !simulate_map_fail && raid.load_map()
	if(!loaded_ok)
		qdel(raid)
		profile.cancel_raid_prepare_in_db(part_id)
		return list("ok" = FALSE, "error" = "Не удалось загрузить карту рейда. Доступ к вашему снаряжению восстановлен.")

	var/datum/efa_raid_participation/part = new(part_id, raid, merc, profile, shelter)
	raid.participants += part
	active_raids += raid

	merc.active_raid_part = part
	merc.forceMove(raid.spawn_turf)
	merc.lastarea = get_area(merc)
	profile.sync_equipped_visuals(merc)

	var/mins = round(duration_seconds / 60)
	to_chat(merc, SPAN_BOLDNOTICE("Вы вошли в рейд #[raid_id]. Время рейда: [mins] мин. Доступный выход: «[raid.extract_name]»."))
	to_chat(merc, SPAN_NOTICE("Нажмите глагол «Проверить время рейда» (вкладка EFA), чтобы узнать остаток времени и названия выходов."))
	return list("ok" = TRUE, "raid" = raid, "participation" = part, "replayed" = FALSE)

/datum/efa_raid_instance
	var/raid_id = 0
	var/map_id = "test_raid_neutral"
	var/map_name = "Тестовый полигон"
	var/extract_name = "Восточный выход"
	var/raid_token = ""
	var/duration_seconds = EFA_RAID_DEFAULT_DURATION_SEC
	var/started_at = 0
	var/ends_at = 0
	var/warned_15m = FALSE
	var/warned_10m = FALSE
	var/closed = FALSE
	var/datum/turf_reservation/reservation
	var/turf/spawn_turf
	var/list/turf/extract_turfs = list()
	var/list/turf/conditional_extract_turfs = list()
	var/list/obj/effect/efa_conditional_extract_zone/conditional_extract_markers = list()
	var/conditional_exit_open = FALSE
	var/conditional_extract_name = "Северный выход (условный)"
	var/list/datum/efa_raid_participation/participants = list()
	var/list/atom/spawned_objects = list()
	var/list/mob/living/carbon/human/efa_scav/scavs = list()
	var/weather_mode = EFA_WEATHER_CLEAR

/datum/efa_raid_instance/New(_raid_id, _map_id, _duration_seconds, _raid_token)
	..()
	raid_id = _raid_id
	map_id = _map_id
	if(map_id == "combat_probe_stage_d")
		map_name = "Боевой полигон (Этап D)"
	duration_seconds = max(5, _duration_seconds)
	raid_token = _raid_token
	started_at = world.time
	ends_at = started_at + (duration_seconds * 10)

/datum/efa_raid_instance/proc/set_weather_mode(new_mode)
	weather_mode = new_mode

/datum/efa_raid_instance/proc/get_weather_label()
	switch(weather_mode)
		if(EFA_WEATHER_RAIN)
			return "Дождь (атмосферный)"
		if(EFA_WEATHER_FOG)
			return "Густой туман"
		if(EFA_WEATHER_NIGHT)
			return "Ночь"
		else
			return "Ясно"

/datum/efa_raid_instance/Destroy()
	if(!closed)
		close_raid()
	return ..()

/datum/efa_raid_instance/proc/get_participation(part_id)
	for(var/datum/efa_raid_participation/P in participants)
		if(P.participation_id == part_id)
			return P
	return null

/datum/efa_raid_instance/proc/get_remaining_seconds(now = world.time)
	return max(0, round((ends_at - now) / 10))

/datum/efa_raid_instance/proc/load_map()
	var/datum/map_template/template = (map_id == "combat_probe_stage_d") ? new /datum/map_template/efa_combat_probe() : new /datum/map_template/efa_test_raid()
	var/w = template.width
	var/h = template.height
	if(!w || !h)
		qdel(template)
		return FALSE

	reservation = SSmapping.request_turf_block_reservation(w, h)
	if(!reservation)
		qdel(template)
		return FALSE

	var/turf/corner = reservation.bottom_left_turfs[1]
	if(!template.load(corner))
		QDEL_NULL(reservation)
		qdel(template)
		return FALSE
	qdel(template)

	for(var/turf/T in reservation.reserved_turfs)
		for(var/atom/A in T)
			if(istype(A, /obj/effect/efa_raid_spawn))
				spawn_turf = T
				qdel(A)
			else if(istype(A, /obj/effect/efa_extract_zone))
				extract_turfs += T
			else if(istype(A, /obj/effect/efa_conditional_extract_zone))
				conditional_extract_turfs += T
				conditional_extract_markers += A
			else if(istype(A, /obj/structure/efa_conditional_exit_switch))
				var/obj/structure/efa_conditional_exit_switch/SW = A
				SW.raid = src
			else if(istype(A, /obj/structure/efa_loot_container))
				var/obj/structure/efa_loot_container/LC = A
				LC.raid = src
			else if(istype(A, /obj/effect/efa_loot_marker))
				var/obj/item/efa_raid_loot/key_loot = new(T, "raid_key_test", src)
				spawned_objects += key_loot
				var/obj/item/efa_raid_loot/bolts_loot = new(T, "bolts_pack", src, 2)
				spawned_objects += bolts_loot
				qdel(A)
			else if(istype(A, /obj/effect/efa_quest_marker))
				var/obj/item/efa_raid_quest_item/journal = new(T, "test_quest_journal", "Тестовый квестовый журнал", src)
				spawned_objects += journal
				qdel(A)
			else if(istype(A, /obj/structure/efa_test_hazard))
				var/obj/structure/efa_test_hazard/H = A
				H.raid = src
			else if(istype(A, /obj/structure/efa_weather_switch))
				var/obj/structure/efa_weather_switch/WS = A
				WS.raid = src
			else if(istype(A, /obj/effect/efa_scav_spawn_calm))
				var/mob/living/carbon/human/efa_scav/calm_bot = new(T, EFA_SCAV_CALM, src)
				scavs += calm_bot
				qdel(A)
			else if(istype(A, /obj/effect/efa_scav_spawn_aggressive))
				var/mob/living/carbon/human/efa_scav/agg_bot = new(T, EFA_SCAV_AGGRESSIVE, src)
				scavs += agg_bot
				qdel(A)
			else if(istype(A, /obj/effect/efa_boss_poi_spawn))
				spawn_boss_squad(T, 2)
				qdel(A)

	if(!spawn_turf)
		spawn_turf = locate(corner.x + 2, corner.y + floor(h / 2), corner.z)
	return TRUE

/datum/efa_raid_instance/proc/open_conditional_exit(mob/activator)
	conditional_exit_open = TRUE
	for(var/obj/effect/efa_conditional_extract_zone/marker in conditional_extract_markers)
		if(!QDELETED(marker))
			marker.set_open_visual()
	notify_active(SPAN_BOLDNOTICE("Питание подано — «[conditional_extract_name]» теперь открыт в этом рейде!"))

/datum/efa_raid_instance/proc/is_turf_in_extract_zone(turf/T)
	if(!T)
		return FALSE
	if(T in extract_turfs)
		return TRUE
	if(conditional_exit_open && (T in conditional_extract_turfs))
		return TRUE
	return FALSE

/datum/efa_raid_instance/proc/tick_raid(now = world.time)
	if(closed)
		return

	var/remaining = ends_at - now
	if(!warned_15m && duration_seconds > 900 && remaining <= EFA_RAID_WARN_15_MIN)
		warned_15m = TRUE
		notify_active(SPAN_WARNING("До окончания рейда осталось 15 минут."))
	if(!warned_10m && duration_seconds > 600 && remaining <= EFA_RAID_WARN_10_MIN)
		warned_10m = TRUE
		notify_active(SPAN_DANGER("ВНИМАНИЕ: до конца рейда осталось 10 минут!"))

	// Paid group transport departure check (answers #28 & #88):
	// one shared timer; each participant inside paid_extract_turfs who paid extracts on departure.
	if(!isnull(paid_exit_depart_at) && now >= paid_exit_depart_at)
		paid_exit_depart_at = null
		for(var/datum/efa_raid_participation/paid_part in participants.Copy())
			if(paid_part.finished || QDELETED(paid_part.mercenary) || paid_part.mercenary.stat == DEAD)
				continue
			var/turf/pt = get_turf(paid_part.mercenary)
			if((pt in paid_extract_turfs) && paid_exit_payers["[paid_part.participation_id]"])
				finish_participant(paid_part, EFA_OUTCOME_EXTRACTED)
		paid_extract_turfs = list()

	var/active_count = 0
	for(var/datum/efa_raid_participation/part in participants.Copy())
		if(part.finished)
			continue
		// Never close the raid while a participant's finish transaction & return-home move is still sleeping on MySQL!
		if(part.finishing)
			active_count++
			continue
		if(QDELETED(part.mercenary))
			finish_participant(part, EFA_OUTCOME_DIED, "Тело наёмника потеряно")
			continue

		if(part.mercenary.stat == DEAD)
			finish_participant(part, EFA_OUTCOME_DIED, part.death_reason || "Погиб от ранений")
			continue

		// Tick stamina, aim fatigue, bleeding, and active medical actions.
		part.mercenary.efa_tick_stamina_and_aim()
		var/datum/efa_health_state/hs = part.mercenary.get_efa_health()
		if(hs)
			hs.step_medical_action()
			hs.tick_bleeding()
			if(part.finished)
				continue

		// Check extraction zone state.
		var/turf/merc_turf = get_turf(part.mercenary)
		var/in_zone = is_turf_in_extract_zone(merc_turf)
		if(in_zone)
			if(!part.in_extract_zone)
				part.in_extract_zone = TRUE
				part.extract_started_at = now
				part.extract_complete_at = now + EFA_RAID_EXTRACT_COUNTDOWN
				to_chat(part.mercenary, SPAN_BOLDNOTICE("Эвакуация «[extract_name]»: оставайтесь в зоне [EFA_RAID_EXTRACT_COUNTDOWN / 10] сек."))
		else if(part.in_extract_zone)
			part.in_extract_zone = FALSE
			part.extract_started_at = null
			part.extract_complete_at = null
			to_chat(part.mercenary, SPAN_WARNING("Вы покинули зону эвакуации. Отсчёт сброшен."))

		// Exact boundary rule (answer #24): if extraction completes on the exact same tick as raid end, extraction wins.
		if(part.in_extract_zone && !isnull(part.extract_complete_at) && now >= part.extract_complete_at && part.extract_complete_at <= ends_at)
			finish_participant(part, EFA_OUTCOME_EXTRACTED)
			continue

		if(now >= ends_at)
			finish_participant(part, EFA_OUTCOME_TIMEOUT, "Время рейда истекло до завершения эвакуации")
			continue

		active_count++

	for(var/mob/living/carbon/human/efa_scav/bot in scavs.Copy())
		if(QDELETED(bot) || bot.stat == DEAD)
			continue
		if(bot.efa_brain)
			bot.efa_brain.tick_ai(now)

	if(active_count == 0 || now >= ends_at)
		close_raid()

/datum/efa_raid_instance/proc/notify_active(msg)
	for(var/datum/efa_raid_participation/part in participants)
		if(!part.finished && !QDELETED(part.mercenary))
			to_chat(part.mercenary, msg)

/datum/efa_raid_instance/proc/finish_participant(datum/efa_raid_participation/part, outcome, reason = null, killer = null, ammo = null, finish_op_key = null)
	if(!part || part.finished || part.finishing)
		return list("ok" = TRUE, "replayed" = TRUE, "committed_outcome" = part ? part.committed_outcome : "")

	// Ensure a stale raid timer can never finish a participant who has moved on to another raid.
	if(!QDELETED(part.mercenary) && part.mercenary.active_raid_part && part.mercenary.active_raid_part.raid_token != raid_token)
		return list("ok" = FALSE, "error" = "stale_raid_token")

	part.finishing = TRUE
	if(reason)
		part.death_reason = reason
	if(killer)
		part.killer_name = killer
	if(ammo)
		part.killer_ammo = ammo

	var/list/report = part.build_report(outcome)
	var/list/db_new_items = part.build_db_new_items(outcome)
	var/list/db_quest_items = (outcome == EFA_OUTCOME_EXTRACTED) ? part.raid_quest_item_ids.Copy() : list()

	var/list/db_res = part.profile.finish_participation_in_db(
		finish_op_key,
		part.participation_id,
		outcome,
		db_new_items,
		db_quest_items,
		report
	)
	if(!db_res["ok"])
		part.finishing = FALSE
		log_world("EFA finish_participant DB failed (part=[part.participation_id]): [db_res["error"]]")
		return db_res

	part.committed_outcome = db_res["committed_outcome"]

	// Stage F: transfer any teammate items looted and carried out with exact single-instance IDs.
	if(outcome == EFA_OUTCOME_EXTRACTED)
		part.commit_transferred_teammate_items()

	// Stage E: death/timeout applies 10% field skill penalty; actual raid time accelerates hideout production on ALL outcomes (answers #74–#75).
	if(outcome == EFA_OUTCOME_DIED || outcome == EFA_OUTCOME_TIMEOUT)
		part.profile.apply_death_skill_penalty()
	var/actual_raid_sec = max(1, round((world.time - part.started_at) / 10))
	part.profile.sync_shelter_time(actual_raid_sec)

	if(part.shelter)
		part.shelter.last_raid_report = report

	// Move mercenary safely back to shelter BEFORE marking part.finished = TRUE / closing the raid reservation!
	var/mob/living/carbon/human/efa_mercenary/merc = part.mercenary
	if(!QDELETED(merc))
		clear_spectators_for_target(merc)
		merc.efa_stop_carry_ally()
		merc.efa_inventory_open = FALSE
		if(merc.active_raid_part == part)
			merc.active_raid_part = null
		// Return home safely (answer #47: at home you do not die; revive test body cleanly on return).
		if(merc.stat == DEAD)
			merc.revive(TRUE)
		else
			merc.rejuvenate()
		if(part.shelter && part.shelter.spawn_point)
			merc.forceMove(part.shelter.spawn_point)
			merc.lastarea = get_area(merc)
		part.profile.sync_equipped_visuals(merc)

		var/outcome_msg = (outcome == EFA_OUTCOME_EXTRACTED) ? "Эвакуация завершена! Вы вернулись в убежище." : "Вы погибли в рейде и вернулись в убежище."
		to_chat(merc, SPAN_BOLDNOTICE(outcome_msg))
		if(merc.client && part.shelter && part.shelter.raid_door)
			part.shelter.raid_door.open_report_ui(merc)

	part.finished = TRUE
	part.finishing = FALSE

	// Close raid immediately when no live or finishing participants remain.
	var/any_live = FALSE
	for(var/datum/efa_raid_participation/other in participants)
		if(!other.finished || other.finishing)
			any_live = TRUE
			break
	if(!any_live)
		close_raid()

	return db_res

/datum/efa_raid_instance/proc/close_raid()
	if(closed)
		return
	closed = TRUE
	clear_spectators_for_target(null)
	mark_living_bot_held_items_in_db()

	// Defensive safety sweep: ensure NO mercenary is still standing inside the raid reservation before releasing turfs!
	if(reservation)
		var/datum/game_mode/efa_shelter/mode = SSticker?.mode
		for(var/turf/T in reservation.reserved_turfs)
			for(var/mob/living/carbon/human/efa_mercenary/stranded in T)
				var/datum/efa_shelter/sh = istype(mode) ? mode.shelters_by_ckey[stranded.ckey] : null
				if(sh && sh.spawn_point)
					stranded.forceMove(sh.spawn_point)
					stranded.lastarea = get_area(stranded)

	for(var/mob/living/carbon/human/efa_scav/bot in scavs)
		if(!QDELETED(bot))
			qdel(bot)
	scavs = list()

	for(var/atom/A in spawned_objects)
		if(!QDELETED(A))
			qdel(A)
	spawned_objects = list()

	if(reservation)
		for(var/turf/T in reservation.reserved_turfs)
			for(var/obj/O in T)
				if(!QDELETED(O))
					qdel(O)
		QDEL_NULL(reservation)

	extract_turfs = list()
	conditional_extract_turfs = list()
	conditional_extract_markers = list()
	spawn_turf = null

	var/datum/efa_db_client/db = get_efa_db()
	db.query_sync("CALL efa_sp_close_raid(?)", list(raid_id))
	efa_resolve_raid_insurance(raid_id)
	SSefa_raids.active_raids -= src

/datum/efa_raid_participation
	var/participation_id = 0
	var/raid_id = 0
	var/raid_token = ""
	var/datum/efa_raid_instance/raid
	var/mob/living/carbon/human/efa_mercenary/mercenary
	var/datum/efa_profile/profile
	var/datum/efa_shelter/shelter
	var/started_at = 0
	var/in_extract_zone = FALSE
	var/extract_started_at = null
	var/extract_complete_at = null
	var/finishing = FALSE
	var/finished = FALSE
	var/committed_outcome = ""

	/// Newly picked-up raid items waiting for commit on extraction/death.
	/// Each entry: list("type_id", "target_slot", "parent_item_id", "grid_x", "grid_y", "rotated", "quantity", "durability", "max_durability")
	var/list/looted_items = list()
	/// Separate personal raid quest inventory (lost on death, extracted on evacuation).
	var/list/raid_quest_item_ids = list()
	var/list/raid_quest_item_names = list()

	// Combat and report counters
	var/kills = 0
	var/blood_lost = 0
	var/shots_fired = 0
	var/shots_hit = 0
	var/health_restored = 0
	var/damage_dealt = 0
	var/death_reason = null
	var/killer_name = null
	var/killer_ammo = null

/datum/efa_raid_participation/New(_part_id, datum/efa_raid_instance/_raid, mob/living/carbon/human/efa_mercenary/_merc, datum/efa_profile/_profile, datum/efa_shelter/_shelter)
	..()
	participation_id = _part_id
	raid = _raid
	raid_id = _raid.raid_id
	raid_token = _raid.raid_token
	mercenary = _merc
	profile = _profile
	shelter = _shelter
	started_at = world.time
	evaluate_black_mark_once()

/datum/efa_raid_participation/proc/get_virtual_children(parent_item_id)
	var/list/combined = profile.get_container_children(parent_item_id)
	for(var/list/entry in looted_items)
		if(entry["parent_item_id"] == parent_item_id)
			var/datum/efa_item_instance/phantom = new()
			phantom.id = -1
			phantom.type_id = entry["type_id"]
			phantom.grid_x = entry["grid_x"]
			phantom.grid_y = entry["grid_y"]
			phantom.rotated = !!entry["rotated"]
			combined += phantom
	return combined

/datum/efa_raid_participation/proc/try_store_loot(type_id, quantity = 1, durability = null, max_durability = null, prefer_secure = FALSE, explicit_target_slot = null)
	var/datum/efa_item_def/def = efa_get_item_def(type_id)
	if(!def)
		return list("ok" = FALSE, "error" = "Неизвестный предмет.")

	var/list/slot_order
	if(explicit_target_slot in list(EFA_SLOT_BACK, EFA_SLOT_RIG, EFA_SLOT_SECURE))
		slot_order = list(explicit_target_slot)
	else
		slot_order = prefer_secure ? list(EFA_SLOT_SECURE) : list(EFA_SLOT_BACK, EFA_SLOT_RIG, EFA_SLOT_SECURE)
	for(var/slot in slot_order)
		var/datum/efa_item_instance/container = profile.get_equipped_item(slot)
		if(!container)
			continue
		var/datum/efa_item_def/cdef = container.get_def()
		if(!cdef || !cdef.is_container())
			continue
		if(cdef.forbids_nested_containers && def.is_container())
			if(prefer_secure)
				return list("ok" = FALSE, "error" = "В защищённый контейнер 2×2 нельзя класть рюкзаки, разгрузки и другие контейнеры.")
			continue
		var/list/existing = get_virtual_children(container.id)
		var/list/pos = efa_find_first_free_slot(existing, cdef.inner_w, cdef.inner_h, -999, def.grid_w, def.grid_h, FALSE)
		if(pos)
			var/list/new_entry = list(
				"type_id" = type_id,
				"name" = def.display_name,
				"location_kind" = EFA_LOC_CONTAINER,
				"parent_item_id" = container.id,
				"target_slot" = slot,
				"grid_x" = pos["x"],
				"grid_y" = pos["y"],
				"rotated" = pos["rotated"] ? 1 : 0,
				"quantity" = quantity,
				"durability" = durability,
				"max_durability" = max_durability,
			)
			looted_items += list(new_entry)
			return list("ok" = TRUE, "slot" = slot, "container_name" = container.get_display_name(), "entry" = new_entry)

	return list("ok" = FALSE, "error" = prefer_secure ? "В защищённом контейнере 2×2 нет свободного места." : "В рюкзаке, разгрузке и защищённом контейнере нет места.")

/datum/efa_raid_participation/proc/add_quest_item(quest_type_id, display_name)
	raid_quest_item_ids += quest_type_id
	raid_quest_item_names += display_name

/datum/efa_raid_participation/proc/build_db_new_items(outcome)
	var/list/out = list()
	var/datum/efa_item_instance/secure = profile.get_equipped_item(EFA_SLOT_SECURE)
	var/secure_id = secure ? secure.id : null
	for(var/list/entry in looted_items)
		if(outcome != EFA_OUTCOME_EXTRACTED && entry["parent_item_id"] != secure_id)
			continue
		out += list(list(
			"type_id" = entry["type_id"],
			"location_kind" = entry["location_kind"],
			"parent_item_id" = entry["parent_item_id"],
			"grid_x" = entry["grid_x"],
			"grid_y" = entry["grid_y"],
			"rotated" = entry["rotated"],
			"quantity" = entry["quantity"],
			"durability" = entry["durability"],
			"max_durability" = entry["max_durability"],
		))
	return out

/datum/efa_raid_participation/proc/build_report(outcome)
	var/elapsed = max(1, round((world.time - started_at) / 10))
	var/outcome_label = "Рейд завершён"
	switch(outcome)
		if(EFA_OUTCOME_EXTRACTED)
			outcome_label = "Эвакуация успешна"
		if(EFA_OUTCOME_DIED)
			outcome_label = "Погиб в рейде"
		if(EFA_OUTCOME_TIMEOUT)
			outcome_label = "Время рейда истекло"

	var/accuracy_text = "Выстрелов не было"
	if(shots_fired > 0)
		var/pct = round((shots_hit / shots_fired) * 100)
		accuracy_text = "[pct]% ([shots_hit] из [shots_fired])"

	var/datum/efa_item_instance/secure = profile.get_equipped_item(EFA_SLOT_SECURE)
	var/secure_id = secure ? secure.id : null
	var/list/extracted_names = list()
	var/list/secure_saved_names = list()
	var/list/lost_names = list()

	for(var/list/entry in looted_items)
		if(outcome == EFA_OUTCOME_EXTRACTED)
			extracted_names += entry["name"]
		else if(entry["parent_item_id"] == secure_id)
			secure_saved_names += entry["name"]
		else
			lost_names += entry["name"]

	if(outcome != EFA_OUTCOME_EXTRACTED)
		for(var/slot in list(EFA_SLOT_BACK, EFA_SLOT_RIG))
			var/datum/efa_item_instance/eq = profile.get_equipped_item(slot)
			if(eq)
				lost_names += eq.get_display_name()

	return list(
		"raid_id" = raid_id,
		"map_name" = raid ? raid.map_name : "Тестовый полигон",
		"outcome" = outcome,
		"outcome_label" = outcome_label,
		"duration_seconds" = elapsed,
		"kills" = kills,
		"blood_lost" = blood_lost,
		"shots_fired" = shots_fired,
		"shots_hit" = shots_hit,
		"accuracy_text" = accuracy_text,
		"health_restored" = health_restored,
		"damage_dealt" = damage_dealt,
		"death_reason" = death_reason,
		"killer_name" = killer_name,
		"killer_ammo" = killer_ammo,
		"extracted_items" = extracted_names,
		"secure_saved_items" = secure_saved_names,
		"lost_items" = lost_names,
		"extracted_quest_items" = (outcome == EFA_OUTCOME_EXTRACTED) ? raid_quest_item_names.Copy() : list(),
		"lost_quest_items" = (outcome != EFA_OUTCOME_EXTRACTED) ? raid_quest_item_names.Copy() : list(),
	)

// Map template and areas for the neutral Stage C test raid.

/datum/map_template/efa_test_raid
	name = "EFA test raid"
	mappath = "maps/efa/test_raid.dmm"
	should_place_on_top = FALSE

/area/efa_raid_test
	name = "Тестовый полигон"
	unique = FALSE
	requires_power = FALSE
	static_lighting = FALSE
	base_lighting_alpha = 255
	daytime_affected = FALSE
	weather_enabled = FALSE

/area/efa_raid_extract
	name = "Восточный выход"
	unique = FALSE
	requires_power = FALSE
	static_lighting = FALSE
	base_lighting_alpha = 255
	daytime_affected = FALSE
	weather_enabled = FALSE

/obj/effect/efa_raid_spawn
	name = "Точка входа отряда"
	invisibility = INVISIBILITY_MAXIMUM

/obj/effect/efa_loot_marker
	name = "Точка добычи"
	invisibility = INVISIBILITY_MAXIMUM

/obj/effect/efa_quest_marker
	name = "Точка квестовой находки"
	invisibility = INVISIBILITY_MAXIMUM

/obj/effect/efa_extract_zone
	name = "Зона эвакуации (Восточный выход)"
	desc = "Встаньте сюда и подождите 5 секунд для гарантированной эвакуации в убежище."
	icon = 'icons/turf/areas.dmi'
	icon_state = "green"
	alpha = 110
	anchored = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	layer = TURF_LAYER + 0.05

/obj/item/efa_raid_loot
	name = "Рейдовая находка"
	desc = "Клик — забрать в рюкзак/разгрузку. Alt+клик — убрать напрямую в защищённый контейнер 2×2."
	icon = 'icons/obj/items/storage/toolbox.dmi'
	icon_state = "yellow"
	var/efa_type_id = "raid_key_test"
	var/efa_quantity = 1
	var/datum/efa_raid_instance/raid

/obj/item/efa_raid_loot/Initialize(mapload, _type_id = "raid_key_test", datum/efa_raid_instance/_raid = null, _quantity = 1)
	. = ..()
	efa_type_id = _type_id
	raid = _raid
	efa_quantity = _quantity
	var/datum/efa_item_def/def = efa_get_item_def(efa_type_id)
	if(def)
		name = def.display_name

/obj/item/efa_raid_loot/proc/collect_by(mob/living/carbon/human/efa_mercenary/merc, prefer_secure = FALSE)
	if(!istype(merc) || !merc.active_raid_part)
		return FALSE
	if(get_dist(src, merc) > 1)
		to_chat(merc, SPAN_WARNING("Подойдите ближе, чтобы забрать «[name]»."))
		return FALSE
	var/list/res = merc.active_raid_part.try_store_loot(efa_type_id, efa_quantity, null, null, prefer_secure)
	if(!res["ok"])
		to_chat(merc, SPAN_WARNING(res["error"]))
		return FALSE
	to_chat(merc, SPAN_NOTICE("Вы убрали «[name]» в «[res["container_name"]]»."))
	qdel(src)
	return TRUE

/obj/item/efa_raid_loot/attack_hand(mob/user)
	return collect_by(user, FALSE)

/obj/item/efa_raid_loot/clicked(mob/user, list/mods)
	if(mods["alt"])
		collect_by(user, TRUE)
		return TRUE
	return ..()

/obj/item/efa_raid_quest_item
	name = "Тестовый квестовый журнал"
	desc = "Персональный квестовый предмет. Идёт в отдельный квестовый инвентарь и теряется при смерти в рейде."
	icon = 'icons/obj/items/paper.dmi'
	icon_state = "folder_blue"
	var/quest_type_id = "test_quest_journal"
	var/datum/efa_raid_instance/raid
	/// Stage F: each participant at the same table receives their own personal copy once.
	var/list/claimed_by_part_ids = list()

/obj/item/efa_raid_quest_item/Initialize(mapload, _quest_type_id = "test_quest_journal", _display_name = "Тестовый квестовый журнал", datum/efa_raid_instance/_raid = null)
	. = ..()
	quest_type_id = _quest_type_id
	name = _display_name
	raid = _raid

/obj/item/efa_raid_quest_item/attack_hand(mob/user)
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(!istype(merc) || !merc.active_raid_part)
		return FALSE
	if(get_dist(src, merc) > 1)
		to_chat(merc, SPAN_WARNING("Подойдите ближе, чтобы забрать «[name]»."))
		return FALSE
	var/pid_key = "[merc.active_raid_part.participation_id]"
	if(claimed_by_part_ids[pid_key])
		to_chat(merc, SPAN_WARNING("Вы уже забрали свой личный экземпляр «[name]» в этом рейде."))
		return FALSE
	claimed_by_part_ids[pid_key] = TRUE
	merc.active_raid_part.add_quest_item(quest_type_id, name)
	to_chat(merc, SPAN_BOLDNOTICE("Квестовый предмет «[name]» помещён в отдельный квестовый инвентарь (потеряется при гибели)."))
	// Only remove the world object once every live participant in this raid has taken their personal copy.
	var/others_remaining = FALSE
	if(raid)
		for(var/datum/efa_raid_participation/P in raid.participants)
			if(!P.finished && !claimed_by_part_ids["[P.participation_id]"])
				others_remaining = TRUE
				break
	if(!others_remaining)
		qdel(src)
	return TRUE

/obj/structure/efa_test_hazard
	name = "Тестовый стенд гибели (Этап C)"
	desc = "Нажмите вплотную, чтобы сымитировать гибель в рейде и проверить сохранность защищённого контейнера 2×2 и отчёт."
	icon = 'icons/obj/structures/machinery/computer.dmi'
	icon_state = "security"
	anchored = TRUE
	density = TRUE
	var/datum/efa_raid_instance/raid

/obj/structure/efa_test_hazard/attack_hand(mob/user)
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(!istype(merc) || !merc.active_raid_part || !raid)
		return FALSE
	if(get_dist(src, merc) > 1)
		to_chat(merc, SPAN_WARNING("Подойдите ближе к стенду."))
		return FALSE
	merc.active_raid_part.blood_lost = 420
	raid.finish_participant(
		merc.active_raid_part,
		EFA_OUTCOME_DIED,
		"Смертельное ранение (тестовый стенд)",
		"Тестовая турель",
		"5.45×39 ПС"
	)
	return TRUE

// Shelter raid door & TGUI launcher / raid report host.

/obj/structure/efa_raid_door
	name = "Выход в рейд"
	desc = "Дверь убежища для выхода в рейд. Подойдите ближе, чтобы выбрать вылазку или посмотреть отчёт прошлого рейда."
	icon = 'icons/obj/structures/doors/Door1.dmi'
	icon_state = "door_closed"
	density = TRUE
	anchored = TRUE
	var/datum/efa_shelter/shelter
	var/last_error = null

/obj/structure/efa_raid_door/Destroy()
	shelter = null
	return ..()

/obj/structure/efa_raid_door/proc/can_user_access(mob/user, notify = FALSE)
	if(!user || !user.client)
		return FALSE
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(istype(merc) && merc.is_efa_spectating())
		if(notify)
			to_chat(user, SPAN_WARNING("Доступ к убежищу заблокирован во время наблюдения за напарником. Сначала выйдите из наблюдения."))
		return FALSE
	if(user.stat != CONSCIOUS || user.is_mob_incapacitated(TRUE))
		return FALSE
	if(get_dist(src, user) > 1)
		if(notify)
			to_chat(user, SPAN_WARNING("Подойдите ближе к «[name]»."))
		return FALSE
	if(!shelter || shelter.owner_ckey != user.ckey)
		if(notify)
			to_chat(user, SPAN_WARNING("Это выход другого убежища."))
		return FALSE
	return TRUE

/obj/structure/efa_raid_door/attack_hand(mob/user)
	if(!can_user_access(user, notify = TRUE))
		return FALSE
	last_error = null
	tgui_interact(user)
	return TRUE

/obj/structure/efa_raid_door/ui_state(mob/user)
	return GLOB.not_incapacitated_and_adjacent_strict_state

/obj/structure/efa_raid_door/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaRaidLaunch", "EFA · Выход в рейд")
		ui.open()

/obj/structure/efa_raid_door/proc/open_report_ui(mob/user)
	if(!user || !user.client || !shelter || !shelter.last_raid_report)
		return
	var/datum/efa_raid_report_viewer/viewer = new(shelter, shelter.last_raid_report)
	viewer.tgui_interact(user)

/obj/structure/efa_raid_door/ui_data(mob/user)
	var/datum/efa_profile/profile = shelter ? shelter.profile : null
	var/datum/efa_item_instance/back_item = profile ? profile.get_equipped_item(EFA_SLOT_BACK) : null
	var/datum/efa_item_instance/rig_item = profile ? profile.get_equipped_item(EFA_SLOT_RIG) : null
	var/datum/efa_item_instance/sec_item = profile ? profile.get_equipped_item(EFA_SLOT_SECURE) : null
	var/user_ckey = user ? user.ckey : ""
	var/datum/efa_squad/squad = SSefa_squads.get_squad_for(user_ckey)
	return list(
		"self_ckey" = user_ckey,
		"mercenary_name" = profile ? profile.display_name : "",
		"equipped_back" = back_item ? "[back_item.get_display_name()] (внутри: [length(profile.get_container_children(back_item.id))])" : "Нет",
		"equipped_rig" = rig_item ? "[rig_item.get_display_name()] (внутри: [length(profile.get_container_children(rig_item.id))])" : "Нет",
		"equipped_secure" = sec_item ? "[sec_item.get_display_name()] (внутри: [length(profile.get_container_children(sec_item.id))])" : "Нет",
		"quest_stash_count" = profile ? length(profile.quest_stash_items) : 0,
		"has_last_report" = !!(shelter && shelter.last_raid_report),
		"pending_crash_notice" = !!(profile && profile.pending_crash_notice),
		"last_error" = last_error,
		"squad" = squad ? squad.to_ui_data() : null,
		"squad_invites" = SSefa_squads.get_invites_for(user_ckey),
		"maps" = list(
			list(
				"id" = "test_raid_neutral",
				"name" = "Тестовый полигон (Этап C)",
				"description" = "Нейтральная тестовая площадка с точкой добычи, квестовым журналом и гарантированным выходом.",
				"landmarks" = "Восточный выход — зелёная зона эвакуации у восточной стены за центральным проходом; Северный выход (условный) — открывается рубильником питания (ориентиры читаются только до входа в рейд).",
			),
			list(
				"id" = "combat_probe_stage_d",
				"name" = "Боевой полигон (Этап D)",
				"description" = "Компактная сцена боя и восприятия: коридор с поворотом, низкая баррикада, пульт погоды/тумана, добыча и два диких разных характеров (спокойный и агрессивный).",
				"landmarks" = "Восточный выход — зелёная зона за залом диких у восточной стены (ориентиры читаются только до входа в рейд).",
			),
		),
	)

/obj/structure/efa_raid_door/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	var/mob/living/carbon/human/efa_mercenary/merc = ui.user
	if(!istype(merc) || !can_user_access(merc, notify = TRUE))
		return TRUE

	last_error = null
	switch(action)
		if("start_raid")
			var/map_id = "[params["map_id"]]"
			if(map_id != "test_raid_neutral" && map_id != "combat_probe_stage_d")
				map_id = "test_raid_neutral"
			var/dur = text2num("[params["duration_seconds"]]")
			if(dur != EFA_RAID_DEFAULT_DURATION_SEC && dur != EFA_RAID_TEST_DURATION_SEC)
				dur = EFA_RAID_DEFAULT_DURATION_SEC
			var/list/res = SSefa_raids.start_solo_raid(merc, shelter, map_id, dur)
			if(!res["ok"])
				last_error = res["error"]
				return TRUE
			ui.close()
			return TRUE

		if("squad_create")
			var/map_id = "[params["map_id"]]"
			if(map_id != "test_raid_neutral" && map_id != "combat_probe_stage_d")
				map_id = "test_raid_neutral"
			var/dur = text2num("[params["duration_seconds"]]")
			if(dur != EFA_RAID_DEFAULT_DURATION_SEC && dur != EFA_RAID_TEST_DURATION_SEC)
				dur = EFA_RAID_DEFAULT_DURATION_SEC
			var/list/res = SSefa_squads.create_squad(merc.ckey, shelter.profile.display_name, map_id, dur)
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("squad_invite")
			var/list/res = SSefa_squads.invite_player(merc.ckey, "[params["target_ckey"]]")
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("squad_accept")
			var/list/res = SSefa_squads.accept_invite(merc.ckey, shelter.profile.display_name, text2num("[params["squad_id"]]"))
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("squad_decline")
			SSefa_squads.decline_invite(merc.ckey, text2num("[params["squad_id"]]"))
			return TRUE

		if("squad_ready")
			var/list/res = SSefa_squads.set_ready(merc.ckey, !!params["ready"])
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("squad_leave")
			var/list/res = SSefa_squads.leave_squad(merc.ckey)
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("squad_set_map")
			var/map_id = "[params["map_id"]]"
			if(map_id != "test_raid_neutral" && map_id != "combat_probe_stage_d")
				map_id = "test_raid_neutral"
			var/dur = text2num("[params["duration_seconds"]]")
			if(dur != EFA_RAID_DEFAULT_DURATION_SEC && dur != EFA_RAID_TEST_DURATION_SEC)
				dur = EFA_RAID_DEFAULT_DURATION_SEC
			var/list/res = SSefa_squads.set_map_and_duration(merc.ckey, map_id, dur)
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("squad_launch")
			var/datum/game_mode/efa_shelter/mode = SSticker.mode
			var/list/res = SSefa_squads.try_launch_squad(merc.ckey, istype(mode) ? mode.shelters_by_ckey : null)
			if(!res["ok"])
				last_error = res["error"]
				return TRUE
			ui.close()
			return TRUE

		if("view_last_report")
			open_report_ui(merc)
			return TRUE

		if("ack_crash_notice")
			if(shelter && shelter.profile)
				shelter.profile.ack_crash_notice()
			return TRUE

	return FALSE

// Standalone TGUI viewer for raid results & crash rollback notice (shown immediately at home).

/datum/efa_raid_report_viewer
	var/datum/efa_shelter/shelter
	var/list/report

/datum/efa_raid_report_viewer/New(datum/efa_shelter/_shelter, list/_report)
	..()
	shelter = _shelter
	report = _report

/datum/efa_raid_report_viewer/ui_state(mob/user)
	return GLOB.always_state

/datum/efa_raid_report_viewer/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaRaidReport", "EFA · Итоги рейда")
		ui.open()

/datum/efa_raid_report_viewer/ui_data(mob/user)
	return list(
		"report" = report,
	)

/datum/efa_raid_report_viewer/ui_close(mob/user)
	. = ..()
	qdel(src)

// Mercenary raid verb: check remaining time and extraction names only (answer #29).

/mob/living/carbon/human/efa_mercenary/verb/efa_check_raid_time()
	set name = "Проверить время рейда"
	set category = "EFA"
	if(!active_raid_part || !active_raid_part.raid)
		to_chat(src, SPAN_NOTICE("Вы сейчас находитесь в убежище, а не в рейде."))
		return
	var/secs = active_raid_part.raid.get_remaining_seconds()
	var/mins = floor(secs / 60)
	var/rem_s = secs % 60
	var/sec_str = (rem_s < 10) ? "0[rem_s]" : "[rem_s]"
	var/time_msg = "До конца рейда: [mins]:[sec_str]. Выходы: «[active_raid_part.raid.extract_name]»."
	if(secs <= 600)
		to_chat(src, SPAN_DANGER(time_msg))
	else
		to_chat(src, SPAN_BOLDNOTICE(time_msg))
