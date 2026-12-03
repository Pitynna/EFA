// EFA persistent mercenary profile and write-through MySQL stash operations.

/datum/efa_profile
	var/ckey = ""
	var/account_id = 0
	var/mercenary_id = 0
	var/display_name = ""
	var/stash_width = 12
	var/stash_height = 50
	var/stash_version = 0
	var/loaded = FALSE
	var/loading = FALSE
	var/load_error = null
	var/busy_op = FALSE
	var/op_counter = 0
	var/list/items_by_id = list()

/datum/efa_profile/New(_ckey, _display_name)
	..()
	ckey = _ckey
	display_name = _display_name || _ckey

/datum/efa_profile/proc/load_from_db()
	if(loading)
		return FALSE
	loading = TRUE
	load_error = null

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/profile_res = db.query_sync(
		"CALL efa_sp_ensure_profile(?, ?)",
		list(ckey, display_name)
	)
	if(!profile_res.ok || !length(profile_res.rows))
		loading = FALSE
		loaded = FALSE
		load_error = "Не удалось открыть схрон"
		log_world("EFA profile load failed for [ckey]: [profile_res.error]")
		return FALSE

	var/list/row = profile_res.rows[1]
	account_id = text2num("[row["account_id"]]")
	mercenary_id = text2num("[row["mercenary_id"]]")
	display_name = row["display_name"] || display_name
	stash_width = text2num("[row["stash_width"]]") || 12
	stash_height = text2num("[row["stash_height"]]") || 50
	stash_version = text2num("[row["stash_version"]]") || 1

	var/items_ok = reload_items_internal(db)
	loading = FALSE
	if(!items_ok)
		loaded = FALSE
		load_error = "Не удалось открыть схрон"
		return FALSE

	loaded = TRUE
	load_error = null
	return TRUE

/datum/efa_profile/proc/reload_from_db()
	if(!mercenary_id)
		return load_from_db()
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/ver_res = db.query_sync(
		"SELECT stash_width, stash_height, stash_version FROM efa_shelters WHERE mercenary_id = ?",
		list(mercenary_id)
	)
	if(!ver_res.ok || !length(ver_res.rows))
		load_error = "Не удалось открыть схрон"
		return FALSE

	var/list/row = ver_res.rows[1]
	stash_width = text2num("[row["stash_width"]]") || stash_width
	stash_height = text2num("[row["stash_height"]]") || stash_height
	stash_version = text2num("[row["stash_version"]]") || stash_version

	if(!reload_items_internal(db))
		load_error = "Не удалось открыть схрон"
		return FALSE

	loaded = TRUE
	load_error = null
	return TRUE

/datum/efa_profile/proc/reload_items_internal(datum/efa_db_client/db)
	var/datum/efa_db_result/items_res = db.query_sync(
		"SELECT id, mercenary_id, type_id, location_kind, parent_item_id, equip_slot, grid_x, grid_y, rotated, quantity, CAST(durability AS DOUBLE) AS durability, CAST(max_durability AS DOUBLE) AS max_durability, flea_eligible FROM efa_item_instances WHERE mercenary_id = ? ORDER BY id ASC",
		list(mercenary_id)
	)
	if(!items_res.ok)
		log_world("EFA items load failed for merc [mercenary_id]: [items_res.error]")
		return FALSE

	var/list/new_map = list()
	for(var/list/r in items_res.rows)
		var/datum/efa_item_instance/inst = new()
		inst.id = text2num("[r["id"]]")
		inst.mercenary_id = text2num("[r["mercenary_id"]]")
		inst.type_id = "[r["type_id"]]"
		inst.location_kind = "[r["location_kind"]]"
		inst.parent_item_id = isnull(r["parent_item_id"]) ? null : text2num("[r["parent_item_id"]]")
		inst.equip_slot = isnull(r["equip_slot"]) ? null : "[r["equip_slot"]]"
		inst.grid_x = isnull(r["grid_x"]) ? null : text2num("[r["grid_x"]]")
		inst.grid_y = isnull(r["grid_y"]) ? null : text2num("[r["grid_y"]]")
		inst.rotated = !!text2num("[r["rotated"]]")
		inst.quantity = text2num("[r["quantity"]]") || 1
		inst.durability = isnull(r["durability"]) ? null : text2num("[r["durability"]]")
		inst.max_durability = isnull(r["max_durability"]) ? null : text2num("[r["max_durability"]]")
		inst.flea_eligible = !!text2num("[r["flea_eligible"]]")
		new_map["[inst.id]"] = inst

	items_by_id = new_map
	return TRUE

