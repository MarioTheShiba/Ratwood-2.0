// Household retainers. The contract/hiring system will spawn these at a property's post.
/datum/controller/subsystem/housing
	var/list/retainer_provisions = list()
	var/list/retainer_dialogue_cache = list()
	var/list/retainer_command_aliases

/datum/controller/subsystem/housing/proc/get_retainer_dialogue(dialogue_file, category)
	if(!(dialogue_file in retainer_dialogue_cache))
		var/list/dialogue = list()
		var/raw_text = file2text(dialogue_file)
		var/list/decoded = length(raw_text) ? safe_json_decode(raw_text) : null
		if(islist(decoded))
			for(var/key in decoded)
				var/list/entries = decoded[key]
				if(!islist(entries))
					continue
				var/list/lines = list()
				for(var/line in entries)
					if(istext(line) && length(trim(line)))
						lines |= line
				dialogue[key] = lines
		else
			log_world("EXPERIMENTAL HOUSING: Could not load retainer dialogue '[dialogue_file]'.")
		// Cache failures, too, so a missing file cannot cause disk reads every AI tick.
		retainer_dialogue_cache[dialogue_file] = dialogue
	var/list/cached_dialogue = retainer_dialogue_cache[dialogue_file]
	if(!(category in cached_dialogue))
		cached_dialogue[category] = list()
		log_world("EXPERIMENTAL HOUSING: No '[category]' dialogue in '[dialogue_file]'.")
	return cached_dialogue[category]

// Spoken equivalents are shared by all retainers, regardless of their individual dialogue.
/datum/controller/subsystem/housing/proc/get_retainer_command_category(command)
	if(isnull(retainer_command_aliases))
		retainer_command_aliases = list()
		var/raw = file2text("strings/rt/retainers/commands.json")
		var/list/decoded = length(raw) ? safe_json_decode(raw) : null
		if(!islist(decoded))
			log_world("EXPERIMENTAL HOUSING: Could not load retainer command aliases.")
		else
			for(var/category in decoded)
				var/list/aliases = decoded[category]
				if(!islist(aliases))
					continue
				for(var/alias in aliases)
					var/phrase = experimental_retainer_normalize(alias)
					if(!length(phrase))
						continue
					if(retainer_command_aliases[phrase] && retainer_command_aliases[phrase] != category)
						log_world("EXPERIMENTAL HOUSING: Retainer phrase '[phrase]' belongs to two command categories.")
						continue
					retainer_command_aliases[phrase] = category
	return retainer_command_aliases[experimental_retainer_normalize(command)]

/proc/experimental_retainer_normalize(message)
	if(!istext(message))
		return ""
	var/static/regex/tags = regex(@"<[^>]+>", "g")
	var/static/regex/punctuation = regex(@"[,.;!?:]+", "g")
	var/static/regex/spaces = regex(@"\s+", "g")
	message = strip_html_simple(replacetext(message, tags, ""))
	message = replacetext(message, "’", "'")
	message = replacetext(message, "&#39;", "'")
	message = replacetext(message, "&#x27;", "'")
	message = replacetext(message, "&apos;", "'")
	message = replacetext(message, "&rsquo;", "'")
	message = replacetext(message, "&nbsp;", " ")
	message = replacetext(message, punctuation, " ")
	return lowertext(trim(replacetext(message, spaces, " ")))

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
	var/retainer_contract_id
	var/list/retainer_provision_coords
	var/list/retainer_bed_coords
	var/list/retainer_kit
	var/list/retainer_appearance
	var/list/retainer_issued_equipment = list()
	var/retainer_outfit_ready = FALSE
	var/retainer_dismiss_until = 0
	var/turf/retainer_post
	var/list/retainer_post_coords
	var/retainer_holder
	var/retainer_owner_strikes = 0
	var/retainer_owner_strike_limit = 3
	var/retainer_owner_apologies = 0
	var/retainer_owner_apology_limit = 2
	var/retainer_owner_last_attack = 0
	var/next_retainer_owner_strike = 0
	// ckey -> character name; permission belongs to the introduced character, not their account alone.
	var/list/retainer_guests = list()
	var/retainer_name
	var/next_retainer_order = 0
	var/next_retainer_reply = 0
	var/retainer_watch_entry = FALSE
	var/mob/living/carbon/human/retainer_warned
	var/retainer_warned_at = 0
	var/retainer_dormant_since
	var/retainer_last_rest_check
	var/retainer_fatigue = 0
	var/retainer_rest_until = 0
	var/obj/structure/bed/retainer_rest_bed
	var/turf/retainer_rest_turf
	var/list/retainer_rest_equipment
	var/retainer_recover_until = 0
	var/next_retainer_needs = 0
	var/next_retainer_banter = 0
	var/next_retainer_path = 0
	var/next_retainer_attack = 0
	var/retainer_dialogue_file = "strings/rt/retainers/watchman.json"
	var/list/retainer_last_lines = list()
	var/retainer_ready = FALSE
	var/atom/retainer_errand
	var/list/retainer_benign_users = list()
	var/retainer_defending_self = FALSE
	var/next_retainer_aggro_banter = 0
	var/retainer_errand_until = 0


