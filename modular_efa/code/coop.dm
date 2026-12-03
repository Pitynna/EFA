// EFA Stage F: Cooperative squads (up to 5 members), shared raid launch, no late-join,
// personal quest copies & group objective credit (incl. live disconnected bodies),
// friendly fire, incapacitated ally extraction carry, paid group exit, spectator mode,
// cross-player item transfer with single-instance ownership, and 7-day direct messaging.

#define EFA_MAX_SQUAD_SIZE 5
#define EFA_PAID_EXIT_FEE 5000
#define EFA_PAID_EXIT_COUNTDOWN 10 SECONDS

// 1. Squad lobby subsystem & datum (answers #81–#84).

/datum/efa_squad
	var/squad_id = 0
	var/leader_ckey = ""
	var/map_id = "test_raid_neutral"
	var/duration_seconds = EFA_RAID_DEFAULT_DURATION_SEC
	var/preparing = FALSE
	/// ckey -> list("ckey", "name", "ready" = FALSE)
	var/list/members = list()
	/// List of invited ckeys awaiting response
	var/list/invited_ckeys = list()

/datum/efa_squad/New(_id, _leader_ckey, _leader_name, _map_id = "test_raid_neutral", _duration = EFA_RAID_DEFAULT_DURATION_SEC)
	..()
	squad_id = _id
	leader_ckey = _leader_ckey
	map_id = _map_id
	duration_seconds = _duration
	members[_leader_ckey] = list("ckey" = _leader_ckey, "name" = _leader_name, "ready" = TRUE)

/datum/efa_squad/proc/is_everyone_ready()
	if(!length(members))
		return FALSE
	for(var/ck in members)
		if(!members[ck]["ready"])
			return FALSE
	return TRUE

/datum/efa_squad/proc/to_ui_data()
	var/list/m_list = list()
	for(var/ck in members)
		var/list/entry = members[ck]
		m_list += list(list(
			"ckey" = entry["ckey"],
			"name" = entry["name"],
			"ready" = !!entry["ready"],
			"is_leader" = (entry["ckey"] == leader_ckey),
		))
	return list(
		"squad_id" = squad_id,
		"leader_ckey" = leader_ckey,
		"map_id" = map_id,
		"duration_seconds" = duration_seconds,
		"preparing" = !!preparing,
		"all_ready" = is_everyone_ready(),
		"max_size" = EFA_MAX_SQUAD_SIZE,
		"members" = m_list,
		"invited_ckeys" = invited_ckeys.Copy(),
	)

SUBSYSTEM_DEF(efa_squads)
	name = "EFA Squads"
	flags = SS_NO_FIRE | SS_NO_INIT
	var/squad_seq = 0
	var/list/datum/efa_squad/squads_by_id = list()
	var/list/datum/efa_squad/squad_by_ckey = list()
	/// invitee_ckey -> list of squad_ids (as text keys)
	var/list/pending_invites_by_ckey = list()

/datum/controller/subsystem/efa_squads/proc/get_squad_for(ckey)
	if(!ckey)
		return null
	return squad_by_ckey[ckey]

/datum/controller/subsystem/efa_squads/proc/get_invites_for(ckey)
	var/list/out = list()
	var/list/ids = pending_invites_by_ckey[ckey]
	if(!islist(ids))
		return out
	for(var/sid_str in ids.Copy())
		var/datum/efa_squad/S = squads_by_id[sid_str]
		if(!S)
			ids -= sid_str
			continue
		var/leader_name = S.members[S.leader_ckey] ? S.members[S.leader_ckey]["name"] : S.leader_ckey
		out += list(list(
			"squad_id" = S.squad_id,
			"leader_ckey" = S.leader_ckey,
			"leader_name" = leader_name,
			"map_id" = S.map_id,
			"member_count" = length(S.members),
		))
	return out

