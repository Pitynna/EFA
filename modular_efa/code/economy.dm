// EFA Stage G: Full economy & late-stage systems:
// - Per-item/plate/module insurance with living-bot exclusion (#77) and 3-day claim via laptop (#78)
// - Flea Market unlocked via radio quest (#80, #89, #90): 3 listings, 12/24/48h, offline life, atomic buy
// - Ordinary trader resale of death-saved secure items (#79)
// - 24h personal daily quests from server acceptance (#62, #63)
// - Voluntary full EFA character reset with typed Russian confirmation phrase (#6, #7)

#define EFA_RESET_CONFIRM_PHRASE "СБРОСИТЬ ПРОГРЕСС EFA"
#define EFA_INSURANCE_DEFAULT_PREMIUM 3000
#define EFA_INSURANCE_WAIT_SECONDS 60
#define EFA_INSURANCE_RETURN_CHANCE 85

/datum/efa_item_instance
	var/flea_listing_id = null

/datum/efa_profile
	var/flea_unlocked = FALSE
	var/list/insurance_policies = list()
	var/list/daily_quests = list()

/datum/efa_profile/proc/load_stage_g_from_db()
	if(!mercenary_id)
		return FALSE
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/mres = db.query_sync(
		"SELECT flea_unlocked, rubles FROM efa_mercenaries WHERE id = ?",
		list(mercenary_id)
	)
	if(mres.ok && length(mres.rows))
		flea_unlocked = !!text2num("[mres.rows[1]["flea_unlocked"]]")
		rubles = text2num("[mres.rows[1]["rubles"]]") || 0
	sync_insurance()
	fetch_daily_quests()
	return TRUE

// 1. Insurance (answers #77 & #78).

/datum/efa_profile/proc/insure_item(item_id, premium = EFA_INSURANCE_DEFAULT_PREMIUM)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_insure_item(?, ?, ?)",
		list(mercenary_id, item_id, premium)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка базы данных при страховании.")
	var/list/row = res.rows[1]
	switch(row["result_code"])
		if("ok")
			rubles = text2num("[row["rubles"]]") || 0
			sync_insurance()
			return list("ok" = TRUE, "policy_id" = text2num("[row["policy_id"]]"), "rubles" = rubles)
		if("insufficient_rubles")
			return list("ok" = FALSE, "error" = "Недостаточно рублей для оплаты страховки ([premium] ₽).")
		if("already_insured")
			return list("ok" = FALSE, "error" = "Этот предмет уже застрахован.")
		if("item_locked")
			return list("ok" = FALSE, "error" = "Нельзя застраховать предмет в рейде или на барахолке.")
		else
			return list("ok" = FALSE, "error" = "Не удалось оформить страховку ([row["result_code"]]).")

/datum/efa_profile/proc/sync_insurance()
	insurance_policies = list()
	if(!mercenary_id)
		return insurance_policies
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_sync_insurance(?)", list(mercenary_id))
	if(!res.ok)
		return insurance_policies
	for(var/list/r in res.rows)
		var/datum/efa_item_def/def = efa_get_item_def("[r["type_id"]]")
		insurance_policies += list(list(
			"id" = text2num("[r["id"]]"),
			"item_id" = text2num("[r["item_id"]]"),
			"type_id" = "[r["type_id"]]",
			"name" = def ? def.display_name : "[r["type_id"]]",
			"quantity" = text2num("[r["quantity"]]") || 1,
			"status" = "[r["status"]]",
			"return_ready_at" = isnull(r["return_ready_str"]) ? "" : "[r["return_ready_str"]]",
			"claim_expires_at" = isnull(r["claim_expires_str"]) ? "" : "[r["claim_expires_str"]]",
		))
	return insurance_policies

