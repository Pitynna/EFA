// EFA item catalog (stable logical type_ids) and server-authoritative 2D grid rules.

#define EFA_LOC_STASH "stash"
#define EFA_LOC_EQUIPPED "equipped"
#define EFA_LOC_CONTAINER "container"

#define EFA_OUTCOME_EXTRACTED "extracted"
#define EFA_OUTCOME_DIED "died"
#define EFA_OUTCOME_TIMEOUT "timeout"

#define EFA_DEFAULT_RADIO_VOLUME 35
#define EFA_DEFAULT_EFFECTS_VOLUME 85

#define EFA_SLOT_BACK "back"
#define EFA_SLOT_RIG "rig"
#define EFA_SLOT_SECURE "secure"
#define EFA_SLOT_PRIMARY "primary"
#define EFA_SLOT_ARMOR "armor"

#define EFA_CAT_BACKPACK "backpack"
#define EFA_CAT_RIG "rig"
#define EFA_CAT_SECURE "secure"
#define EFA_CAT_MEDICAL "medical"
#define EFA_CAT_MATERIAL "material"
#define EFA_CAT_KEY "key"
#define EFA_CAT_WEAPON "weapon"
#define EFA_CAT_MOD "mod"
#define EFA_CAT_ARMOR "armor"
#define EFA_CAT_FUEL "fuel"

GLOBAL_LIST_EMPTY(efa_item_catalog)

/proc/efa_get_item_def(type_id)
	if(!length(GLOB.efa_item_catalog))
		efa_init_item_catalog()
	return GLOB.efa_item_catalog[type_id]

/proc/efa_init_item_catalog()
	GLOB.efa_item_catalog = list()
	for(var/path in subtypesof(/datum/efa_item_def))
		var/datum/efa_item_def/def = new path()
		if(def.type_id)
			GLOB.efa_item_catalog[def.type_id] = def

/datum/efa_item_def
	var/type_id = ""
	var/display_name = "Предмет"
	var/category = EFA_CAT_MATERIAL
	var/grid_w = 1
	var/grid_h = 1
	var/inner_w = 0
	var/inner_h = 0
	var/list/allowed_equip_slots = list()
	/// Whether this container can be placed inside another container while holding items.
	var/allow_nested_filled = FALSE
	/// If TRUE (2x2 secure container), forbids nesting ANY container/backpack/rig inside it even when empty.
	var/forbids_nested_containers = FALSE
	/// If TRUE, item stays locked in its equipped slot and cannot be unequipped to stash.
	var/locked_to_slot = FALSE
	var/durability_label = null
	var/default_max_durability = null
	var/accent_color = "#4a6572"
	var/visual_item_path = null

/datum/efa_item_def/proc/is_container()
	return inner_w > 0 && inner_h > 0

/datum/efa_item_def/backpack_test_4x4
	type_id = "backpack_test_4x4"
	display_name = "Тестовый рюкзак (4×4)"
	category = EFA_CAT_BACKPACK
	grid_w = 4
	grid_h = 4
	inner_w = 4
	inner_h = 4
	allowed_equip_slots = list(EFA_SLOT_BACK)
	allow_nested_filled = FALSE
	accent_color = "#546e3a"
	visual_item_path = /obj/item/storage/backpack/efa_visual

/datum/efa_item_def/rig_test_3x2
	type_id = "rig_test_3x2"
	display_name = "Тестовая разгрузка (3×2)"
	category = EFA_CAT_RIG
	grid_w = 3
	grid_h = 2
	inner_w = 3
	inner_h = 2
	allowed_equip_slots = list(EFA_SLOT_RIG)
	allow_nested_filled = TRUE
	accent_color = "#6b5b3e"
	visual_item_path = /obj/item/storage/belt/marine/efa_visual

/datum/efa_item_def/secure_container_2x2
	type_id = "secure_container_2x2"
	display_name = "Защищённый контейнер (2×2)"
	category = EFA_CAT_SECURE
	grid_w = 2
	grid_h = 2
	inner_w = 2
	inner_h = 2
	allowed_equip_slots = list(EFA_SLOT_SECURE)
	forbids_nested_containers = TRUE
	locked_to_slot = TRUE
	accent_color = "#7a5c1f"

/datum/efa_item_def/medkit_ifak
	type_id = "medkit_ifak"
	display_name = "Аптечка ИФАК"
	category = EFA_CAT_MEDICAL
	grid_w = 1
	grid_h = 2
	durability_label = "Ресурс"
	default_max_durability = 400
	accent_color = "#9e3b3b"

