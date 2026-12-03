// EFA Stage E progression: Trader Zavkhoz & personal quests, field/home skills with 10% death penalty,
// home weapon workbench with conflict explanations & presets, and shelter hideout stations
// (generator + fuel canisters, stash upgrade, real-time crafting orders).

#define EFA_TRADER_ZAVKHOZ "zavkhoz"
#define EFA_QUEST_JOURNAL_1 "zavkhoz_journal_1"
#define EFA_STATION_WORKBENCH "workbench"
#define EFA_FUEL_CANISTER_SECONDS 3600

// Author-editable quest definitions (Stage E #3).
GLOBAL_LIST_INIT(efa_quest_defs, list(
	EFA_QUEST_JOURNAL_1 = list(
		"id" = EFA_QUEST_JOURNAL_1,
		"trader_id" = EFA_TRADER_ZAVKHOZ,
		"title" = "Забытый журнал",
		"full_dialogue" = "Слушай, наёмник. На полигоне в комнате наблюдения остался мой журнал учёта. Вытащи его живым — погибнешь, бумага пропадёт, придётся идти снова. Принесёшь домой — сдай через ноутбук, получишь 25 000 ₽, собранный АКСУ и постоянный доступ к его покупке.",
		"brief" = "Найти «Тестовый квестовый журнал» в рейде, вынести живым и сдать Завхозу из убежища.",
		"required_quest_item" = "test_quest_journal",
		"target_count" = 1,
		"reward_rubles" = 25000,
		"reward_item_type" = "weapon_aksu_mod",
		"unlock_offer" = "offer_aksu_mod",
	),
))

// Author-editable Zavkhoz shop offers.
GLOBAL_LIST_INIT(efa_trader_offers, list(
	list("id" = "offer_bandage", "trader_id" = EFA_TRADER_ZAVKHOZ, "type_id" = "bandage_basic", "name" = "Бинт армейский", "price" = 2500, "qty" = 1, "requires_unlock" = FALSE),
	list("id" = "offer_bolts", "trader_id" = EFA_TRADER_ZAVKHOZ, "type_id" = "bolts_pack", "name" = "Болты (×3)", "price" = 6000, "qty" = 3, "requires_unlock" = FALSE),
	list("id" = "offer_ifak", "trader_id" = EFA_TRADER_ZAVKHOZ, "type_id" = "medkit_ifak", "name" = "Аптечка ИФАК (400)", "price" = 14000, "qty" = 1, "requires_unlock" = FALSE),
	list("id" = "offer_aksu_mod", "trader_id" = EFA_TRADER_ZAVKHOZ, "type_id" = "weapon_aksu_mod", "name" = "АКСУ (сборка Завхоза)", "price" = 42000, "qty" = 1, "requires_unlock" = TRUE),
))

// Author-editable weapon module catalog & conflict rules (Stage E #5).
GLOBAL_LIST_INIT(efa_weapon_mod_defs, list(
	"mod_optic_reddot" = list(
		"type_id" = "mod_optic_reddot",
		"name" = "Коллиматор ОКП-7",
		"slot" = "optic",
		"conflicts_with" = list("mod_optic_acog"),
		"conflict_reason" = "На верхнюю планку АКСУ нельзя поставить одновременно ОКП-7 и ПСО-1.",
		"ergo_delta" = 4,
		"recoil_delta" = 0,
		"accuracy_delta" = 8,
	),
	"mod_optic_acog" = list(
		"type_id" = "mod_optic_acog",
		"name" = "Оптика ПСО-1",
		"slot" = "optic",
		"conflicts_with" = list("mod_optic_reddot"),
		"conflict_reason" = "Оптика ПСО-1 конфликтует с коллиматором ОКП-7 на одном посадочном месте.",
		"ergo_delta" = -3,
		"recoil_delta" = -2,
		"accuracy_delta" = 18,
	),
	"mod_grip_angled" = list(
		"type_id" = "mod_grip_angled",
		"name" = "Угловая рукоятка",
		"slot" = "grip",
		"conflicts_with" = list(),
		"conflict_reason" = "",
		"ergo_delta" = 8,
		"recoil_delta" = -12,
		"accuracy_delta" = 2,
	),
))