/datum/efa_profile/proc/get_item(item_id)
	if(isnull(item_id))
		return null
	return items_by_id["[item_id]"]

/datum/efa_profile/proc/get_stash_items()
	var/list/result = list()
	for(var/key in items_by_id)
		var/datum/efa_item_instance/inst = items_by_id[key]
		if(inst.location_kind == EFA_LOC_STASH)
			result += inst
	return result

/datum/efa_profile/proc/get_container_children(parent_id)
	var/list/result = list()
	for(var/key in items_by_id)
		var/datum/efa_item_instance/inst = items_by_id[key]
		if(inst.location_kind == EFA_LOC_CONTAINER && inst.parent_item_id == parent_id)
			result += inst
	return result

/datum/efa_profile/proc/get_equipped_item(slot)
	for(var/key in items_by_id)
		var/datum/efa_item_instance/inst = items_by_id[key]
		if(inst.location_kind == EFA_LOC_EQUIPPED && inst.equip_slot == slot)
			return inst
	return null

/datum/efa_profile/proc/next_op_key(prefix = "mv")
	op_counter++
	return "[prefix]-[mercenary_id]-[world.realtime]-[op_counter]-[rand(1000, 9999)]"

/datum/efa_profile/proc/move_item(item_id, target_kind, target_parent_id = null, target_slot = null, target_x = null, target_y = null, target_rotated = FALSE, op_key = null, simulate_fail = FALSE)
	if(!loaded)
		return list("ok" = FALSE, "error" = "Схрон не загружен.")
	if(busy_op)
		return list("ok" = FALSE, "error" = "Дождитесь завершения предыдущей операции.")

	var/datum/efa_item_instance/inst = get_item(item_id)
	if(!inst)
		return list("ok" = FALSE, "error" = "Предмет не найден.")

	var/datum/efa_item_def/def = inst.get_def()
	if(!def)
		return list("ok" = FALSE, "error" = "Неизвестный тип предмета.")

	var/rot_flag = !!target_rotated
	var/eff_w = inst.get_width(rot_flag)
	var/eff_h = inst.get_height(rot_flag)

	switch(target_kind)
		if(EFA_LOC_STASH)
			target_parent_id = null
			target_slot = null
			var/list/stash_items = get_stash_items()
			if(!efa_can_place_in_grid(stash_items, stash_width, stash_height, inst.id, target_x, target_y, eff_w, eff_h))
				return list("ok" = FALSE, "error" = "В схроне нет свободного места для размещения в этой позиции. Предмет остался на месте.")

		if(EFA_LOC_CONTAINER)
			target_slot = null
			var/datum/efa_item_instance/parent_inst = get_item(target_parent_id)
			if(!parent_inst)
				return list("ok" = FALSE, "error" = "Целевой контейнер не найден.")
			var/datum/efa_item_def/parent_def = parent_inst.get_def()
			if(!parent_def || !parent_def.is_container())
				return list("ok" = FALSE, "error" = "В этот предмет нельзя складывать вещи.")
			if(efa_would_create_cycle(items_by_id, inst.id, parent_inst.id))
				return list("ok" = FALSE, "error" = "Нельзя положить контейнер внутрь самого себя.")
			if(def.is_container() && !def.allow_nested_filled)
				var/list/moving_children = get_container_children(inst.id)
				if(length(moving_children))
					return list("ok" = FALSE, "error" = "В другой контейнер можно класть только пустой рюкзак. Освободите его или положите в схрон.")
			var/list/siblings = get_container_children(parent_inst.id)
			if(!efa_can_place_in_grid(siblings, parent_def.inner_w, parent_def.inner_h, inst.id, target_x, target_y, eff_w, eff_h))
				return list("ok" = FALSE, "error" = "В контейнере нет места для размещения в этой позиции. Предмет остался на месте.")

		if(EFA_LOC_EQUIPPED)
			target_parent_id = null
			target_x = null
			target_y = null
			rot_flag = FALSE
			if(!(target_slot in def.allowed_equip_slots))
				return list("ok" = FALSE, "error" = "Этот предмет нельзя надеть в выбранный слот.")
			var/datum/efa_item_instance/current_in_slot = get_equipped_item(target_slot)
			if(current_in_slot && current_in_slot.id != inst.id)
				return list("ok" = FALSE, "error" = "Слот уже занят. Сначала уберите текущую вещь в схрон.")

		else
			return list("ok" = FALSE, "error" = "Неизвестное назначение переноса.")

	var/used_op_key = op_key || next_op_key("move")
	busy_op = TRUE
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_move_item(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
		list(
			used_op_key,
			mercenary_id,
			stash_version,
			inst.id,
			target_kind,
			target_parent_id,
			target_slot,
			target_x,
			target_y,
			rot_flag ? 1 : 0,
			simulate_fail ? 1 : 0,
		)
	)
	busy_op = FALSE

	if(!res.ok || !length(res.rows))
		log_world("EFA move_item DB error (merc=[mercenary_id], item=[inst.id]): [res.error]")
		return list("ok" = FALSE, "error" = "Ошибка сохранения схрона. Предмет остался на прежнем месте.", "db_error" = res.error, "offline" = res.offline)

	var/list/row = res.rows[1]
	var/result_code = "[row["result_code"]]"
	var/new_version = text2num("[row["stash_version"]]") || stash_version
	var/replayed = !!text2num("[row["replayed"]]")

	if(result_code != "ok")
		if(result_code == "version_mismatch")
			reload_from_db()
			return list("ok" = FALSE, "error" = "Схрон был обновлён. Состояние синхронизировано, повторите действие.", "code" = result_code)
		return list("ok" = FALSE, "error" = "Не удалось переместить предмет ([result_code]). Предмет остался на месте.", "code" = result_code)

	stash_version = new_version
	inst.location_kind = target_kind
	inst.parent_item_id = target_parent_id
	inst.equip_slot = target_slot
	inst.grid_x = target_x
	inst.grid_y = target_y
	inst.rotated = rot_flag

	return list("ok" = TRUE, "stash_version" = stash_version, "replayed" = replayed, "op_key" = used_op_key)

