/datum/element/gunpoint_hit
	element_flags = ELEMENT_BESPOKE | ELEMENT_DETACH_ON_HOST_DESTROY
	argument_hash_start_idx = 2
	var/blast

/datum/element/gunpoint_hit/Attach(datum/target, hit_type, blast = FALSE)
	. = ..()
	if(!isprojectile(target))
		return ELEMENT_INCOMPATIBLE
	src.blast = blast
	switch(hit_type)
		if(GUNPOINT_HIT_DISORIENTING)
			RegisterSignal(target, COMSIG_PROJECTILE_SELF_POST_HIT_LIVING, PROC_REF(disorienting_hit))
		if(GUNPOINT_HIT_CRIPPLING)
			RegisterSignal(target, COMSIG_PROJECTILE_SELF_POST_HIT_LIVING, PROC_REF(crippling_hit))
		if(GUNPOINT_HIT_EXECUTION)
			RegisterSignal(target, COMSIG_PROJECTILE_SELF_POST_HIT_LIVING, PROC_REF(execution_hit))

/datum/element/gunpoint_hit/Detach(datum/source)
	. = ..()
	UnregisterSignal(source, COMSIG_PROJECTILE_SELF_POST_HIT_LIVING)

/datum/element/gunpoint_hit/proc/disorienting_hit(obj/projectile/source, mob/living/hit_mob, def_zone, blocked)
	SIGNAL_HANDLER

	if(blocked >= 100)
		return
	hit_mob.set_confusion_if_lower(5 SECONDS)
	hit_mob.drop_all_held_items()

/datum/element/gunpoint_hit/proc/crippling_hit(obj/projectile/source, mob/living/hit_mob, def_zone, blocked)
	SIGNAL_HANDLER

	if(blocked >= 100)
		return
	if(blast && !hit_mob.throwing)
		hit_mob.throw_at(get_edge_target_turf(hit_mob, angle2dir(source.angle)), GUNPOINT_BLAST_THROW_RANGE, 4, force = MOVE_FORCE_EXTREMELY_STRONG)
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

/datum/element/gunpoint_hit/proc/execution_hit(obj/projectile/source, mob/living/hit_mob, def_zone, blocked)
	SIGNAL_HANDLER

	if(blocked >= 100)
		return
	if(blast && source.damage_type == BRUTE && iscarbon(hit_mob) && !HAS_TRAIT(hit_mob, TRAIT_NODISMEMBER))
		hit_mob.spill_organs(no_bodyparts = TRUE)
		hit_mob.spread_bodyparts(violent = TRUE)
		return
	var/obj/item/bodypart/executed_limb = hit_mob.get_bodypart(hit_mob.check_hit_limb_zone_name(def_zone))
	if(!executed_limb?.dismember(source.damage_type) || source.damage_type != BURN)
		return
	hit_mob.visible_message(span_danger("[hit_mob]'s [executed_limb.plaintext_zone] is vaporized!"))
	new /obj/effect/decal/cleanable/ash(get_turf(hit_mob))
	executed_limb.drop_organs()
	qdel(executed_limb)