/proc/efa_compute_weapon_stats(list/module_ids)
	var/ergo = 52
	var/recoil = 85
	var/accuracy = 60
	var/list/conflicts = list()
	var/list/seen = list()
	for(var/mod_id in module_ids)
		var/list/mdef = GLOB.efa_weapon_mod_defs[mod_id]
		if(!islist(mdef))
			continue
		for(var/other_id in seen)
			if(other_id in mdef["conflicts_with"])
				conflicts += mdef["conflict_reason"]
		seen += mod_id
		ergo += mdef["ergo_delta"]
		recoil += mdef["recoil_delta"]
		accuracy += mdef["accuracy_delta"]
	return list(
		"base_ergo" = 52,
		"base_recoil" = 85,
		"base_accuracy" = 60,
		"ergo" = clamp(ergo, 0, 100),
		"recoil" = clamp(recoil, 10, 150),
		"accuracy" = clamp(accuracy, 0, 100),
		"conflicts" = conflicts,
		"valid" = !length(conflicts),
	)

// Profile DB helpers for Stage E progression.

/datum/efa_profile
	var/rubles = 50000
	var/stash_upgrade_level = 1
	var/workbench_level = 1
	var/generator_running = FALSE
	var/fuel_seconds_remaining = 0
	var/list/skills = list()
	var/list/quests = list()
	var/list/trader_unlocks = list()
	var/list/weapon_presets = list()
	var/list/craft_orders = list()

/datum/efa_profile/proc/load_progression_from_db()
	if(!mercenary_id)
		return FALSE
	var/datum/efa_db_client/db = get_efa_db()

	var/datum/efa_db_result/meta_res = db.query_sync(
		"SELECT m.rubles, s.stash_upgrade_level, s.workbench_level, s.generator_running, s.fuel_seconds_remaining, s.stash_height FROM efa_mercenaries m INNER JOIN efa_shelters s ON s.mercenary_id = m.id WHERE m.id = ?",
		list(mercenary_id)
	)
	if(meta_res.ok && length(meta_res.rows))
		var/list/r = meta_res.rows[1]
		rubles = text2num("[r["rubles"]]") || 0
		stash_upgrade_level = text2num("[r["stash_upgrade_level"]]") || 1
		workbench_level = text2num("[r["workbench_level"]]") || 1
		generator_running = !!text2num("[r["generator_running"]]")
		fuel_seconds_remaining = text2num("[r["fuel_seconds_remaining"]]") || 0
		stash_height = text2num("[r["stash_height"]]") || stash_height

	var/datum/efa_db_result/sk_res = db.query_sync(
		"SELECT skill_id, is_field_skill, level, xp, level_cost FROM efa_skills WHERE mercenary_id = ? ORDER BY is_field_skill DESC, skill_id ASC",
		list(mercenary_id)
	)
	if(sk_res.ok)
		skills = list()
		for(var/list/sr in sk_res.rows)
			skills["[sr["skill_id"]]"] = list(
				"skill_id" = "[sr["skill_id"]]",
				"is_field_skill" = !!text2num("[sr["is_field_skill"]]"),
				"level" = text2num("[sr["level"]]") || 0,
				"xp" = text2num("[sr["xp"]]") || 0,
				"level_cost" = text2num("[sr["level_cost"]]") || 100,
			)

	var/datum/efa_db_result/q_res = db.query_sync(
		"SELECT quest_id, status, progress_count, target_count, reward_claimed FROM efa_quest_progress WHERE mercenary_id = ?",
		list(mercenary_id)
	)
	if(q_res.ok)
		quests = list()
		for(var/list/qr in q_res.rows)
			quests["[qr["quest_id"]]"] = list(
				"quest_id" = "[qr["quest_id"]]",
				"status" = "[qr["status"]]",
				"progress_count" = text2num("[qr["progress_count"]]") || 0,
				"target_count" = text2num("[qr["target_count"]]") || 1,
				"reward_claimed" = !!text2num("[qr["reward_claimed"]]"),
			)

	var/datum/efa_db_result/u_res = db.query_sync(
		"SELECT trader_id, offer_id FROM efa_trader_unlocks WHERE mercenary_id = ?",
		list(mercenary_id)
	)
	if(u_res.ok)
		trader_unlocks = list()
		for(var/list/ur in u_res.rows)
			trader_unlocks += "[ur["offer_id"]]"

	var/datum/efa_db_result/p_res = db.query_sync(
		"SELECT id, preset_name, base_weapon_type, CAST(modules_json AS CHAR) AS modules_json FROM efa_weapon_presets WHERE mercenary_id = ? ORDER BY id ASC",
		list(mercenary_id)
	)
	if(p_res.ok)
		weapon_presets = list()
		for(var/list/pr in p_res.rows)
			var/list/mods = list()
			if(pr["modules_json"])
				var/decoded = json_decode("[pr["modules_json"]]")
				if(islist(decoded))
					mods = decoded
			weapon_presets["[pr["preset_name"]]"] = list(
				"id" = text2num("[pr["id"]]"),
				"preset_name" = "[pr["preset_name"]]",
				"base_weapon_type" = "[pr["base_weapon_type"]]",
				"modules" = mods,
			)

	var/datum/efa_db_result/c_res = db.query_sync(
		"SELECT station_id, recipe_id, output_type_id, output_qty, duration_seconds, progress_seconds, requires_generator, status FROM efa_craft_orders WHERE mercenary_id = ?",
		list(mercenary_id)
	)
	if(c_res.ok)
		craft_orders = list()
		for(var/list/cr in c_res.rows)
			craft_orders["[cr["station_id"]]"] = list(
				"station_id" = "[cr["station_id"]]",
				"recipe_id" = "[cr["recipe_id"]]",
				"output_type_id" = "[cr["output_type_id"]]",
				"output_qty" = text2num("[cr["output_qty"]]") || 1,
				"duration_seconds" = text2num("[cr["duration_seconds"]]") || 60,
				"progress_seconds" = text2num("[cr["progress_seconds"]]") || 0,
				"requires_generator" = !!text2num("[cr["requires_generator"]]"),
				"status" = "[cr["status"]]",
			)
	return TRUE