/mob/living/carbon/human/species/human/northern/household_guard/Initialize(mapload)
	. = ..()
	RegisterSignal(src, COMSIG_MOB_ATTACKED_BY_HAND, PROC_REF(retainer_on_hand_attack))
	retainer_post = get_turf(src)
	if(retainer_post)
		retainer_post_coords = list(retainer_post.x, retainer_post.y, retainer_post.z)
	retainer_last_rest_check = world.time
	next_retainer_banter = world.time + rand(30 SECONDS, 75 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(after_creation)), 1 SECONDS)

/mob/living/carbon/human/species/human/northern/household_guard/after_creation()
	..()
	job = "Household Watchman"
	if(islist(retainer_appearance))
		for(var/field in experimental_retainer_appearance_fields())
			if(istext(retainer_appearance[field]))
				vars[field] = retainer_appearance[field]
	if(!retainer_name && (!real_name || (lowertext(real_name) in list("unknown", "human", "humen", "household watchman", "household guard", "watchman"))))
		retainer_name = dna.species.random_name(gender, TRUE)
	if(retainer_name)
		real_name = retainer_name
		name = retainer_name
		dna.real_name = retainer_name
	ADD_TRAIT(src, TRAIT_MEDIUMARMOR, TRAIT_GENERIC)
	retainer_ready = TRUE
	retainer_sync_holder()
	if(!QDELETED(src))
		queue_icon_update(PENDING_UPDATE_BODY_REDRAW)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_sync_holder()
	if(!SShousing)
		return
	if(retainer_post)
		retainer_post = locate(retainer_post.x, retainer_post.y, retainer_post.z)
	else if(length(retainer_post_coords) == 3)
		retainer_post = locate(retainer_post_coords[1], retainer_post_coords[2], retainer_post_coords[3])
	if(!retainer_post)
		return
	if(!retainer_property_id)
		retainer_property_id = SShousing.get_property_id_at_turf(retainer_post)
		if(retainer_property_id)
			log_world("EXPERIMENTAL HOUSING: Watchman '[real_name]' bound to '[retainer_property_id]' at [AREACOORD(retainer_post)].")
	if(retainer_property_id && !SShousing.is_property_turf(retainer_property_id, retainer_post))
		retainer_property_id = null
	var/datum/experimental_property_record/record = SShousing.get_property_record(retainer_property_id)
	if(retainer_contract_id && (!record || record.holder_id != retainer_holder || !record.retainer_contracts[retainer_contract_id]))
		retainer_ready = FALSE
		SShousing.retire_live_retainer(retainer_contract_id)
		return
	if(record?.holder_id == retainer_holder)
		return
	// An eviction or sale must not leave the former owner's permissions in place.
	retainer_holder = record?.holder_id
	retainer_owner_strikes = 0
	retainer_owner_apologies = 0
	retainer_owner_last_attack = 0
	next_retainer_owner_strike = 0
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

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_valid_target(mob/living/L, self_defense = FALSE)
	if(!L || L == src || QDELETED(L) || L.stat != CONSCIOUS || L.looks_dead() || L.InFullCritical() || !isturf(L.loc) || !isturf(loc) || L.z != z)
		return FALSE
	if(retainer_contains(get_turf(L)) && retainer_contains(get_turf(src)))
		return TRUE
	// An attacker at the fence can still be struck, but the guard may not pursue them off the premises.
	return self_defense && Adjacent(L)

/mob/living/carbon/human/species/human/northern/household_guard/should_target(mob/living/L)
	return L == target && retainer_valid_target(L, retainer_defending_self) && !(L.alpha == 0 && L.rogue_sneaking) && !HAS_TRAIT(src, TRAIT_PACIFISM)

