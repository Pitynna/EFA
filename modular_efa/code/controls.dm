// EFA Stage D controls: 4-direction cardinal WASD (first-key priority, no diagonals),
// cursor-tracking facing (paused while inventory/UI is open), RMB aiming with camera offset
// and hand fatigue, persistent quiet walk, and prone stance.

#define EFA_TURN_DELAY_EMPTY 3.0
#define EFA_TURN_DELAY_ARMED 4.5
#define EFA_TURN_DELAY_AIMING 5.5
#define EFA_AIM_OFFSET_IRON 32
#define EFA_AIM_OFFSET_OPTIC 96

#define EFA_SOUND_RADIUS_WALK 6
#define EFA_SOUND_RADIUS_QUIET 2
#define EFA_SOUND_RADIUS_PRONE 2

/mob/living/carbon/human/efa_mercenary
	var/efa_look_dir = SOUTH
	var/efa_quiet_walk = FALSE
	var/efa_prone = FALSE
	var/efa_aiming = FALSE
	var/efa_inventory_open = FALSE
	var/efa_next_turn_time = 0
	var/efa_weapon_ready_at = 0
	var/efa_aim_spread = 0
	var/efa_sway_x = 0
	var/efa_sway_y = 0
	var/efa_has_optic = FALSE
	var/efa_last_cardinal_dir = NONE

// Strictly 4-direction WASD without diagonal steps.
// Answer #34: while two movement keys are held together, priority belongs to the FIRST pressed key.
/proc/efa_resolve_cardinal_move_dir(list/keys_held, list/movement_keys)
	if(!islist(keys_held) || !islist(movement_keys))
		return NONE
	for(var/held_key in keys_held)
		var/d = movement_keys[held_key]
		if(d == NORTH || d == SOUTH || d == EAST || d == WEST)
			return d
	return NONE

/mob/living/carbon/human/efa_mercenary/keyLoop(client/user)
	if(!user)
		return
	var/movement_dir = efa_resolve_cardinal_move_dir(user.keys_held, user.movement_keys)
	if(!movement_dir)
		efa_last_cardinal_dir = NONE
		return

	movement_dir = turn(movement_dir, -dir2angle(user.dir))
	// Guarantee cardinal output even after camera rotation.
	if(!(movement_dir in list(NORTH, SOUTH, EAST, WEST)))
		if(movement_dir & NORTH)
			movement_dir = NORTH
		else if(movement_dir & SOUTH)
			movement_dir = SOUTH
		else if(movement_dir & EAST)
			movement_dir = EAST
		else if(movement_dir & WEST)
			movement_dir = WEST
		else
			return

	efa_last_cardinal_dir = movement_dir
	usr = user.mob
	if(user.movement_locked)
		keybind_face_direction(movement_dir)
	else
		user.Move(get_step(src, movement_dir), movement_dir)

/mob/living/carbon/human/efa_mercenary/Moved(atom/old_loc, movement_dir, forced, list/old_locs, momentum_change = TRUE)
	. = ..()
	if(forced || !isturf(loc))
		return
	var/datum/efa_health_state/hs = get_efa_health()
	if(hs)
		var/drain = efa_prone ? 1.5 : (efa_quiet_walk ? 0.4 : 1.0)
		hs.drain_leg_stamina(drain)
	var/raid_id = (active_raid_part && active_raid_part.raid) ? active_raid_part.raid.raid_id : 0
	var/sound_radius = efa_prone ? EFA_SOUND_RADIUS_PRONE : (efa_quiet_walk ? EFA_SOUND_RADIUS_QUIET : EFA_SOUND_RADIUS_WALK)
	var/sound_kind = efa_quiet_walk ? EFA_SOUND_QUIET_STEP : EFA_SOUND_FOOTSTEP
	efa_emit_sound_event(src, sound_radius, sound_kind, raid_id, FALSE)

/mob/living/carbon/human/efa_mercenary/proc/efa_has_empty_hands()
	return !l_hand && !r_hand

/mob/living/carbon/human/efa_mercenary/proc/efa_face_towards(atom/target, now = world.time)
	if(efa_inventory_open)
		return FALSE
	if(stat != CONSCIOUS)
		return FALSE
	if(now < efa_next_turn_time)
		return FALSE
	var/turf/my_turf = get_turf(src)
	var/turf/target_turf = get_turf(target)
	if(!my_turf || !target_turf || my_turf == target_turf)
		return FALSE

	var/new_look = get_dir(my_turf, target_turf)
	if(!new_look)
		return FALSE

	var/sprite_dir = new_look
	if(!(sprite_dir in list(NORTH, SOUTH, EAST, WEST)))
		var/dx = target_turf.x - my_turf.x
		var/dy = target_turf.y - my_turf.y
		if(abs(dx) >= abs(dy))
			sprite_dir = (dx >= 0) ? EAST : WEST
		else
			sprite_dir = (dy >= 0) ? NORTH : SOUTH

	// Don't burn turn cooldown if already facing this direction.
	if(sprite_dir == dir)
		efa_look_dir = new_look
		if(efa_aiming)
			efa_update_aim_camera()
		return TRUE

	// Weighty tactical turning: 180-degree snap steps smoothly through 90 degrees first.
	if(sprite_dir == turn(dir, 180))
		sprite_dir = turn(dir, 90)

	efa_look_dir = new_look
	setDir(sprite_dir)

	var/turn_delay = efa_aiming ? EFA_TURN_DELAY_AIMING : (efa_has_empty_hands() ? EFA_TURN_DELAY_EMPTY : EFA_TURN_DELAY_ARMED)
	efa_next_turn_time = now + turn_delay

	if(efa_aiming)
		efa_update_aim_camera()
	return TRUE

