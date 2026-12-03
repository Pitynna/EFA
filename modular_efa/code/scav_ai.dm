// EFA Stage D Scav AI: built on /mob/living/carbon/human + /datum/component/human_ai (SShuman_ai),
// with two clearly distinguishable personalities (Calm vs Aggressive) using identical equipment,
// symmetric fog/sound perception isolated per raid copy, real item pickup & drop on death,
// 20-second voice line cooldown, and full debug telemetry.

#define EFA_SCAV_CALM "calm"
#define EFA_SCAV_AGGRESSIVE "aggressive"

#define EFA_AI_STATE_PATROL "patrol"
#define EFA_AI_STATE_INVESTIGATE "investigate"
#define EFA_AI_STATE_COMBAT "combat"
#define EFA_AI_STATE_SEARCH "search"
#define EFA_AI_STATE_RETREAT "retreat"

#define EFA_SCAV_VOICELINE_COOLDOWN 20 SECONDS

/mob/living/carbon/human/efa_scav
	faction = FACTION_CLF
	var/datum/efa_scav_brain/efa_brain

/mob/living/carbon/human/efa_scav/Initialize(mapload, _personality = EFA_SCAV_CALM, datum/efa_raid_instance/_raid = null)
	. = ..()
	name = (_personality == EFA_SCAV_AGGRESSIVE) ? "Дикий (Агрессивный)" : "Дикий (Спокойный)"
	real_name = name
	// Identical base equipment for both personalities (answer #41).
	equip_to_slot_or_del(new /obj/item/clothing/under/colonist/workwear(src), WEAR_BODY)
	equip_to_slot_or_del(new /obj/item/clothing/shoes/brown(src), WEAR_FEET)
	// Attach CM-SS13's real human AI component when ticker mode is active.
	if(SSticker && SSticker.mode)
		AddComponent(/datum/component/human_ai)
	efa_brain = new /datum/efa_scav_brain(src, _personality, _raid)

/mob/living/carbon/human/efa_scav/Destroy()
	QDEL_NULL(efa_brain)
	return ..()

/mob/living/carbon/human/efa_scav/death(cause, gibbed)
	if(efa_brain)
		efa_brain.on_scav_death()
	return ..()

/datum/efa_scav_brain
	var/mob/living/carbon/human/efa_scav/body
	var/datum/efa_raid_instance/raid
	var/raid_id = 0
	var/personality = EFA_SCAV_CALM
	var/ai_state = EFA_AI_STATE_PATROL
	var/mob/living/carbon/human/efa_mercenary/current_target
	var/turf/last_known_pos
	var/last_seen_at = 0
	var/last_event = "spawned"
	var/last_decision_reason = "Начальное патрулирование"
	var/last_voiceline_at = -999999
	var/last_voiceline_text = null
	var/search_timeout_ds = 8 SECONDS
	var/preferred_range = 6
	var/backpack_capacity = 2
	var/list/carried_loot = list() // Real picked-up items (type_id, name, quantity)
	var/dropped_loot_on_death = FALSE

/datum/efa_scav_brain/New(mob/living/carbon/human/efa_scav/_body, _personality = EFA_SCAV_CALM, datum/efa_raid_instance/_raid = null)
	..()
	body = _body
	personality = _personality
	raid = _raid
	raid_id = _raid ? _raid.raid_id : 0
	if(personality == EFA_SCAV_AGGRESSIVE)
		search_timeout_ds = 18 SECONDS
		preferred_range = 2
	else
		search_timeout_ds = 8 SECONDS
		preferred_range = 6
	GLOB.efa_active_scavs += src

/datum/efa_scav_brain/Destroy()
	GLOB.efa_active_scavs -= src
	body = null
	raid = null
	current_target = null
	last_known_pos = null
	return ..()

/datum/efa_scav_brain/proc/try_say_voiceline(text, now = world.time)
	// Answer #95: minimum ~20s pause before repeating a scav voice line.
	if(now - last_voiceline_at < EFA_SCAV_VOICELINE_COOLDOWN)
		return FALSE
	last_voiceline_at = now
	last_voiceline_text = text
	if(body && !QDELETED(body))
		efa_emit_sound_event(body, 7, EFA_SOUND_VOICELINE, raid_id, FALSE)
		for(var/mob/living/carbon/human/efa_mercenary/M in viewers(7, body))
			to_chat(M, SPAN_DANGER("[body.name] кричит: «[text]»"))
	return TRUE

/datum/efa_scav_brain/proc/on_hear_sound(atom/source, turf/src_turf, sound_kind, z_diff)
	if(QDELETED(body) || body.stat == DEAD)
		return
	if(istype(source, /mob/living/carbon/human/efa_scav))
		// Scavs are peaceful among themselves.
		return
	last_event = "heard_[sound_kind]_zdiff_[z_diff]"
	last_known_pos = src_turf
	last_seen_at = world.time
	if(ai_state == EFA_AI_STATE_PATROL)
		ai_state = EFA_AI_STATE_INVESTIGATE
		last_decision_reason = "Услышал звук ([sound_kind]) на расстоянии [get_dist(body, src_turf)] кл., перешёл к проверке"

