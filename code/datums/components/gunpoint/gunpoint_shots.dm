#define GUNPOINT_EXECUTION_DISMEMBERMENT 1000
#define GUNPOINT_EXECUTION_SLEEP (5 MINUTES)
#define GUNPOINT_NONLETHAL_SHOT(shot) (shot.damage_type == STAMINA || initial(shot.stamina) >= initial(shot.damage))
#define GUNPOINT_DART_THREAT "That dart WILL home in on you."

/obj/item/gun/proc/gunpoint_multiplier(datum/gunpoint_tier/tier)
	if(chambered?.pellets > 1)
		return tier.mult_shotgun
	if(weapon_weight >= WEAPON_MEDIUM)
		return tier.mult_two_handed
	return tier.mult_one_handed

/obj/item/gun/ballistic/shotgun/gunpoint_multiplier(datum/gunpoint_tier/tier)
	return tier.mult_shotgun

/obj/item/gun/proc/gunpoint_disable(obj/projectile/shot, mob/living/target, shot_reason)
	if(GUNPOINT_NONLETHAL_SHOT(shot))
		shot.slur = max(shot.slur, 5 SECONDS)
		shot.eyeblur = max(shot.eyeblur, 5 SECONDS)
		shot.stamina += 70
		RegisterSignal(shot, COMSIG_PROJECTILE_SELF_POST_HIT_LIVING, PROC_REF(gunpoint_disorienting_hit))
		return
	RegisterSignal(shot, COMSIG_PROJECTILE_SELF_POST_HIT_LIVING, PROC_REF(gunpoint_crippling_hit))
	shot.def_zone = BODY_ZONE_CHEST
	if(shot.damage_type == BURN || !GUNPOINT_SIDEARM(src))
		return
	switch(shot_reason)
		if(GUNPOINT_REASON_FIRED)
			shot.def_zone = BODY_ZONE_HEAD
		if(GUNPOINT_REASON_FLED)
			shot.def_zone = target.get_random_valid_zone(blacklisted_parts = GLOB.all_body_zones - GLOB.leg_zones, even_weights = TRUE) || BODY_ZONE_CHEST
		else
			shot.def_zone = target.get_random_valid_zone(blacklisted_parts = GLOB.all_body_zones - GLOB.arm_zones, even_weights = TRUE) || BODY_ZONE_CHEST

/obj/item/gun/proc/gunpoint_disorienting_hit(obj/projectile/source, mob/living/hit_mob, def_zone, blocked)
	SIGNAL_HANDLER

	if(blocked >= 100)
		return
	hit_mob.set_confusion_if_lower(5 SECONDS)
	hit_mob.drop_all_held_items()

/obj/item/gun/proc/gunpoint_crippling_hit(obj/projectile/source, mob/living/hit_mob, def_zone, blocked)
	SIGNAL_HANDLER

	if(blocked >= 100)
		return
	var/obj/item/bodypart/crippled_limb = hit_mob.get_bodypart(hit_mob.check_hit_limb_zone_name(def_zone))
	if(isnull(crippled_limb))
		return
	var/crippling_wound = WOUND_PIERCE
	if(source.damage_type == BURN)
		crippling_wound = WOUND_BURN
	crippled_limb.owner.cause_wound_of_type_and_severity(crippling_wound, crippled_limb, WOUND_SEVERITY_CRITICAL, wound_source = source.name)
	if(crippled_limb.body_zone == BODY_ZONE_HEAD)
		hit_mob.visible_message(span_danger("[source] tears through [hit_mob]'s throat!"), span_userdanger("[source] tears through your throat!"))
		crippled_limb.owner.cause_wound_of_type_and_severity(WOUND_SLASH, crippled_limb, WOUND_SEVERITY_CRITICAL, wound_source = source.name)
		hit_mob.apply_status_effect(/datum/status_effect/throat_shot)
		return
	if(!(crippled_limb.body_zone in GLOB.limb_zones))
		return
	ADD_TRAIT(crippled_limb, TRAIT_PARALYSIS, GUNPOINT_TRAIT)
	addtimer(TRAIT_CALLBACK_REMOVE(crippled_limb, TRAIT_PARALYSIS, GUNPOINT_TRAIT), GUNPOINT_CRIPPLE_DURATION)
	if(crippled_limb.body_zone in GLOB.leg_zones)
		hit_mob.Paralyze(2 SECONDS)

/obj/item/gun/ballistic/shotgun/gunpoint_crippling_hit(obj/projectile/source, mob/living/hit_mob, def_zone, blocked)
	. = ..()
	if(blocked >= 100 || hit_mob.throwing)
		return
	hit_mob.throw_at(get_edge_target_turf(hit_mob, angle2dir(source.angle)), GUNPOINT_BLAST_THROW_RANGE, 4, force = MOVE_FORCE_EXTREMELY_STRONG)