/datum/efa_item_def/bandage_basic
	type_id = "bandage_basic"
	display_name = "Бинт армейский"
	category = EFA_CAT_MEDICAL
	grid_w = 1
	grid_h = 1
	durability_label = "Исп."
	default_max_durability = 2
	accent_color = "#7c8f99"

/datum/efa_item_def/bolts_pack
	type_id = "bolts_pack"
	display_name = "Болты"
	category = EFA_CAT_MATERIAL
	grid_w = 1
	grid_h = 1
	accent_color = "#5d6873"

/datum/efa_item_def/raid_key_test
	type_id = "raid_key_test"
	display_name = "Редкий ключ (тест)"
	category = EFA_CAT_KEY
	grid_w = 1
	grid_h = 1
	accent_color = "#b7791f"

/datum/efa_item_def/fuel_canister
	type_id = "fuel_canister"
	display_name = "Канистра топлива"
	category = EFA_CAT_FUEL
	grid_w = 2
	grid_h = 2
	durability_label = "Топливо"
	default_max_durability = 100
	accent_color = "#b85d19"

/datum/efa_item_def/weapon_aksu
	type_id = "weapon_aksu"
	display_name = "АКСУ (база)"
	category = EFA_CAT_WEAPON
	grid_w = 4
	grid_h = 2
	allowed_equip_slots = list(EFA_SLOT_PRIMARY)
	durability_label = "Состояние"
	default_max_durability = 100
	accent_color = "#4a5568"
	visual_item_path = /obj/item/weapon/gun/rifle/mar40/efa_aksu

/datum/efa_item_def/weapon_aksu_mod
	type_id = "weapon_aksu_mod"
	display_name = "АКСУ (сборка Завхоза)"
	category = EFA_CAT_WEAPON
	grid_w = 4
	grid_h = 2
	allowed_equip_slots = list(EFA_SLOT_PRIMARY)
	durability_label = "Состояние"
	default_max_durability = 100
	accent_color = "#2b6cb0"
	visual_item_path = /obj/item/weapon/gun/rifle/mar40/efa_aksu

/datum/efa_item_def/mod_optic_reddot
	type_id = "mod_optic_reddot"
	display_name = "Коллиматор ОКП-7"
	category = EFA_CAT_MOD
	grid_w = 1
	grid_h = 1
	accent_color = "#3182ce"

/datum/efa_item_def/mod_optic_acog
	type_id = "mod_optic_acog"
	display_name = "Оптика ПСО-1"
	category = EFA_CAT_MOD
	grid_w = 2
	grid_h = 1
	accent_color = "#2c5282"

/datum/efa_item_def/mod_grip_angled
	type_id = "mod_grip_angled"
	display_name = "Угловая рукоятка"
	category = EFA_CAT_MOD
	grid_w = 1
	grid_h = 1
	accent_color = "#38a169"

/datum/efa_item_def/armor_vest_test
	type_id = "armor_vest_test"
	display_name = "Бронежилет 6Б23 (грудь + живот)"
	category = EFA_CAT_ARMOR
	grid_w = 3
	grid_h = 3
	allowed_equip_slots = list(EFA_SLOT_ARMOR)
	durability_label = "Чехол"
	default_max_durability = 60
	accent_color = "#4a5d4a"

/datum/efa_item_def/armor_plate_class4
	type_id = "armor_plate_class4"
	display_name = "Бронеплита кл. 4 (грудь)"
	category = EFA_CAT_ARMOR
	grid_w = 2
	grid_h = 2
	durability_label = "Плита"
	default_max_durability = 50
	accent_color = "#2f4f4f"

/datum/efa_item_instance
	var/id = 0
	var/mercenary_id = 0
	var/type_id = ""
	var/location_kind = EFA_LOC_STASH
	var/parent_item_id = null
	var/equip_slot = null
	var/grid_x = null
	var/grid_y = null
	var/rotated = FALSE
	var/quantity = 1
	var/durability = null
	var/max_durability = null
	var/flea_eligible = FALSE
	var/in_raid_participation_id = null

/datum/efa_item_instance/proc/get_def()
	return efa_get_item_def(type_id)

/datum/efa_item_instance/proc/get_display_name()
	var/datum/efa_item_def/def = get_def()
	return def ? def.display_name : "Неизвестный предмет ([type_id])"

/datum/efa_item_instance/proc/get_width(use_rotated = null)
	var/datum/efa_item_def/def = get_def()
	if(!def)
		return 1
	var/is_rot = isnull(use_rotated) ? rotated : !!use_rotated
	return is_rot ? def.grid_h : def.grid_w