/mob/living/carbon/human/species/human/northern/household_guard/attack_hand(mob/user)
	var/mob/living/carbon/human/H = user
	// The parent human's faction check can treat even a helping hand as an attack.
	if(istype(H) && H.used_intent?.type == INTENT_HELP)
		retainer_benign_users |= H
		. = ..()
		retainer_benign_users -= H
		return
	return ..()

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_on_hand_attack(datum/source, mob/living/carbon/human/attacker, mob/living/carbon/human/victim, datum/martial_art/style)
	SIGNAL_HANDLER
	if(victim != src || !istype(attacker) || attacker == src || !attacker.used_intent)
		return
	if(istype(attacker.used_intent, /datum/intent/unarmed) || (attacker.used_intent.type in list(INTENT_HARM, INTENT_GRAB, INTENT_DISARM)))
		// Native attack_hand only retaliates against hostile factions. A punch from an ally still counts.
		INVOKE_ASYNC(src, PROC_REF(retaliate), attacker)

/mob/living/carbon/human/species/human/northern/household_guard/attackby(obj/item/W, mob/user, params)
	var/mob/living/carbon/human/H = user
	if(istype(H) && !H.cmode && H.used_intent.type != INTENT_HARM && (istype(W, /obj/item/reagent_containers/food/snacks) || istype(W, /obj/item/reagent_containers/glass)))
		retainer_benign_users |= H
		. = ..()
		retainer_benign_users -= H
		return
	return ..()

/mob/living/carbon/human/species/human/northern/household_guard/retaliate(mob/living/L, self_defense = TRUE)
	if(L in retainer_benign_users)
		var/mob/living/carbon/human/H = L
		if(istype(H) && (!H.cmode || H.used_intent?.type == INTENT_HELP))
			return
	if(client || !retainer_ready || mode == NPC_AI_OFF || stat == DEAD || !retainer_valid_target(L, self_defense))
		return
	if(!self_defense && !retainer_is_intruder(L))
		return
	if(retainer_rest_until)
		retainer_end_rest()
	retainer_errand = null
	retainer_sync_holder()
	if(QDELETED(src) || !retainer_ready)
		return
	var/is_owner_attack = self_defense && retainer_is_holder(L)
	if(is_owner_attack && !retainer_count_owner_strike())
		return
	var/new_attacker = target != L || mode != NPC_AI_HUNT
	..(L)
	if(target == L)
		retainer_defending_self = self_defense
		cmode = TRUE
		if(new_attacker && self_defense && !is_owner_attack && world.time >= next_retainer_aggro_banter)
			next_retainer_aggro_banter = world.time + 8 SECONDS
			retainer_answer("self_defense")
		handle_ai()

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_is_holder(mob/living/carbon/human/H)
	return istype(H) && H.client?.ckey && H.client.ckey == retainer_holder

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_count_owner_strike()
	retainer_owner_last_attack = world.time
	// Native retaliation and the hand-attack signal can both report the same blow.
	if(world.time < next_retainer_owner_strike)
		return FALSE
	next_retainer_owner_strike = world.time + 0.5 SECONDS
	if(retainer_owner_strikes >= retainer_owner_strike_limit)
		return TRUE
	retainer_owner_strikes++
	if(retainer_owner_strikes >= retainer_owner_strike_limit)
		retainer_answer("owner_strike_final")
		return TRUE
	if(retainer_owner_strikes == retainer_owner_strike_limit - 1)
		retainer_answer("owner_strike_last")
	else
		retainer_answer("owner_strike_first")
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_accept_apology(mob/living/carbon/human/H)
	if(!retainer_owner_strikes)
		retainer_answer("owner_apology_unneeded")
		return
	if(retainer_owner_apologies >= retainer_owner_apology_limit)
		retainer_answer("owner_apology_refused")
		return
	// Words between swings aren't an apology.
	if(world.time < retainer_owner_last_attack + 2 SECONDS)
		retainer_answer("owner_apology_wait")
		return
	retainer_owner_apologies++
	retainer_owner_strikes = max(0, retainer_owner_strikes - 1)
	if(mode == NPC_AI_HUNT && retainer_defending_self && target == H)
		back_to_idle()
	if(retainer_owner_apologies >= retainer_owner_apology_limit)
		retainer_answer("owner_apology_last")
	else
		retainer_answer("owner_apology_accepted")

/mob/living/carbon/human/species/human/northern/household_guard/back_to_idle()
	..()
	retainer_defending_self = FALSE
	wander = FALSE
	cmode = FALSE
	clear_path()