/datum/efa_scav_brain/proc/step_toward(turf/dest)
	if(!dest || QDELETED(body) || !isturf(body.loc))
		return FALSE
	if(get_dist(body, dest) == 0)
		return FALSE
	var/move_dir = get_dir(body, dest)
	// Keep scav movement cardinal too for predictable grid navigation.
	if(!(move_dir in list(NORTH, SOUTH, EAST, WEST)))
		var/dx = dest.x - body.x
		var/dy = dest.y - body.y
		move_dir = (abs(dx) >= abs(dy)) ? ((dx >= 0) ? EAST : WEST) : ((dy >= 0) ? NORTH : SOUTH)
	var/turf/next_t = get_step(body, move_dir)
	if(next_t && !next_t.density && !locate(/obj/structure/efa_low_cover) in next_t)
		body.setDir(move_dir)
		body.forceMove(next_t)
		return TRUE
	// Try perpendicular sidestep around obstacle.
	for(var/alt_dir in list(turn(move_dir, 90), turn(move_dir, -90)))
		var/turf/alt_t = get_step(body, alt_dir)
		if(alt_t && !alt_t.density && !(locate(/obj/structure/efa_low_cover) in alt_t))
			body.setDir(alt_dir)
			body.forceMove(alt_t)
			return TRUE
	return FALSE

/datum/efa_scav_brain/proc/step_away_from(turf/threat)
	if(!threat || QDELETED(body) || !isturf(body.loc))
		return FALSE
	var/away_dir = get_dir(threat, body)
	if(!(away_dir in list(NORTH, SOUTH, EAST, WEST)))
		var/dx = body.x - threat.x
		var/dy = body.y - threat.y
		away_dir = (abs(dx) >= abs(dy)) ? ((dx >= 0) ? EAST : WEST) : ((dy >= 0) ? NORTH : SOUTH)
	for(var/d in list(away_dir, turn(away_dir, 90), turn(away_dir, -90)))
		var/turf/next_t = get_step(body, d)
		if(next_t && !next_t.density && !(locate(/obj/structure/efa_low_cover) in next_t))
			body.setDir(d)
			body.forceMove(next_t)
			return TRUE
	return FALSE

// Answer #48: scav picks up real world items (materials/bolts/food) up to backpack capacity; leaves if full.
/datum/efa_scav_brain/proc/try_scavenge_nearby_loot()
	if(QDELETED(body) || !isturf(body.loc))
		return FALSE
	if(length(carried_loot) >= backpack_capacity)
		last_decision_reason = "Рюкзак дикого полон ([length(carried_loot)]/[backpack_capacity]), добыча оставлена"
		return FALSE
	for(var/obj/item/efa_raid_loot/loot in range(1, body))
		if(QDELETED(loot))
			continue
		if(raid && loot.raid && loot.raid.raid_id != raid_id)
			continue
		carried_loot += list(list(
			"type_id" = loot.efa_type_id,
			"name" = loot.name,
			"quantity" = loot.efa_quantity,
		))
		last_event = "picked_up_[loot.efa_type_id]"
		last_decision_reason = "Подобрал реальный предмет «[loot.name]» в рюкзак ([length(carried_loot)]/[backpack_capacity])"
		qdel(loot)
		return TRUE
	return FALSE

/datum/efa_scav_brain/proc/on_scav_death()
	if(dropped_loot_on_death || QDELETED(body))
		return
	dropped_loot_on_death = TRUE
	var/turf/drop_t = get_turf(body)
	if(!drop_t)
		return
	// Drop all picked-up items plus a standard scav kit piece so player can loot everything.
	for(var/list/entry in carried_loot)
		var/obj/item/efa_raid_loot/dropped = new(drop_t, entry["type_id"], raid, entry["quantity"])
		if(raid)
			raid.spawned_objects += dropped
	carried_loot = list()
	var/obj/item/efa_raid_loot/scav_bandage = new(drop_t, "bandage_basic", raid, 1)
	if(raid)
		raid.spawned_objects += scav_bandage
	last_event = "died_and_dropped_loot"

