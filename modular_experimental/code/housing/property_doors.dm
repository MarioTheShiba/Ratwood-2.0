/obj/structure/mineral_door/wood/experimental_property
	keylock = TRUE
	locked = TRUE

	var/property_id = null
	var/retainer_door_pending = FALSE
	var/retainer_door_relock = FALSE
	var/retainer_door_lockhash


/obj/structure/mineral_door/wood/experimental_property/Initialize(mapload)
	keylock = FALSE
	lockid = null
	lockhash = 0

	. = ..()

	if(bind_property_lock())
		return .

	if(!SShousing.initialized && istext(property_id) && length(property_id))
		SShousing.pending_property_doors += src
	else
		log_mapping("Experimental property door '[property_id]' at [AREACOORD(src)] could not bind its lock.")


/obj/structure/mineral_door/wood/experimental_property/Destroy()
	if(SShousing)
		SShousing.pending_property_doors -= src
		SShousing.registered_property_doors -= src

	return ..()


/obj/structure/mineral_door/wood/experimental_property/proc/bind_property_lock()
	var/property_lockhash = SShousing.get_property_lockhash(property_id)

	if(!property_lockhash)
		return FALSE

	var/datum/experimental_property_record/record = SShousing.get_property_record(property_id)

	lockid = record.lock_id
	lockhash = property_lockhash
	keylock = TRUE
	if(record.tenure_type == EXP_PROPERTY_TENURE_VACANT && !brokenstate && !lockbroken)
		locked = TRUE
	SShousing.registered_property_doors |= src

	return TRUE


/obj/structure/mineral_door/wood/experimental_property/experimental_get_save_vars()
	. = ..()
	. -= list("icon_state", "density", "opacity")
	. |= "property_id"

/datum/controller/subsystem/housing/proc/refresh_property_locks(property_id)
	for(var/obj/structure/mineral_door/wood/experimental_property/door as anything in registered_property_doors.Copy())
		if(QDELETED(door) || door.property_id != property_id)
			continue
		if(!door.bind_property_lock())
			log_world("EXPERIMENTAL HOUSING: Could not rekey a door for '[property_id]'.")
			continue
		// Rekey the lock, not the physical damage. Do not shut a door on a living mob.
		if(door.brokenstate || door.lockbroken)
			continue
		door.locked = TRUE
		if(door.door_opened && !door.isSwitchingStates)
			var/occupied = FALSE
			for(var/mob/living/occupant in get_turf(door))
				occupied = TRUE
				break
			if(!occupied)
				door.force_closed()

/obj/structure/mineral_door/wood/experimental_property/proc/retainer_has_access(mob/living/carbon/human/species/human/northern/household_guard/G)
	if(!istype(G) || QDELETED(G) || G.client || !G.retainer_ready || !G.retainer_holder || G.retainer_property_id != property_id)
		return FALSE
	if(G.handcuffed || G.has_status_effect(/datum/status_effect/debuff/zizo_knock) || !anchored || brokenstate || (locked && (!keylock || lockbroken)))
		return FALSE
	if(!G.retainer_contains(get_turf(src)) || !G.retainer_contains(get_turf(G)))
		return FALSE
	var/datum/experimental_property_record/record = SShousing.get_property_record(property_id)
	return record?.holder_id == G.retainer_holder && lockhash && lockhash == SShousing.get_property_lockhash(property_id)

/obj/structure/mineral_door/wood/experimental_property/CanAStarPass(ID, to_dir, datum/caller)
	if(retainer_has_access(caller))
		return TRUE
	return ..()

/obj/structure/mineral_door/wood/experimental_property/Bumped(atom/movable/AM)
	if(retainer_open_for(AM))
		return
	return ..()

/obj/structure/mineral_door/wood/experimental_property/proc/retainer_open_for(mob/living/carbon/human/species/human/northern/household_guard/G)
	if(!retainer_has_access(G) || G.IsDeadOrIncap() || !(G.mobility_flags & MOBILITY_MOVE) || !Adjacent(G))
		return FALSE
	if(door_opened || isSwitchingStates || !density)
		return FALSE
	if(!retainer_door_pending)
		retainer_door_relock = locked
		retainer_door_lockhash = lockhash
	if(locked)
		lock_toggle(G)
	if(locked)
		return FALSE
	playsound(src, openSound, 100)
	force_open()
	add_forensic_action(G, "opened", routine = TRUE)
	if(!retainer_door_pending)
		retainer_door_pending = TRUE
		addtimer(CALLBACK(src, PROC_REF(retainer_shut_after_passage)), 2 SECONDS)
	return TRUE

/obj/structure/mineral_door/wood/experimental_property/proc/retainer_shut_after_passage()
	if(!retainer_door_pending)
		return
	if(!anchored || brokenstate)
		retainer_door_pending = FALSE
		retainer_door_relock = FALSE
		retainer_door_lockhash = null
		return
	if(retainer_door_lockhash != lockhash)
		retainer_door_relock = FALSE // The lease was rekeyed while we were passing through.
	if(isSwitchingStates)
		addtimer(CALLBACK(src, PROC_REF(retainer_shut_after_passage)), 1 SECONDS)
		return
	if(door_opened)
		for(var/mob/living/L in get_turf(src))
			addtimer(CALLBACK(src, PROC_REF(retainer_shut_after_passage)), 1 SECONDS)
			return
		playsound(src, closeSound, 100)
		force_closed()
	if(retainer_door_relock && !locked && keylock && !lockbroken)
		locked = TRUE
		playsound(src, locksound, 100)
	retainer_door_pending = FALSE
	retainer_door_relock = FALSE
	retainer_door_lockhash = null
