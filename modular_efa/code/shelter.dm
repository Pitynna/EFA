/proc/efa_shelter_enabled()
	return CONFIG_GET(flag/efa_shelter_mode) && !world.params["local_test"]

/datum/game_mode/efa_shelter
	name = "EFA"
	config_tag = EFA_SHELTER_MODE
	flags_round_type = MODE_NO_SPAWN | MODE_NO_LATEJOIN
	taskbar_icon = null
	var/accepting_players = FALSE
	var/list/datum/efa_shelter/shelters_by_ckey = list()

/datum/game_mode/efa_shelter/announce()
	return

/datum/game_mode/efa_shelter/post_setup()
	accepting_players = TRUE
	efa_maybe_run_selftest()
	return ..()

/datum/efa_shelter
	var/owner_ckey = ""
	var/loading = FALSE
	var/datum/turf_reservation/reservation
	var/turf/spawn_point
	var/mob/living/carbon/human/efa_mercenary/mercenary
	var/datum/efa_profile/profile
	var/list/obj/structure/efa_stash_locker/lockers = list()
	var/obj/structure/efa_raid_door/raid_door
	var/obj/structure/efa_comms_laptop/comms_laptop
	var/obj/structure/efa_workbench/workbench
	var/obj/structure/efa_generator/generator
	var/list/last_raid_report

/datum/efa_shelter/proc/load_room()
	var/datum/map_template/efa_shelter/template = new
	var/width = template.width
	var/height = template.height
	if(width && height)
		reservation = SSmapping.request_turf_block_reservation(width, height)
		if(reservation)
			var/turf/corner = reservation.bottom_left_turfs[1]
			if(template.load(corner))
				spawn_point = locate(corner.x + floor(width / 2), corner.y + floor(height / 2), corner.z)
				bind_lockers()
			else
				QDEL_NULL(reservation)
	qdel(template)
	return spawn_point

/datum/efa_shelter/proc/bind_lockers()
	lockers = list()
	raid_door = null
	comms_laptop = null
	workbench = null
	generator = null
	if(!reservation)
		return
	for(var/turf/T in reservation.reserved_turfs)
		for(var/obj/structure/efa_stash_locker/locker in T)
			locker.shelter = src
			lockers += locker
		for(var/obj/structure/efa_raid_door/door in T)
			door.shelter = src
			raid_door = door
		for(var/obj/structure/efa_comms_laptop/lap in T)
			lap.shelter = src
			comms_laptop = lap
		for(var/obj/structure/efa_workbench/wb in T)
			wb.shelter = src
			workbench = wb
		for(var/obj/structure/efa_generator/gen in T)
			gen.shelter = src
			generator = gen

/datum/map_template/efa_shelter
	name = "EFA shelter"
	mappath = "maps/efa/shelter.dmm"
	should_place_on_top = FALSE

/area/efa_shelter
	name = "Тестовое убежище"
	unique = FALSE
	requires_power = FALSE
	static_lighting = FALSE
	base_lighting_alpha = 255
	daytime_affected = FALSE
	weather_enabled = FALSE
	block_game_interaction = TRUE

/mob/living/carbon/human/efa_mercenary
	faction = FACTION_NEUTRAL
	var/datum/efa_profile/efa_profile
	var/datum/efa_raid_participation/active_raid_part

/mob/living/carbon/human/efa_mercenary/Login()
	. = ..()
	efa_apply_clean_hud()
	if(active_raid_part && !active_raid_part.finished)
		to_chat(src, SPAN_BOLDNOTICE("Вы вернулись к своему телу в активном рейде #[active_raid_part.raid_id]."))
	else
		to_chat(src, SPAN_NOTICE("Вы в убежище. Нажмите «Инвентарь» (или глагол в вкладке EFA), чтобы открыть снаряжение, либо подойдите к шкафу схрона или двери «Выход в рейд»."))
		if(efa_profile && efa_profile.pending_crash_notice)
			to_chat(src, SPAN_WARNING("Предыдущий незавершённый рейд был отменён из-за аварийной остановки сервера. Вы возвращены в убежище живым со снаряжением и защищённым контейнером на момент входа (без добычи отменённого рейда)."))
	log_world("EFA shelter login: [ckey] at [x],[y],[z], admin=[!!client?.admin_holder], merc_id=[efa_profile?.mercenary_id || 0], in_raid=[!!active_raid_part]")

