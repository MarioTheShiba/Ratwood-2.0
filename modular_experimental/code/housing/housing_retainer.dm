// Household retainers. The contract/hiring system will spawn these at a property's post.
/datum/controller/subsystem/housing
	var/list/retainer_provisions = list()

/obj/effect/landmark/retainer_provisions
	name = "retainer provisions"
	icon = 'modular_experimental/sprites/landmarks.dmi'
	icon_state = "property"

/obj/effect/landmark/retainer_provisions/Initialize(mapload)
	. = ..()
	var/turf/T = get_turf(src)
	if(T)
		SShousing.retainer_provisions |= T
	return INITIALIZE_HINT_QDEL

/mob/living/carbon/human/species/human/northern/household_guard
	mode = NPC_AI_IDLE
	aggressive = FALSE
	faction = list("neutral")
	wander = FALSE
	ambushable = FALSE
	flee_in_pain = FALSE
	smart_combatant = TRUE
	d_intent = INTENT_PARRY
	dodgetime = 3 SECONDS
	possible_rmb_intents = list()
	find_targets_above = FALSE
	maxStepsTick = 3
	var/retainer_tier = 1
	var/retainer_property_id
	var/turf/retainer_post
	var/retainer_holder
	var/list/retainer_guests = list()
	var/retainer_watch_entry = FALSE
	var/mob/living/carbon/human/retainer_warned
	var/retainer_warned_at = 0
	var/retainer_dormant_since
	var/retainer_last_rest_check
	var/retainer_fatigue = 0
	var/retainer_rest_until = 0
	var/obj/structure/bed/retainer_rest_bed
	var/next_retainer_needs = 0
	var/next_retainer_banter = 0
	var/next_retainer_path = 0
	var/next_retainer_attack = 0
	var/retainer_last_banter
	var/retainer_ready = FALSE
	var/atom/retainer_errand
	var/mob/living/carbon/human/retainer_feeder
	var/retainer_errand_until = 0

	var/list/retainer_idle_lines = list(
		"Quiet enough today.",
		"Hope the hearth's still warm.",
		"Another day, another watch.",
		"Could do with a bit of sunshine.",
		"Better a dull watch than a bloody one.",
		"These boots have seen better days.",
		"Wonder what's cooking down at the tavern.",
		"Nothing to report.",
		"Keep your purse close about here."
	)

/mob/living/carbon/human/species/human/northern/household_guard/Initialize(mapload)
	. = ..()
	retainer_post = get_turf(src)
	retainer_last_rest_check = world.time
	next_retainer_banter = world.time + rand(30 SECONDS, 75 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(after_creation)), 1 SECONDS)

/mob/living/carbon/human/species/human/northern/household_guard/after_creation()
	..()
	job = "Household Watchman"
	ADD_TRAIT(src, TRAIT_MEDIUMARMOR, TRAIT_GENERIC)
	retainer_ready = TRUE
	queue_icon_update(PENDING_UPDATE_BODY_REDRAW)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_sync_holder()
	if(!retainer_post)
		return
	if(!retainer_property_id)
		retainer_property_id = SShousing.get_property_id_at_turf(retainer_post)
	if(retainer_property_id && !SShousing.is_property_turf(retainer_property_id, retainer_post))
		retainer_property_id = null
	var/datum/experimental_property_record/record = SShousing.get_property_record(retainer_property_id)
	if(record?.holder_id == retainer_holder)
		return
	// An eviction or sale must not leave the former owner's permissions in place.
	retainer_holder = record?.holder_id
	retainer_guests.Cut()
	retainer_watch_entry = FALSE
	retainer_warned = null
	if(mode == NPC_AI_HUNT)
		back_to_idle()

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_contains(turf/T)
	if(!T || !retainer_post || T.z != retainer_post.z)
		return FALSE
	if(retainer_property_id)
		return SShousing.is_property_turf(retainer_property_id, T)
	// Unbound, admin-spawned test NPCs can defend themselves near their post.
	return get_dist(retainer_post, T) <= 3

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_valid_target(mob/living/L)
	return L && L != src && !QDELETED(L) && L.stat == CONSCIOUS && !L.looks_dead() && !L.InFullCritical() && retainer_contains(get_turf(L)) && retainer_contains(get_turf(src))