/datum/efa_scav_brain/proc/tick_ai(now = world.time)
	if(QDELETED(body) || body.stat == DEAD)
		return

	var/vis_range = raid ? efa_get_weather_visibility_range(raid.weather_mode) : EFA_VISIBILITY_CLEAR
	var/mob/living/carbon/human/efa_mercenary/spotted = null

	// Scan only mercenaries belonging to the SAME raid copy!
	if(raid)
		for(var/datum/efa_raid_participation/P in raid.participants)
			if(P.finished || QDELETED(P.mercenary) || P.mercenary.stat == DEAD)
				continue
			if(efa_can_see_target(body, P.mercenary, body.dir, vis_range, FALSE))
				spotted = P.mercenary
				break

	if(spotted)
		current_target = spotted
		last_known_pos = get_turf(spotted)
		last_seen_at = now
		last_event = "spotted_target"
		var/dist = get_dist(body, spotted)
		var/body_hp_pct = (body.maxHealth > 0) ? ((body.health / body.maxHealth) * 100) : 100

		if(personality == EFA_SCAV_CALM)
			// Calm scav retreats and breaks contact when player is close or scav is hurt!
			if(dist <= 4 || body_hp_pct < 85)
				ai_state = EFA_AI_STATE_RETREAT
				last_decision_reason = "Спокойный характер: отступает от цели (дистанция=[dist], HP=[round(body_hp_pct)]%)"
				try_say_voiceline("Отхожу! Не лезь!", now)
				step_away_from(last_known_pos)
			else
				ai_state = EFA_AI_STATE_COMBAT
				last_decision_reason = "Спокойный характер: держит дистанцию ([dist] кл.)"
				body.setDir(get_dir(body, spotted))
		else
			// Aggressive scav actively presses and closes distance!
			ai_state = EFA_AI_STATE_COMBAT
			try_say_voiceline("Вон он! Дожимай!", now)
			if(dist > preferred_range)
				last_decision_reason = "Агрессивный характер: сближается с целью (дистанция=[dist] -> [preferred_range])"
				step_toward(last_known_pos)
			else
				last_decision_reason = "Агрессивный характер: атакует вблизи (дистанция=[dist])"
				body.setDir(get_dir(body, spotted))
		return

	// Target NOT currently visible: transition smoothly through SEARCH / INVESTIGATE -> lose target -> PATROL.
	if(ai_state == EFA_AI_STATE_COMBAT || ai_state == EFA_AI_STATE_RETREAT)
		ai_state = EFA_AI_STATE_SEARCH
		last_event = "lost_visual"
		last_decision_reason = "Потерял цель из виду, проверяет последнюю позицию"

	if(ai_state == EFA_AI_STATE_SEARCH || ai_state == EFA_AI_STATE_INVESTIGATE)
		if((now - last_seen_at) >= search_timeout_ds)
			// Quietly lose target and return to normal patrol (answer #42: no explicit player alert).
			current_target = null
			last_known_pos = null
			ai_state = EFA_AI_STATE_PATROL
			last_event = "target_lost_timeout"
			last_decision_reason = "Цель скрылась, возврат к обычному патрулированию"
			return

		if(last_known_pos)
			if(personality == EFA_SCAV_CALM && last_event == "lost_visual")
				// Calm scav avoids rushing blind corners; pauses and gives up faster.
				last_decision_reason = "Спокойный характер: осторожно осматривается после потери цели"
			else
				step_toward(last_known_pos)
				last_decision_reason = "Движется к последней известной точке ([last_known_pos.x],[last_known_pos.y])"
		return

	// PATROL: scavenge real nearby loot or wander cleanly.
	if(!try_scavenge_nearby_loot())
		last_decision_reason = "Обычное патрулирование сектора"

/datum/efa_scav_brain/proc/get_debug_info()
	return list(
		"name" = body ? body.name : "deleted",
		"personality" = personality,
		"state" = ai_state,
		"raid_id" = raid_id,
		"last_event" = last_event,
		"last_decision_reason" = last_decision_reason,
		"last_known_pos" = last_known_pos ? "[last_known_pos.x],[last_known_pos.y],[last_known_pos.z]" : null,
		"carried_loot_count" = length(carried_loot),
	)

// Map markers and weather/fog control switch for the Stage D combat probe.

/obj/effect/efa_scav_spawn_calm
	name = "Спавн спокойного дикого"
	invisibility = INVISIBILITY_MAXIMUM

/obj/effect/efa_scav_spawn_aggressive
	name = "Спавн агрессивного дикого"
	invisibility = INVISIBILITY_MAXIMUM

/obj/structure/efa_weather_switch
	name = "Переключатель погоды и тумана (Этап D)"
	desc = "Переключает режим сцены: Ясно -> Дождь (атмосферный) -> Туман (режет обзор игрокам и ботам одинаково) -> Ночь."
	icon = 'icons/obj/structures/machinery/computer.dmi'
	icon_state = "atmos"
	anchored = TRUE
	density = TRUE
	var/datum/efa_raid_instance/raid

/obj/structure/efa_weather_switch/attack_hand(mob/user)
	if(!raid || get_dist(src, user) > 1)
		to_chat(user, SPAN_WARNING("Подойдите ближе к пульту погоды."))
		return FALSE
	var/next_mode = EFA_WEATHER_CLEAR
	switch(raid.weather_mode)
		if(EFA_WEATHER_CLEAR)
			next_mode = EFA_WEATHER_RAIN
		if(EFA_WEATHER_RAIN)
			next_mode = EFA_WEATHER_FOG
		if(EFA_WEATHER_FOG)
			next_mode = EFA_WEATHER_NIGHT
		else
			next_mode = EFA_WEATHER_CLEAR
	raid.set_weather_mode(next_mode)
	to_chat(user, SPAN_BOLDNOTICE("Режим сцены: [raid.get_weather_label()] (дальность обзора игроков и ботов: [efa_get_weather_visibility_range(next_mode)] кл.)."))
	return TRUE

/datum/map_template/efa_combat_probe
	name = "EFA combat probe"
	mappath = "maps/efa/combat_probe.dmm"
	should_place_on_top = FALSE
