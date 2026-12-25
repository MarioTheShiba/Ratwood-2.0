#define EXP_HOUSING_TREASURY_PATH "modular_experimental/data/housing/treasury.json"

/datum/fund/housing

/obj/structure/roguemachine/vaultbank/housing
	name = "\improper LAND REGISTRY JAWBANK"
	desc = "The coffers of the Land Registry, charged with keeping the rents and dues of the Crown's holdings."
	alert_jobs = list("Landwarden")
	alert_location = "the Land Registry"
	bash_floor = 500
	lump_payout = 100
	supports_loans = FALSE

/obj/structure/roguemachine/vaultbank/housing/Initialize(mapload)
	. = ..()
	if(SStreasury?.housing_fund)
		update_icon()

/obj/structure/roguemachine/vaultbank/housing/disburse(mob/living/carbon/human/user, list/params)
	. = ..()
	update_icon()

/obj/structure/roguemachine/vaultbank/housing/get_fund_id()
	return "housing"

/obj/structure/roguemachine/vaultbank/housing/get_faction_label()
	return "the Land Registry"

/obj/structure/roguemachine/vaultbank/housing/can_issue_loan(mob/user)
	return FALSE

/obj/structure/roguemachine/vaultbank/housing/can_withdraw(mob/user, amount)
	return experimental_housing_document_official(user)

/obj/structure/roguemachine/vaultbank/housing/get_authority_label()
	return "the Landwarden"

/obj/structure/roguemachine/vaultbank/housing/enforce_placement()
	return

/datum/controller/subsystem/treasury/proc/read_housing_fund_balance(path)
	if(!fexists(path))
		return null
	var/list/data = safe_json_decode(file2text(path))
	if(!islist(data) || data["version"] != 1)
		return null
	var/balance = data["balance"]
	if(!isnum(balance) || balance < 0 || balance != round(balance))
		return null
	return balance

/datum/controller/subsystem/treasury/proc/load_housing_fund()
	var/path = EXP_HOUSING_TREASURY_PATH
	var/backup_path = "[path].backup.tmp"
	var/balance = read_housing_fund_balance(path)
	if(isnull(balance))
		if(!fexists(path) && !fexists(backup_path))
			return new /datum/fund/housing("Land Registry", null, 0, CURRENCY_MAMMON)
		balance = read_housing_fund_balance(backup_path)
		if(isnull(balance))
			log_world("EXPERIMENTAL HOUSING: Could not read the housing treasury. The Jawbank will remain unbound.")
			return null
		if(fexists(path) && !fdel(path))
			return null
		if(!fcopy(backup_path, path))
			return null
		var/restored = read_housing_fund_balance(path)
		if(isnull(restored) || restored != balance)
			log_world("EXPERIMENTAL HOUSING: Could not restore the housing treasury backup.")
			return null
	if(fexists(backup_path))
		fdel(backup_path)
	return new /datum/fund/housing("Land Registry", null, balance, CURRENCY_MAMMON)

// The fund survives restarts. Store the new balance before releasing or consuming any coins.
/datum/controller/subsystem/treasury/proc/persist_housing_fund_balance(balance)
	if(!isnum(balance) || balance < 0 || balance != round(balance))
		return FALSE
	var/path = EXP_HOUSING_TREASURY_PATH
	var/temp_path = "[path].tmp"
	var/backup_path = "[path].backup.tmp"
	if(fexists(temp_path) && !fdel(temp_path))
		return FALSE
	if(!text2file(json_encode(list("version" = 1, "balance" = balance)), temp_path))
		return FALSE
	var/staged_balance = read_housing_fund_balance(temp_path)
	if(isnull(staged_balance) || staged_balance != balance)
		fdel(temp_path)
		return FALSE
	if(fexists(path))
		if(fexists(backup_path) && !fdel(backup_path))
			fdel(temp_path)
			return FALSE
		if(!fcopy(path, backup_path) || !fdel(path))
			fdel(temp_path)
			return FALSE
	var/copied = fcopy(temp_path, path)
	var/saved_balance = read_housing_fund_balance(path)
	if(!copied || isnull(saved_balance) || saved_balance != balance)
		if(fexists(path))
			fdel(path)
		if(fexists(backup_path))
			fcopy(backup_path, path)
		fdel(temp_path)
		log_world("EXPERIMENTAL HOUSING: Failed to save housing treasury.")
		return FALSE
	fdel(temp_path)
	if(fexists(backup_path))
		fdel(backup_path)
	return TRUE

#undef EXP_HOUSING_TREASURY_PATH
