// Shelter stash lockers: physical access points to the mercenary's single logical stash.
// All lockers in a shelter share the same /datum/efa_profile and require adjacency.

/obj/structure/efa_stash_locker
	name = "Шкаф схрона"
	desc = "Личный шкаф убежища. Открывает единый схрон вашего наёмника. Подойдите вплотную, чтобы открыть."
	icon = 'icons/obj/structures/closet.dmi'
	icon_state = "closed"
	density = TRUE
	anchored = TRUE
	layer = BELOW_OBJ_LAYER
	var/datum/efa_shelter/shelter
	var/last_message = null
	var/last_error = null

/obj/structure/efa_stash_locker/crate
	name = "Ящик схрона"
	desc = "Дополнительный ящик в убежище. Подключён к тому же единому схрону, что и основной шкаф."
	icon = 'icons/obj/structures/crates.dmi'
	icon_state = "closed_basic"

/obj/structure/efa_stash_locker/Destroy()
	shelter = null
	return ..()

/obj/structure/efa_stash_locker/proc/can_user_access(mob/user, notify = FALSE)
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
			to_chat(user, SPAN_WARNING("Подойдите ближе к «[name]», чтобы открыть схрон."))
		return FALSE
	if(!shelter || !shelter.owner_ckey || shelter.owner_ckey != user.ckey)
		if(notify)
			to_chat(user, SPAN_WARNING("Этот шкаф принадлежит другому наёмнику."))
		return FALSE
	return TRUE

/obj/structure/efa_stash_locker/attack_hand(mob/user)
	if(!can_user_access(user, notify = TRUE))
		return FALSE
	last_message = null
	last_error = null
	tgui_interact(user)
	return TRUE

/obj/structure/efa_stash_locker/attackby(obj/item/W, mob/user)
	if(!can_user_access(user, notify = TRUE))
		return FALSE
	tgui_interact(user)
	return TRUE

/obj/structure/efa_stash_locker/ui_state(mob/user)
	return GLOB.not_incapacitated_and_adjacent_strict_state

/obj/structure/efa_stash_locker/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaStash", name)
		ui.open()
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(istype(merc))
		merc.efa_inventory_open = TRUE

/obj/structure/efa_stash_locker/ui_close(mob/user)
	. = ..()
	var/mob/living/carbon/human/efa_mercenary/merc = user
	if(istype(merc))
		merc.efa_inventory_open = FALSE

/obj/structure/efa_stash_locker/ui_data(mob/user)
	var/list/data = list(
		"locker_name" = name,
		"loading" = FALSE,
		"load_error" = null,
		"busy" = FALSE,
		"mercenary_name" = user ? user.name : "",
		"ckey" = user ? user.ckey : "",
		"stash_width" = 12,
		"stash_height" = 50,
		"stash_version" = 0,
		"items" = list(),
		"last_message" = last_message,
		"last_error" = last_error,
	)
	if(!shelter || !shelter.profile)
		data["load_error"] = "Не удалось открыть схрон"
		return data

	var/datum/efa_profile/profile = shelter.profile
	data["mode"] = "shelter"
	data["loading"] = profile.loading
	data["load_error"] = profile.load_error
	data["busy"] = profile.busy_op
	data["mercenary_name"] = profile.display_name
	data["ckey"] = profile.ckey
	data["stash_width"] = profile.stash_width
	data["stash_height"] = profile.stash_height
	data["stash_version"] = profile.stash_version
	data["rubles"] = profile.rubles
	data["quest_items"] = list()
	if(profile.loaded)
		data["items"] = profile.build_ui_items()
	return data

