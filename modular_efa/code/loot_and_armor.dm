// EFA Stage E: Gradual per-player searchable loot container, armor vest with swappable
// plate preserving separate durability, and conditional power-switch raid extraction.

// 1. Gradual per-player searchable loot container (answers #20 & #68):
// - Only 1 player searches at a time.
// - Reveals slots progressively; same player resumes from revealed slots in the same raid;
//   a second player starts from 0 revealed slots.
// - Closing search immediately permits aiming with 0 delay.
/obj/structure/efa_loot_container
	name = "Шкаф с добычей"
	desc = "Обыскать содержимое (постепенный индивидуальный поиск)."
	icon = 'icons/obj/structures/closet.dmi'
	icon_state = "closed"
	density = TRUE
	anchored = TRUE
	var/datum/efa_raid_instance/raid
	var/current_searcher_ckey = null
	/// List of slots: each is list("type_id", "name", "qty", "taken" = FALSE)
	var/list/loot_slots = list()
	/// Per-ckey number of revealed slots in this raid.
	var/list/revealed_by_ckey = list()

/obj/structure/efa_loot_container/Initialize(mapload, datum/efa_raid_instance/_raid = null)
	. = ..()
	raid = _raid
	loot_slots = list(
		list("type_id" = "bolts_pack", "name" = "Болты", "qty" = 2, "taken" = FALSE),
		list("type_id" = "bandage_basic", "name" = "Бинт армейский", "qty" = 1, "taken" = FALSE),
		list("type_id" = "raid_key_test", "name" = "Редкий ключ (тест)", "qty" = 1, "taken" = FALSE),
	)

/obj/structure/efa_loot_container/proc/begin_search(mob/living/carbon/human/efa_mercenary/merc)
	if(!istype(merc))
		return list("ok" = FALSE, "error" = "Недоступно.")
	if(get_dist(src, merc) > 1)
		return list("ok" = FALSE, "error" = "Подойдите ближе, чтобы обыскать «[name]».")
	var/key = merc.ckey || "[REF(merc)]"
	if(current_searcher_ckey && current_searcher_ckey != key)
		return list("ok" = FALSE, "error" = "Контейнер уже обыскивает другой наёмник.")
	current_searcher_ckey = key
	merc.efa_inventory_open = TRUE
	if(isnull(revealed_by_ckey[key]))
		revealed_by_ckey[key] = 0
	var/raid_id = raid ? raid.raid_id : 0
	efa_emit_sound_event(src, 4, EFA_SOUND_SEARCH, raid_id, FALSE)
	return list("ok" = TRUE, "revealed" = revealed_by_ckey[key], "total" = length(loot_slots))

/obj/structure/efa_loot_container/proc/reveal_next_slot(mob/living/carbon/human/efa_mercenary/merc)
	if(!istype(merc))
		return list("ok" = FALSE, "error" = "Недоступно.")
	var/key = merc.ckey || "[REF(merc)]"
	if(current_searcher_ckey != key)
		return list("ok" = FALSE, "error" = "Сначала начните обыск контейнера.")
	var/cur = revealed_by_ckey[key] || 0
	if(cur >= length(loot_slots))
		return list("ok" = TRUE, "revealed" = cur, "total" = length(loot_slots), "done" = TRUE)
	cur++
	revealed_by_ckey[key] = cur
	// Answer #68: search skill trains per revealed cell.
	if(merc.efa_profile && merc.efa_profile.mercenary_id)
		var/datum/efa_db_client/db = get_efa_db()
		db.query_sync("UPDATE efa_skills SET xp = xp + 2 WHERE mercenary_id = ? AND skill_id = 'search'", list(merc.efa_profile.mercenary_id))
	var/list/slot = loot_slots[cur]
	return list("ok" = TRUE, "revealed" = cur, "total" = length(loot_slots), "slot" = slot, "done" = (cur >= length(loot_slots)))

/obj/structure/efa_loot_container/proc/close_search(mob/living/carbon/human/efa_mercenary/merc)
	if(!istype(merc))
		return FALSE
	var/key = merc.ckey || "[REF(merc)]"
	if(current_searcher_ckey == key)
		current_searcher_ckey = null
	merc.efa_inventory_open = FALSE
	// Immediate aim readiness after closing search (Stage E #2 / answer #46).
	merc.efa_weapon_ready_at = 0
	return TRUE