/datum/controller/subsystem/efa_squads/proc/create_squad(ckey, display_name, map_id = "test_raid_neutral", duration_seconds = EFA_RAID_DEFAULT_DURATION_SEC)
	if(!ckey)
		return list("ok" = FALSE, "error" = "Некорректный профиль.")
	if(squad_by_ckey[ckey])
		return list("ok" = FALSE, "error" = "Вы уже состоите в отряде.")
	squad_seq++
	var/datum/efa_squad/S = new(squad_seq, ckey, display_name || ckey, map_id, duration_seconds)
	squads_by_id["[S.squad_id]"] = S
	squad_by_ckey[ckey] = S
	return list("ok" = TRUE, "squad" = S)

/datum/controller/subsystem/efa_squads/proc/invite_player(leader_ckey, target_ckey)
	var/datum/efa_squad/S = squad_by_ckey[leader_ckey]
	if(!S)
		return list("ok" = FALSE, "error" = "Сначала создайте отряд.")
	if(S.leader_ckey != leader_ckey)
		return list("ok" = FALSE, "error" = "Приглашать в отряд может только лидер.")
	if(S.preparing)
		return list("ok" = FALSE, "error" = "Нельзя приглашать во время подготовки запуска.")
	var/clean_target = lowertext(trim("[target_ckey]"))
	if(!clean_target || clean_target == leader_ckey)
		return list("ok" = FALSE, "error" = "Укажите ckey другого игрока.")
	if(length(S.members) >= EFA_MAX_SQUAD_SIZE)
		return list("ok" = FALSE, "error" = "Отряд заполнен (максимум [EFA_MAX_SQUAD_SIZE] участников).")
	if(S.members[clean_target])
		return list("ok" = FALSE, "error" = "Игрок уже в вашем отряде.")
	if(squad_by_ckey[clean_target])
		return list("ok" = FALSE, "error" = "Игрок уже состоит в другом отряде.")
	if(!(clean_target in S.invited_ckeys))
		S.invited_ckeys += clean_target
	if(!islist(pending_invites_by_ckey[clean_target]))
		pending_invites_by_ckey[clean_target] = list()
	var/sid_str = "[S.squad_id]"
	if(!(sid_str in pending_invites_by_ckey[clean_target]))
		pending_invites_by_ckey[clean_target] += sid_str
	return list("ok" = TRUE, "squad_id" = S.squad_id)

/datum/controller/subsystem/efa_squads/proc/accept_invite(target_ckey, target_name, squad_id)
	var/clean_target = lowertext(trim("[target_ckey]"))
	if(!clean_target)
		return list("ok" = FALSE, "error" = "Некорректный профиль.")
	if(squad_by_ckey[clean_target])
		return list("ok" = FALSE, "error" = "Вы уже состоите в отряде.")
	var/sid_str = "[squad_id]"
	var/datum/efa_squad/S = squads_by_id[sid_str]
	if(!S || !(clean_target in S.invited_ckeys))
		return list("ok" = FALSE, "error" = "Приглашение недействительно или отряд распущен.")
	if(S.preparing)
		return list("ok" = FALSE, "error" = "Отряд уже готовится к запуску.")
	if(length(S.members) >= EFA_MAX_SQUAD_SIZE)
		return list("ok" = FALSE, "error" = "Отряд уже достиг лимита ([EFA_MAX_SQUAD_SIZE] участников).")

	S.invited_ckeys -= clean_target
	if(islist(pending_invites_by_ckey[clean_target]))
		pending_invites_by_ckey[clean_target] -= sid_str
	S.members[clean_target] = list("ckey" = clean_target, "name" = target_name || clean_target, "ready" = FALSE)
	squad_by_ckey[clean_target] = S
	return list("ok" = TRUE, "squad" = S)