/obj/structure/efa_stash_locker/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	var/mob/user = ui.user
	if(!can_user_access(user, notify = TRUE))
		return TRUE
	if(!shelter || !shelter.profile)
		last_error = "Не удалось открыть схрон"
		return TRUE

	var/datum/efa_profile/profile = shelter.profile
	var/mob/living/carbon/human/efa_mercenary/merc = user
	last_message = null
	last_error = null

	switch(action)
		if("retry_load")
			if(profile.load_from_db())
				if(istype(merc))
					profile.sync_equipped_visuals(merc)
			else
				last_error = profile.load_error || "Не удалось открыть схрон"
			return TRUE

		if("move_to_stash")
			var/item_id = text2num("[params["item_id"]]")
			var/auto_place = !!text2num("[params["auto"]]")
			var/list/res
			if(auto_place)
				res = profile.auto_move_to_stash(item_id)
			else
				var/tx = text2num("[params["x"]]")
				var/ty = text2num("[params["y"]]")
				var/trot = !!text2num("[params["rotated"]]")
				res = profile.move_item(item_id, EFA_LOC_STASH, null, null, tx, ty, trot)
			if(res["ok"])
				if(istype(merc))
					profile.sync_equipped_visuals(merc)
			else
				last_error = res["error"]
			return TRUE

		if("move_to_container")
			var/item_id = text2num("[params["item_id"]]")
			var/parent_id = text2num("[params["parent_item_id"]]")
			var/auto_place = !!text2num("[params["auto"]]")
			var/list/res
			if(auto_place)
				res = profile.auto_move_to_container(item_id, parent_id)
			else
				var/tx = text2num("[params["x"]]")
				var/ty = text2num("[params["y"]]")
				var/trot = !!text2num("[params["rotated"]]")
				res = profile.move_item(item_id, EFA_LOC_CONTAINER, parent_id, null, tx, ty, trot)
			if(res["ok"])
				if(istype(merc))
					profile.sync_equipped_visuals(merc)
			else
				last_error = res["error"]
			return TRUE

		if("equip_item")
			var/item_id = text2num("[params["item_id"]]")
			var/slot = "[params["slot"]]"
			if(!(slot in list(EFA_SLOT_BACK, EFA_SLOT_RIG, EFA_SLOT_PRIMARY, EFA_SLOT_ARMOR)))
				last_error = "Неверный слот экипировки."
				return TRUE
			var/list/res = profile.move_item(item_id, EFA_LOC_EQUIPPED, null, slot, null, null, FALSE)
			if(res["ok"])
				if(istype(merc))
					profile.sync_equipped_visuals(merc)
			else
				last_error = res["error"]
			return TRUE

		if("rotate_item")
			var/item_id = text2num("[params["item_id"]]")
			var/list/res = profile.rotate_item_in_place(item_id)
			if(!res["ok"])
				last_error = res["error"]
			return TRUE

		if("clear_notice")
			last_message = null
			last_error = null
			return TRUE

	return FALSE

// Unified EFT Tactical Inventory usable anywhere (both in Raid and in Shelter!).
/datum/efa_raid_inventory_ui
	var/mob/living/carbon/human/efa_mercenary/owner
	var/last_error = null

/datum/efa_raid_inventory_ui/New(mob/living/carbon/human/efa_mercenary/_owner)
	..()
	owner = _owner

/datum/efa_raid_inventory_ui/ui_state(mob/user)
	return GLOB.always_state

/datum/efa_raid_inventory_ui/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaStash", "EFA · Снаряжение и рюкзак")
		ui.open()
	if(!QDELETED(owner))
		owner.efa_inventory_open = TRUE

/datum/efa_raid_inventory_ui/ui_close(mob/user)
	. = ..()
	if(!QDELETED(owner))
		owner.efa_inventory_open = FALSE
	qdel(src)

