GLOBAL_LIST_INIT(gunpoint_tiers, init_subtypes_w_path_keys(/datum/gunpoint_tier, list()))

/datum/gunpoint_tier
	var/name
	var/freezes_target = TRUE
	var/executes = FALSE
	var/flinch_hit_chance
	var/windup
	var/mult_one_handed
	var/mult_two_handed
	var/mult_shotgun

/datum/gunpoint_tier/proc/damage_multiplier(obj/item/gun/weapon)
	if(weapon.gunpoint_blast || weapon.chambered?.pellets > 1)
		return mult_shotgun
	if(weapon.weapon_weight >= WEAPON_MEDIUM)
		return mult_two_handed
	return mult_one_handed

/datum/gunpoint_tier/held_up
	name = "held up"
	freezes_target = FALSE
	flinch_hit_chance = 25
	windup = 2 SECONDS
	mult_one_handed = 2
	mult_two_handed = 1.5
	mult_shotgun = 1.25

/datum/gunpoint_tier/dead_to_rights
	name = "dead to rights"
	flinch_hit_chance = 50
	windup = 1 SECONDS
	mult_one_handed = 3
	mult_two_handed = 2
	mult_shotgun = 1.5

/datum/gunpoint_tier/execution
	name = "execution stance"
	executes = TRUE
	flinch_hit_chance = 75
	windup = 0.5 SECONDS
	mult_one_handed = 5
	mult_two_handed = 5
	mult_shotgun = 1.5