/datum/controller/subsystem/efa_squads/proc/decline_invite(target_ckey, squad_id)
	var/clean_target = lowertext(trim("[target_ckey]"))
	var/sid_str = "[squad_id]"
	var/datum/efa_squad/S = squads_by_id[sid_str]
	if(S)
		S.invited_ckeys -= clean_target
	if(islist(pending_invites_by_ckey[clean_target]))
		pending_invites_by_ckey[clean_target] -= sid_str
	return list("ok" = TRUE)

/datum/controller/subsystem/efa_squads/proc/set_ready(member_ckey, ready_flag)
	var/datum/efa_squad/S = squad_by_ckey[member_ckey]
	if(!S || !S.members[member_ckey])
		return list("ok" = FALSE, "error" = "Вы не состоите в отряде.")
	var/new_ready = !!ready_flag
	S.members[member_ckey]["ready"] = new_ready
	// Answer #82: losing readiness during preparation cancels launch for the whole group.
	var/cancelled_prepare = FALSE
	if(S.preparing && !new_ready)
		S.preparing = FALSE
		cancelled_prepare = TRUE
	return list("ok" = TRUE, "ready" = new_ready, "cancelled_prepare" = cancelled_prepare)

/datum/controller/subsystem/efa_squads/proc/set_map_and_duration(leader_ckey, map_id, duration_seconds)
	var/datum/efa_squad/S = squad_by_ckey[leader_ckey]
	if(!S)
		return list("ok" = FALSE, "error" = "Отряд не найден.")
	if(S.leader_ckey != leader_ckey)
		return list("ok" = FALSE, "error" = "Менять локацию может только лидер отряда.")
	if(S.preparing)
		return list("ok" = FALSE, "error" = "Отмените подготовку перед сменой локации.")
	var/changed = (S.map_id != map_id || S.duration_seconds != duration_seconds)
	S.map_id = map_id
	S.duration_seconds = duration_seconds
	if(changed)
		for(var/ck in S.members)
			if(ck != leader_ckey)
				S.members[ck]["ready"] = FALSE
	return list("ok" = TRUE)

/datum/controller/subsystem/efa_squads/proc/disband_squad(datum/efa_squad/S)
	if(!S)
		return
	var/sid_str = "[S.squad_id]"
	for(var/ck in S.members)
		if(squad_by_ckey[ck] == S)
			squad_by_ckey -= ck
	for(var/inv_ck in S.invited_ckeys)
		if(islist(pending_invites_by_ckey[inv_ck]))
			pending_invites_by_ckey[inv_ck] -= sid_str
	S.members = list()
	S.invited_ckeys = list()
	S.preparing = FALSE
	squads_by_id -= sid_str

/datum/controller/subsystem/efa_squads/proc/leave_squad(member_ckey)
	var/datum/efa_squad/S = squad_by_ckey[member_ckey]
	if(!S)
		return list("ok" = FALSE, "error" = "Вы не в отряде.")
	// Answer #81: if leader leaves before raid start, the entire squad disbands and pending invites vanish.
	if(S.leader_ckey == member_ckey)
		disband_squad(S)
		return list("ok" = TRUE, "disbanded" = TRUE)
	S.members -= member_ckey
	squad_by_ckey -= member_ckey
	if(S.preparing)
		S.preparing = FALSE
	return list("ok" = TRUE, "disbanded" = FALSE)

