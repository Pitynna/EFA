// EFA Stage D medicine, body zones, fractures, bleeds, hand/leg stamina,
// continuous-heal vs atomic-splint interruption semantics, home safety, and ally inspection.

#define EFA_ZONE_HEAD "head"
#define EFA_ZONE_CHEST "chest"
#define EFA_ZONE_STOMACH "stomach"
#define EFA_ZONE_L_ARM "l_arm"
#define EFA_ZONE_R_ARM "r_arm"
#define EFA_ZONE_L_LEG "l_leg"
#define EFA_ZONE_R_LEG "r_leg"

#define EFA_MED_ACTION_NONE "none"
#define EFA_MED_ACTION_HEAL "heal"
#define EFA_MED_ACTION_SPLINT "splint"

#define EFA_MAX_BLOOD_ML 5000
#define EFA_LETHAL_BLOOD_ML 1500
#define EFA_MED_CANCEL_SHOOT_DELAY 1 SECONDS

/datum/efa_body_zone
	var/zone_id = ""
	var/display_name = ""
	var/hp = 60
	var/max_hp = 60
	var/fractured = FALSE
	var/bleeding = FALSE
	var/internal_bleeding = FALSE

/datum/efa_body_zone/New(_id, _name, _max_hp)
	..()
	zone_id = _id
	display_name = _name
	max_hp = _max_hp
	hp = _max_hp

/datum/efa_body_zone/proc/to_ui_data()
	return list(
		"id" = zone_id,
		"name" = display_name,
		"hp" = round(hp),
		"max_hp" = max_hp,
		"fractured" = fractured,
		"bleeding" = bleeding,
		"internal_bleeding" = internal_bleeding,
	)

/datum/efa_health_state
	var/mob/living/carbon/human/efa_mercenary/owner
	var/list/datum/efa_body_zone/zones = list()
	var/blood_ml = EFA_MAX_BLOOD_ML
	var/hand_stamina = 100
	var/leg_stamina = 100
	var/selected_target_zone = EFA_ZONE_CHEST

	// Active medical action state (medkit continuous heal or atomic splint).
	var/active_med_action = EFA_MED_ACTION_NONE
	var/active_med_zone = null
	var/active_med_remaining_ticks = 0
	var/active_med_total_ticks = 0
	var/active_med_heal_per_tick = 0
	var/active_med_cost_per_tick = 0
	var/medkit_resource_pool = 340
	var/splint_count = 2
	var/last_med_message = null

/datum/efa_health_state/New(mob/living/carbon/human/efa_mercenary/_owner)
	..()
	owner = _owner
	zones = list(
		EFA_ZONE_HEAD = new /datum/efa_body_zone(EFA_ZONE_HEAD, "Голова", 35),
		EFA_ZONE_CHEST = new /datum/efa_body_zone(EFA_ZONE_CHEST, "Грудь", 85),
		EFA_ZONE_STOMACH = new /datum/efa_body_zone(EFA_ZONE_STOMACH, "Живот", 70),
		EFA_ZONE_L_ARM = new /datum/efa_body_zone(EFA_ZONE_L_ARM, "Левая рука", 60),
		EFA_ZONE_R_ARM = new /datum/efa_body_zone(EFA_ZONE_R_ARM, "Правая рука", 60),
		EFA_ZONE_L_LEG = new /datum/efa_body_zone(EFA_ZONE_L_LEG, "Левая нога", 65),
		EFA_ZONE_R_LEG = new /datum/efa_body_zone(EFA_ZONE_R_LEG, "Правая нога", 65),
	)

/datum/efa_health_state/proc/get_zone(zone_id)
	return zones[zone_id]

/datum/efa_health_state/proc/get_total_hp()
	var/sum = 0
	for(var/k in zones)
		var/datum/efa_body_zone/Z = zones[k]
		sum += max(0, Z.hp)
	return round(sum)

/datum/efa_health_state/proc/get_max_total_hp()
	var/sum = 0
	for(var/k in zones)
		var/datum/efa_body_zone/Z = zones[k]
		sum += Z.max_hp
	return sum

/datum/efa_health_state/proc/both_arms_fractured()
	var/datum/efa_body_zone/la = zones[EFA_ZONE_L_ARM]
	var/datum/efa_body_zone/ra = zones[EFA_ZONE_R_ARM]
	return la && ra && la.fractured && ra.fractured

/datum/efa_health_state/proc/can_aim()
	return !both_arms_fractured()

/datum/efa_health_state/proc/get_manual_action_mult()
	return both_arms_fractured() ? 1.6 : 1.0

