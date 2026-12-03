// EFA Stage D perception: raid-isolated sound propagation with Z-level attenuation,
// ambient vs gameplay sound separation, symmetric player/bot fog/night visibility,
// behind-the-back peripheral sight, low-cover prone occlusion, and 3-second silhouette memory.

#define EFA_SOUND_FOOTSTEP "footstep"
#define EFA_SOUND_QUIET_STEP "quiet_step"
#define EFA_SOUND_SEARCH "loot_search"
#define EFA_SOUND_GUNSHOT "gunshot"
#define EFA_SOUND_VOICELINE "voiceline"
#define EFA_SOUND_AMBIENT "ambient"

#define EFA_WEATHER_CLEAR "clear"
#define EFA_WEATHER_RAIN "rain"
#define EFA_WEATHER_FOG "fog"
#define EFA_WEATHER_NIGHT "night"

#define EFA_VISIBILITY_CLEAR 10
#define EFA_VISIBILITY_RAIN 10
#define EFA_VISIBILITY_FOG 5
#define EFA_VISIBILITY_NIGHT 6

#define EFA_REAR_PERIPHERY_TILES 3
#define EFA_REAR_PERIPHERY_DARK_TILES 1
#define EFA_SILHOUETTE_MEMORY_DS 3 SECONDS

GLOBAL_LIST_EMPTY(efa_active_scavs)
GLOBAL_LIST_EMPTY(efa_silhouette_memory)

/proc/efa_get_weather_visibility_range(weather_mode)
	switch(weather_mode)
		if(EFA_WEATHER_FOG)
			return EFA_VISIBILITY_FOG
		if(EFA_WEATHER_NIGHT)
			return EFA_VISIBILITY_NIGHT
		if(EFA_WEATHER_RAIN)
			// Answer #93: rain is atmospheric; fog and night affect gameplay visibility.
			return EFA_VISIBILITY_RAIN
		else
			return EFA_VISIBILITY_CLEAR

/proc/efa_is_dir_behind(viewer_dir, dir_to_target)
	if(!viewer_dir || !dir_to_target)
		return FALSE
	var/opp = turn(viewer_dir, 180)
	if(dir_to_target == opp)
		return TRUE
	// Diagonal behind angles relative to cardinal facing.
	if(viewer_dir == NORTH && (dir_to_target & SOUTH))
		return TRUE
	if(viewer_dir == SOUTH && (dir_to_target & NORTH))
		return TRUE
	if(viewer_dir == EAST && (dir_to_target & WEST))
		return TRUE
	if(viewer_dir == WEST && (dir_to_target & EAST))
		return TRUE
	return FALSE

/proc/efa_get_line_turfs(turf/from_turf, turf/to_turf)
	var/list/out = list()
	if(!from_turf || !to_turf || from_turf.z != to_turf.z)
		return out
	var/x0 = from_turf.x
	var/y0 = from_turf.y
	var/x1 = to_turf.x
	var/y1 = to_turf.y
	var/dx = abs(x1 - x0)
	var/dy = abs(y1 - y0)
	var/sx = (x0 < x1) ? 1 : -1
	var/sy = (y0 < y1) ? 1 : -1
	var/err = dx - dy
	var/guard = 0
	while(guard < 64)
		guard++
		var/turf/T = locate(x0, y0, from_turf.z)
		if(T)
			out += T
		if(x0 == x1 && y0 == y1)
			break
		var/e2 = err * 2
		if(e2 > -dy)
			err -= dy
			x0 += sx
		if(e2 < dx)
			err += dx
			y0 += sy
	return out

/proc/efa_has_low_cover_between(turf/from_turf, turf/to_turf)
	if(!from_turf || !to_turf)
		return FALSE
	for(var/turf/T in efa_get_line_turfs(from_turf, to_turf))
		if(T == from_turf || T == to_turf)
			continue
		if(locate(/obj/structure/efa_low_cover) in T)
			return TRUE
	return FALSE

/proc/efa_has_opaque_wall_between(turf/from_turf, turf/to_turf)
	if(!from_turf || !to_turf)
		return TRUE
	for(var/turf/T in efa_get_line_turfs(from_turf, to_turf))
		if(T == from_turf || T == to_turf)
			continue
		if(T.opacity)
			return TRUE
		for(var/atom/A in T)
			if(A.opacity)
				return TRUE
	return FALSE

