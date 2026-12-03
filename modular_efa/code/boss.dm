// EFA Stage G: Boss + Guards POI spawning with coordinated aggro, strippable special gear,
// and living-bot insured item tracking (answer #77).

#define EFA_SCAV_BOSS "boss"
#define EFA_SCAV_GUARD "guard"

/datum/efa_scav_brain
	/// Insured player DB item_ids currently held by this living bot (excluded from insurance return if still alive at raid close, answer #77).
	var/list/held_insured_item_ids = list()
	/// Optional squad list shared between a boss and their guards for coordinated alert.
	var/list/mob/living/carbon/human/efa_scav/boss_squad

/datum/efa_scav_brain/proc/pickup_player_dropped_item(item_id, type_id, display_name)
	if(length(carried_loot) >= backpack_capacity)
		return FALSE
	carried_loot += list(list("type_id" = type_id, "name" = display_name, "qty" = 1, "insured_item_id" = item_id))
	if(item_id && !(item_id in held_insured_item_ids))
		held_insured_item_ids += item_id
	last_event = "looted_player_item:[item_id]"
	return TRUE

/datum/efa_scav_brain/proc/alert_boss_squad(mob/living/carbon/human/efa_mercenary/target, turf/pos)
	if(!islist(boss_squad))
		return
	for(var/mob/living/carbon/human/efa_scav/mate in boss_squad)
		if(QDELETED(mate) || mate == body || mate.stat == DEAD || !mate.efa_brain)
			continue
		mate.efa_brain.current_target = target
		mate.efa_brain.last_known_pos = pos
		mate.efa_brain.ai_state = EFA_AI_STATE_COMBAT
		mate.efa_brain.last_event = "boss_squad_alert"
		mate.efa_brain.last_decision_reason = "Свита коменданта получила общую тревогу"

/mob/living/carbon/human/efa_scav/boss
	maxHealth = 180
	health = 180

/mob/living/carbon/human/efa_scav/boss/Initialize(mapload, _personality = EFA_SCAV_BOSS, datum/efa_raid_instance/_raid = null)
	. = ..(mapload, EFA_SCAV_AGGRESSIVE, _raid)
	name = "Комендант полигона (Босс)"
	real_name = name
	if(efa_brain)
		efa_brain.personality = EFA_SCAV_BOSS
		efa_brain.backpack_capacity = 5
		efa_brain.search_timeout_ds = 24 SECONDS
		efa_brain.carried_loot += list(
			list("type_id" = "weapon_aksu_mod", "name" = "АКСУ (сборка Коменданта)", "qty" = 1),
			list("type_id" = "armor_plate_class4", "name" = "Бронеплита 4 кл. (Коменданта)", "qty" = 1),
			list("type_id" = "raid_key_test", "name" = "Ключ Коменданта", "qty" = 1),
		)

/mob/living/carbon/human/efa_scav/guard
	maxHealth = 130
	health = 130

/mob/living/carbon/human/efa_scav/guard/Initialize(mapload, _personality = EFA_SCAV_GUARD, datum/efa_raid_instance/_raid = null)
	. = ..(mapload, EFA_SCAV_AGGRESSIVE, _raid)
	name = "Охрана коменданта"
	real_name = name
	if(efa_brain)
		efa_brain.personality = EFA_SCAV_GUARD
		efa_brain.backpack_capacity = 3
		efa_brain.carried_loot += list(
			list("type_id" = "armor_plate_class4", "name" = "Бронеплита 4 кл.", "qty" = 1),
			list("type_id" = "medkit_ifak", "name" = "Аптечка ИФАК (400)", "qty" = 1),
		)

/obj/effect/efa_boss_poi_spawn
	name = "Точка возможного появления босса и свиты"
	invisibility = INVISIBILITY_MAXIMUM

/datum/efa_raid_instance/proc/spawn_boss_squad(turf/poi_turf, guard_count = 2)
	if(!poi_turf)
		return list()
	var/list/mob/living/carbon/human/efa_scav/squad = list()
	var/mob/living/carbon/human/efa_scav/boss/B = new(poi_turf, EFA_SCAV_BOSS, src)
	squad += B
	scavs += B
	for(var/i in 1 to guard_count)
		var/turf/gt = locate(poi_turf.x + i, poi_turf.y, poi_turf.z) || poi_turf
		var/mob/living/carbon/human/efa_scav/guard/G = new(gt, EFA_SCAV_GUARD, src)
		squad += G
		scavs += G
	for(var/mob/living/carbon/human/efa_scav/S in squad)
		if(S.efa_brain)
			S.efa_brain.boss_squad = squad
	return squad

/datum/efa_raid_instance/proc/mark_living_bot_held_items_in_db()
	var/datum/efa_db_client/db = get_efa_db()
	var/marked = 0
	for(var/mob/living/carbon/human/efa_scav/bot in scavs)
		if(QDELETED(bot) || bot.stat == DEAD || !bot.efa_brain)
			continue
		for(var/iid in bot.efa_brain.held_insured_item_ids)
			db.query_sync(
				"UPDATE efa_raid_dropped_items SET held_by_living_bot = 1 WHERE item_id = ? AND raid_id = ?",
				list(iid, raid_id)
			)
			marked++
	return marked