/datum/efa_profile/proc/apply_death_skill_penalty()
	if(!mercenary_id)
		return FALSE
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_apply_death_skill_penalty(?)", list(mercenary_id))
	if(res.ok)
		load_progression_from_db()
	return res.ok

/datum/efa_profile/proc/sync_shelter_time(extra_raid_seconds = 0)
	if(!mercenary_id)
		return FALSE
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_sync_shelter_time(?, ?)", list(mercenary_id, max(0, round(extra_raid_seconds))))
	if(res.ok)
		load_progression_from_db()
	return res.ok

/datum/efa_profile/proc/accept_quest(quest_id)
	var/list/qdef = GLOB.efa_quest_defs[quest_id]
	if(!islist(qdef))
		return list("ok" = FALSE, "error" = "Задание не найдено.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_accept_quest(?, ?, ?)", list(mercenary_id, quest_id, qdef["target_count"]))
	if(!res.ok)
		return list("ok" = FALSE, "error" = "Ошибка БД при принятии задания.")
	load_progression_from_db()
	return list("ok" = TRUE, "dialogue" = qdef["full_dialogue"])

/datum/efa_profile/proc/complete_quest(quest_id)
	var/list/qdef = GLOB.efa_quest_defs[quest_id]
	if(!islist(qdef))
		return list("ok" = FALSE, "error" = "Задание не найдено.")

	var/reward_type = qdef["reward_item_type"]
	var/rx = null
	var/ry = null
	if(reward_type)
		var/datum/efa_item_def/rdef = efa_get_item_def(reward_type)
		if(rdef)
			var/list/free_slot = efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, -999, rdef.grid_w, rdef.grid_h, FALSE)
			if(!free_slot)
				return list("ok" = FALSE, "error" = "В схроне нет места для награды «[rdef.display_name]».")
			rx = free_slot["x"]
			ry = free_slot["y"]

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_complete_quest(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
		list(
			next_op_key("qcomp"),
			mercenary_id,
			quest_id,
			qdef["required_quest_item"],
			qdef["reward_rubles"],
			reward_type,
			rx,
			ry,
			qdef["trader_id"],
			qdef["unlock_offer"],
		)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка БД при сдаче задания.")
	var/code = "[res.rows[1]["result_code"]]"
	reload_from_db()
	load_progression_from_db()
	if(code != "ok")
		var/msg = "Не удалось сдать задание ([code])."
		if(code == "already_completed")
			msg = "Задание уже сдано и награда получена."
		else if(code == "missing_quest_item")
			msg = "Сначала вынесите «Тестовый квестовый журнал» из рейда."
		return list("ok" = FALSE, "error" = msg, "code" = code)
	return list("ok" = TRUE, "replayed" = FALSE)

/datum/efa_profile/proc/buy_trader_offer(offer_id)
	var/list/offer = null
	for(var/list/cand in GLOB.efa_trader_offers)
		if(cand["id"] == offer_id)
			offer = cand
			break
	if(!islist(offer))
		return list("ok" = FALSE, "error" = "Предложение не найдено.")
	if(offer["requires_unlock"] && !(offer_id in trader_unlocks))
		return list("ok" = FALSE, "error" = "Предложение откроется после выполнения задания Завхоза.")

	var/datum/efa_item_def/idef = efa_get_item_def(offer["type_id"])
	if(!idef)
		return list("ok" = FALSE, "error" = "Неизвестный товар.")
	var/list/slot = efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, -999, idef.grid_w, idef.grid_h, FALSE)
	if(!slot)
		return list("ok" = FALSE, "error" = "В схроне нет свободного места для покупки.")

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_buy_trader_offer(?, ?, ?, ?, ?, ?)",
		list(mercenary_id, offer["price"], offer["type_id"], offer["qty"], slot["x"], slot["y"])
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка БД при покупке.")
	var/code = "[res.rows[1]["result_code"]]"
	reload_from_db()
	load_progression_from_db()
	if(code != "ok")
		return list("ok" = FALSE, "error" = (code == "insufficient_rubles") ? "Недостаточно рублей." : "Ошибка покупки ([code]).")
	return list("ok" = TRUE)