/mob/living/carbon/human/species/human/northern/household_guard/process_ai()
	if(!retainer_ready)
		return
	if(client || mode == NPC_AI_OFF || mode == NPC_AI_SLEEP)
		return TRUE
	retainer_sync_holder()
	if(QDELETED(src) || !retainer_ready || retainer_rest_until)
		return
	retainer_recover_rest_gear()
	if(mode == NPC_AI_HUNT && (!retainer_valid_target(target, retainer_defending_self) || (!retainer_defending_self && !retainer_is_intruder(target))))
		back_to_idle()
	. = ..()
	if(mode == NPC_AI_IDLE)
		cmode = FALSE

/mob/living/carbon/human/species/human/northern/household_guard/handle_combat()
	if(mode == NPC_AI_HUNT)
		if(!should_target(target) || (!retainer_defending_self && !retainer_is_intruder(target)))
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
			retainer_answer("trespass_escalate")
			retaliate(intruder, FALSE)
			return TRUE
		else
			return FALSE
	for(var/mob/living/carbon/human/H in view(6, src))
		if(!retainer_is_intruder(H))
			continue
		face_atom(H)
		if(!retainer_answer("trespass_warn"))
			break
		retainer_warned = H
		retainer_warned_at = world.time
		break
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_is_intruder(mob/living/carbon/human/H)
	// A ghosted or disconnected body can retain a key without an active player.
	if(!istype(H) || !H.client?.ckey || !retainer_valid_target(H) || H.alpha == 0)
		return FALSE
	return H.client.ckey != retainer_holder && !retainer_guest_allowed(H)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_guest_allowed(mob/living/carbon/human/H)
	var/guest_key = H.client?.ckey
	if(!guest_key)
		return FALSE
	var/guest_name = retainer_guests[guest_key]
	return guest_name && cmptext(guest_name, H.real_name)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_speaker_nearby(mob/living/carbon/human/H)
	return H && !QDELETED(H) && H.client && H.z == z && get_dist(src, H) <= 5 && H.stat == CONSCIOUS && !H.incapacitated() && stat == CONSCIOUS && !IsDeadOrIncap() && can_hear() && !client && retainer_ready && mode != NPC_AI_OFF

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_owned_by(mob/living/carbon/human/H)
	retainer_sync_holder()
	return !QDELETED(src) && retainer_speaker_nearby(H) && retainer_is_holder(H)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_normalize(message)
	return experimental_retainer_normalize(message)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_first_name(full_name)
	var/list/words = splittext(retainer_normalize(full_name), " ")
	return length(words) ? words[1] : ""

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_addressed(message)
	var/normalized = retainer_normalize(message)
	var/full_name = retainer_normalize(real_name)
	var/short_name = retainer_first_name(real_name)
	if(!length(full_name))
		return null
	var/static/regex/hail = regex(@"^(?:hey|hi|hello|hail|oi|good day|good morning|greetings) ", "i")
	var/without_hail = replacetext(normalized, hail, "")
	// Full name first, allowing "Gonzalo, hello", "hey Gonzalo" and "how are you, Gonzalo".
	for(var/call_name in list(full_name, short_name))
		if(!length(call_name))
			continue
		for(var/phrase in list(normalized, without_hail))
			if(cmptext(phrase, call_name))
				return ""
			if(cmptext(copytext(phrase, 1, length(call_name) + 2), "[call_name] "))
				return trim(copytext(phrase, length(call_name) + 2))
		var/name_start = length(normalized) - length(call_name)
		if(name_start > 1 && cmptext(copytext(normalized, name_start), " [call_name]"))
			return trim(copytext(normalized, 1, name_start))
	return null