/datum/efa_profile/proc/claim_insurance(policy_id)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	sync_insurance()
	var/list/target_pol = null
	for(var/list/pol in insurance_policies)
		if(pol["id"] == policy_id)
			target_pol = pol
			break
	if(!target_pol)
		return list("ok" = FALSE, "error" = "Страховой возврат не найден или срок получения (3 дня) истёк.")
	if(target_pol["status"] != "ready_to_claim")
		return list("ok" = FALSE, "error" = "Страховой возврат ещё в пути.")
	var/datum/efa_item_def/def = efa_get_item_def(target_pol["type_id"])
	var/w = def ? def.grid_w : 2
	var/h = def ? def.grid_h : 2
	var/list/pos = efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, -999, w, h, FALSE)
	if(!pos)
		return list("ok" = FALSE, "error" = "В схроне нет свободного места для страхового возврата. Освободите клетки и заберите позже (в пределах 3 дней).")

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_claim_insurance(?, ?, ?, ?)",
		list(mercenary_id, policy_id, pos["x"], pos["y"])
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка базы данных при получении страховки.")
	var/code = res.rows[1]["result_code"]
	if(code != "ok")
		sync_insurance()
		if(code == "expired")
			return list("ok" = FALSE, "error" = "Срок хранения страхового возврата (3 дня) истёк.")
		if(code == "already_owned_elsewhere")
			return list("ok" = FALSE, "error" = "Этот предмет уже находится у другого владельца и не может быть дублирован.")
		return list("ok" = FALSE, "error" = "Возврат уже получен или недоступен.")

	reload_from_db()
	sync_insurance()
	return list("ok" = TRUE, "returned_item_id" = text2num("[res.rows[1]["returned_item_id"]]"))

/proc/efa_resolve_raid_insurance(raid_id, wait_seconds = EFA_INSURANCE_WAIT_SECONDS, return_chance_pct = EFA_INSURANCE_RETURN_CHANCE)
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_resolve_raid_insurance(?, ?, ?)",
		list(raid_id, wait_seconds, return_chance_pct)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "scheduled" = 0, "excluded" = 0)
	return list(
		"ok" = TRUE,
		"scheduled" = text2num("[res.rows[1]["scheduled_returns"]]") || 0,
		"excluded" = text2num("[res.rows[1]["excluded_lost"]]") || 0,
	)

// 2. Trader resale (including death-saved secure items — answer #79) & Flea Market (answers #80, #89, #90).

/datum/efa_profile/proc/unlock_flea_via_radio_quest()
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync("CALL efa_sp_unlock_flea(?)", list(mercenary_id))
	if(!res.ok)
		return list("ok" = FALSE, "error" = "Ошибка разблокировки барахолки.")
	flea_unlocked = TRUE
	return list("ok" = TRUE)

/datum/efa_profile/proc/sell_item_to_trader(item_id, payout = 4500)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_sell_item_to_trader(?, ?, ?)",
		list(mercenary_id, item_id, payout)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка продажи торговцу.")
	var/code = res.rows[1]["result_code"]
	if(code != "ok")
		return list("ok" = FALSE, "error" = "Нельзя продать этот предмет торговцу ([code]).")
	rubles = text2num("[res.rows[1]["rubles"]]") || rubles
	reload_from_db()
	return list("ok" = TRUE, "rubles" = rubles)

/proc/efa_validate_weapon_mods_for_flea(list/attached_mod_flea_flags)
	// Answer #80: if a weapon has a trader-bought (non-flea-eligible) optic/mod attached, reject until detached.
	if(!islist(attached_mod_flea_flags))
		return list("ok" = TRUE)
	for(var/mod_name in attached_mod_flea_flags)
		if(!attached_mod_flea_flags[mod_name])
			return list("ok" = FALSE, "error" = "Чтобы выставить оружие на барахолке, сначала снимите купленный у торговца модуль «[mod_name]».")
	return list("ok" = TRUE)