/datum/controller/subsystem/efa_squads/proc/try_launch_squad(leader_ckey, list/shelters_by_ckey, list/mercs_by_ckey = null, simulate_unready_ckey = null, simulate_map_fail = FALSE)
	var/datum/efa_squad/S = squad_by_ckey[leader_ckey]
	if(!S)
		return list("ok" = FALSE, "error" = "Отряд не найден.")
	if(S.leader_ckey != leader_ckey)
		return list("ok" = FALSE, "error" = "Запускать рейд может только лидер отряда.")
	if(S.preparing)
		return list("ok" = FALSE, "error" = "Запуск отряда уже готовится.")
	if(!S.is_everyone_ready())
		return list("ok" = FALSE, "error" = "Не все участники отряда подтвердили готовность.")

	// Verify every participant has a loaded profile, shelter, body, is not in a raid, and is not spectating.
	var/list/launch_entries = list()
	for(var/ck in S.members)
		var/datum/efa_shelter/sh = shelters_by_ckey ? shelters_by_ckey[ck] : null
		var/mob/living/carbon/human/efa_mercenary/merc = mercs_by_ckey ? mercs_by_ckey[ck] : (sh ? sh.mercenary : null)
		if(!sh || !sh.profile || !sh.profile.loaded || QDELETED(merc))
			return list("ok" = FALSE, "error" = "Участник [ck] ещё не готов в убежище.")
		if(merc.active_raid_part && !merc.active_raid_part.finished)
			return list("ok" = FALSE, "error" = "Участник [sh.profile.display_name] уже находится в рейде.")
		if(merc.is_efa_spectating())
			return list("ok" = FALSE, "error" = "Участник [sh.profile.display_name] сейчас в режиме наблюдения. Сначала нужно вернуться в убежище.")
		launch_entries += list(list("ckey" = ck, "shelter" = sh, "mercenary" = merc, "profile" = sh.profile))

	// Begin preparation phase.
	S.preparing = TRUE

	// Test hook or live readiness drop during preparation cancels launch for the whole group (answer #82).
	if(simulate_unready_ckey && S.members[simulate_unready_ckey])
		set_ready(simulate_unready_ckey, FALSE)
	if(!S.preparing || !S.is_everyone_ready())
		S.preparing = FALSE
		return list("ok" = FALSE, "cancelled" = TRUE, "error" = "Запуск отменён для всей группы: один из участников снял готовность во время подготовки.")

	var/list/res = SSefa_raids.start_group_raid(launch_entries, S.map_id, S.duration_seconds, simulate_map_fail)
	S.preparing = FALSE
	if(!res["ok"])
		return res

	// Disband lobby squad once everyone successfully enters the raid so extracted players can later form new squads freely.
	disband_squad(S)
	return res

// 2. Group raid launch & no late-join check on SSefa_raids.

/datum/controller/subsystem/efa_raids/proc/try_late_join(mob/living/carbon/human/efa_mercenary/merc, target_raid_id)
	if(QDELETED(merc))
		return list("ok" = FALSE, "error" = "Некорректный наёмник.")
	// Answer #8 & #84: reconnecting to own live body in the raid is allowed; late-joining a running raid is forbidden.
	if(merc.active_raid_part && !merc.active_raid_part.finished && merc.active_raid_part.raid_id == target_raid_id && merc.stat != DEAD)
		return list("ok" = TRUE, "reconnected" = TRUE)
	return list("ok" = FALSE, "error" = "Позднее присоединение к уже идущему рейду недоступно (разрешено только возвращение к своему живому телу).")