/mob/living/carbon/human/species/human/northern/household_guard/Hear(message, atom/movable/speaker, datum/language/message_language, raw_message, radio_freq, list/spans, message_mode, original_message)
	. = ..()
	if(speaker == src || radio_freq || (message_mode && message_mode != MODE_WHISPER))
		return
	var/mob/living/carbon/human/H = speaker
	if(!istype(H) || !retainer_speaker_nearby(H))
		return
	if(message_mode == MODE_WHISPER && get_dist(src, H) > 1)
		return
	if(message_language && !(has_language(message_language) || check_language_hear(message_language)))
		return
	// Parse what was actually heard, not the pre-treatment message (slurring, unintelligible speech, etc).
	var/command = retainer_addressed(raw_message)
	if(isnull(command))
		return
	// Only recognized commands consume a cooldown, and greetings don't delay an owner's orders.
	// Let the original say finish reaching listeners before we reply.
	addtimer(CALLBACK(src, PROC_REF(retainer_handle_speech), H, command), 3)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_answer(category, subject = null)
	var/list/lines = SShousing.get_retainer_dialogue(retainer_dialogue_file, category)
	if(!length(lines))
		return FALSE
	var/list/choices = lines.Copy()
	if(length(choices) > 1)
		choices -= retainer_last_lines[category]
	var/line = pick(choices)
	retainer_last_lines[category] = line
	if(istext(subject))
		line = replacetext(line, "%name%", subject)
		line = replacetext(line, "%guests%", subject)
	next_retainer_banter = world.time + rand(55 SECONDS, 110 SECONDS)
	say(line)
	return TRUE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_handle_speech(mob/living/carbon/human/H, command)
	if(!SShousing || !retainer_speaker_nearby(H))
		return
	var/static/regex/polite_start = regex(@"^(?:(?:can|could|would|will) you(?: please)? |please )", "i")
	var/static/regex/polite_end = regex(@"(?: please| for me| if you please)$", "i")
	command = retainer_normalize(replacetext(replacetext(command, polite_start, ""), polite_end, ""))
	var/category = length(command) ? SShousing.get_retainer_command_category(command) : "greeting"
	var/guest_name
	if(!category)
		// Orders with a character's name need an anchored pattern instead of a fixed phrase.
		var/static/regex/revoke_guest = regex(@"^(?:bar|ban|deny|forget|remove|revoke access for|stop letting|(?:do not|don't|dont|never|not) (?:allow|let|admit|permit|welcome)) (.+?)(?: (?:in|inside|through|out|away|to enter|from the guest list))?(?: (?:anymore|any more|from now on))?$", "i")
		var/static/regex/revoke_out = regex(@"^(?:keep|turn|send) (.+?) (?:out|away)(?: (?:anymore|any more|from now on))?$", "i")
		var/static/regex/allow_guest = regex(@"^(?:allow|let|admit|permit|welcome|grant entry to|give access to) (.+?)(?: (?:in|inside|through|pass|enter|come in|to enter|to come in|into the house|into the property))?$", "i")
		var/static/regex/add_guest = regex(@"^add (.+?) to (?:the )?guest list$", "i")
		var/static/regex/welcome_guest = regex(@"^(.+?) (?:is welcome|is allowed in|may enter|can come in)$", "i")
		if(revoke_guest.Find(command))
			category = "revoke_guest"
			guest_name = trim(revoke_guest.group[1])
		else if(revoke_out.Find(command))
			category = "revoke_guest"
			guest_name = trim(revoke_out.group[1])
		else if(allow_guest.Find(command))
			category = "allow_guest"
			guest_name = trim(allow_guest.group[1])
		else if(add_guest.Find(command))
			category = "allow_guest"
			guest_name = trim(add_guest.group[1])
		else if(welcome_guest.Find(command))
			category = "allow_guest"
			guest_name = trim(welcome_guest.group[1])
		else
			return

	var/is_owner = retainer_owned_by(H)
	if(QDELETED(src))
		return
	var/is_public = (category in list("greeting", "status", "entry_request"))
	if(is_public || !is_owner)
		if(world.time < next_retainer_reply)
			return
		next_retainer_reply = world.time + 2 SECONDS
	else
		if(world.time < next_retainer_order)
			return
		next_retainer_order = world.time + 1 SECONDS

	switch(category)
		if("greeting")
			retainer_answer("greeting")
			return
		if("status")
			if(hydration <= HYDRATION_LEVEL_THIRSTY)
				retainer_answer("status_thirsty")
			else if(nutrition <= NUTRITION_LEVEL_HUNGRY)
				retainer_answer("status_hungry")
			else if(retainer_fatigue >= 60)
				retainer_answer("status_tired")
			else
				retainer_answer("status_well")
			return
		if("entry_request")
			if(is_owner || retainer_guest_allowed(H) || !retainer_watch_entry)
				retainer_answer("entry_allowed")
			else
				retainer_answer("entry_denied")
			return

	if(!is_owner)
		retainer_answer(category == "apology" ? "apology_other" : "not_owner")
		return

	switch(category)
		if("apology")
			retainer_accept_apology(H)
		if("assign_post", "assign_provisions", "assign_bed")
			retainer_assign_point(H, category)
		if("dismiss")
			if(!retainer_contract_id)
				retainer_answer("not_contracted")
				return
			if(mode == NPC_AI_HUNT)
				retainer_answer("assignment_busy")
				return
			retainer_dismiss_until = world.time + 30 SECONDS
			retainer_answer("dismiss_confirm")
		if("confirm_dismiss")
			if(!retainer_contract_id || !retainer_dismiss_until || world.time > retainer_dismiss_until || mode == NPC_AI_HUNT)
				return
			if(!SShousing.end_retainer_contract(retainer_property_id, retainer_contract_id, "dismissed", FALSE))
				retainer_answer("assignment_failed")
				return
			retainer_contract_id = null
			retainer_answer("dismissed")
			qdel(src)
		if("watch_order")
			if(!retainer_watch_entry && !retainer_save_changes(list("watch" = TRUE)))
				return
			retainer_watch_entry = TRUE
			retainer_answer("watch_order")
		if("stand_down")
			// Orders to stand down must not override a guard defending himself from his employer.
			if(mode == NPC_AI_HUNT && retainer_defending_self && target == H && retainer_owner_strikes >= retainer_owner_strike_limit)
				retainer_answer("owner_stand_down_refused")
				return
			if(retainer_watch_entry && !retainer_save_changes(list("watch" = FALSE)))
				return
			retainer_watch_entry = FALSE
			retainer_warned = null
			if(mode == NPC_AI_HUNT)
				back_to_idle()
			retainer_answer("stand_down")
		if("forget_guests")
			if(length(retainer_guests) && !retainer_save_changes(list("guests" = list())))
				return
			retainer_guests.Cut()
			retainer_warned = null
			retainer_answer("forget_guests")
		if("guest_list")
			var/list/names = list()
			for(var/guest_key in retainer_guests)
				names += retainer_guests[guest_key]
			if(length(names))
				retainer_answer("guest_list", english_list(names))
			else
				retainer_answer("guest_list_empty")
		if("allow_guest")
			if(length(guest_name))
				retainer_allow_guest(guest_name)
		if("revoke_guest")
			if(length(guest_name))
				retainer_revoke_guest(guest_name)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_allow_guest(guest_name)
	var/list/matches = list()
	// An owner can authorize a currently living character by their exact full name before they arrive.
	for(var/mob/living/carbon/human/H in GLOB.player_list)
		if(!H.ckey || H.ckey == retainer_holder || H.stat == DEAD)
			continue
		if(cmptext(retainer_normalize(H.real_name), guest_name))
			matches += H
	// Given names alone are only enough when an unambiguous guest is present for an introduction.
	for(var/mob/living/carbon/human/H in view(6, src))
		if(!H.ckey || H.ckey == retainer_holder || H.stat == DEAD || H.alpha == 0)
			continue
		if(cmptext(retainer_first_name(H.real_name), guest_name))
			matches |= H
	if(length(matches) > 1)
		retainer_answer("guest_ambiguous")
		return
	if(!length(matches))
		retainer_answer("guest_unknown")
		return
	var/mob/living/carbon/human/guest = matches[1]
	var/list/updated_guests = retainer_guests.Copy()
	updated_guests[guest.ckey] = guest.real_name
	if(!retainer_save_changes(list("guests" = updated_guests)))
		return
	retainer_guests = updated_guests
	if(retainer_warned == guest)
		retainer_warned = null
	if(target == guest)
		back_to_idle()
	retainer_answer("guest_allowed", guest.real_name)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_revoke_guest(guest_name)
	var/list/matches = list()
	var/list/first_name_matches = list()
	for(var/guest_key in retainer_guests)
		var/registered_name = retainer_guests[guest_key]
		if(cmptext(retainer_normalize(registered_name), guest_name))
			matches += guest_key
		else if(cmptext(retainer_first_name(registered_name), guest_name))
			first_name_matches += guest_key
	if(!length(matches))
		matches = first_name_matches
	if(length(matches) > 1)
		retainer_answer("guest_ambiguous")
		return
	if(!length(matches))
		retainer_answer("guest_not_listed")
		return
	var/guest_key = matches[1]
	var/registered_name = retainer_guests[guest_key]
	var/list/updated_guests = retainer_guests.Copy()
	updated_guests -= guest_key
	if(!retainer_save_changes(list("guests" = updated_guests)))
		return
	retainer_guests = updated_guests
	retainer_answer("guest_revoked", registered_name)

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_save_changes(list/changes)
	if(SShousing.update_retainer_contract(src, changes))
		return TRUE
	retainer_answer("assignment_failed")
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_assign_point(mob/living/carbon/human/H, category)
	if(mode == NPC_AI_HUNT)
		retainer_answer("assignment_busy")
		return
	var/turf/T = get_turf(H)
	if(!retainer_contains(T))
		retainer_answer("assignment_outside")
		return
	if(category == "assign_bed")
		var/list/beds = list()
		for(var/obj/structure/bed/B in T)
			beds += B
		if(!length(beds))
			for(var/obj/structure/bed/B in range(1, H))
				if(retainer_contains(get_turf(B)))
					beds |= B
		if(length(beds) != 1)
			retainer_answer("assignment_bed_unclear")
			return
		T = get_turf(beds[1])
	else if(!SShousing.retainer_floor(T))
		retainer_answer("assignment_blocked")
		return
	var/list/coords = list(T.x, T.y, T.z)
	switch(category)
		if("assign_post")
			if(!retainer_save_changes(list("post" = coords)))
				return
			retainer_post = T
			retainer_post_coords = coords
			clear_path()
			retainer_answer("post_assigned")
		if("assign_provisions")
			if(!retainer_save_changes(list("provisions" = coords)))
				return
			retainer_provision_coords = coords
			retainer_answer("provisions_assigned")
		if("assign_bed")
			if(!retainer_save_changes(list("bed" = coords)))
				return
			retainer_bed_coords = coords
			retainer_answer("bed_assigned")

