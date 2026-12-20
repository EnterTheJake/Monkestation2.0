#define GUNPOINT_EXECUTION_SLEEP (5 MINUTES)
#define GUNPOINT_NONLETHAL_SHOT(shot) (shot.damage_type == STAMINA || initial(shot.stamina) >= initial(shot.damage))
#define GUNPOINT_DART_THREAT "That dart WILL home in on you."

/datum/component/gunpoint/proc/disable_shot(obj/projectile/shot)
	if(GUNPOINT_NONLETHAL_SHOT(shot))
		shot.slur = max(shot.slur, 5 SECONDS)
		shot.eyeblur = max(shot.eyeblur, 5 SECONDS)
		shot.stamina += 70
		shot.AddElement(/datum/element/gunpoint_hit, GUNPOINT_HIT_DISORIENTING)
		return
	shot.AddElement(/datum/element/gunpoint_hit, GUNPOINT_HIT_CRIPPLING, weapon.gunpoint_blast)
	shot.def_zone = BODY_ZONE_CHEST
	if(shot.damage_type == BURN || !GUNPOINT_SIDEARM(weapon))
		return
	switch(shot_reason)
		if(GUNPOINT_REASON_FIRED)
			shot.def_zone = BODY_ZONE_HEAD
		if(GUNPOINT_REASON_FLED)
			shot.def_zone = target.get_random_valid_zone(blacklisted_parts = GLOB.all_body_zones - GLOB.leg_zones, even_weights = TRUE) || BODY_ZONE_CHEST
		else
			shot.def_zone = target.get_random_valid_zone(blacklisted_parts = GLOB.all_body_zones - GLOB.arm_zones, even_weights = TRUE) || BODY_ZONE_CHEST

/obj/projectile/proc/gunpoint_execute(obj/item/gun/weapon, mob/living/shooter)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		unconscious = GUNPOINT_EXECUTION_SLEEP
		return
	if(damage_type == BRUTE || damage_type == BURN)
		AddElement(/datum/element/gunpoint_hit, GUNPOINT_HIT_EXECUTION, weapon.gunpoint_blast)

/obj/projectile/bullet/rocket/gunpoint_execute(obj/item/gun/weapon, mob/living/shooter)
	damage = 0
	dismemberment = 0
	wound_bonus = CANT_WOUND
	ADD_TRAIT(src, TRAIT_EXECUTION_ROCKET, REF(weapon))
	if(shooter.mind)
		ADD_TRAIT(shooter.mind, TRAIT_EXECUTION_ROCKET_USED, REF(weapon))

/obj/projectile/proc/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		return list("target" = "That shot WILL knock you senseless and make you drop everything.", "shooter" = "If [target.p_they()] make[target.p_s()] a move, your shot will knock [target.p_them()] senseless and make [target.p_them()] drop everything.")
	if(weapon.gunpoint_blast)
		return list("target" = "That blast WILL tear you open and send you flying.", "shooter" = "If [target.p_they()] make[target.p_s()] a move, your blast will tear [target.p_them()] open and send [target.p_them()] flying.")
	if(damage_type == BURN)
		return list("target" = "That shot WILL burn your chest to the bone.", "shooter" = "If [target.p_they()] make[target.p_s()] a move, your shot will burn [target.p_their()] chest to the bone.")
	if(GUNPOINT_SIDEARM(weapon))
		var/list/limb_threat = GUNPOINT_LIMB_THREAT(target)
		return list("target" = limb_threat["target"], "shooter" = "Fire now to pierce [target.p_their()] throat. [limb_threat["shooter"]]")
	return list("target" = "That shot WILL ventilate your chest.", "shooter" = "If [target.p_they()] make[target.p_s()] a move, your shot will ventilate [target.p_their()] chest.")

/obj/projectile/bullet/dart/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	return list("target" = GUNPOINT_DART_THREAT, "shooter" = "If [target.p_they()] make[target.p_s()] a move, your dart will home in on [target.p_them()].")

/obj/projectile/proc/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		return list("stance" = "Lights out", "alert" = "[shooter] is about to PUT YOU DOWN!", "threat" = "That shot WILL knock you out cold.")
	if(weapon.gunpoint_blast)
		return list("stance" = "Blown away", "alert" = "[shooter] is about to BLOW YOU APART!", "threat" = "That blast WILL blow you to pieces.")
	return GUNPOINT_EXECUTION_THREAT(shooter)

/obj/projectile/bullet/dart/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return list("stance" = "Bullseye", "alert" = "[shooter] has a dart with your name on it!", "threat" = GUNPOINT_DART_THREAT)

/obj/projectile/bullet/rocket/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return list("stance" = "Shooting star", "alert" = "[shooter] is about to SEND YOU FLYING!", "threat" = "That rocket WILL carry you off and blow you sky-high.")

#undef GUNPOINT_EXECUTION_SLEEP
#undef GUNPOINT_NONLETHAL_SHOT
#undef GUNPOINT_DART_THREAT
