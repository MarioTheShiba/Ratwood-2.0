/obj/structure/mineral_door/wood/experimental_property
	keylock = TRUE
	locked = TRUE

	var/property_id = null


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