/mob/living/carbon/human/species/human/northern/household_guard/death(gibbed, nocutscene = FALSE)
	. = ..()
	if(stat == DEAD && retainer_contract_id)
		SShousing.end_retainer_contract(retainer_property_id, retainer_contract_id, "died", FALSE)
		retainer_contract_id = null
		retainer_ready = FALSE
		retainer_watch_entry = FALSE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_track_issued_kit()
	var/list/kit = experimental_retainer_kit()
	var/list/equipment = get_equipped_items(TRUE) + held_items
	var/list/slots = islist(retainer_kit) ? retainer_kit : kit
	for(var/slot in slots)
		for(var/obj/item/I in equipment)
			if(I.type == kit[slot])
				retainer_issued_equipment[slot] = I
				break

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_current_kit()
	var/list/remaining = list()
	for(var/slot in retainer_issued_equipment)
		var/obj/item/I = retainer_issued_equipment[slot]
		if(!I || QDELETED(I))
			continue
		if(I.loc == src || (retainer_rest_equipment && (I in retainer_rest_equipment) && I.loc == retainer_rest_turf && retainer_contains(retainer_rest_turf) && !I.experimental_can_persist_in_property()))
			remaining += slot
	return remaining

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_current_appearance()
	var/list/appearance = list()
	for(var/field in experimental_retainer_appearance_fields())
		if(istext(vars[field]) && length(vars[field]) <= 120)
			appearance[field] = vars[field]
	return appearance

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
	if(mode == NPC_AI_HUNT && !retainer_valid_target(target, retainer_defending_self))
		back_to_idle()
		return 0
	for(var/turf/T as anything in myPath)
		if(!retainer_contains(T))
			clear_path()
			return 0
	return ..()