/datum/efa_profile/proc/save_weapon_preset(preset_name, base_weapon_type, list/module_ids)
	if(!preset_name)
		return list("ok" = FALSE, "error" = "Укажите название сборки.")
	var/list/stats = efa_compute_weapon_stats(module_ids)
	if(!stats["valid"])
		return list("ok" = FALSE, "error" = jointext(stats["conflicts"], " "), "conflicts" = stats["conflicts"])

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_save_weapon_preset(?, ?, ?, ?)",
		list(mercenary_id, preset_name, base_weapon_type, json_encode(module_ids))
	)
	if(!res.ok)
		return list("ok" = FALSE, "error" = "Ошибка сохранения сборки в БД.")
	load_progression_from_db()
	return list("ok" = TRUE, "stats" = stats)

// Safe module detachment check (Stage E #5): never destroys a removed part if stash is full.
/datum/efa_profile/proc/can_detach_mod_to_stash(mod_type_id)
	var/datum/efa_item_def/mdef = efa_get_item_def(mod_type_id)
	if(!mdef)
		return FALSE
	return !isnull(efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, -999, mdef.grid_w, mdef.grid_h, FALSE))

/datum/efa_profile/proc/toggle_generator(enable)
	sync_shelter_time(0)
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_toggle_generator(?, ?)", list(mercenary_id, enable ? 1 : 0))
	if(!res.ok)
		return list("ok" = FALSE, "error" = "Ошибка управления генератором.")
	load_progression_from_db()
	if(enable && !generator_running)
		return list("ok" = FALSE, "error" = "Нет топлива в генераторе. Сначала заправьте его канистрой из схрона.")
	return list("ok" = TRUE, "generator_running" = generator_running)

/datum/efa_profile/proc/refuel_generator()
	var/datum/efa_item_instance/canister = null
	for(var/datum/efa_item_instance/inst in get_stash_items())
		if(inst.type_id == "fuel_canister")
			canister = inst
			break
	if(!canister)
		return list("ok" = FALSE, "error" = "В схроне нет канистры топлива.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_refuel_generator(?, ?, ?)", list(mercenary_id, canister.id, EFA_FUEL_CANISTER_SECONDS))
	if(!res.ok || !length(res.rows) || "[res.rows[1]["result_code"]]" != "ok")
		return list("ok" = FALSE, "error" = "Не удалось заправить генератор.")
	reload_from_db()
	load_progression_from_db()
	return list("ok" = TRUE, "fuel_seconds_remaining" = fuel_seconds_remaining)

/datum/efa_profile/proc/upgrade_shelter_stash()
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_upgrade_stash(?, ?, ?)", list(mercenary_id, 3, 60))
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка БД при улучшении склада.")
	var/code = "[res.rows[1]["result_code"]]"
	reload_from_db()
	load_progression_from_db()
	if(code != "ok")
		var/msg = "Не удалось улучшить склад ([code])."
		if(code == "insufficient_materials")
			msg = "Недостаточно болтов в схроне (нужно 3 шт. сразу)."
		else if(code == "already_upgraded")
			msg = "Склад уже улучшен до уровня 2 (12×60)."
		return list("ok" = FALSE, "error" = msg, "code" = code)
	return list("ok" = TRUE, "stash_height" = stash_height, "stash_upgrade_level" = stash_upgrade_level)