/datum/efa_profile/proc/auto_move_to_stash(item_id)
	var/datum/efa_item_instance/inst = get_item(item_id)
	if(!inst)
		return list("ok" = FALSE, "error" = "Предмет не найден.")
	var/datum/efa_item_def/def = inst.get_def()
	if(!def)
		return list("ok" = FALSE, "error" = "Неизвестный тип предмета.")
	var/list/slot = efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, inst.id, def.grid_w, def.grid_h, inst.rotated)
	if(!slot)
		return list("ok" = FALSE, "error" = "Схрон полностью заполнен. Предмет остался на прежнем месте.")
	return move_item(inst.id, EFA_LOC_STASH, null, null, slot["x"], slot["y"], slot["rotated"])

/datum/efa_profile/proc/auto_move_to_container(item_id, parent_item_id)
	var/datum/efa_item_instance/inst = get_item(item_id)
	var/datum/efa_item_instance/parent_inst = get_item(parent_item_id)
	if(!inst || !parent_inst)
		return list("ok" = FALSE, "error" = "Предмет или контейнер не найден.")
	var/datum/efa_item_def/def = inst.get_def()
	var/datum/efa_item_def/parent_def = parent_inst.get_def()
	if(!def || !parent_def || !parent_def.is_container())
		return list("ok" = FALSE, "error" = "Выбранный предмет не является контейнером.")
	var/list/slot = efa_find_first_free_slot(get_container_children(parent_inst.id), parent_def.inner_w, parent_def.inner_h, inst.id, def.grid_w, def.grid_h, inst.rotated)
	if(!slot)
		return list("ok" = FALSE, "error" = "В контейнере «[parent_inst.get_display_name()]» нет свободного места. Предмет остался на прежнем месте.")
	return move_item(inst.id, EFA_LOC_CONTAINER, parent_inst.id, null, slot["x"], slot["y"], slot["rotated"])

/datum/efa_profile/proc/rotate_item_in_place(item_id)
	var/datum/efa_item_instance/inst = get_item(item_id)
	if(!inst)
		return list("ok" = FALSE, "error" = "Предмет не найден.")
	if(inst.location_kind == EFA_LOC_EQUIPPED)
		return list("ok" = FALSE, "error" = "Надетую экипировку повернуть нельзя.")
	var/new_rot = !inst.rotated
	return move_item(inst.id, inst.location_kind, inst.parent_item_id, null, inst.grid_x, inst.grid_y, new_rot)

