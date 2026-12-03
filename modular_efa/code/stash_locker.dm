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
	data["loading"] = profile.loading
	data["load_error"] = profile.load_error
	data["busy"] = profile.busy_op
	data["mercenary_name"] = profile.display_name
	data["ckey"] = profile.ckey
	data["stash_width"] = profile.stash_width
	data["stash_height"] = profile.stash_height
	data["stash_version"] = profile.stash_version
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
				last_message = "Схрон загружен."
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
				last_message = "Предмет сохранён в схроне."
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
				last_message = "Предмет перемещён в контейнер."
			else
				last_error = res["error"]
			return TRUE

		if("equip_item")
			var/item_id = text2num("[params["item_id"]]")
			var/slot = "[params["slot"]]"
			if(slot != EFA_SLOT_BACK && slot != EFA_SLOT_RIG)
				last_error = "Неверный слот экипировки."
				return TRUE
			var/list/res = profile.move_item(item_id, EFA_LOC_EQUIPPED, null, slot, null, null, FALSE)
			if(res["ok"])
				if(istype(merc))
					profile.sync_equipped_visuals(merc)
				last_message = "Экипировка обновлена."
			else
				last_error = res["error"]
			return TRUE

		if("rotate_item")
			var/item_id = text2num("[params["item_id"]]")
			var/list/res = profile.rotate_item_in_place(item_id)
			if(res["ok"])
				last_message = "Предмет повёрнут и сохранён."
			else
				last_error = res["error"]
			return TRUE

		if("clear_notice")
			last_message = null
			last_error = null
			return TRUE

	return FALSE