/datum/controller/subsystem/efa_raids/proc/start_group_raid(list/launch_entries, map_id = "test_raid_neutral", duration_seconds = EFA_RAID_DEFAULT_DURATION_SEC, simulate_map_fail = FALSE)
	if(!length(launch_entries) || length(launch_entries) > EFA_MAX_SQUAD_SIZE)
		return list("ok" = FALSE, "error" = "Недопустимый размер отряда.")

	var/list/db_members = list()
	var/list/entries_by_merc_id = list()
	for(var/list/E in launch_entries)
		var/datum/efa_profile/P = E["profile"]
		var/op_key = "grp-[P.mercenary_id]-[world.realtime]-[rand(10000, 99999)]"
		db_members += list(list("mercenary_id" = P.mercenary_id, "op_key" = op_key))
		entries_by_merc_id["[P.mercenary_id]"] = E

	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_start_group_raid(?, ?, ?)",
		list(map_id, duration_seconds, json_encode(db_members))
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Ошибка базы данных при запуске группового рейда.")

	var/list/row = res.rows[1]
	if(row["result_code"] != "ok")
		return list("ok" = FALSE, "error" = "Не удалось запустить рейд для группы ([row["result_code"]]).")

	var/raid_id = text2num("[row["raid_id"]]")
	var/list/parts_json = json_decode("[row["participations_json"]]")
	if(!islist(parts_json) || !length(parts_json))
		return list("ok" = FALSE, "error" = "Пустой список участий после старта группового рейда.")

	var/datum/efa_raid_instance/raid = new(raid_id, map_id, duration_seconds, next_raid_token())
	var/loaded_ok = !simulate_map_fail && raid.load_map()
	if(!loaded_ok)
		qdel(raid)
		for(var/list/pinfo in parts_json)
			var/mid = text2num("[pinfo["mercenary_id"]]")
			var/pid = text2num("[pinfo["participation_id"]]")
			var/list/E = entries_by_merc_id["[mid]"]
			if(E)
				var/datum/efa_profile/P = E["profile"]
				P.cancel_raid_prepare_in_db(pid)
		return list("ok" = FALSE, "error" = "Не удалось загрузить карту для отряда. Снаряжение всех участников разблокировано.")

	var/list/created_parts = list()
	for(var/list/pinfo in parts_json)
		var/mid = text2num("[pinfo["mercenary_id"]]")
		var/pid = text2num("[pinfo["participation_id"]]")
		var/list/E = entries_by_merc_id["[mid]"]
		if(!E)
			continue
		var/datum/efa_profile/P = E["profile"]
		var/datum/efa_shelter/sh = E["shelter"]
		var/mob/living/carbon/human/efa_mercenary/merc = E["mercenary"]
		P.reload_from_db()

		var/datum/efa_raid_participation/part = new(pid, raid, merc, P, sh)
		raid.participants += part
		created_parts += part
		merc.active_raid_part = part
		merc.forceMove(raid.spawn_turf)
		merc.lastarea = get_area(merc)
		P.sync_equipped_visuals(merc)
		to_chat(merc, SPAN_BOLDNOTICE("Отряд вошёл в рейд #[raid_id] (участников: [length(parts_json)]). Доступный выход: «[raid.extract_name]»."))

	active_raids += raid
	return list("ok" = TRUE, "raid" = raid, "participations" = created_parts)

// 3. Spectator mode, incapacitated ally carry, and friendly fire on efa_mercenary.

/mob/living/carbon/human/efa_mercenary
	var/mob/living/carbon/human/efa_mercenary/efa_spectate_target
	var/datum/efa_raid_instance/efa_spectate_raid
	var/mob/living/carbon/human/efa_mercenary/efa_carrying_ally
	var/mob/living/carbon/human/efa_mercenary/efa_carried_by

/mob/living/carbon/human/efa_mercenary/proc/is_efa_spectating()
	return !QDELETED(efa_spectate_target) && !isnull(efa_spectate_raid) && !efa_spectate_raid.closed

/mob/living/carbon/human/efa_mercenary/proc/efa_enter_spectate(mob/living/carbon/human/efa_mercenary/target, datum/efa_raid_instance/raid)
	if(!raid || raid.closed || QDELETED(target) || target == src)
		return list("ok" = FALSE, "error" = "Нет живого напарника для наблюдения.")
	if(active_raid_part && !active_raid_part.finished)
		return list("ok" = FALSE, "error" = "Нельзя перейти в наблюдение, пока вы живы в рейде.")
	if(!target.active_raid_part || target.active_raid_part.finished || target.active_raid_part.raid != raid || target.stat == DEAD)
		return list("ok" = FALSE, "error" = "Выбранный напарник уже не активен в этом рейде.")

	efa_spectate_target = target
	efa_spectate_raid = raid
	if(!(src in raid.spectators))
		raid.spectators += src
	if(client)
		client.eye = target
	to_chat(src, SPAN_BOLDNOTICE("Вы наблюдаете глазами напарника ([target.real_name]). Окна его инвентаря недоступны; для возврата в убежище используйте команду «Выйти из наблюдения»."))
	return list("ok" = TRUE, "target" = target)