/datum/efa_health_state/proc/has_leg_trauma()
	var/datum/efa_body_zone/ll = zones[EFA_ZONE_L_LEG]
	var/datum/efa_body_zone/rl = zones[EFA_ZONE_R_LEG]
	return (ll && (ll.fractured || ll.hp <= 0)) || (rl && (rl.fractured || rl.hp <= 0))

/datum/efa_health_state/proc/drain_hand_stamina(amount)
	hand_stamina = max(0, hand_stamina - amount)

/datum/efa_health_state/proc/drain_leg_stamina(amount)
	leg_stamina = max(0, leg_stamina - amount)

/datum/efa_health_state/proc/recover_stamina(hand_gain, leg_gain)
	hand_stamina = min(100, hand_stamina + hand_gain)
	leg_stamina = min(100, leg_stamina + leg_gain)

/datum/efa_health_state/proc/is_at_home()
	return owner && istype(get_area(owner), /area/efa_shelter)

/datum/efa_health_state/proc/apply_zone_damage(zone_id, amount, cause_bleed = FALSE, cause_fracture = FALSE, cause_internal = FALSE, killer_name = null, killer_ammo = null)
	var/datum/efa_body_zone/Z = zones[zone_id]
	if(!Z)
		Z = zones[EFA_ZONE_CHEST]

	Z.hp = max(0, Z.hp - amount)
	if(cause_bleed)
		Z.bleeding = TRUE
	if(cause_fracture)
		Z.fractured = TRUE
	if(cause_internal)
		Z.internal_bleeding = TRUE

	// Answer #46: breaking both arms cancels aiming immediately.
	if(owner && both_arms_fractured() && owner.efa_aiming)
		owner.efa_set_aiming(FALSE)
		to_chat(owner, SPAN_DANGER("Обе руки сломаны — прицеливание прервано!"))

	// Answer #51: severe leg damage drops mercenary prone, still able to crawl and self-treat.
	if(owner && has_leg_trauma() && !owner.efa_prone)
		owner.efa_set_prone(TRUE)
		to_chat(owner, SPAN_DANGER("Ноги повреждены — вы упали, но можете ползти и оказать себе помощь."))

	// Answer #47: at home in the shelter, you never die from wounds.
	if(is_at_home())
		if(Z.hp <= 0 && (zone_id == EFA_ZONE_HEAD || zone_id == EFA_ZONE_CHEST))
			Z.hp = 1
		return FALSE

	// Lethal check in raid: zeroed head/chest or critical blood loss.
	var/fatal = (Z.hp <= 0 && (zone_id == EFA_ZONE_HEAD || zone_id == EFA_ZONE_CHEST)) || blood_ml <= EFA_LETHAL_BLOOD_ML
	if(fatal && owner && owner.active_raid_part && owner.active_raid_part.raid)
		owner.active_raid_part.blood_lost = EFA_MAX_BLOOD_ML - blood_ml
		owner.active_raid_part.raid.finish_participant(
			owner.active_raid_part,
			EFA_OUTCOME_DIED,
			"Смертельное ранение ([Z.display_name])",
			killer_name,
			killer_ammo
		)
		return TRUE
	return FALSE

/datum/efa_health_state/proc/tick_bleeding()
	if(is_at_home())
		// Home passive gentle recovery (never die at home).
		for(var/k in zones)
			var/datum/efa_body_zone/Z = zones[k]
			if(Z.hp < Z.max_hp)
				Z.hp = min(Z.max_hp, Z.hp + 0.5)
		blood_ml = min(EFA_MAX_BLOOD_ML, blood_ml + 20)
		return

	var/loss = 0
	for(var/k in zones)
		var/datum/efa_body_zone/Z = zones[k]
		if(Z.bleeding)
			loss += 25
		if(Z.internal_bleeding)
			loss += 45
	if(loss > 0)
		blood_ml = max(0, blood_ml - loss)
		if(owner && owner.active_raid_part)
			owner.active_raid_part.blood_lost = EFA_MAX_BLOOD_ML - blood_ml
		if(blood_ml <= EFA_LETHAL_BLOOD_ML && owner && owner.active_raid_part && owner.active_raid_part.raid)
			owner.active_raid_part.raid.finish_participant(
				owner.active_raid_part,
				EFA_OUTCOME_DIED,
				"Критическая кровопотеря"
			)