/datum/efa_profile/proc/start_workbench_craft(duration_seconds = 60)
	sync_shelter_time(0)
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_start_craft_order(?, ?, ?, ?, ?, ?, ?, ?, ?)",
		list(mercenary_id, EFA_STATION_WORKBENCH, "craft_ifak", "medkit_ifak", 1, duration_seconds, 1, "bolts_pack", 2)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка БД при запуске заказа.")
	var/code = "[res.rows[1]["result_code"]]"
	reload_from_db()
	load_progression_from_db()
	if(code != "ok")
		var/msg = "Не удалось запустить заказ ([code])."
		if(code == "station_busy")
			msg = "На верстаке уже есть активный или невостребованный заказ."
		else if(code == "insufficient_materials")
			msg = "Недостаточно болтов в схроне (нужно 2 шт.)."
		return list("ok" = FALSE, "error" = msg, "code" = code)
	return list("ok" = TRUE)

/datum/efa_profile/proc/claim_workbench_craft()
	sync_shelter_time(0)
	var/list/order = craft_orders[EFA_STATION_WORKBENCH]
	if(!islist(order))
		return list("ok" = FALSE, "error" = "На верстаке нет заказа.")
	if(order["status"] != "ready")
		return list("ok" = FALSE, "error" = "Заказ ещё выполняется ([order["progress_seconds"]]/[order["duration_seconds"]] сек.).")
	var/datum/efa_item_def/odef = efa_get_item_def(order["output_type_id"])
	var/list/slot = efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, -999, odef ? odef.grid_w : 1, odef ? odef.grid_h : 1, FALSE)
	if(!slot)
		return list("ok" = FALSE, "error" = "Схрон заполнен — готовый предмет остаётся на верстаке и ждёт освобождения места.")

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_claim_craft_order(?, ?, ?, ?)",
		list(mercenary_id, EFA_STATION_WORKBENCH, slot["x"], slot["y"])
	)
	if(!res.ok || !length(res.rows) || "[res.rows[1]["result_code"]]" != "ok")
		return list("ok" = FALSE, "error" = "Не удалось забрать результат с верстака.")
	reload_from_db()
	load_progression_from_db()
	return list("ok" = TRUE)

// Physical shelter stations (adjacent-only TGUI hosts bound to shelter.profile):

/obj/structure/efa_comms_laptop
	name = "Ноутбук связи (Завхоз и задания)"
	desc = "Связь с торговцем «Завхоз», журнал поручений и навыки наёмника."
	icon = 'icons/obj/structures/machinery/computer.dmi'
	icon_state = "comm"
	density = TRUE
	anchored = TRUE
	var/datum/efa_shelter/shelter
	var/last_message = null
	var/last_error = null

/obj/structure/efa_comms_laptop/attack_hand(mob/user)
	if(!shelter || shelter.owner_ckey != user.ckey || get_dist(src, user) > 1)
		to_chat(user, SPAN_WARNING("Подойдите ближе к ноутбуку связи."))
		return FALSE
	shelter.profile?.load_progression_from_db()
	tgui_interact(user)
	return TRUE

/obj/structure/efa_comms_laptop/ui_state(mob/user)
	return GLOB.not_incapacitated_and_adjacent_strict_state

/obj/structure/efa_comms_laptop/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaTrader", "EFA · Завхоз, задания и навыки")
		ui.open()