// Symmetric visibility rule shared by BOTH players and bots regardless of client graphics quality.
/proc/efa_can_see_target(atom/viewer, atom/target, viewer_dir, fog_visibility_range = EFA_VISIBILITY_CLEAR, viewer_prone = FALSE, is_dark = FALSE)
	var/turf/vt = get_turf(viewer)
	var/turf/tt = get_turf(target)
	if(!vt || !tt || vt.z != tt.z)
		return FALSE

	var/dist = get_dist(vt, tt)
	if(dist == 0)
		return TRUE
	if(dist > fog_visibility_range)
		return FALSE

	// Opaque walls/closed doors block everyone.
	if(efa_has_opaque_wall_between(vt, tt))
		return FALSE

	// Prone behind low cover blocks the prone viewer's own sightline over the barricade.
	if(viewer_prone && efa_has_low_cover_between(vt, tt))
		return FALSE

	var/dir_to_target = get_dir(vt, tt)
	if(efa_is_dir_behind(viewer_dir, dir_to_target))
		// Answer #31: 3 tiles behind in light, 1 tile behind in darkness.
		var/rear_limit = is_dark ? EFA_REAR_PERIPHERY_DARK_TILES : EFA_REAR_PERIPHERY_TILES
		return dist <= rear_limit

	return TRUE

/proc/efa_record_silhouette(observer_key, target_id, turf/seen_turf, now = world.time)
	if(!observer_key || !target_id || !seen_turf)
		return
	var/list/bucket = GLOB.efa_silhouette_memory[observer_key]
	if(!islist(bucket))
		bucket = list()
		GLOB.efa_silhouette_memory[observer_key] = bucket
	bucket["[target_id]"] = list(
		"x" = seen_turf.x,
		"y" = seen_turf.y,
		"z" = seen_turf.z,
		"expires_at" = now + EFA_SILHOUETTE_MEMORY_DS,
	)

/proc/efa_get_remembered_silhouette(observer_key, target_id, now = world.time)
	var/list/bucket = GLOB.efa_silhouette_memory[observer_key]
	if(!islist(bucket))
		return null
	var/list/entry = bucket["[target_id]"]
	if(!islist(entry))
		return null
	if(now > entry["expires_at"])
		bucket -= "[target_id]"
		return null
	return entry

// Gameplay sound propagation: strictly isolated by raid_id, with Z-level attenuation.
// Ambient personal sounds (is_ambient = TRUE) NEVER alert bots!
/proc/efa_emit_sound_event(atom/source, radius, sound_kind, raid_id = 0, is_ambient = FALSE)
	if(is_ambient || !source || radius <= 0)
		return 0

	var/turf/src_turf = get_turf(source)
	if(!src_turf)
		return 0

	var/heard_count = 0
	for(var/datum/efa_scav_brain/scav in GLOB.efa_active_scavs.Copy())
		if(QDELETED(scav) || QDELETED(scav.body) || scav.body.stat == DEAD)
			GLOB.efa_active_scavs -= scav
			continue
		if(scav.raid_id != raid_id)
			continue
		if(scav.body == source)
			continue
		var/turf/st = get_turf(scav.body)
		if(!st)
			continue
		var/z_diff = abs(src_turf.z - st.z)
		if(z_diff > 1)
			continue
		// Steps on an adjacent floor are audible with attenuation (radius - 2).
		var/effective_radius = max(0, radius - (z_diff * 2))
		var/dist = max(abs(src_turf.x - st.x), abs(src_turf.y - st.y))
		if(dist <= effective_radius)
			scav.on_hear_sound(source, src_turf, sound_kind, z_diff)
			heard_count++

	return heard_count

// Low barricade cover for Stage D combat probe (blocks prone sightlines, step-over/cover).
/obj/structure/efa_low_cover
	name = "Низкая баррикада"
	desc = "Низкое укрытие. Лёжа за ним обзор перекрыт, стоя можно смотреть поверх."
	icon = 'icons/obj/structures/barricades.dmi'
	icon_state = "sandbag_0"
	density = TRUE
	anchored = TRUE
	opacity = FALSE
	layer = BELOW_OBJ_LAYER