/mob/living/carbon/human/efa_mercenary/proc/efa_can_view_spectate_inventory()
	// Answer #38: spectator ONLY sees world view through teammate's eyes, never their inventory/inspect UI.
	return FALSE

/mob/living/carbon/human/efa_mercenary/proc/efa_leave_spectate(datum/efa_shelter/home_shelter = null)
	if(efa_spectate_raid)
		efa_spectate_raid.spectators -= src
	efa_spectate_target = null
	efa_spectate_raid = null
	if(client)
		client.eye = src
	if(home_shelter && home_shelter.spawn_point && !active_raid_part)
		forceMove(home_shelter.spawn_point)
		lastarea = get_area(src)
	to_chat(src, SPAN_NOTICE("Наблюдение завершено. Вы снова в убежище и можете собрать новый рейд."))
	return TRUE

/mob/living/carbon/human/efa_mercenary/verb/efa_leave_spectate_verb()
	set name = "Выйти из наблюдения"
	set category = "EFA"
	if(!is_efa_spectating())
		to_chat(src, SPAN_NOTICE("Вы сейчас не находитесь в режиме наблюдения."))
		return
	var/datum/game_mode/efa_shelter/mode = SSticker.mode
	var/datum/efa_shelter/sh = istype(mode) ? mode.shelters_by_ckey[ckey] : null
	efa_leave_spectate(sh)

// Carrying a live incapacitated ally to extraction (answers #27 & #87).
/mob/living/carbon/human/efa_mercenary/proc/efa_start_carry_ally(mob/living/carbon/human/efa_mercenary/ally)
	if(QDELETED(ally) || ally == src)
		return list("ok" = FALSE, "error" = "Некорректная цель переноса.")
	if(!active_raid_part || !ally.active_raid_part || active_raid_part.raid_id != ally.active_raid_part.raid_id)
		return list("ok" = FALSE, "error" = "Переносить можно только напарника в том же рейде.")
	if(ally.stat == DEAD)
		return list("ok" = FALSE, "error" = "Погибшего напарника нельзя эвакуировать переносом.")
	if(get_dist(src, ally) > 1)
		return list("ok" = FALSE, "error" = "Подойдите вплотную к раненому напарнику.")
	efa_carrying_ally = ally
	ally.efa_carried_by = src
	ally.forceMove(get_turf(src))
	return list("ok" = TRUE)

/mob/living/carbon/human/efa_mercenary/proc/efa_move_with_carried(turf/dest)
	if(!dest)
		return FALSE
	forceMove(dest)
	if(!QDELETED(efa_carrying_ally) && efa_carrying_ally.efa_carried_by == src)
		efa_carrying_ally.forceMove(dest)
	return TRUE

/mob/living/carbon/human/efa_mercenary/proc/efa_stop_carry_ally()
	if(!QDELETED(efa_carrying_ally) && efa_carrying_ally.efa_carried_by == src)
		efa_carrying_ally.efa_carried_by = null
	efa_carrying_ally = null