/mob/living/carbon/human/species/human/northern/household_guard/Move(NewLoc, direct)
	if(ai_currently_active && !client && retainer_ready)
		var/turf/destination = get_turf(NewLoc)
		if(!retainer_contains(destination))
			return FALSE
		if(isturf(NewLoc) && get_dist(src, destination) == 1 && (mobility_flags & MOBILITY_MOVE) && !IsDeadOrIncap() && !is_move_blocked_by_grab())
			for(var/obj/structure/mineral_door/wood/experimental_property/D in destination)
				if(D.density)
					D.retainer_open_for(src)
	return ..()

// Do not arm ourselves with somebody else's belongings when disarmed.
/mob/living/carbon/human/species/human/northern/household_guard/equip_item(obj/item/I)
	if(!I || QDELETED(I))
		return FALSE
	if(I.loc == src)
		return TRUE
	if(!isturf(I.loc) || !retainer_contains(get_turf(I)) || (get_turf(src) != I.loc && !Adjacent(I)))
		return FALSE
	for(var/slot in retainer_issued_equipment)
		if(retainer_issued_equipment[slot] == I)
			return ..()
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/npc_try_jump(force = FALSE)
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/npc_try_backstep()
	return FALSE

/mob/living/carbon/human/species/human/northern/household_guard/monkey_attack(mob/living/L)
	if(!retainer_valid_target(L, retainer_defending_self) || world.time < next_retainer_attack)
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
	if(!client && retainer_ready && retainer_rest_equipment && !retainer_rest_until)
		retainer_recover_rest_gear()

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
	retainer_recover_until = world.time + 8 SECONDS
	retainer_recover_rest_gear()

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_recover_rest_gear()
	if(!retainer_rest_equipment || retainer_rest_until || IsSleeping() || stat == DEAD)
		return
	var/waiting = FALSE
	var/missing = FALSE
	for(var/i in 1 to length(retainer_rest_equipment))
		var/obj/item/I = retainer_rest_equipment[i]
		if(isnull(I))
			continue
		if(!QDELETED(I) && I.loc == src)
			continue
		if(QDELETED(I) || I.loc != retainer_rest_turf || !retainer_contains(retainer_rest_turf) || !retainer_contains(get_turf(src)) || (get_turf(src) != retainer_rest_turf && !Adjacent(I)))
			missing = TRUE
			continue
		if(!IsDeadOrIncap() && (mobility_flags & MOBILITY_PICKUP) && !I.anchored && put_in_hand(I, i))
			visible_message(span_notice("[src] picks up [I]."))
			continue
		if(world.time < retainer_recover_until)
			waiting = TRUE
		else
			missing = TRUE
	if(waiting)
		return
	retainer_rest_equipment = null
	retainer_rest_turf = null
	retainer_recover_until = 0
	if(missing)
		retainer_answer("rest_gear_missing")

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_bed_free(obj/structure/bed/B)
	if(!B || QDELETED(B) || !retainer_contains(get_turf(B)) || length(B.buckled_mobs))
		return FALSE
	for(var/mob/living/L in get_turf(B))
		if(L != src)
			return FALSE
	return TRUE