/obj/item/gun/proc/gunpoint_lethal_execution(obj/projectile/shot)
	if(shot.damage_type != BURN)
		return
	shot.dismemberment += GUNPOINT_EXECUTION_DISMEMBERMENT
	ADD_TRAIT(shot, TRAIT_EXECUTION_SHOT, REF(src))

/obj/item/gun/ballistic/gunpoint_lethal_execution(obj/projectile/shot)
	if(shot.damage_type != BRUTE)
		return ..()
	shot.dismemberment += GUNPOINT_EXECUTION_DISMEMBERMENT
	ADD_TRAIT(shot, TRAIT_EXECUTION_SHOT, REF(src))

/obj/item/gun/ballistic/shotgun/gunpoint_lethal_execution(obj/projectile/shot)
	. = ..()
	if(HAS_TRAIT(shot, TRAIT_EXECUTION_SHOT))
		ADD_TRAIT(shot, TRAIT_EXECUTION_BLAST, REF(src))

/obj/projectile/proc/gunpoint_execute(obj/item/gun/weapon, mob/living/shooter)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		unconscious = GUNPOINT_EXECUTION_SLEEP
		return
	weapon.gunpoint_lethal_execution(src)

/obj/projectile/bullet/rocket/gunpoint_execute(obj/item/gun/weapon, mob/living/shooter)
	damage = 0
	dismemberment = 0
	wound_bonus = CANT_WOUND
	ADD_TRAIT(src, TRAIT_EXECUTION_ROCKET, REF(weapon))
	if(shooter.mind)
		ADD_TRAIT(shooter.mind, TRAIT_EXECUTION_ROCKET_USED, REF(weapon))

/obj/projectile/proc/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		return list("That shot WILL knock you senseless and make you drop everything.", "If [target.p_they()] make[target.p_s()] a move, your shot will knock [target.p_them()] senseless and make [target.p_them()] drop everything.")
	if(damage_type == BURN)
		return list("That shot WILL burn your chest to the bone.", "If [target.p_they()] make[target.p_s()] a move, your shot will burn [target.p_their()] chest to the bone.")
	if(GUNPOINT_SIDEARM(weapon))
		var/list/limb_threat = GUNPOINT_LIMB_THREAT(target)
		return list(limb_threat[1], "Fire now to pierce [target.p_their()] throat. [limb_threat[2]]")
	return list("That shot WILL ventilate your chest.", "If [target.p_they()] make[target.p_s()] a move, your shot will ventilate [target.p_their()] chest.")

/obj/projectile/bullet/dart/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	return list(GUNPOINT_DART_THREAT, "If [target.p_they()] make[target.p_s()] a move, your dart will home in on [target.p_them()].")

/obj/projectile/proc/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		return list("Lights out", "[shooter] is about to PUT YOU DOWN!", "That shot WILL knock you out cold.")
	return GUNPOINT_EXECUTION_THREAT(shooter)

/obj/projectile/bullet/dart/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return list("Bullseye", "[shooter] has a dart with your name on it!", GUNPOINT_DART_THREAT)

/obj/projectile/bullet/rocket/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return list("Shooting star", "[shooter] is about to SEND YOU FLYING!", "That rocket WILL carry you off and blow you sky-high.")

/obj/item/ammo_casing/proc/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	return loaded_projectile?.gunpoint_dead_to_rights_threat(weapon, target)

/obj/item/ammo_casing/proc/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return loaded_projectile?.gunpoint_execution_threat(weapon, shooter)

/obj/item/ammo_casing/shotgun/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	if(isnull(loaded_projectile) || GUNPOINT_NONLETHAL_SHOT(loaded_projectile))
		return ..()
	return list("That blast WILL tear you open and send you flying.", "If [target.p_they()] make[target.p_s()] a move, your blast will tear [target.p_them()] open and send [target.p_them()] flying.")

/obj/item/ammo_casing/shotgun/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	if(isnull(loaded_projectile) || GUNPOINT_NONLETHAL_SHOT(loaded_projectile))
		return ..()
	return list("Blown away", "[shooter] is about to BLOW YOU APART!", "That blast WILL blow you to pieces.")

/obj/item/ammo_casing/shotgun/dart/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	return loaded_projectile?.gunpoint_dead_to_rights_threat(weapon, target)

/obj/item/ammo_casing/shotgun/dart/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return loaded_projectile?.gunpoint_execution_threat(weapon, shooter)

#undef GUNPOINT_EXECUTION_DISMEMBERMENT
#undef GUNPOINT_EXECUTION_SLEEP
#undef GUNPOINT_NONLETHAL_SHOT
#undef GUNPOINT_DART_THREAT