/datum/efa_profile/proc/create_flea_listing(item_id, price, duration_hours = 24, list/attached_mod_flea_flags = null)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/list/mod_chk = efa_validate_weapon_mods_for_flea(attached_mod_flea_flags)
	if(!mod_chk["ok"])
		return mod_chk

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_create_flea_listing(?, ?, ?, ?)",
		list(mercenary_id, item_id, price, duration_hours)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка выставления лота на барахолку.")
	var/code = res.rows[1]["result_code"]
	switch(code)
		if("ok")
			reload_from_db()
			return list("ok" = TRUE, "listing_id" = text2num("[res.rows[1]["listing_id"]]"))
		if("flea_locked")
			return list("ok" = FALSE, "error" = "Барахолка закрыта. Сначала отремонтируйте радиостанцию по поручению Завхоза.")
		if("listing_limit_reached")
			return list("ok" = FALSE, "error" = "Достигнут лимит: не более 3 активных объявлений одновременно.")
		if("not_flea_eligible")
			return list("ok" = FALSE, "error" = "Этот предмет нельзя продать на барахолке (нет права продажи: куплен у торговца или спасён в подсумке после смерти).")
		if("invalid_duration")
			return list("ok" = FALSE, "error" = "Допустимый срок объявления: 12, 24 или 48 часов.")
		else
			return list("ok" = FALSE, "error" = "Не удалось выставить предмет на барахолку ([code]).")

/datum/efa_profile/proc/cancel_flea_listing(listing_id)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_cancel_flea_listing(?, ?)",
		list(mercenary_id, listing_id)
	)
	if(!res.ok || !length(res.rows) || res.rows[1]["result_code"] != "ok")
		return list("ok" = FALSE, "error" = "Объявление уже не активно.")
	reload_from_db()
	return list("ok" = TRUE)

/proc/efa_fetch_active_flea_listings()
	var/datum/efa_db_client/db = get_efa_db()
	db.query_sync("CALL efa_sp_expire_flea_listings()", list())
	var/datum/efa_db_result/res = db.query_sync(
		"SELECT id, seller_mercenary_id, seller_name, item_id, type_id, quantity, price, duration_hours, DATE_FORMAT(expires_at, '%Y-%m-%d %H:%i') AS expires_str FROM efa_flea_listings WHERE status = 'active' AND expires_at > CURRENT_TIMESTAMP ORDER BY id DESC LIMIT 100",
		list()
	)
	var/list/out = list()
	if(!res.ok)
		return out
	for(var/list/r in res.rows)
		var/datum/efa_item_def/def = efa_get_item_def("[r["type_id"]]")
		out += list(list(
			"id" = text2num("[r["id"]]"),
			"seller_mercenary_id" = text2num("[r["seller_mercenary_id"]]"),
			"seller_name" = "[r["seller_name"]]",
			"item_id" = text2num("[r["item_id"]]"),
			"type_id" = "[r["type_id"]]",
			"name" = def ? def.display_name : "[r["type_id"]]",
			"quantity" = text2num("[r["quantity"]]") || 1,
			"price" = text2num("[r["price"]]") || 0,
			"duration_hours" = text2num("[r["duration_hours"]]") || 24,
			"expires_at" = "[r["expires_str"]]",
		))
	return out

/datum/efa_profile/proc/buy_flea_listing(listing_id, op_key = null)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/list/pos = efa_find_first_free_slot(get_stash_items(), stash_width, stash_height, -999, 2, 2, FALSE)
	if(!pos)
		return list("ok" = FALSE, "error" = "В схроне нет свободного места для покупки на барахолке.")

	var/use_op_key = op_key || next_op_key("flea")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_buy_flea_listing(?, ?, ?, ?, ?)",
		list(use_op_key, mercenary_id, listing_id, pos["x"], pos["y"])
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка базы данных при покупке лота.")
	var/list/row = res.rows[1]
	switch(row["result_code"])
		if("ok")
			reload_from_db()
			load_stage_g_from_db()
			return list("ok" = TRUE, "replayed" = !!text2num("[row["replayed"]]"), "item_id" = text2num("[row["item_id"]]"))
		if("already_sold")
			// Answer #90: explicit message to second concurrent buyer.
			return list("ok" = FALSE, "already_sold" = TRUE, "error" = "Товар уже продан.")
		if("own_listing")
			return list("ok" = FALSE, "error" = "Нельзя купить собственное объявление.")
		if("flea_locked")
			return list("ok" = FALSE, "error" = "Барахолка закрыта. Сначала отремонтируйте радиостанцию.")
		if("insufficient_rubles")
			return list("ok" = FALSE, "error" = "Недостаточно рублей для покупки лота.")
		else
			return list("ok" = FALSE, "error" = "Не удалось купить лот ([row["result_code"]]).")

// 3. Daily Quests (24h from server acceptance — answers #62 & #63).