/mob/living/carbon/human/species/human/northern/household_guard/should_target(mob/living/L)
	return L == target && retainer_valid_target(L) && !(L.alpha == 0 && L.rogue_sneaking) && !HAS_TRAIT(src, TRAIT_PACIFISM)

/mob/living/carbon/human/species/human/northern/household_guard/attackby(obj/item/W, mob/user, params)
	var/mob/living/carbon/human/H = user
	if(istype(H) && !H.cmode && H.used_intent.type != INTENT_HARM && (istype(W, /obj/item/reagent_containers/food/snacks) || istype(W, /obj/item/reagent_containers/glass)))
		retainer_feeder = H
		. = ..()
		retainer_feeder = null
		return
	return ..()

/mob/living/carbon/human/species/human/northern/household_guard/retaliate(mob/living/L)
	if(retainer_feeder && L == retainer_feeder && !retainer_feeder.cmode)
		return
	if(client || !retainer_ready || !retainer_valid_target(L))
		return
	if(retainer_rest_until)
		retainer_end_rest()
	retainer_errand = null
	..()
	if(target == L)
		handle_ai()

/mob/living/carbon/human/species/human/northern/household_guard/back_to_idle()
	..()
	wander = FALSE
	cmode = FALSE
	clear_path()

/mob/living/carbon/human/species/human/northern/household_guard/process_ai()
	if(!retainer_ready)
		return
	if(client || mode == NPC_AI_OFF || mode == NPC_AI_SLEEP)
		return TRUE
	retainer_sync_holder()
	if(retainer_rest_until)
		return
	if(mode == NPC_AI_HUNT && !retainer_valid_target(target))
		back_to_idle()
	. = ..()
	if(mode == NPC_AI_IDLE)
		cmode = FALSE

/mob/living/carbon/human/species/human/northern/household_guard/handle_combat()
	if(mode == NPC_AI_HUNT)
		if(!should_target(target))
			back_to_idle()
			return TRUE
		return ..()
	// No default faction-wide aggression. A guard only watches the leased premises.
	if(mode != NPC_AI_IDLE || !retainer_watch_entry || !retainer_holder || !retainer_property_id)
		return FALSE
	if(world.time < next_seek)
		return FALSE
	next_seek = world.time + 3 SECONDS
	if(retainer_warned)
		if(!(retainer_warned in view(6, src)) || !retainer_is_intruder(retainer_warned))
			retainer_warned = null
		else if(world.time >= retainer_warned_at + 15 SECONDS)
			var/mob/living/carbon/human/intruder = retainer_warned
			retainer_warned = null
			say("I told you to leave!")
			retaliate(intruder)
			return TRUE
		else
			return FALSE
	for(var/mob/living/carbon/human/H in view(6, src))
		if(!retainer_is_intruder(H))
			continue
		retainer_warned = H
		retainer_warned_at = world.time
		face_atom(H)
		say(pick("Private grounds. Off with you.", "Hold there. You have no leave to be here.", "You aren't expected. Best be on your way."))
		next_retainer_banter = world.time + 60 SECONDS
		break
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_is_intruder(mob/living/carbon/human/H)
	if(!retainer_valid_target(H) || !H.ckey || H.alpha == 0)
		return FALSE
	return H.ckey != retainer_holder && !(H.ckey in retainer_guests)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_owned_by(mob/user)
	retainer_sync_holder()
	return user?.ckey && user.ckey == retainer_holder && Adjacent(user) && !user.incapacitated() && stat == CONSCIOUS && !client && retainer_ready