/datum/efa_item_instance/proc/get_height(use_rotated = null)
	var/datum/efa_item_def/def = get_def()
	if(!def)
		return 1
	var/is_rot = isnull(use_rotated) ? rotated : !!use_rotated
	return is_rot ? def.grid_w : def.grid_h

/datum/efa_item_instance/proc/to_ui_data(children_count = 0)
	var/datum/efa_item_def/def = get_def()
	return list(
		"id" = id,
		"type_id" = type_id,
		"name" = get_display_name(),
		"category" = def ? def.category : EFA_CAT_MATERIAL,
		"base_w" = def ? def.grid_w : 1,
		"base_h" = def ? def.grid_h : 1,
		"w" = get_width(),
		"h" = get_height(),
		"inner_w" = def ? def.inner_w : 0,
		"inner_h" = def ? def.inner_h : 0,
		"is_container" = def ? def.is_container() : FALSE,
		"allow_nested_filled" = def ? def.allow_nested_filled : FALSE,
		"forbids_nested_containers" = def ? def.forbids_nested_containers : FALSE,
		"locked_to_slot" = def ? def.locked_to_slot : FALSE,
		"location_kind" = location_kind,
		"parent_item_id" = parent_item_id,
		"equip_slot" = equip_slot,
		"grid_x" = grid_x,
		"grid_y" = grid_y,
		"rotated" = rotated,
		"quantity" = quantity,
		"durability" = durability,
		"max_durability" = max_durability,
		"durability_label" = def ? def.durability_label : null,
		"flea_eligible" = flea_eligible,
		"in_raid" = !isnull(in_raid_participation_id),
		"accent_color" = def ? def.accent_color : "#4a6572",
		"can_equip_back" = def ? (EFA_SLOT_BACK in def.allowed_equip_slots) : FALSE,
		"can_equip_rig" = def ? (EFA_SLOT_RIG in def.allowed_equip_slots) : FALSE,
		"can_equip_primary" = def ? (EFA_SLOT_PRIMARY in def.allowed_equip_slots) : FALSE,
		"can_equip_armor" = def ? (EFA_SLOT_ARMOR in def.allowed_equip_slots) : FALSE,
		"children_count" = children_count,
	)

/proc/efa_can_place_in_grid(list/existing_items, container_w, container_h, moving_item_id, target_x, target_y, item_w, item_h)
	if(isnull(target_x) || isnull(target_y))
		return FALSE
	if(target_x < 0 || target_y < 0)
		return FALSE
	if(target_x + item_w > container_w || target_y + item_h > container_h)
		return FALSE

	for(var/datum/efa_item_instance/other in existing_items)
		if(other.id == moving_item_id)
			continue
		if(isnull(other.grid_x) || isnull(other.grid_y))
			continue
		var/other_w = other.get_width()
		var/other_h = other.get_height()
		var/separated = (target_x + item_w <= other.grid_x) \
			|| (other.grid_x + other_w <= target_x) \
			|| (target_y + item_h <= other.grid_y) \
			|| (other.grid_y + other_h <= target_y)
		if(!separated)
			return FALSE
	return TRUE

/proc/efa_find_first_free_slot(list/existing_items, container_w, container_h, moving_item_id, base_w, base_h, prefer_rotated = FALSE)
	var/list/rotations = prefer_rotated ? list(TRUE, FALSE) : list(FALSE, TRUE)
	if(base_w == base_h)
		rotations = list(!!prefer_rotated)
	for(var/rot in rotations)
		var/w = rot ? base_h : base_w
		var/h = rot ? base_w : base_h
		if(w > container_w || h > container_h)
			continue
		for(var/y in 0 to (container_h - h))
			for(var/x in 0 to (container_w - w))
				if(efa_can_place_in_grid(existing_items, container_w, container_h, moving_item_id, x, y, w, h))
					return list("x" = x, "y" = y, "rotated" = rot)
	return null

/proc/efa_would_create_cycle(list/items_by_id, moving_item_id, target_parent_id)
	if(!target_parent_id)
		return FALSE
	if(moving_item_id == target_parent_id)
		return TRUE
	var/current_id = target_parent_id
	var/guard = 0
	while(current_id && guard < 128)
		guard++
		if(current_id == moving_item_id)
			return TRUE
		var/datum/efa_item_instance/node = items_by_id["[current_id]"]
		if(!node)
			break
		current_id = node.parent_item_id
	return FALSE
