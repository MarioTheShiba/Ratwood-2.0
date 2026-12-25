/datum/controller/subsystem/housing
	var/rent_round_closed = FALSE

/datum/experimental_property_record/proc/has_rent_account()
	return tenure_type == EXP_PROPERTY_TENURE_RENTED && holder_id && active_lease_id && rent_amount > 0 && rent_interval_rounds > 0

/datum/controller/subsystem/housing/proc/get_property_rent_status(datum/experimental_property_record/record)
	if(!record?.has_rent_account() || !SStreasury?.housing_fund)
		return null
	var/paid = SStreasury.get_housing_rent_paid(record.active_lease_id)
	var/assessed = floor(record.rent_rounds_elapsed / record.rent_interval_rounds) * record.rent_amount
	var/due = max(0, assessed - paid)
	var/paid_periods = floor(paid / record.rent_amount)
	var/delinquency = due ? max(1, record.rent_rounds_elapsed - ((paid_periods + 1) * record.rent_interval_rounds) + 1) : 0
	return list(
		"paid" = paid,
		"assessed" = assessed,
		"due" = due,
		"credit" = max(0, paid - assessed),
		"next_in" = record.rent_interval_rounds - (record.rent_rounds_elapsed % record.rent_interval_rounds),
		"payable" = max(0, assessed + record.rent_amount - paid),
		"delinquent_rounds" = delinquency
	)

/datum/controller/subsystem/housing/proc/can_pay_property_rent(datum/experimental_property_record/record, mob/living/user)
	if(!record?.has_rent_account() || !ishuman(user) || !user.client)
		return FALSE
	return experimental_housing_document_official(user) || record.holder_id == user.ckey

/datum/controller/subsystem/housing/proc/get_payable_rent_properties(mob/living/user, holder_only = FALSE)
	var/list/results = list()
	for(var/property_id in property_records)
		var/datum/experimental_property_record/record = property_records[property_id]
		if(can_pay_property_rent(record, user) && (!holder_only || record.holder_id == user.ckey))
			results += property_id
	return results

// Pay a lease at the registry or Jawbank. A general deposit never counts towards rent.
/datum/controller/subsystem/housing/proc/accept_rent_coins(obj/structure/roguemachine/machine, obj/item/roguecoin/coin, mob/living/user, holder_only = FALSE)
	if(!ishuman(user) || !user.client || QDELETED(machine) || QDELETED(coin) || !user.canUseTopic(machine, BE_CLOSE) || !user.is_holding(coin))
		return FALSE
	if(SSticker.current_state != GAME_STATE_PLAYING)
		return FALSE
	if(!istype(coin) || istype(coin, /obj/item/roguecoin/gilbranze) || istype(coin, /obj/item/roguecoin/inqcoin))
		to_chat(user, span_warning("The registry does not accept that coinage."))
		return FALSE
	var/amount = coin.get_real_price()
	if(!isnum(amount) || amount <= 0 || amount != round(amount))
		return FALSE
	var/obj/structure/roguemachine/vaultbank/housing/bank = SStreasury.find_jawbank_for_fund_id("housing")
	if(!bank || !bank.get_linked_fund())
		to_chat(user, span_warning("The registry's Jawbank is unavailable."))
		return FALSE
	var/list/properties = get_payable_rent_properties(user, holder_only)
	if(!length(properties))
		to_chat(user, span_warning("I have no tenancy to pay for."))
		return FALSE
	var/list/lease_ids = list()
	for(var/eligible_id in properties)
		var/datum/experimental_property_record/eligible = get_property_record(eligible_id)
		lease_ids[eligible_id] = eligible.active_lease_id
	var/property_id = input(user, "Apply [amount] mammons to which tenancy?", "Pay rent") as null|anything in properties
	if(!property_id || QDELETED(machine) || QDELETED(coin) || QDELETED(user) || !user.client || !user.canUseTopic(machine, BE_CLOSE) || !user.is_holding(coin) || coin.get_real_price() != amount || SSticker.current_state != GAME_STATE_PLAYING)
		return FALSE
	var/datum/experimental_property_record/record = get_property_record(property_id)
	if(!can_pay_property_rent(record, user) || (holder_only && record.holder_id != user.ckey) || record.active_lease_id != lease_ids[property_id])
		return FALSE
	var/list/status = get_property_rent_status(record)
	bank = SStreasury.find_jawbank_for_fund_id("housing")
	if(!status || !bank || !bank.get_linked_fund())
		to_chat(user, span_warning("The registry's Jawbank is unavailable."))
		return FALSE
	if(amount > status["payable"])
		to_chat(user, span_warning("Only [status["payable"]]m can be paid towards this tenancy presently. Split the coins if necessary."))
		return FALSE
	if(!SStreasury.credit_housing_rent(record.active_lease_id, property_id, amount, user))
		to_chat(user, span_warning("The payment could not be recorded. My coins have not been taken."))
		return FALSE
	qdel(coin)
	bank.update_icon()
	playsound(machine, 'sound/misc/coininsert.ogg', 100, FALSE, -1)
	status = get_property_rent_status(record)
	record.delinquent_rounds = status["delinquent_rounds"]
	user.visible_message(span_notice("[user] pays rent at [machine]."), span_notice("Paid [amount]m towards [property_id]. Arrears: [status["due"]]m. Prepaid: [status["credit"]]m."))
	return TRUE

// Only completed game rounds count. Let the tenant have the full term after signing.
/datum/controller/subsystem/housing/proc/close_rent_round()
	if(rent_round_closed)
		return
	rent_round_closed = TRUE
	if(!SStreasury?.housing_fund || !SStreasury.find_jawbank_for_fund_id("housing"))
		log_world("EXPERIMENTAL HOUSING: Rent clock paused; no housing Jawbank available.")
		return
	var/advanced = 0
	for(var/property_id in property_records)
		CHECK_TICK
		var/datum/experimental_property_record/record = property_records[property_id]
		if(!record?.has_rent_account() || record.lease_started_this_round || is_property_on_leave(property_id))
			continue
		var/old_rounds = record.rent_rounds_elapsed
		var/old_delinquency = record.delinquent_rounds
		record.rent_rounds_elapsed++
		var/list/status = get_property_rent_status(record)
		if(!status)
			record.rent_rounds_elapsed = old_rounds
			continue
		record.delinquent_rounds = status["delinquent_rounds"]
		if(!write_property_record(record))
			record.rent_rounds_elapsed = old_rounds
			record.delinquent_rounds = old_delinquency
			log_world("EXPERIMENTAL HOUSING: Could not advance the rent clock for '[property_id]'.")
			continue
		advanced++
	log_world("EXPERIMENTAL HOUSING: Advanced the rent clock for [advanced] tenancies.")