/mob/living/carbon/human/species/human/northern/household_guard/verb/retainer_orders()
	set name = "Give watchman orders"
	set category = "Object"
	set src in oview(1)

	var/mob/living/carbon/human/owner = usr
	if(!istype(owner) || !retainer_owned_by(owner))
		return
	var/order = input(owner, "What should the watchman do?", "Watchman's orders") as null|anything in list("Watch for intruders", "Stand down", "Allow a guest", "Forget guests")
	if(!order || !retainer_owned_by(owner))
		return
	switch(order)
		if("Watch for intruders")
			retainer_watch_entry = TRUE
			say("Aye. Nobody gets in without your leave.")
		if("Stand down")
			retainer_watch_entry = FALSE
			retainer_warned = null
			if(mode == NPC_AI_HUNT)
				back_to_idle()
			say("As you wish.")
		if("Allow a guest")
			var/list/guests = list()
			for(var/mob/living/carbon/human/H in view(5, owner))
				if(H.ckey && H.ckey != retainer_holder && H.stat == CONSCIOUS)
					guests += H
			if(!length(guests))
				to_chat(owner, span_notice("There's nobody nearby to introduce."))
				return
			var/mob/living/carbon/human/guest = input(owner, "Introduce whom?", "Watchman's orders") as null|anything in guests
			if(!guest?.ckey || !retainer_owned_by(owner) || !(guest in view(5, owner)))
				return
			retainer_guests |= guest.ckey
			if(retainer_warned == guest)
				retainer_warned = null
			if(target == guest)
				back_to_idle()
			say("I'll remember your face, [guest.real_name].")
		if("Forget guests")
			retainer_guests.Cut()
			retainer_warned = null
			say("Understood. No visitors.")

/mob/living/carbon/human/species/human/northern/household_guard/start_pathing_to(new_target)
	if(world.time < next_retainer_path || !retainer_contains(get_turf(new_target)))
		return FALSE
	next_retainer_path = world.time + 3 SECONDS
	. = ..()
	if(.)
		for(var/turf/T as anything in myPath)
			if(!retainer_contains(T))
				clear_path()
				return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/move_along_path()
	if(mode == NPC_AI_HUNT && !retainer_valid_target(target))
		back_to_idle()
		return 0
	for(var/turf/T as anything in myPath)
		if(!retainer_contains(T))
			clear_path()
			return 0
	return ..()

/mob/living/carbon/human/species/human/northern/household_guard/Move(NewLoc, direct)
	if(ai_currently_active && !client && retainer_ready && !retainer_contains(get_turf(NewLoc)))
		return FALSE
	return ..()

/mob/living/carbon/human/species/human/northern/household_guard/npc_try_jump(force = FALSE)
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/npc_try_backstep()
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/monkey_attack(mob/living/L)
	if(!retainer_valid_target(L) || world.time < next_retainer_attack)
		return FALSE
	. = ..()
	if(. && retainer_fatigue >= 80)
		next_retainer_attack = world.time + 2 SECONDS