// Friendly fire in raids (Stage F: fire on teammates is enabled).
/mob/living/carbon/human/efa_mercenary/proc/efa_apply_friendly_fire(mob/living/carbon/human/efa_mercenary/target, damage, zone = EFA_ZONE_CHEST, ammo = "5.45×39 ПС")
	if(QDELETED(target) || target == src)
		return list("ok" = FALSE, "error" = "Некорректная цель.")
	if(!active_raid_part || !target.active_raid_part || active_raid_part.raid_id != target.active_raid_part.raid_id)
		return list("ok" = FALSE, "error" = "Огонь по своим действует только внутри одного рейда.")
	var/datum/efa_health_state/hs = target.get_efa_health()
	if(!hs)
		return list("ok" = FALSE, "error" = "Нет состояния здоровья цели.")
	active_raid_part.shots_fired++
	active_raid_part.shots_hit++
	active_raid_part.damage_dealt += damage
	var/died = hs.apply_zone_damage(zone, damage, FALSE, FALSE)
	if(died && target.active_raid_part && !target.active_raid_part.finished)
		target.active_raid_part.raid.finish_participant(
			target.active_raid_part,
			EFA_OUTCOME_DIED,
			"Дружественный огонь",
			real_name || ckey,
			ammo
		)
	var/datum/efa_body_zone/Z = hs.zones[zone]
	return list("ok" = TRUE, "damage" = damage, "target_died" = died, "remaining_hp" = Z ? Z.hp : 0)

// 4. Paid group exit (answers #28 & #88) + group objective credit (answer #64) on efa_raid_instance.

/datum/efa_raid_instance
	var/list/mob/living/carbon/human/efa_mercenary/spectators = list()
	var/list/turf/paid_extract_turfs = list()
	var/paid_exit_name = "Платный транспорт"
	var/paid_exit_fee = EFA_PAID_EXIT_FEE
	var/paid_exit_depart_at = null
	var/list/paid_exit_payers = list() // participation_id (text) -> TRUE

/datum/efa_raid_instance/proc/pay_for_group_exit(datum/efa_raid_participation/part, now = world.time)
	if(!part || part.finished || part.raid != src)
		return list("ok" = FALSE, "error" = "Участник не активен в этом рейде.")
	var/pid_key = "[part.participation_id]"
	if(paid_exit_payers[pid_key])
		return list("ok" = TRUE, "already_paid" = TRUE, "depart_at" = paid_exit_depart_at)
	if(!part.profile || part.profile.rubles < paid_exit_fee)
		return list("ok" = FALSE, "error" = "Недостаточно рублей для оплаты транспорта (нужно [paid_exit_fee] ₽).")
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"UPDATE efa_mercenaries SET rubles = rubles - ? WHERE id = ? AND rubles >= ?",
		list(paid_exit_fee, part.profile.mercenary_id, paid_exit_fee)
	)
	if(!res.ok)
		return list("ok" = FALSE, "error" = "Ошибка списания оплаты за транспорт.")
	part.profile.rubles -= paid_exit_fee
	paid_exit_payers[pid_key] = TRUE
	// Answer #88 & #28: first payer starts ONE shared departure timer; latecomers can join and pay up to the last second.
	if(isnull(paid_exit_depart_at))
		paid_exit_depart_at = now + EFA_PAID_EXIT_COUNTDOWN
		notify_active(SPAN_BOLDNOTICE("Оплачен «[paid_exit_name]»! Отправление через [EFA_PAID_EXIT_COUNTDOWN / 10] сек. Каждый участник должен оплатить свой проезд."))
	return list("ok" = TRUE, "already_paid" = FALSE, "depart_at" = paid_exit_depart_at)

/datum/efa_raid_instance/proc/record_group_objective(datum/efa_raid_participation/actor_part, objective_id, is_kill = FALSE)
	if(!actor_part || actor_part.raid != src)
		return 0
	if(is_kill)
		actor_part.kills++
	var/credited = 0
	for(var/datum/efa_raid_participation/P in participants)
		if(P.finished || QDELETED(P.mercenary) || P.mercenary.stat == DEAD)
			continue
		// Answer #64: even a disconnected participant receives group objective credit while their body is alive in the same raid!
		if(!(objective_id in P.group_objectives_completed))
			P.group_objectives_completed += objective_id
			credited++
	return credited