// Hide legacy CM-SS13 marine gear HUD cluster (Screenshot 2) and show a clean EFT Inventory button.
/mob/living/carbon/human/efa_mercenary/proc/efa_apply_clean_hud()
	if(!client || !hud_used)
		return
	hud_used.inventory_shown = FALSE
	hud_used.hidden_inventory_update()
	for(var/atom/movable/screen/S in client.screen.Copy())
		if(istype(S, /atom/movable/screen/inventory))
			var/atom/movable/screen/inventory/inv = S
			// Keep only hands visible; hide legacy CM marine slots (back/belt/id/pockets/clothes/toggle)!
			if(inv.slot_id != WEAR_L_HAND && inv.slot_id != WEAR_R_HAND)
				client.screen -= S
		else if(S.name == "equip" || S.name == "toggle")
			client.screen -= S
	var/atom/movable/screen/efa_inv_btn/btn = new()
	client.screen += btn

/atom/movable/screen/efa_inv_btn
	name = "Инвентарь EFA"
	icon = 'icons/obj/items/clothing/backpacks.dmi'
	icon_state = "backpack"
	screen_loc = "WEST+1:6,SOUTH:5"
	layer = HUD_LAYER

/atom/movable/screen/efa_inv_btn/Click(location, control, params)
	var/mob/living/carbon/human/efa_mercenary/merc = usr
	if(istype(merc))
		merc.efa_open_inventory_ui()
	return TRUE

/mob/living/carbon/human/efa_mercenary/proc/efa_open_inventory_ui()
	if(!client || !efa_profile)
		return
	// If in shelter and adjacent to a locker, open the full stash + equipment EFT UI; otherwise open equipment/raid inventory UI!
	if(!active_raid_part)
		var/datum/game_mode/efa_shelter/mode = SSticker?.mode
		var/datum/efa_shelter/sh = istype(mode) ? mode.shelters_by_ckey[ckey] : null
		if(sh && length(sh.lockers))
			var/obj/structure/efa_stash_locker/locker = sh.lockers[1]
			if(locker && get_dist(src, locker) <= 1)
				locker.tgui_interact(src)
				return
	var/datum/efa_raid_inventory_ui/inv_ui = new(src)
	inv_ui.tgui_interact(src)

/mob/living/carbon/human/efa_mercenary/verb/efa_verb_open_inventory()
	set name = "Инвентарь и снаряжение (EFT)"
	set category = "EFA"
	efa_open_inventory_ui()

/mob/living/carbon/human/efa_mercenary/proc/describe_item_home_place(obj/item/I)
	if(I == back)
		return "у вас на спине"
	if(I == belt)
		return "у вас на поясе"
	if(I == l_hand)
		return "у вас в левой руке"
	if(I == r_hand)
		return "у вас в правой руке"
	if(I == w_uniform)
		return "на вас"
	if(I == shoes)
		return "у вас на ногах"
	return "при вас"

/mob/living/carbon/human/efa_mercenary/proc/block_shelter_floor_drop(obj/item/I)
	var/where_text = describe_item_home_place(I)
	to_chat(src, SPAN_WARNING("На полу убежища вещи хранить нельзя: «[I.name]» остался [where_text]. Откройте шкаф или ящик, чтобы убрать его в схрон."))

/mob/living/carbon/human/efa_mercenary/drop_inv_item_on_ground(obj/item/I, nomoveupdate, force)
	if(!force && I && istype(get_area(src), /area/efa_shelter))
		block_shelter_floor_drop(I)
		return FALSE
	return ..()

/mob/living/carbon/human/efa_mercenary/drop_inv_item_to_loc(obj/item/I, atom/newloc, nomoveupdate, force)
	if(!force && I && isturf(newloc) && istype(get_area(src), /area/efa_shelter))
		block_shelter_floor_drop(I)
		return FALSE
	return ..()

/mob/living/carbon/human/efa_mercenary/throw_item(atom/target)
	if(istype(get_area(src), /area/efa_shelter))
		var/obj/item/held = get_active_hand()
		if(held)
			block_shelter_floor_drop(held)
		return FALSE
	return ..()