/mob/living/carbon/human/species/human/northern/household_guard/Life()
	if(!client && retainer_ready && mode != NPC_AI_OFF)
		// Native human Life skips dormant NPCs. Charge normal hunger/thirst on wake, not every sleeping tick.
		if(mode == NPC_AI_SLEEP)
			if(isnull(retainer_dormant_since))
				retainer_dormant_since = world.time
		else if(!isnull(retainer_dormant_since))
			var/missed_ticks = max(0, (world.time - retainer_dormant_since) / max(1, SSmobs.wait))
			adjust_nutrition(-HUNGER_FACTOR * missed_ticks)
			adjust_hydration(-HUNGER_FACTOR * missed_ticks)
			retainer_dormant_since = null
		if(mode != NPC_AI_SLEEP || retainer_rest_until)
			retainer_update_rest()
	. = ..()

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_update_rest()
	var/elapsed = max(0, world.time - retainer_last_rest_check)
	retainer_last_rest_check = world.time
	if(retainer_rest_until)
		if(QDELETED(retainer_rest_bed) || buckled != retainer_rest_bed || !IsSleeping())
			retainer_end_rest()
			return
		// A full minute in bed recovers about half an hour on watch.
		retainer_fatigue = max(0, retainer_fatigue - elapsed / (1 SECONDS))
		energy_add(elapsed / (1 SECONDS) * 5)
		if(world.time >= retainer_rest_until || retainer_fatigue <= 5)
			retainer_end_rest()
		return
	retainer_fatigue = min(100, retainer_fatigue + elapsed / (30 SECONDS))

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_end_rest()
	if(retainer_rest_bed && buckled == retainer_rest_bed)
		retainer_rest_bed.unbuckle_mob(src, force = TRUE)
	retainer_rest_until = 0
	retainer_rest_bed = null
	SetSleeping(0)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_bed_free(obj/structure/bed/B)
	if(!B || QDELETED(B) || !retainer_contains(get_turf(B)) || length(B.buckled_mobs))
		return FALSE
	for(var/mob/living/L in get_turf(B))
		if(L != src)
			return FALSE
	return TRUE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_find_bed()
	var/list/territory = retainer_property_id ? SShousing.get_property_turfs(retainer_property_id) : range(3, retainer_post)
	var/obj/structure/bed/closest
	for(var/turf/T as anything in territory)
		if(!isturf(T) || !retainer_contains(T))
			continue
		for(var/obj/structure/bed/B in T)
			if(retainer_bed_free(B) && (!closest || get_dist(src, B) < get_dist(src, closest)))
				closest = B
	return closest

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_food_valid(obj/item/reagent_containers/food/snacks/F)
	return F?.reagents?.total_volume && F.get_nutrition() > 0 && !(F.eat_effect in list(/datum/status_effect/debuff/rotfood, /datum/status_effect/debuff/burnedfood, /datum/status_effect/debuff/uncookedfood)) && F.canconsume(src, src, TRUE)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_water_valid(obj/item/reagent_containers/glass/G)
	if(!G?.reagents?.total_volume || !G.is_drainable() || !G.canconsume(src, src, TRUE))
		return FALSE
	return G.reagents.get_reagent_amount(/datum/reagent/water) == G.reagents.total_volume

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_provision_spot(turf/T)
	if(!retainer_contains(T))
		return FALSE
	if(T in SShousing.retainer_provisions)
		return TRUE
	if(T != retainer_post)
		return FALSE
	for(var/turf/P as anything in SShousing.retainer_provisions)
		if(retainer_contains(P))
			return FALSE
	return TRUE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_find_provisions(thirsty)
	// Only take loose provisions at the designated spot, never food from pockets or storage.
	var/list/spots = list()
	for(var/turf/T as anything in SShousing.retainer_provisions)
		if(retainer_contains(T))
			spots |= T
	if(!length(spots))
		spots += retainer_post
	for(var/turf/T as anything in spots)
		if(!T || !retainer_contains(T))
			continue
		if(thirsty)
			for(var/obj/item/reagent_containers/glass/G in T)
				if(retainer_water_valid(G))
					return G
		else
			for(var/obj/item/reagent_containers/food/snacks/F in T)
				if(retainer_food_valid(F))
					return F
	return null

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_do_errand()
	if(world.time > retainer_errand_until || !retainer_errand || QDELETED(retainer_errand) || !isturf(retainer_errand.loc) || !retainer_contains(get_turf(retainer_errand)))
		retainer_errand = null
		clear_path()
		return FALSE
	if(!Adjacent(retainer_errand) && get_turf(src) != get_turf(retainer_errand))
		if(!length(myPath))
			if(!start_pathing_to(retainer_errand))
				retainer_errand = null
				clear_path()
				return FALSE
		return TRUE
	clear_path()
	if(istype(retainer_errand, /obj/structure/bed))
		var/obj/structure/bed/B = retainer_errand
		retainer_errand = null
		if(!retainer_bed_free(B))
			return FALSE
		if(get_turf(src) != get_turf(B))
			step_towards(src, B)
		if(get_turf(src) != get_turf(B) || !retainer_bed_free(B) || !B.buckle_mob(src))
			return FALSE
		visible_message(span_notice("[src] lies down for a while."))
		retainer_rest_bed = B
		retainer_rest_until = world.time + 75 SECONDS
		Sleeping(80 SECONDS)
		return TRUE
	if(istype(retainer_errand, /obj/item/reagent_containers/food/snacks))
		var/obj/item/reagent_containers/food/snacks/F = retainer_errand
		retainer_errand = null
		if(retainer_provision_spot(get_turf(F)) && retainer_food_valid(F))
			a_intent = INTENT_HELP
			cmode = FALSE
			F.attack(src, src)
			return TRUE
	if(istype(retainer_errand, /obj/item/reagent_containers/glass))
		var/obj/item/reagent_containers/glass/G = retainer_errand
		retainer_errand = null
		if(retainer_provision_spot(get_turf(G)) && retainer_water_valid(G))
			visible_message(span_notice("[src] takes a drink from [G]."))
			G.reagents.trans_to(src, min(5, G.reagents.total_volume), transfered_by = src, method = INGEST)
			return TRUE
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_banter()
	if(world.time < next_retainer_banter)
		return
	next_retainer_banter = world.time + rand(55 SECONDS, 110 SECONDS)
	var/has_listener = FALSE
	for(var/mob/living/L in hearers(5, src))
		if(L.client)
			has_listener = TRUE
			break
	if(!has_listener)
		return
	var/list/lines = retainer_idle_lines.Copy()
	if(hydration <= HYDRATION_LEVEL_THIRSTY)
		lines = list("My throat's like sand.", "Could I trouble you for a drink?", "Any water left?")
	else if(nutrition <= NUTRITION_LEVEL_HUNGRY)
		lines = list("A bit of bread wouldn't go amiss.", "Haven't had much to eat today.", "Is there anything to eat?")
	else if(retainer_fatigue >= 60)
		lines = list("My feet are killing me.", "Could do with a bed, if there's one spare.", "Even a watchman needs some shut-eye.")
	if(length(lines) > 1)
		lines -= retainer_last_banter
	retainer_last_banter = pick(lines)
	say(retainer_last_banter)