/datum/efa_raid_instance/proc/clear_spectators_for_target(mob/living/carbon/human/efa_mercenary/target)
	for(var/mob/living/carbon/human/efa_mercenary/spec in spectators.Copy())
		if(QDELETED(spec))
			spectators -= spec
			continue
		if(!target || spec.efa_spectate_target == target)
			var/datum/game_mode/efa_shelter/mode = SSticker.mode
			var/datum/efa_shelter/sh = istype(mode) ? mode.shelters_by_ckey[spec.ckey] : null
			spec.efa_leave_spectate(sh)

// 5. Cross-player raid item looting & single-instance extraction transfer.

/datum/efa_raid_participation
	var/list/group_objectives_completed = list()
	/// Existing DB item_ids stripped/taken from teammates in this raid to transfer atomically on extraction.
	var/list/transferred_teammate_item_ids = list()

/datum/efa_raid_participation/proc/take_teammate_item(datum/efa_raid_participation/owner_part, item_id)
	if(!owner_part || owner_part == src || owner_part.raid_id != raid_id)
		return list("ok" = FALSE, "error" = "Забирать можно только снаряжение напарника из этого же рейда.")
	if(!item_id)
		return list("ok" = FALSE, "error" = "Некорректный идентификатор предмета.")
	if(!(item_id in transferred_teammate_item_ids))
		transferred_teammate_item_ids += item_id
	return list("ok" = TRUE, "item_id" = item_id)

/datum/efa_raid_participation/proc/commit_transferred_teammate_items()
	if(!length(transferred_teammate_item_ids) || !profile)
		return 0
	var/datum/efa_db_client/db = get_efa_db()
	var/transferred = 0
	for(var/tid in transferred_teammate_item_ids)
		var/list/pos = efa_find_first_free_slot(profile.get_stash_items(), profile.stash_width, profile.stash_height, -999, 2, 2, FALSE)
		if(!pos)
			pos = list("x" = 0, "y" = 0)
		var/datum/efa_db_result/res = db.query_sync(
			"CALL efa_sp_transfer_raid_item_on_extract(?, ?, ?, ?, ?)",
			list(profile.mercenary_id, participation_id, tid, pos["x"], pos["y"])
		)
		if(res.ok && length(res.rows) && res.rows[1]["result_code"] == "ok")
			transferred++
			profile.reload_from_db()
	transferred_teammate_item_ids = list()
	return transferred

// 6. Direct & offline personal messaging (answer #85: 7-day retention).

/datum/efa_profile/proc/send_direct_message(recipient_ckey, body)
	var/clean_to = lowertext(trim("[recipient_ckey]"))
	var/clean_body = trim("[body]")
	if(!clean_to || clean_to == ckey)
		return list("ok" = FALSE, "error" = "Укажите ckey получателя.")
	if(!length(clean_body))
		return list("ok" = FALSE, "error" = "Сообщение не может быть пустым.")
	if(length(clean_body) > 500)
		clean_body = copytext(clean_body, 1, 501)
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_send_direct_message(?, ?, ?, ?)",
		list(ckey, display_name || ckey, clean_to, clean_body)
	)
	if(!res.ok || !length(res.rows))
		return list("ok" = FALSE, "error" = "Не удалось отправить сообщение.")
	return list("ok" = TRUE, "message_id" = text2num("[res.rows[1]["message_id"]]"))

/datum/efa_profile/proc/fetch_direct_messages(mark_read = TRUE)
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"CALL efa_sp_fetch_direct_messages(?, ?)",
		list(ckey, mark_read ? 1 : 0)
	)
	var/list/out = list()
	if(!res.ok)
		return out
	for(var/list/row in res.rows)
		out += list(list(
			"id" = text2num("[row["id"]]"),
			"sender_ckey" = "[row["sender_ckey"]]",
			"sender_name" = "[row["sender_name"]]",
			"recipient_ckey" = "[row["recipient_ckey"]]",
			"body" = "[row["body"]]",
			"is_read" = !!text2num("[row["is_read"]]"),
			"created_at" = "[row["created_at_str"]]",
			"expires_at" = "[row["expires_at_str"]]",
		))
	return out