/obj/structure/efa_loot_container/proc/take_revealed_slot(mob/living/carbon/human/efa_mercenary/merc, slot_index, prefer_secure = FALSE, target_slot = null)
	if(!istype(merc) || !merc.active_raid_part)
		return list("ok" = FALSE, "error" = "Забирать добычу можно только в рейде.")
	var/key = merc.ckey || "[REF(merc)]"
	var/rev = revealed_by_ckey[key] || 0
	if(slot_index < 1 || slot_index > rev || slot_index > length(loot_slots))
		return list("ok" = FALSE, "error" = "Ячейка ещё не осмотрена.")
	var/list/slot = loot_slots[slot_index]
	if(slot["taken"])
		return list("ok" = FALSE, "error" = "Предмет уже забран.")
	var/list/res = merc.active_raid_part.try_store_loot(slot["type_id"], slot["qty"], null, null, prefer_secure, target_slot)
	if(!res["ok"])
		return res
	slot["taken"] = TRUE
	return list("ok" = TRUE, "item_name" = slot["name"], "container_name" = res["container_name"])

/obj/structure/efa_loot_container/attack_hand(mob/user)
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(!istype(merc))
		return FALSE
	var/list/start_res = begin_search(merc)
	if(!start_res["ok"])
		to_chat(merc, SPAN_WARNING(start_res["error"]))
		return FALSE
	// Open EFT split-screen loot container interface — items are NEVER auto-taken!
	if(merc.client)
		tgui_interact(merc)
	return TRUE

/obj/structure/efa_loot_container/ui_state(mob/user)
	return GLOB.not_incapacitated_and_adjacent_strict_state

/obj/structure/efa_loot_container/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaLoot", "EFA · Обыск: [name]")
		ui.open()

/obj/structure/efa_loot_container/ui_close(mob/user)
	. = ..()
	close_search(user)

/obj/structure/efa_loot_container/ui_data(mob/user)
	var/mob/living/carbon/human/efa_mercenary/merc = user
	var/key = istype(merc) ? (merc.ckey || "[REF(merc)]") : ""
	var/rev = revealed_by_ckey[key] || 0
	var/list/slot_rows = list()
	for(var/i in 1 to length(loot_slots))
		var/list/s = loot_slots[i]
		var/datum/efa_item_def/def = efa_get_item_def(s["type_id"])
		if(i <= rev)
			slot_rows += list(list(
				"index" = i,
				"revealed" = TRUE,
				"taken" = !!s["taken"],
				"type_id" = s["type_id"],
				"name" = s["name"],
				"qty" = s["qty"],
				"grid_w" = def ? def.grid_w : 1,
				"grid_h" = def ? def.grid_h : 1,
				"category" = def ? def.category : "material",
			))
		else
			slot_rows += list(list(
				"index" = i,
				"revealed" = FALSE,
				"taken" = FALSE,
				"type_id" = "",
				"name" = "???",
				"qty" = 0,
				"grid_w" = 1,
				"grid_h" = 1,
				"category" = "unknown",
			))

	var/list/raid_inv = list()
	var/has_back = FALSE
	var/has_rig = FALSE
	var/has_secure = FALSE
	if(istype(merc) && merc.active_raid_part && merc.efa_profile)
		has_back = !isnull(merc.efa_profile.get_equipped_item(EFA_SLOT_BACK))
		has_rig = !isnull(merc.efa_profile.get_equipped_item(EFA_SLOT_RIG))
		has_secure = !isnull(merc.efa_profile.get_equipped_item(EFA_SLOT_SECURE))
		for(var/list/entry in merc.active_raid_part.looted_items)
			raid_inv += list(list(
				"name" = entry["name"],
				"qty" = entry["quantity"],
				"slot" = entry["target_slot"],
			))

	return list(
		"container_name" = name,
		"revealed_count" = rev,
		"total_count" = length(loot_slots),
		"slots" = slot_rows,
		"has_back" = has_back,
		"has_rig" = has_rig,
		"has_secure" = has_secure,
		"raid_loot" = raid_inv,
	)

/obj/structure/efa_loot_container/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	var/mob/living/carbon/human/efa_mercenary/merc = ui.user
	if(!istype(merc) || get_dist(src, merc) > 1)
		return TRUE
	switch(action)
		if("reveal_next")
			reveal_next_slot(merc)
			return TRUE
		if("take_slot")
			var/idx = text2num("[params["index"]]")
			var/target = "[params["target_slot"]]"
			var/prefer_sec = (target == EFA_SLOT_SECURE)
			var/list/res = take_revealed_slot(merc, idx, prefer_sec, target)
			if(!res["ok"])
				to_chat(merc, SPAN_WARNING(res["error"]))
			return TRUE
	return FALSE