/obj/structure/efa_comms_laptop/ui_data(mob/user)
	var/datum/efa_profile/P = shelter ? shelter.profile : null
	var/list/quest_rows = list()
	var/has_journal_home = FALSE
	if(P)
		for(var/list/qi in P.quest_stash_items)
			if(qi["type_id"] == "test_quest_journal")
				has_journal_home = TRUE
				break
	for(var/qid in GLOB.efa_quest_defs)
		var/list/qdef = GLOB.efa_quest_defs[qid]
		var/list/qp = P ? P.quests[qid] : null
		var/cur_status = qp ? qp["status"] : "available"
		var/cur_count = (cur_status == "completed") ? qdef["target_count"] : (has_journal_home ? 1 : 0)
		quest_rows += list(list(
			"id" = qid,
			"title" = qdef["title"],
			"full_dialogue" = qdef["full_dialogue"],
			"brief" = qdef["brief"],
			"status" = cur_status,
			"progress_count" = cur_count,
			"target_count" = qdef["target_count"],
			"can_turn_in" = (cur_status == "accepted" && has_journal_home),
			"reward_rubles" = qdef["reward_rubles"],
		))

	var/list/offers = list()
	for(var/list/off in GLOB.efa_trader_offers)
		var/unlocked = !off["requires_unlock"] || (P && (off["id"] in P.trader_unlocks))
		offers += list(list(
			"id" = off["id"],
			"name" = off["name"],
			"price" = off["price"],
			"unlocked" = unlocked,
		))

	var/list/skill_list = list()
	var/list/stash_ops = list()
	if(P)
		for(var/sk in P.skills)
			skill_list += list(P.skills[sk])
		for(var/datum/efa_item_instance/inst in P.get_stash_items())
			stash_ops += list(list(
				"id" = inst.id,
				"name" = inst.get_display_name(),
				"type_id" = inst.type_id,
				"flea_eligible" = !!inst.flea_eligible,
				"quantity" = inst.quantity,
			))

	return list(
		"rubles" = P ? P.rubles : 0,
		"mercenary_id" = P ? P.mercenary_id : 0,
		"flea_unlocked" = P ? !!P.flea_unlocked : FALSE,
		"quests" = quest_rows,
		"offers" = offers,
		"skills" = skill_list,
		"direct_messages" = P ? P.fetch_direct_messages(TRUE) : list(),
		"insurance_policies" = P ? P.sync_insurance() : list(),
		"flea_listings" = efa_fetch_active_flea_listings(),
		"daily_quests" = P ? P.fetch_daily_quests() : list(),
		"stash_items" = stash_ops,
		"self_ckey" = P ? P.ckey : "",
		"last_message" = last_message,
		"last_error" = last_error,
	)

/obj/structure/efa_comms_laptop/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	var/mob/living/carbon/human/efa_mercenary/merc = ui.user
	if(istype(merc) && merc.is_efa_spectating())
		return TRUE
	if(!shelter || !shelter.profile || shelter.owner_ckey != ui.user.ckey || get_dist(src, ui.user) > 1)
		return TRUE
	last_message = null
	last_error = null
	switch(action)
		if("accept_quest")
			var/list/res = shelter.profile.accept_quest("[params["quest_id"]]")
			if(res["ok"])
				last_message = res["dialogue"]
			else
				last_error = res["error"]
			return TRUE
		if("complete_quest")
			var/list/res = shelter.profile.complete_quest("[params["quest_id"]]")
			if(res["ok"])
				last_message = "Задание сдано! Награда начислена, в продаже у Завхоза открылся модифицированный АКСУ."
			else
				last_error = res["error"]
			return TRUE
		if("buy_offer")
			var/list/res = shelter.profile.buy_trader_offer("[params["offer_id"]]")
			if(res["ok"])
				last_message = "Покупка помещена в ваш схрон."
			else
				last_error = res["error"]
			return TRUE
		if("send_dm")
			var/list/res = shelter.profile.send_direct_message("[params["recipient_ckey"]]", "[params["body"]]")
			if(res["ok"])
				last_message = "Личное сообщение отправлено (хранится 7 дней, дойдёт даже если адресат сейчас офлайн)."
			else
				last_error = res["error"]
			return TRUE
		if("insure_item")
			var/list/res = shelter.profile.insure_item(text2num("[params["item_id"]]"))
			if(res["ok"])
				last_message = "Предмет застрахован (возврат хранится 3 дня после уведомления)."
			else
				last_error = res["error"]
			return TRUE
		if("claim_insurance")
			var/list/res = shelter.profile.claim_insurance(text2num("[params["policy_id"]]"))
			if(res["ok"])
				last_message = "Страховой возврат помещён в ваш схрон."
			else
				last_error = res["error"]
			return TRUE
		if("unlock_flea")
			var/list/res = shelter.profile.unlock_flea_via_radio_quest()
			if(res["ok"])
				last_message = "Радиостанция отремонтирована! Доступ к барахолке открыт (до 3 активных объявлений)."
			else
				last_error = res["error"]
			return TRUE
		if("create_flea_listing")
			var/list/res = shelter.profile.create_flea_listing(
				text2num("[params["item_id"]]"),
				text2num("[params["price"]]"),
				text2num("[params["duration_hours"]]") || 24
			)
			if(res["ok"])
				last_message = "Объявление выставлено на барахолку и живёт офлайн."
			else
				last_error = res["error"]
			return TRUE
		if("cancel_flea_listing")
			var/list/res = shelter.profile.cancel_flea_listing(text2num("[params["listing_id"]]"))
			if(res["ok"])
				last_message = "Объявление снято, предмет разблокирован в схроне."
			else
				last_error = res["error"]
			return TRUE
		if("buy_flea_listing")
			var/list/res = shelter.profile.buy_flea_listing(text2num("[params["listing_id"]]"))
			if(res["ok"])
				last_message = "Покупка на барахолке завершена! Товар помещён в схрон."
			else
				last_error = res["error"]
			return TRUE
		if("accept_daily")
			var/list/res = shelter.profile.accept_daily_quest()
			if(res["ok"])
				last_message = "Ежедневное задание принято. Таймер 24 часа запущен."
			else
				last_error = res["error"]
			return TRUE
		if("complete_daily")
			var/list/res = shelter.profile.complete_daily_quest(text2num("[params["daily_id"]]"))
			if(res["ok"])
				last_message = "Ежедневное задание сдано! Награда начислена."
			else
				last_error = res["error"]
			return TRUE
	return FALSE