/mob/new_player/proc/show_efa_shelter_panel(status_title = "Убежище", status_body = null, show_retry = FALSE)
	var/datum/game_mode/efa_shelter/mode = SSticker.mode
	var/content = status_body
	if(!content)
		if(istype(mode) && mode.accepting_players)
			content = "<p><a href='byond://?src=\ref[src];lobby_choice=efa_enter'>Войти в убежище</a></p>"
		else
			content = "<p>Сервер готовит убежище…</p>"
	else if(show_retry)
		content += "<p><a href='byond://?src=\ref[src];lobby_choice=efa_enter'>Попробовать ещё раз</a></p>"

	src << browse({"
		<!doctype html>
		<html lang="ru">
		<head>
			<meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
			<title>EFA</title>
			<style>
				body { background: #1e2024; color: #e8ecf1; font: 15px/1.45 sans-serif; margin: 20px; }
				h2 { font-size: 20px; margin: 0 0 12px; }
				p { margin: 0 0 12px; }
				a { display: inline-block; padding: 8px 14px; background: #2f5d8a; color: #ffffff; text-decoration: none; border-radius: 4px; }
				a:hover { background: #3b72a8; }
				.note { color: #a7b4c2; font-size: 13px; }
			</style>
		</head>
		<body><h2>[status_title]</h2>[content]</body>
		</html>
	"}, "window=playersetup;size=380x210;can_close=0;can_minimize=0")

/mob/new_player/proc/enter_efa_shelter()
	var/datum/game_mode/efa_shelter/mode = SSticker.mode
	if(!istype(mode) || !mode.accepting_players || SSticker.current_state != GAME_STATE_PLAYING || spawning)
		return
	if(!GLOB.enter_allowed)
		to_chat(src, SPAN_WARNING("Вход в игру временно закрыт."))
		return

	var/datum/efa_shelter/shelter = mode.shelters_by_ckey[ckey]
	if(!shelter)
		shelter = new()
		shelter.owner_ckey = ckey
		mode.shelters_by_ckey[ckey] = shelter
	if(shelter.loading)
		show_efa_shelter_panel("Убежище", "<p>Загрузка схрона и убежища… Подождите несколько секунд.</p>", FALSE)
		return

	var/client/entering_client = client
	spawning = TRUE
	shelter.loading = TRUE
	show_efa_shelter_panel("Убежище", "<p>Загрузка профиля и схрона…</p>", FALSE)

	if(!shelter.profile)
		shelter.profile = new /datum/efa_profile(ckey, key)

	var/profile_ok = shelter.profile.loaded ? shelter.profile.reload_from_db() : shelter.profile.load_from_db()
	if(!profile_ok)
		shelter.loading = FALSE
		spawning = FALSE
		if(client == entering_client && !QDELETED(src))
			show_efa_shelter_panel(
				"Не удалось открыть схрон",
				"<p>База данных временно недоступна или не ответила вовремя.</p><p class='note'>Сохранённые вещи остаются на месте. Попробуйте повторить вход позже.</p>",
				TRUE
			)
		return

	if(!shelter.spawn_point)
		shelter.load_room()

	shelter.loading = FALSE
	if(!shelter.spawn_point || client != entering_client || QDELETED(src))
		spawning = FALSE
		if(client == entering_client && !QDELETED(src) && !shelter.spawn_point)
			show_efa_shelter_panel(
				"Не удалось загрузить убежище",
				"<p>Не удалось подготовить комнату убежища.</p>",
				TRUE
			)
		return

	var/mob/living/carbon/human/efa_mercenary/mercenary = shelter.mercenary
	if(QDELETED(mercenary))
		mercenary = new(shelter.spawn_point)
		shelter.mercenary = mercenary
		mercenary.efa_profile = shelter.profile
		mercenary.lastarea = get_area(mercenary)
		mercenary.equip_to_slot_or_del(new /obj/item/clothing/under/colonist/workwear(mercenary), WEAR_BODY)
		mercenary.equip_to_slot_or_del(new /obj/item/clothing/shoes/brown(mercenary), WEAR_FEET)
		setup_human(mercenary, src)
		mercenary.job = "Наёмник"
		shelter.profile.sync_equipped_visuals(mercenary)
	else
		mercenary.efa_profile = shelter.profile
		// Answer #8 & #10: reconnect in an active live raid returns to the body in the raid;
		// reconnect at home always returns to the fixed shelter spawn point.
		var/in_live_raid = mercenary.active_raid_part && !mercenary.active_raid_part.finished && mercenary.stat != DEAD
		if(!in_live_raid)
			mercenary.forceMove(shelter.spawn_point)
			mercenary.lastarea = get_area(mercenary)
		shelter.profile.sync_equipped_visuals(mercenary)
		close_spawn_windows()
		mercenary.key = key
	qdel(src)