// Prevent R key in EFA inventory/stash/loot windows from toggling CM-SS13 throw mode!
/mob/living/carbon/human/efa_mercenary/toggle_throw_mode(type)
	if(efa_inventory_open)
		return
	return ..()

/mob/living/carbon/human/efa_mercenary/proc/efa_can_aim()
	var/datum/efa_health_state/hs = get_efa_health()
	if(hs && !hs.can_aim())
		return FALSE
	if(stat != CONSCIOUS)
		return FALSE
	return TRUE

/mob/living/carbon/human/efa_mercenary/proc/efa_set_aiming(enable)
	if(enable)
		if(!efa_can_aim())
			to_chat(src, SPAN_WARNING("Обе руки сломаны — прицеливание недоступно."))
			efa_aiming = FALSE
			efa_update_aim_camera()
			return FALSE
		efa_aiming = TRUE
		efa_update_aim_camera()
		return TRUE

	efa_aiming = FALSE
	efa_aim_spread = 0
	efa_sway_x = 0
	efa_sway_y = 0
	efa_update_aim_camera()
	return TRUE

/mob/living/carbon/human/efa_mercenary/proc/efa_update_aim_camera()
	if(!client)
		return
	if(!efa_aiming)
		client.pixel_x = 0
		client.pixel_y = 0
		return

	var/dist = efa_has_optic ? EFA_AIM_OFFSET_OPTIC : EFA_AIM_OFFSET_IRON
	var/ox = 0
	var/oy = 0
	if(efa_look_dir & EAST)
		ox += dist
	if(efa_look_dir & WEST)
		ox -= dist
	if(efa_look_dir & NORTH)
		oy += dist
	if(efa_look_dir & SOUTH)
		oy -= dist
	client.pixel_x = ox + efa_sway_x
	client.pixel_y = oy + efa_sway_y

/mob/living/carbon/human/efa_mercenary/proc/efa_tick_stamina_and_aim()
	var/datum/efa_health_state/hs = get_efa_health()
	if(!hs)
		return
	if(efa_aiming)
		if(!hs.can_aim())
			efa_set_aiming(FALSE)
			return
		var/drain = efa_prone ? 1.5 : 4.0
		hs.drain_hand_stamina(drain)
		var/fatigue_ratio = max(0, (40 - hs.hand_stamina) / 40)
		efa_aim_spread = (efa_prone ? 1 : 2) + round(fatigue_ratio * 10)
		if(fatigue_ratio > 0)
			efa_sway_x = rand(-round(fatigue_ratio * 6), round(fatigue_ratio * 6))
			efa_sway_y = rand(-round(fatigue_ratio * 6), round(fatigue_ratio * 6))
		else
			efa_sway_x = 0
			efa_sway_y = 0
		efa_update_aim_camera()
	else
		hs.recover_stamina(efa_prone ? 4.0 : 2.5, efa_prone ? 4.5 : 3.0)

/mob/living/carbon/human/efa_mercenary/proc/efa_set_quiet_walk(enable)
	efa_quiet_walk = !!enable
	to_chat(src, SPAN_NOTICE(efa_quiet_walk ? "Включён тихий шаг." : "Обычный шаг."))
	return efa_quiet_walk

/mob/living/carbon/human/efa_mercenary/proc/efa_set_prone(enable)
	efa_prone = !!enable
	// Answer #39: selected quiet walk persists across stance changes!
	if(efa_prone)
		set_body_position(LYING_DOWN)
		to_chat(src, SPAN_NOTICE("Вы легли. Руки устают медленнее, но укрытия закрывают обзор."))
	else
		set_body_position(STANDING_UP)
		to_chat(src, SPAN_NOTICE("Вы встали."))
	return efa_prone

/mob/living/carbon/human/efa_mercenary/verb/efa_verb_toggle_aim()
	set name = "Переключить прицеливание"
	set category = "EFA"
	efa_set_aiming(!efa_aiming)

/mob/living/carbon/human/efa_mercenary/verb/efa_verb_toggle_quiet()
	set name = "Тихий шаг (вкл/выкл)"
	set category = "EFA"
	efa_set_quiet_walk(!efa_quiet_walk)

/mob/living/carbon/human/efa_mercenary/verb/efa_verb_toggle_prone()
	set name = "Лечь / Встать"
	set category = "EFA"
	efa_set_prone(!efa_prone)

/mob/living/carbon/human/efa_mercenary/verb/efa_verb_open_status()
	set name = "Здоровье и выносливость"
	set category = "EFA"
	var/datum/efa_health_state/hs = get_efa_health()
	if(hs)
		hs.tgui_interact(src)

/client/MouseMove(atom/object, location, control, params)
	. = ..()
	if(istype(mob, /mob/living/carbon/human/efa_mercenary))
		var/mob/living/carbon/human/efa_mercenary/merc = mob
		if(object && !merc.efa_inventory_open)
			merc.efa_face_towards(object)