// Continuous medkit healing: partial progress is preserved and proportional resource is spent on interruption (answer #54).
/datum/efa_health_state/proc/start_medkit_heal(zone_id, heal_amount = 40, ticks = 4)
	if(active_med_action != EFA_MED_ACTION_NONE)
		last_med_message = "Уже выполняется медицинское действие."
		return FALSE
	var/datum/efa_body_zone/Z = zones[zone_id]
	if(!Z)
		return FALSE
	var/needed = max(0, Z.max_hp - Z.hp)
	if(needed <= 0 && !Z.bleeding)
		last_med_message = "Зона «[Z.display_name]» не нуждается в аптечке."
		return FALSE
	if(medkit_resource_pool <= 0)
		last_med_message = "Ресурс аптечки исчерпан."
		return FALSE

	var/planned_heal = min(heal_amount, max(needed, 10), medkit_resource_pool)
	var/effective_ticks = max(1, round(ticks * get_manual_action_mult()))
	active_med_action = EFA_MED_ACTION_HEAL
	active_med_zone = zone_id
	active_med_total_ticks = effective_ticks
	active_med_remaining_ticks = effective_ticks
	active_med_heal_per_tick = planned_heal / effective_ticks
	active_med_cost_per_tick = planned_heal / effective_ticks
	last_med_message = "Лечение зоны «[Z.display_name]» начато…"
	return TRUE

// Atomic splinting: interrupting consumes the splint WITHOUT fixing the fracture (answer #54).
/datum/efa_health_state/proc/start_splint(zone_id, ticks = 4)
	if(active_med_action != EFA_MED_ACTION_NONE)
		last_med_message = "Уже выполняется медицинское действие."
		return FALSE
	var/datum/efa_body_zone/Z = zones[zone_id]
	if(!Z || !Z.fractured)
		last_med_message = "В зоне «[Z ? Z.display_name : zone_id]» нет перелома."
		return FALSE
	if(splint_count <= 0)
		last_med_message = "Нет доступных шин."
		return FALSE

	var/effective_ticks = max(1, round(ticks * get_manual_action_mult()))
	active_med_action = EFA_MED_ACTION_SPLINT
	active_med_zone = zone_id
	active_med_total_ticks = effective_ticks
	active_med_remaining_ticks = effective_ticks
	last_med_message = "Наложение шины на «[Z.display_name]»…"
	return TRUE

/datum/efa_health_state/proc/step_medical_action()
	if(active_med_action == EFA_MED_ACTION_NONE)
		return FALSE

	var/datum/efa_body_zone/Z = zones[active_med_zone]
	if(!Z)
		active_med_action = EFA_MED_ACTION_NONE
		return FALSE

	if(active_med_action == EFA_MED_ACTION_HEAL)
		var/spend = min(active_med_cost_per_tick, medkit_resource_pool)
		var/heal = min(active_med_heal_per_tick, Z.max_hp - Z.hp)
		medkit_resource_pool = max(0, medkit_resource_pool - spend)
		Z.hp = min(Z.max_hp, Z.hp + heal)
		if(owner && owner.active_raid_part)
			owner.active_raid_part.health_restored += round(heal)
		active_med_remaining_ticks--
		if(active_med_remaining_ticks <= 0 || medkit_resource_pool <= 0)
			Z.bleeding = FALSE
			active_med_action = EFA_MED_ACTION_NONE
			last_med_message = "Лечение «[Z.display_name]» завершено."
		return TRUE

	if(active_med_action == EFA_MED_ACTION_SPLINT)
		active_med_remaining_ticks--
		if(active_med_remaining_ticks <= 0)
			splint_count = max(0, splint_count - 1)
			Z.fractured = FALSE
			active_med_action = EFA_MED_ACTION_NONE
			last_med_message = "Шина успешно наложена на «[Z.display_name]»."
		return TRUE

	return FALSE

/datum/efa_health_state/proc/interrupt_medical_action(now = world.time)
	if(active_med_action == EFA_MED_ACTION_NONE)
		return FALSE

	var/prev_action = active_med_action
	var/datum/efa_body_zone/Z = zones[active_med_zone]
	active_med_action = EFA_MED_ACTION_NONE
	active_med_remaining_ticks = 0

	if(owner)
		owner.efa_weapon_ready_at = now + EFA_MED_CANCEL_SHOOT_DELAY

	if(prev_action == EFA_MED_ACTION_SPLINT)
		// Answer #54: atomic splint interrupted -> splint consumed, fracture remains!
		splint_count = max(0, splint_count - 1)
		last_med_message = "Наложение шины прервано: шина потрачена, перелом «[Z ? Z.display_name : ""]» остался. Стрельба доступна через 1 сек."
	else
		// Continuous heal interrupted -> partial heal + proportional resource already applied!
		last_med_message = "Лечение прервано: полученный эффект сохранён, ресурс аптечки частично списан. Стрельба доступна через 1 сек."
	return TRUE