/mob/living/carbon/human/species/human/northern/household_guard/proc/retainer_find_bed()
	if(islist(retainer_bed_coords))
		var/turf/assigned_bed = experimental_retainer_turf(retainer_bed_coords)
		if(!retainer_contains(assigned_bed))
			return null
		for(var/obj/structure/bed/B in assigned_bed)
			if(retainer_bed_free(B))
				return B
		return null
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
	if(islist(retainer_provision_coords))
		return T == experimental_retainer_turf(retainer_provision_coords)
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
	if(islist(retainer_provision_coords))
		var/turf/assigned = experimental_retainer_turf(retainer_provision_coords)
		if(!retainer_contains(assigned))
			return null
		spots += assigned
	else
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
		if(get_turf(src) != get_turf(B) || !retainer_bed_free(B))
			return FALSE
		// Buckling or falling asleep can drop the contents of both hands.
		retainer_rest_equipment = held_items.Copy()
		retainer_rest_turf = get_turf(B)
		if(!B.buckle_mob(src))
			retainer_rest_equipment = null
			retainer_rest_turf = null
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
	if(hydration <= HYDRATION_LEVEL_THIRSTY)
		retainer_answer("idle_thirsty")
	else if(nutrition <= NUTRITION_LEVEL_HUNGRY)
		retainer_answer("idle_hungry")
	else if(retainer_fatigue >= 60)
		retainer_answer("idle_tired")
	else
		retainer_answer("idle")

/mob/living/carbon/human/species/human/northern/household_guard/npc_idle()
	cmode = FALSE
	wander = FALSE
	if(retainer_rest_equipment)
		// Give ourselves a chance to stand and collect our kit before leaving the bed.
		return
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
	if(retainer_outfit_ready)
		return
	..()
	if(QDELETED(src))
		return
	retainer_outfit_ready = TRUE
	equipOutfit(new /datum/outfit/job/roguetown/human/species/human/northern/household_guard)
	retainer_track_issued_kit()
	queue_icon_update(PENDING_UPDATE_BODY_REDRAW)

/datum/outfit/job/roguetown/human/species/human/northern/household_guard/pre_equip(mob/living/carbon/human/H)
	var/list/kit = experimental_retainer_kit()
	var/mob/living/carbon/human/species/human/northern/household_guard/G = H
	var/list/slots = istype(G) && islist(G.retainer_kit) ? G.retainer_kit : kit
	for(var/slot in kit)
		vars[slot] = (slot in slots) ? kit[slot] : null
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