/datum/efa_profile/proc/sync_equipped_visuals(mob/living/carbon/human/efa_mercenary/merc)
	if(QDELETED(merc))
		return

	sync_single_visual_slot(merc, EFA_SLOT_BACK, WEAR_BACK)
	sync_single_visual_slot(merc, EFA_SLOT_RIG, WEAR_WAIST)

/datum/efa_profile/proc/sync_single_visual_slot(mob/living/carbon/human/efa_mercenary/merc, efa_slot, cm_slot)
	var/datum/efa_item_instance/inst = get_equipped_item(efa_slot)
	var/obj/item/existing = merc.get_item_by_slot(cm_slot)
	var/visual_type = (efa_slot == EFA_SLOT_BACK) ? /obj/item/storage/backpack/efa_visual : /obj/item/storage/belt/marine/efa_visual

	if(!inst)
		if(existing && istype(existing, visual_type))
			merc.drop_inv_item_to_loc(existing, null, TRUE, TRUE)
			qdel(existing)
		for(var/obj/item/held in list(merc.l_hand, merc.r_hand))
			if(held && istype(held, visual_type))
				merc.drop_inv_item_to_loc(held, null, TRUE, TRUE)
				qdel(held)
		return

	var/datum/efa_item_def/def = inst.get_def()
	if(!def || !def.visual_item_path)
		return

	// If player took their visual gear into hands in the shelter, keep it synced instead of duplicating.
	for(var/obj/item/held in list(merc.l_hand, merc.r_hand))
		if(held && istype(held, def.visual_item_path))
			held.name = inst.get_display_name()
			return

	if(existing && istype(existing, def.visual_item_path))
		existing.name = inst.get_display_name()
		return

	if(existing)
		merc.drop_inv_item_to_loc(existing, null, TRUE, TRUE)
		qdel(existing)

	var/obj/item/visual = new def.visual_item_path(merc)
	visual.name = inst.get_display_name()
	if(!merc.equip_to_slot_or_del(visual, cm_slot))
		return

/datum/efa_profile/proc/build_ui_items()
	var/list/child_counts = list()
	for(var/key in items_by_id)
		var/datum/efa_item_instance/inst = items_by_id[key]
		if(inst.location_kind == EFA_LOC_CONTAINER && inst.parent_item_id)
			var/pkey = "[inst.parent_item_id]"
			child_counts[pkey] = (child_counts[pkey] || 0) + 1

	var/list/out = list()
	for(var/key in items_by_id)
		var/datum/efa_item_instance/inst = items_by_id[key]
		out += list(inst.to_ui_data(child_counts["[inst.id]"] || 0))
	return out

// Visual representations of equipped EFA gear on the mercenary in the shelter.
// Actual persistent contents live in MySQL and are managed through the EFA stash/inventory UI.

/obj/item/storage/backpack/efa_visual
	name = "Тестовый рюкзак (4×4)"
	desc = "Ваш рюкзак наёмника. Содержимое хранится в системе схрона EFA и доступно через шкаф убежища."
	icon = 'icons/obj/items/clothing/backpacks.dmi'
	icon_state = "backpack"

/obj/item/storage/backpack/efa_visual/open(mob/user)
	to_chat(user, SPAN_NOTICE("Откройте шкаф или ящик схрона в убежище, чтобы просмотреть и переложить содержимое рюкзака."))

/obj/item/storage/backpack/efa_visual/attackby(obj/item/W, mob/user)
	to_chat(user, SPAN_NOTICE("В убежище складывайте вещи через шкаф схрона."))
	return FALSE

/obj/item/storage/belt/marine/efa_visual
	name = "Тестовая разгрузка (3×2)"
	desc = "Ваша разгрузка наёмника. Содержимое хранится в системе схрона EFA и доступно через шкаф убежища."

/obj/item/storage/belt/marine/efa_visual/open(mob/user)
	to_chat(user, SPAN_NOTICE("Откройте шкаф или ящик схрона в убежище, чтобы просмотреть и переложить содержимое разгрузки."))

/obj/item/storage/belt/marine/efa_visual/attackby(obj/item/W, mob/user)
	to_chat(user, SPAN_NOTICE("В убежище складывайте вещи через шкаф схрона."))
	return FALSE