/datum/efa_profile/proc/fetch_daily_quests()
	daily_quests = list()
	if(!mercenary_id)
		return daily_quests
	var/datum/efa_db_client/db = get_efa_db()
	db.query_sync("UPDATE efa_daily_quests SET status = 'expired' WHERE mercenary_id = ? AND status = 'accepted' AND expires_at <= CURRENT_TIMESTAMP", list(mercenary_id))
	var/datum/efa_db_result/res = db.query_sync(
		"SELECT id, daily_key, title, target_count, progress_count, reward_rubles, status, DATE_FORMAT(expires_at, '%Y-%m-%d %H:%i') AS expires_str FROM efa_daily_quests WHERE mercenary_id = ? ORDER BY id DESC LIMIT 10",
		list(mercenary_id)
	)
	if(!res.ok)
		return daily_quests
	for(var/list/r in res.rows)
		daily_quests += list(list(
			"id" = text2num("[r["id"]]"),
			"daily_key" = "[r["daily_key"]]",
			"title" = "[r["title"]]",
			"target_count" = text2num("[r["target_count"]]") || 1,
			"progress_count" = text2num("[r["progress_count"]]") || 0,
			"reward_rubles" = text2num("[r["reward_rubles"]]") || 0,
			"status" = "[r["status"]]",
			"expires_at" = "[r["expires_str"]]",
		))
	return daily_quests

/datum/efa_profile/proc/accept_daily_quest(daily_key = "daily_scav_patrol", title = "Ежедневка: зачистка полигона", target_count = 1, reward_rubles = 15000)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_accept_daily_quest(?, ?, ?, ?, ?)",
		list(mercenary_id, daily_key, title, target_count, reward_rubles)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка принятия ежедневного задания.")
	fetch_daily_quests()
	var/code = res.rows[1]["result_code"]
	if(code != "ok")
		return list("ok" = FALSE, "error" = "Это ежедневное задание уже принято (отменить вручную нельзя — ответ № 62).")
	return list("ok" = TRUE, "daily_id" = text2num("[res.rows[1]["daily_id"]]"))

/datum/efa_profile/proc/complete_daily_quest(daily_id)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_complete_daily_quest(?, ?)",
		list(mercenary_id, daily_id)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка сдачи ежедневного задания.")
	var/code = res.rows[1]["result_code"]
	fetch_daily_quests()
	if(code != "ok")
		if(code == "expired")
			return list("ok" = FALSE, "error" = "24-часовой срок ежедневного задания истёк.")
		return list("ok" = FALSE, "error" = "Ежедневное задание уже завершено или не найдено.")
	load_stage_g_from_db()
	return list("ok" = TRUE, "reward_rubles" = text2num("[res.rows[1]["reward_rubles"]]"))

// 4. Voluntary full EFA character reset (answers #6 & #7).

/datum/efa_profile/proc/voluntary_full_reset(confirmation_phrase)
	if(!account_id || !mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	if(trim("[confirmation_phrase]") != EFA_RESET_CONFIRM_PHRASE)
		return list("ok" = FALSE, "error" = "Для полного сброса прогресса EFA (аккаунт BYOND не удаляется) введите точную фразу: «[EFA_RESET_CONFIRM_PHRASE]».")

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_reset_mercenary(?, ?)",
		list(account_id, mercenary_id)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка базы данных при сбросе персонажа.")
	var/code = res.rows[1]["result_code"]
	switch(code)
		if("ok")
			var/new_mid = text2num("[res.rows[1]["new_mercenary_id"]]")
			var/new_gen = text2num("[res.rows[1]["new_generation"]]")
			mercenary_id = 0
			loaded = FALSE
			load_from_db()
			return list("ok" = TRUE, "new_mercenary_id" = new_mid, "new_generation" = new_gen)
		if("in_active_raid")
			return list("ok" = FALSE, "error" = "Полный сброс доступен только в убежище (завершите активный рейд).")
		if("open_deals_exist")
			return list("ok" = FALSE, "error" = "Сначала снимите или дождитесь завершения всех активных объявлений на барахолке.")
		else
			return list("ok" = FALSE, "error" = "Не удалось выполнить сброс персонажа ([code]).")