/mob/living/carbon/human/species/human/northern/household_guard/npc_idle()
	cmode = FALSE
	wander = FALSE
	if(retainer_errand)
		if(retainer_do_errand())
			return
	if(world.time >= next_retainer_needs)
		next_retainer_needs = world.time + 15 SECONDS
		retainer_errand_until = world.time + 30 SECONDS
		if(hydration <= HYDRATION_LEVEL_SMALLTHIRST)
			retainer_errand = retainer_find_provisions(TRUE)
		if(!retainer_errand && nutrition <= NUTRITION_LEVEL_HUNGRY + 100)
			retainer_errand = retainer_find_provisions(FALSE)
		if(!retainer_errand && retainer_fatigue >= 60)
			retainer_errand = retainer_find_bed()
		if(retainer_errand && retainer_do_errand())
			return
	if(retainer_post && get_turf(src) != retainer_post && !length(myPath) && (mobility_flags & MOBILITY_MOVE))
		if(Adjacent(retainer_post))
			step_towards(src, retainer_post)
		else
			start_pathing_to(retainer_post)
	retainer_banter()

/mob/living/carbon/human/species/human/northern/household_guard/tier_one
	retainer_tier = 1

/mob/living/carbon/human/species/human/northern/household_guard/tier_one/after_creation()
	..()
	equipOutfit(new /datum/outfit/job/roguetown/human/species/human/northern/household_guard)
	queue_icon_update(PENDING_UPDATE_BODY_REDRAW)

/datum/outfit/job/roguetown/human/species/human/northern/household_guard/pre_equip(mob/living/carbon/human/H)
	shirt = /obj/item/clothing/suit/roguetown/armor/gambeson/light
	pants = /obj/item/clothing/under/roguetown/trou/leather
	head = /obj/item/clothing/head/roguetown/helmet/kettle/iron
	neck = /obj/item/clothing/neck/roguetown/coif
	gloves = /obj/item/clothing/gloves/roguetown/fingerless_leather
	wrists = /obj/item/clothing/wrists/roguetown/bracers/leather
	shoes = /obj/item/clothing/shoes/roguetown/boots/leather
	r_hand = /obj/item/rogueweapon/sword/short/iron
	l_hand = /obj/item/rogueweapon/shield/wood
	H.STASTR = 11
	H.STASPD = 10
	H.STACON = 11
	H.STAWIL = 11
	H.STAPER = 10
	H.STAINT = 10
	H.adjust_skillrank(/datum/skill/combat/swords, 3, TRUE)
	H.adjust_skillrank(/datum/skill/combat/shields, 3, TRUE)
	H.adjust_skillrank(/datum/skill/combat/unarmed, 2, TRUE)
	H.adjust_skillrank(/datum/skill/combat/wrestling, 2, TRUE)
	H.adjust_skillrank(/datum/skill/misc/swimming, 1, TRUE)
	H.adjust_skillrank(/datum/skill/misc/climbing, 1, TRUE)