/obj/structure/efa_workbench
	name = "Оружейный верстак"
	desc = "Сборка и модификация оружия дома: совместимость деталей, конфликты, характеристики и сохранённые пресеты."
	icon = 'icons/obj/structures/tables.dmi'
	icon_state = "reinftable"
	density = TRUE
	anchored = TRUE
	var/datum/efa_shelter/shelter
	var/last_message = null
	var/last_error = null

/obj/structure/efa_workbench/attack_hand(mob/user)
	if(!shelter || shelter.owner_ckey != user.ckey || get_dist(src, user) > 1)
		to_chat(user, SPAN_WARNING("Подойдите ближе к оружейному верстаку."))
		return FALSE
	shelter.profile?.load_progression_from_db()
	tgui_interact(user)
	return TRUE

/obj/structure/efa_workbench/ui_state(mob/user)
	return GLOB.not_incapacitated_and_adjacent_strict_state

/obj/structure/efa_workbench/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaWorkbench", "EFA · Оружейный верстак")
		ui.open()

/obj/structure/efa_workbench/ui_data(mob/user)
	var/datum/efa_profile/P = shelter ? shelter.profile : null
	var/list/mods = list()
	for(var/mid in GLOB.efa_weapon_mod_defs)
		mods += list(GLOB.efa_weapon_mod_defs[mid])
	var/list/presets = list()
	if(P)
		for(var/pname in P.weapon_presets)
			presets += list(P.weapon_presets[pname])
	return list(
		"base_weapon" = "АКСУ (база)",
		"mods" = mods,
		"presets" = presets,
		"last_message" = last_message,
		"last_error" = last_error,
	)

/obj/structure/efa_workbench/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(!shelter || !shelter.profile || shelter.owner_ckey != ui.user.ckey || get_dist(src, ui.user) > 1)
		return TRUE
	last_message = null
	last_error = null
	if(action == "save_preset")
		var/pname = trim("[params["preset_name"]]") || "Моя сборка АКСУ"
		var/list/mids = islist(params["modules"]) ? params["modules"] : list()
		var/list/res = shelter.profile.save_weapon_preset(pname, "weapon_aksu", mids)
		if(res["ok"])
			last_message = "Сборка «[pname]» сохранена в базе данных."
		else
			last_error = res["error"]
		return TRUE
	return FALSE

/obj/structure/efa_generator
	name = "Генератор и стройка убежища"
	desc = "Управление генератором (топливо), улучшением склада и производством на верстаке в реальном времени."
	icon = 'icons/obj/structures/machinery/field_generator.dmi'
	icon_state = "Field_Gen"
	density = TRUE
	anchored = TRUE
	var/datum/efa_shelter/shelter
	var/last_message = null
	var/last_error = null

/obj/structure/efa_generator/attack_hand(mob/user)
	if(!shelter || shelter.owner_ckey != user.ckey || get_dist(src, user) > 1)
		to_chat(user, SPAN_WARNING("Подойдите ближе к генератору."))
		return FALSE
	shelter.profile?.sync_shelter_time(0)
	tgui_interact(user)
	return TRUE

