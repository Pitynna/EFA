// EFA Polish Pack:
// 1. Black Mark (Tagged & Cursed — docs/Проект.md §5, answers #45–#46):
//    Evaluated ONCE at raid entry on non-secure carried gear; equal to threshold is NOT marked;
//    keys in 2x2 secure don't count; post-entry gear doesn't remove it; strictly isolated per raid copy.
// 2. Persistent mercenary appearance (hair, beard, eye color, base jacket — answers #3 & #4)
//    and Shelter Volume Mixer (effects louder than home radio by default — answer #96).

#define EFA_BLACK_MARK_THRESHOLD 15000

GLOBAL_LIST_INIT(efa_gear_values, list(
	"backpack_test_4x4" = 8000,
	"rig_test_3x2" = 7000,
	"armor_vest_test" = 12000,
	"armor_plate_class4" = 10000,
	"weapon_aksu" = 15000,
	"weapon_aksu_mod" = 25000,
))

/proc/efa_compute_entry_gear_value(datum/efa_profile/profile)
	if(!profile)
		return 0
	var/total = 0
	var/datum/efa_item_instance/secure = profile.get_equipped_item(EFA_SLOT_SECURE)
	var/secure_id = secure ? secure.id : null
	for(var/key in profile.items_by_id)
		var/datum/efa_item_instance/inst = profile.items_by_id[key]
		// Only gear actually brought into the raid (equipped outside secure, or inside equipped non-secure containers).
		if(inst.location_kind == EFA_LOC_STASH)
			continue
		if(inst.equip_slot == EFA_SLOT_SECURE || (!isnull(secure_id) && inst.parent_item_id == secure_id))
			continue
		var/val = GLOB.efa_gear_values[inst.type_id]
		if(val)
			total += val
	return total

/datum/efa_raid_participation
	var/entry_gear_value = 0
	var/black_marked = FALSE

/datum/efa_raid_participation/proc/evaluate_black_mark_once()
	entry_gear_value = efa_compute_entry_gear_value(profile)
	// Answer #46: strictly less than threshold triggers the mark; exact threshold does NOT mark.
	black_marked = (entry_gear_value < EFA_BLACK_MARK_THRESHOLD)
	return black_marked

/datum/efa_raid_instance/proc/apply_black_mark_scav_pressure()
	var/list/datum/efa_raid_participation/marked_parts = list()
	for(var/datum/efa_raid_participation/P in participants)
		if(!P.finished && P.black_marked && !QDELETED(P.mercenary) && P.mercenary.stat != DEAD)
			marked_parts += P
	if(!length(marked_parts))
		return 0
	var/alerted = 0
	for(var/mob/living/carbon/human/efa_scav/bot in scavs)
		if(QDELETED(bot) || bot.stat == DEAD || !bot.efa_brain)
			continue
		// Strictly scoped to this raid copy.
		if(bot.efa_brain.raid_id != raid_id)
			continue
		if(bot.efa_brain.ai_state != EFA_AI_STATE_PATROL)
			continue
		var/datum/efa_raid_participation/target_part = marked_parts[1]
		var/best_dist = get_dist(bot, target_part.mercenary)
		for(var/datum/efa_raid_participation/cand in marked_parts)
			var/d = get_dist(bot, cand.mercenary)
			if(d < best_dist)
				best_dist = d
				target_part = cand
		bot.efa_brain.ai_state = EFA_AI_STATE_INVESTIGATE
		bot.efa_brain.last_known_pos = get_turf(target_part.mercenary)
		bot.efa_brain.last_event = "black_mark_hunt"
		bot.efa_brain.last_decision_reason = "Дикие чувствуют слабую экипировку (чёрная метка в этой копии рейда)"
		alerted++
	return alerted

// Persistent mercenary appearance & shelter audio mixer (answers #3, #4, #96).

/datum/efa_profile
	var/hair_style = "Короткая"
	var/beard_style = "Без бороды"
	var/eye_color = "Карие"
	var/jacket_style = "Полевая куртка (олива)"
	var/appearance_configured = FALSE
	var/radio_volume = EFA_DEFAULT_RADIO_VOLUME
	var/effects_volume = EFA_DEFAULT_EFFECTS_VOLUME

/datum/efa_profile/proc/load_appearance_and_audio()
	if(!mercenary_id)
		return FALSE
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"SELECT CAST(appearance_json AS CHAR) AS app_str FROM efa_mercenaries WHERE id = ?",
		list(mercenary_id)
	)
	if(!res.ok || !length(res.rows) || isnull(res.rows[1]["app_str"]))
		return TRUE
	var/list/app = json_decode("[res.rows[1]["app_str"]]")
	if(!islist(app))
		return TRUE
	hair_style = app["hair_style"] || hair_style
	beard_style = app["beard_style"] || beard_style
	eye_color = app["eye_color"] || eye_color
	jacket_style = app["jacket_style"] || jacket_style
	appearance_configured = !!app["appearance_configured"]
	if(!isnull(app["radio_volume"]))
		radio_volume = clamp(text2num("[app["radio_volume"]]"), 0, 100)
	if(!isnull(app["effects_volume"]))
		effects_volume = clamp(text2num("[app["effects_volume"]]"), 0, 100)
	return TRUE

/datum/efa_profile/proc/save_appearance_and_audio(new_hair, new_beard, new_eye, new_jacket, new_radio_vol = null, new_effects_vol = null)
	if(!mercenary_id)
		return list("ok" = FALSE, "error" = "Профиль не загружен.")
	hair_style = trim("[new_hair]") || hair_style
	beard_style = trim("[new_beard]") || beard_style
	eye_color = trim("[new_eye]") || eye_color
	jacket_style = trim("[new_jacket]") || jacket_style
	appearance_configured = TRUE
	if(!isnull(new_radio_vol))
		radio_volume = clamp(text2num("[new_radio_vol]"), 0, 100)
	if(!isnull(new_effects_vol))
		effects_volume = clamp(text2num("[new_effects_vol]"), 0, 100)

	var/payload = json_encode(list(
		"hair_style" = hair_style,
		"beard_style" = beard_style,
		"eye_color" = eye_color,
		"jacket_style" = jacket_style,
		"appearance_configured" = TRUE,
		"radio_volume" = radio_volume,
		"effects_volume" = effects_volume,
	))
	var/datum/efa_db_client/db = get_efa_db()
	var/datum/efa_db_result/res = db.query_sync(
		"UPDATE efa_mercenaries SET appearance_json = ? WHERE id = ?",
		list(payload, mercenary_id)
	)
	if(!res.ok)
		return list("ok" = FALSE, "error" = "Не удалось сохранить внешность и настройки звука.")
	return list("ok" = TRUE)