// 2. Armor vest + removable armor plate (answer #56 & Stage E #2):
// Cover protects chest + stomach; removable plate reinforces chest.
// Swapping plates in raid preserves the exact durability of both plates!
/datum/efa_armor_state
	var/vest_name = "Бронежилет 6Б23"
	var/covers_stomach = TRUE
	var/vest_durability = 60
	var/vest_max_durability = 60
	var/has_plate = TRUE
	var/plate_name = "Бронеплита кл. 4"
	var/plate_durability = 50
	var/plate_max_durability = 50

/datum/efa_armor_state/proc/absorb_hit(zone_id, raw_damage)
	var/remaining = raw_damage
	if(zone_id == EFA_ZONE_CHEST && has_plate && plate_durability > 0)
		var/plate_absorb = min(plate_durability, round(remaining * 0.65))
		plate_durability = max(0, plate_durability - plate_absorb)
		remaining = max(1, remaining - plate_absorb)
	if((zone_id == EFA_ZONE_CHEST || (zone_id == EFA_ZONE_STOMACH && covers_stomach)) && vest_durability > 0)
		var/vest_absorb = min(vest_durability, round(remaining * 0.35))
		vest_durability = max(0, vest_durability - vest_absorb)
		remaining = max(1, remaining - vest_absorb)
	return remaining

/datum/efa_armor_state/proc/swap_plate(new_plate_name, new_durability, new_max_durability)
	var/list/old_plate = null
	if(has_plate)
		old_plate = list(
			"name" = plate_name,
			"durability" = plate_durability,
			"max_durability" = plate_max_durability,
		)
	has_plate = TRUE
	plate_name = new_plate_name
	plate_durability = new_durability
	plate_max_durability = new_max_durability
	return old_plate

/datum/efa_armor_state/proc/get_examine_summary()
	var/stomach_txt = covers_stomach ? "грудь и живот" : "только грудь"
	var/plate_txt = has_plate ? "[plate_name] ([round(plate_durability)]/[plate_max_durability])" : "плита не установлена"
	return "[vest_name]: чехол [round(vest_durability)]/[vest_max_durability] (защита: [stomach_txt]); [plate_txt]."

/mob/living/carbon/human/efa_mercenary
	var/datum/efa_armor_state/efa_armor

/mob/living/carbon/human/efa_mercenary/proc/get_efa_armor()
	if(!efa_armor)
		efa_armor = new /datum/efa_armor_state()
	return efa_armor

// 3. Conditional raid extraction (power switch + readable closed/open gate in world):
/obj/structure/efa_conditional_exit_switch
	name = "Рубильник условного выхода"
	desc = "Включает питание ворот «Северного выхода (условный)» в текущей копии рейда."
	icon = 'icons/obj/structures/machinery/power.dmi'
	icon_state = "light0"
	anchored = TRUE
	density = TRUE
	var/datum/efa_raid_instance/raid
	var/activated = FALSE

/obj/structure/efa_conditional_exit_switch/attack_hand(mob/user)
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(!istype(merc) || !raid)
		return FALSE
	if(get_dist(src, merc) > 1)
		to_chat(merc, SPAN_WARNING("Подойдите ближе к рубильнику."))
		return FALSE
	if(activated)
		to_chat(merc, SPAN_NOTICE("Питание уже подано — «Северный выход» открыт."))
		return TRUE
	activated = TRUE
	icon_state = "light1"
	raid.open_conditional_exit(merc)
	return TRUE

/obj/effect/efa_conditional_extract_zone
	name = "Северный выход (условный · ЗАКРЫТ)"
	desc = "Ворота обесточены. Найдите и включите рубильник питания, чтобы открыть этот выход."
	icon = 'icons/turf/areas.dmi'
	icon_state = "yellow"
	color = "#e53e3e"
	alpha = 110
	anchored = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	layer = TURF_LAYER + 0.05

/obj/effect/efa_conditional_extract_zone/proc/set_open_visual()
	name = "Северный выход (условный · ОТКРЫТ)"
	desc = "Питание подано. Встаньте в зону на 5 секунд для эвакуации."
	icon_state = "green"
	color = null
