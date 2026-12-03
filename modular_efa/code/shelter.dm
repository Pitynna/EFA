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
	return ..()

/datum/efa_shelter
	var/loading = FALSE
	var/datum/turf_reservation/reservation
	var/turf/spawn_point
	var/mob/living/carbon/human/efa_mercenary/mercenary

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
			else
				QDEL_NULL(reservation)
	qdel(template)
	return spawn_point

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

/mob/living/carbon/human/efa_mercenary/Login()
	. = ..()
	to_chat(src, SPAN_NOTICE("Вы в своём тестовом убежище."))
	log_world("EFA shelter login: [ckey] at [x],[y],[z], admin=[!!client?.admin_holder]")

/mob/new_player/proc/show_efa_shelter_panel()
	var/datum/game_mode/efa_shelter/mode = SSticker.mode
	var/content = "<p>Сервер готовит убежище…</p>"
	if(istype(mode) && mode.accepting_players)
		content = "<p><a href='byond://?src=\ref[src];lobby_choice=efa_enter'>Войти в убежище</a></p>"
	src << browse({"
		<!doctype html>
		<html lang="ru">
		<head>
			<meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
			<title>EFA</title>
			<style>
				body { background: #222; color: #eee; font: 16px sans-serif; margin: 20px; }
				h2 { font-size: 20px; margin: 0 0 16px; }
				a { color: #b7dcff; }
			</style>
		</head>
		<body><h2>Убежище</h2>[content]</body>
		</html>
	"}, "window=playersetup;size=320x174;can_close=0;can_minimize=0")

/mob/new_player/proc/enter_efa_shelter()
	var/datum/game_mode/efa_shelter/mode = SSticker.mode
	if(!istype(mode) || !mode.accepting_players || SSticker.current_state != GAME_STATE_PLAYING || spawning)
		return
	if(!GLOB.enter_allowed)
		to_chat(src, SPAN_WARNING("Вход в игру временно закрыт."))
		return

	var/datum/efa_shelter/shelter = mode.shelters_by_ckey[ckey]
	if(!shelter)
		shelter = new
		mode.shelters_by_ckey[ckey] = shelter
	if(shelter.loading)
		to_chat(src, SPAN_NOTICE("Убежище ещё загружается. Попробуйте снова через несколько секунд."))
		return

	var/client/entering_client = client
	spawning = TRUE
	if(!shelter.spawn_point)
		shelter.loading = TRUE
		shelter.load_room()
		shelter.loading = FALSE
	if(!shelter.spawn_point || client != entering_client || QDELETED(src))
		spawning = FALSE
		if(client && !shelter.spawn_point)
			to_chat(src, SPAN_WARNING("Не удалось загрузить тестовое убежище. Попробуйте войти снова."))
		return

	var/mob/living/carbon/human/efa_mercenary/mercenary = shelter.mercenary
	if(QDELETED(mercenary))
		mercenary = new(shelter.spawn_point)
		shelter.mercenary = mercenary
		mercenary.lastarea = get_area(mercenary)
		mercenary.equip_to_slot_or_del(new /obj/item/clothing/under/colonist/workwear(mercenary), WEAR_BODY)
		mercenary.equip_to_slot_or_del(new /obj/item/clothing/shoes/brown(mercenary), WEAR_FEET)
		setup_human(mercenary, src)
		mercenary.job = "Наёмник"
	else
		close_spawn_windows()
		mercenary.key = key
	qdel(src)