/obj/structure/efa_generator/ui_state(mob/user)
	return GLOB.not_incapacitated_and_adjacent_strict_state

/obj/structure/efa_generator/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaHideout", "EFA · Убежище, генератор и производство")
		ui.open()

/obj/structure/efa_generator/ui_data(mob/user)
	var/datum/efa_profile/P = shelter ? shelter.profile : null
	var/fuel_canisters = 0
	var/bolts_count = 0
	if(P)
		for(var/datum/efa_item_instance/inst in P.get_stash_items())
			if(inst.type_id == "fuel_canister")
				fuel_canisters += inst.quantity
			else if(inst.type_id == "bolts_pack")
				bolts_count += inst.quantity
	return list(
		"generator_running" = P ? P.generator_running : FALSE,
		"fuel_seconds" = P ? P.fuel_seconds_remaining : 0,
		"fuel_canisters_in_stash" = fuel_canisters,
		"bolts_in_stash" = bolts_count,
		"stash_upgrade_level" = P ? P.stash_upgrade_level : 1,
		"stash_width" = P ? P.stash_width : 12,
		"stash_height" = P ? P.stash_height : 50,
		"workbench_order" = P ? P.craft_orders[EFA_STATION_WORKBENCH] : null,
		"hair_style" = P ? P.hair_style : "Короткая",
		"beard_style" = P ? P.beard_style : "Без бороды",
		"eye_color" = P ? P.eye_color : "Карие",
		"jacket_style" = P ? P.jacket_style : "Полевая куртка (олива)",
		"radio_volume" = P ? P.radio_volume : EFA_DEFAULT_RADIO_VOLUME,
		"effects_volume" = P ? P.effects_volume : EFA_DEFAULT_EFFECTS_VOLUME,
		"last_message" = last_message,
		"last_error" = last_error,
	)

/obj/structure/efa_generator/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(!shelter || !shelter.profile || shelter.owner_ckey != ui.user.ckey || get_dist(src, ui.user) > 1)
		return TRUE
	last_message = null
	last_error = null
	switch(action)
		if("toggle_generator")
			var/list/res = shelter.profile.toggle_generator(!shelter.profile.generator_running)
			if(res["ok"])
				last_message = res["generator_running"] ? "Генератор запущен." : "Генератор остановлен."
			else
				last_error = res["error"]
			return TRUE
		if("refuel")
			var/list/res = shelter.profile.refuel_generator()
			if(res["ok"])
				last_message = "Канистра залита в генератор (+60 мин топлива)."
			else
				last_error = res["error"]
			return TRUE
		if("upgrade_stash")
			var/list/res = shelter.profile.upgrade_shelter_stash()
			if(res["ok"])
				last_message = "Склад улучшен до уровня 2 (12×60)! Новые клетки уже доступны."
			else
				last_error = res["error"]
			return TRUE
		if("start_craft")
			var/list/res = shelter.profile.start_workbench_craft(60)
			if(res["ok"])
				last_message = "Заказ «Собрать аптечку ИФАК» запущен на верстаке (требует работающий генератор)."
			else
				last_error = res["error"]
			return TRUE
		if("claim_craft")
			var/list/res = shelter.profile.claim_workbench_craft()
			if(res["ok"])
				last_message = "Готовая аптечка ИФАК перенесена в схрон (допущена на барахолку)."
			else
				last_error = res["error"]
			return TRUE
		if("sync_time")
			shelter.profile.sync_shelter_time(0)
			last_message = "Состояние генератора и станка обновлено."
			return TRUE
		if("voluntary_reset")
			var/list/res = shelter.profile.voluntary_full_reset("[params["confirm_phrase"]]")
			if(res["ok"])
				last_message = "Полный сброс прогресса EFA выполнен (поколение [res["new_generation"]]). Выдан свежий стартовый комплект."
			else
				last_error = res["error"]
			return TRUE
		if("save_appearance_audio")
			var/list/res = shelter.profile.save_appearance_and_audio(
				"[params["hair_style"]]",
				"[params["beard_style"]]",
				"[params["eye_color"]]",
				"[params["jacket_style"]]",
				params["radio_volume"],
				params["effects_volume"]
			)
			if(res["ok"])
				last_message = "Внешность наёмника и микшер громкости убежища сохранены."
			else
				last_error = res["error"]
			return TRUE
	return FALSE