/datum/efa_raid_inventory_ui/ui_data(mob/user)
	var/datum/efa_profile/profile = owner ? owner.efa_profile : null
	var/datum/efa_raid_participation/part = owner ? owner.active_raid_part : null
	var/list/ui_items = list()
	var/list/q_items = list()
	if(profile && profile.loaded)
		var/list/base_items = profile.build_ui_items()
		for(var/list/it in base_items)
			// In raid mode, only show carried/equipped items & their contents (not home stash).
			if(part && it["location_kind"] == EFA_LOC_STASH)
				continue
			ui_items += list(it)
		if(part)
			var/raid_seq = -100
			for(var/list/entry in part.looted_items)
				raid_seq--
				var/datum/efa_item_def/def = efa_get_item_def(entry["type_id"])
				var/is_rot = !!entry["rotated"]
				ui_items += list(list(
					"id" = raid_seq,
					"raid_loot_index" = part.looted_items.Find(entry),
					"type_id" = entry["type_id"],
					"name" = entry["name"],
					"category" = def ? def.category : EFA_CAT_MATERIAL,
					"base_w" = def ? def.grid_w : 1,
					"base_h" = def ? def.grid_h : 1,
					"w" = is_rot ? (def ? def.grid_h : 1) : (def ? def.grid_w : 1),
					"h" = is_rot ? (def ? def.grid_w : 1) : (def ? def.grid_h : 1),
					"inner_w" = 0,
					"inner_h" = 0,
					"is_container" = FALSE,
					"allow_nested_filled" = FALSE,
					"forbids_nested_containers" = FALSE,
					"locked_to_slot" = FALSE,
					"location_kind" = EFA_LOC_CONTAINER,
					"parent_item_id" = entry["parent_item_id"],
					"equip_slot" = null,
					"grid_x" = entry["grid_x"],
					"grid_y" = entry["grid_y"],
					"rotated" = is_rot,
					"quantity" = entry["quantity"],
					"durability" = entry["durability"],
					"max_durability" = entry["max_durability"],
					"durability_label" = def ? def.durability_label : null,
					"flea_eligible" = TRUE,
					"in_raid" = TRUE,
					"is_raid_loot" = TRUE,
					"accent_color" = def ? def.accent_color : "#4a6572",
					"can_equip_back" = FALSE,
					"can_equip_rig" = FALSE,
					"can_equip_primary" = FALSE,
					"can_equip_armor" = FALSE,
					"children_count" = 0,
				))
			q_items = part.raid_quest_item_names.Copy()

	return list(
		"mode" = part ? "raid" : "equipment",
		"locker_name" = part ? "Инвентарь в рейде" : "Снаряжение наёмника",
		"loading" = FALSE,
		"load_error" = null,
		"busy" = FALSE,
		"mercenary_name" = profile ? profile.display_name : "",
		"ckey" = profile ? profile.ckey : "",
		"stash_width" = profile ? profile.stash_width : 12,
		"stash_height" = profile ? profile.stash_height : 50,
		"stash_version" = profile ? profile.stash_version : 0,
		"rubles" = profile ? profile.rubles : 0,
		"items" = ui_items,
		"quest_items" = q_items,
		"last_message" = null,
		"last_error" = last_error,
	)

/datum/efa_raid_inventory_ui/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(QDELETED(owner) || !owner.efa_profile)
		return TRUE
	last_error = null
	var/datum/efa_raid_participation/part = owner.active_raid_part

	// In raid: allow moving newly looted raid items between Backpack / Rig / Secure 2x2 or dropping them!
	if(part && action == "drop_raid_loot")
		var/idx = text2num("[params["raid_loot_index"]]")
		if(idx >= 1 && idx <= length(part.looted_items))
			var/list/entry = part.looted_items[idx]
			part.looted_items.Cut(idx, idx + 1)
			var/turf/T = get_turf(owner)
			if(T && part.raid)
				var/obj/item/efa_raid_loot/dropped = new(T, entry["type_id"], part.raid, entry["quantity"])
				part.raid.spawned_objects += dropped
		return TRUE

	if(part && action == "move_raid_loot_slot")
		var/idx = text2num("[params["raid_loot_index"]]")
		var/target_slot = "[params["target_slot"]]"
		if(idx >= 1 && idx <= length(part.looted_items))
			var/list/entry = part.looted_items[idx]
			part.looted_items.Cut(idx, idx + 1)
			var/list/res = part.try_store_loot(entry["type_id"], entry["quantity"], entry["durability"], entry["max_durability"], target_slot == EFA_SLOT_SECURE, target_slot)
			if(!res["ok"])
				// Put back if destination didn't fit!
				part.looted_items.Insert(idx, list(entry))
				last_error = res["error"]
		return TRUE

	if(action == "clear_notice")
		last_error = null
		return TRUE

	return FALSE