/datum/efa_health_state/proc/home_full_heal()
	if(!is_at_home())
		last_med_message = "Полное домашнее лечение доступно только в убежище."
		return FALSE
	for(var/k in zones)
		var/datum/efa_body_zone/Z = zones[k]
		Z.hp = Z.max_hp
		Z.fractured = FALSE
		Z.bleeding = FALSE
		Z.internal_bleeding = FALSE
	blood_ml = EFA_MAX_BLOOD_ML
	hand_stamina = 100
	leg_stamina = 100
	active_med_action = EFA_MED_ACTION_NONE
	last_med_message = "Вы полностью восстановились дома."
	return TRUE

/datum/efa_health_state/proc/build_ally_inspection_report(mob/inspector)
	if(!owner || !inspector)
		return null
	if(get_dist(owner, inspector) > 1)
		return list("ok" = FALSE, "error" = "Подойдите вплотную к напарнику для осмотра.")
	var/list/issues = list()
	for(var/k in zones)
		var/datum/efa_body_zone/Z = zones[k]
		var/list/tags = list()
		if(Z.fractured)
			tags += "перелом"
		if(Z.bleeding)
			tags += "кровотечение"
		if(Z.internal_bleeding)
			tags += "внутреннее кровотечение"
		if(length(tags) || Z.hp < Z.max_hp)
			issues += "[Z.display_name]: [round(Z.hp)]/[Z.max_hp][length(tags) ? " ([jointext(tags, ", ")])" : ""]"
	return list(
		"ok" = TRUE,
		"target_name" = owner.name,
		"blood_ml" = blood_ml,
		"issues" = length(issues) ? issues : list("Серьёзных травм не обнаружено"),
	)

/datum/efa_health_state/ui_state(mob/user)
	return GLOB.always_state

/datum/efa_health_state/tgui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "EfaStatus", "EFA · Состояние и медицина")
		ui.open()

/datum/efa_health_state/ui_data(mob/user)
	var/list/z_list = list()
	for(var/k in zones)
		var/datum/efa_body_zone/Z = zones[k]
		z_list += list(Z.to_ui_data())
	return list(
		"total_hp" = get_total_hp(),
		"max_total_hp" = get_max_total_hp(),
		"blood_ml" = blood_ml,
		"max_blood_ml" = EFA_MAX_BLOOD_ML,
		"hand_stamina" = round(hand_stamina),
		"leg_stamina" = round(leg_stamina),
		"selected_target_zone" = selected_target_zone,
		"aiming" = owner ? owner.efa_aiming : FALSE,
		"can_aim" = can_aim(),
		"quiet_walk" = owner ? owner.efa_quiet_walk : FALSE,
		"prone" = owner ? owner.efa_prone : FALSE,
		"at_home" = is_at_home(),
		"active_med_action" = active_med_action,
		"medkit_resource" = round(medkit_resource_pool),
		"splint_count" = splint_count,
		"last_message" = last_med_message,
		"zones" = z_list,
	)

/datum/efa_health_state/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(ui.user != owner)
		return TRUE

	switch(action)
		if("select_zone")
			var/z = "[params["zone"]]"
			if(zones[z])
				selected_target_zone = z
			return TRUE
		if("heal_zone")
			var/z = "[params["zone"]]"
			if(start_medkit_heal(z))
				step_medical_action()
			return TRUE
		if("splint_zone")
			var/z = "[params["zone"]]"
			if(start_splint(z))
				step_medical_action()
			return TRUE
		if("interrupt_med")
			interrupt_medical_action()
			return TRUE
		if("home_heal")
			home_full_heal()
			return TRUE
		if("toggle_quiet")
			owner.efa_set_quiet_walk(!owner.efa_quiet_walk)
			return TRUE
		if("toggle_prone")
			owner.efa_set_prone(!owner.efa_prone)
			return TRUE
		if("toggle_aim")
			owner.efa_set_aiming(!owner.efa_aiming)
			return TRUE
	return FALSE

/mob/living/carbon/human/efa_mercenary
	var/datum/efa_health_state/efa_health

/mob/living/carbon/human/efa_mercenary/proc/get_efa_health()
	if(!efa_health)
		efa_health = new /datum/efa_health_state(src)
	return efa_health
