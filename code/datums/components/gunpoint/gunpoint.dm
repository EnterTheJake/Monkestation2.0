/// If the projectile doesn't have a wound_bonus of CANT_WOUND, we add (this * the stage mult) to their wound_bonus and bare_wound_bonus upon triggering
#define GUNPOINT_BASE_WOUND_BONUS 5
#define GUNPOINT_HELD_UP_GRACE (60 SECONDS)
#define GUNPOINT_HARMLESS_SHOT(shot) (!shot.damage && !shot.stamina)
#define GUNPOINT_MOVE_WARNING "Fight back or walk too far away and you get shot."

/datum/component/gunpoint
	dupe_mode = COMPONENT_DUPE_UNIQUE

	var/mob/living/target
	var/obj/item/gun/weapon

	var/datum/gunpoint_tier/tier
	var/shot_reason = GUNPOINT_REASON_FIRED

	var/point_of_no_return = FALSE
	var/target_dodged = FALSE
	var/disabling_shot = FALSE
	var/empowered_shot_time
	var/empowered_at
	var/target_warning
	var/shooter_warning

// *extremely bad russian accent* no!
/datum/component/gunpoint/Initialize(mob/living/targ, obj/item/gun/wep, datum/gunpoint_tier/holdup_tier)
	if(!isliving(parent))
		return COMPONENT_INCOMPATIBLE

	var/mob/living/shooter = parent
	target = targ
	weapon = wep
	tier = holdup_tier
	empowered_at = world.time + GUNPOINT_FREEZE_DURATION
	RegisterSignals(targ, list(COMSIG_MOB_ATTACK_HAND, COMSIG_MOB_ITEM_ATTACK, COMSIG_MOB_FIRED_GUN, COMSIG_MOB_THROW), PROC_REF(trigger_reaction))
	RegisterSignal(targ, COMSIG_MOVABLE_MOVED, PROC_REF(check_flee))
	RegisterSignal(targ, COMSIG_MOB_EMOTED("surrender"), PROC_REF(on_surrender))

	RegisterSignals(weapon, list(COMSIG_ITEM_DROPPED, COMSIG_ITEM_EQUIPPED), PROC_REF(cancel))

	shooter.visible_message(span_danger("[shooter] aims [weapon] point blank at [target]!"), \
		span_danger("You aim [weapon] point blank at [target]!"), ignored_mobs = target)
	add_memory_in_range(target, 7, /datum/memory/held_at_gunpoint, protagonist = target, deuteragonist = shooter, antagonist = weapon)

	shooter.apply_status_effect(/datum/status_effect/holdup, shooter)
	target.apply_status_effect(/datum/status_effect/grouped/heldup, REF(shooter))
	var/atom/movable/screen/alert/holding_up_alert = shooter.has_status_effect(/datum/status_effect/holdup)?.linked_alert
	var/atom/movable/screen/alert/held_up_alert = target.has_status_effect(/datum/status_effect/grouped/heldup)?.linked_alert

	if(istype(weapon, /obj/item/gun/ballistic/rocketlauncher) && weapon.chambered)
		if(target.stat == CONSCIOUS && IS_NUKE_OP(shooter) && !IS_NUKE_OP(target) && (locate(/obj/item/disk/nuclear) in target.get_contents()) && shooter.client)
			shooter.client.give_award(/datum/award/achievement/misc/rocket_holdup, shooter)

	target.do_alert_animation()
	target.playsound_local(target.loc, 'sound/machines/chime.ogg', 50, TRUE)
	target.add_mood_event("gunpoint", /datum/mood_event/gunpoint)
	START_PROCESSING(SSfastprocess, src)

	if(istype(tier, /datum/gunpoint_tier/held_up))
		var/held_up_warning = "You're too scared to call for help on the radio. [GUNPOINT_MOVE_WARNING]"
		var/holding_up_warning = "[target] is too scared to call for help on the radio. If [target.p_they()] fight[target.p_s()] back or walk[target.p_s()] too far away, you'll shoot."
		to_chat(target, "[span_userdanger("[shooter] is holding you up with [weapon]!")]\n[span_danger("[held_up_warning] You can *surrender.")]")
		to_chat(shooter, span_notice(holding_up_warning))
		held_up_alert?.desc = held_up_warning
		holding_up_alert?.desc = holding_up_warning
		return

	target.apply_status_effect(/datum/status_effect/grouped/gunpoint_cowed, REF(src))
	RegisterSignal(shooter, COMSIG_MOB_SWAP_HANDS, PROC_REF(cancel))
	TIMER_COOLDOWN_START(shooter, COOLDOWN_HOLDUP_FREEZE, GUNPOINT_FREEZE_DURATION)
	target.apply_status_effect(/datum/status_effect/gunpoint_nerve/frozen)
	for(var/obj/item/held_item in target.get_held_items())
		if(target.dropItemToGround(held_item))
			held_item.throw_at(get_ranged_target_turf(target, pick(GLOB.alldirs - get_dir(target, shooter)), 5), 5, 2)

	if(istype(tier, /datum/gunpoint_tier/dead_to_rights))
		disabling_shot = TRUE
		shooter.apply_status_effect(/datum/status_effect/gunpoint_nerve/frozen)
		var/list/threat = weapon.chambered?.gunpoint_dead_to_rights_threat(weapon, target) || GUNPOINT_LIMB_THREAT(target)
		target_warning = "[shooter] has the gun trained right on you. [GUNPOINT_MOVE_WARNING] [threat[1]]"
		shooter_warning = "You have [target] in your sights. [threat[2]]"
		to_chat(target, "[span_userdanger(span_big("[shooter] has you DEAD TO RIGHTS!"))]\n[span_danger("You freeze up and drop everything, too scared to call for help on the radio.")]")
		to_chat(shooter, span_nicegreen("[target] freezes up and drops everything."))
		return

	target.set_jitter_if_lower(20 SECONDS)
	target.set_slurring_if_lower(20 SECONDS)
	var/list/stance = weapon.chambered?.gunpoint_execution_threat(weapon, shooter) || GUNPOINT_EXECUTION_THREAT(shooter)
	target_warning = "[stance[1]]! [GUNPOINT_MOVE_WARNING] [stance[3]]"
	shooter_warning = "[stance[1]]! [target] is at your mercy."
	to_chat(target, "[span_reallybig(span_stargazer_big(stance[2]))]\n[span_userdanger("You panic and drop everything!")]")
	to_chat(shooter, span_boldnicegreen("[stance[1]]! [target] panics and drops everything."))

/datum/component/gunpoint/Destroy(force)
	var/mob/living/shooter = parent
	STOP_PROCESSING(SSfastprocess, src)
	shooter.remove_status_effect(/datum/status_effect/gunpoint_nerve/frozen)
	target.remove_status_effect(/datum/status_effect/gunpoint_nerve/frozen)
	target.remove_status_effect(/datum/status_effect/grouped/gunpoint_cowed, REF(src))
	shooter.remove_status_effect(/datum/status_effect/holdup)
	target.remove_status_effect(/datum/status_effect/grouped/heldup, REF(shooter))
	target.clear_mood_event("gunpoint")
	if(!istype(tier, /datum/gunpoint_tier/held_up) && target.stat != DEAD)
		TIMER_COOLDOWN_START(target, COOLDOWN_HELD_UP_GRACE, GUNPOINT_HELD_UP_GRACE)
		to_chat(target, span_notice("Your nerves are on high alert. You won't freeze up at gunpoint again for a while."))
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(to_chat), target, span_notice("Your nerves have settled. You could freeze up at gunpoint again.")), GUNPOINT_HELD_UP_GRACE)
	return ..()

/datum/component/gunpoint/RegisterWithParent()
	RegisterSignal(parent, COMSIG_MOVABLE_MOVED, PROC_REF(check_deescalate))
	RegisterSignal(parent, COMSIG_MOB_APPLY_DAMAGE, PROC_REF(flinch))
	RegisterSignal(parent, COMSIG_ATOM_HITBY, PROC_REF(flinch_shot))
	RegisterSignal(parent, COMSIG_MOB_ATTACK_HAND, PROC_REF(check_shove))
	RegisterSignal(parent, COMSIG_MOB_UPDATE_SIGHT, PROC_REF(check_deescalate))
	RegisterSignal(parent, COMSIG_PROJECTILE_FIRER_BEFORE_FIRE, PROC_REF(guide_shot))
	RegisterSignals(parent, list(COMSIG_LIVING_START_PULL, COMSIG_MOVABLE_BUMP), PROC_REF(check_bump))

/datum/component/gunpoint/UnregisterFromParent()
	UnregisterSignal(parent, list(COMSIG_MOVABLE_MOVED, COMSIG_MOB_APPLY_DAMAGE, COMSIG_ATOM_HITBY, COMSIG_MOB_UPDATE_SIGHT, COMSIG_MOB_ATTACK_HAND, COMSIG_LIVING_START_PULL, COMSIG_MOVABLE_BUMP, COMSIG_MOB_SWAP_HANDS, COMSIG_PROJECTILE_FIRER_BEFORE_FIRE))

///If the shooter bumps the target, cancel the holdup to avoid cheesing and forcing the charged shot
/datum/component/gunpoint/proc/check_bump(atom/B, atom/A)
	SIGNAL_HANDLER

	if(A != target)
		return
	var/mob/living/shooter = parent
	shooter.visible_message(span_danger("[shooter] bumps into [target] and fumbles [shooter.p_their()] aim!"), \
		span_danger("You bump into [target] and fumble your aim!"), ignored_mobs = target)
	to_chat(target, span_userdanger("[shooter] bumps into you and fumbles [shooter.p_their()] aim!"))
	qdel(src)

///If the shooter shoves or grabs the target, cancel the holdup to avoid cheesing and forcing the charged shot
/datum/component/gunpoint/proc/check_shove(mob/living/carbon/shooter, mob/shooter_again, mob/living/T, datum/martial_art/attacker_style, modifiers)
	SIGNAL_HANDLER

	if(T != target || (shooter.istate & ISTATE_SECONDARY))
		return
	shooter.visible_message(span_danger("[shooter] bumps into [target] and fumbles [shooter.p_their()] aim!"), \
		span_danger("You bump into [target] and fumble your aim!"), ignored_mobs = target)
	to_chat(target, span_userdanger("[shooter] bumps into you and fumbles [shooter.p_their()] aim!"))
	qdel(src)

///Cancel the holdup if the shooter moves out of sight or out of range of the target
/datum/component/gunpoint/proc/check_deescalate()
	SIGNAL_HANDLER

	if(!can_see(parent, target, GUNPOINT_HELD_UP_STRAY_RANGE))
		cancel()
		return TRUE

/datum/component/gunpoint/proc/check_flee()
	SIGNAL_HANDLER

	if(!can_see(parent, target, GUNPOINT_HELD_UP_STRAY_RANGE))
		INVOKE_ASYNC(src, PROC_REF(async_trigger_reaction), GUNPOINT_REASON_FLED)

/datum/component/gunpoint/proc/on_surrender()
	SIGNAL_HANDLER

	if(!target.has_status_effect(/datum/status_effect/gunpoint_nerve/surrendered))
		log_combat(target, parent, "surrendered to")
	target.apply_status_effect(/datum/status_effect/gunpoint_nerve/surrendered)

/datum/component/gunpoint/process(seconds_per_tick)
	var/mob/living/shooter = parent
	if(point_of_no_return)
		return
	if(shooter.IsKnockdown() || shooter.has_status_effect(/datum/status_effect/staggered))
		cancel()
		return
	if(target_warning && !target.has_status_effect(/datum/status_effect/gunpoint_nerve/frozen))
		to_chat(target, span_userdanger("[target_warning] Comply or *surrender."))
		to_chat(shooter, span_notice(shooter_warning))
		var/datum/status_effect/held_up = target.has_status_effect(/datum/status_effect/grouped/heldup)
		var/datum/status_effect/holding_up = shooter.has_status_effect(/datum/status_effect/holdup)
		held_up?.linked_alert?.desc = target_warning
		holding_up?.linked_alert?.desc = shooter_warning
		target_warning = null
	check_deescalate()

///Bang bang, we're firing a charged shot off
/datum/component/gunpoint/proc/trigger_reaction()
	SIGNAL_HANDLER
	INVOKE_ASYNC(src, PROC_REF(async_trigger_reaction), GUNPOINT_REASON_FOUGHT)

/datum/component/gunpoint/proc/async_trigger_reaction(reason)
	var/mob/living/shooter = parent
	shooter.remove_status_effect(/datum/status_effect/holdup) // try doing these before the trigger gets pulled since the target (or shooter even) may not exist after pulling the trigger, dig?
	target.remove_status_effect(/datum/status_effect/grouped/heldup, REF(shooter))
	target.clear_mood_event("gunpoint")

	if(point_of_no_return)
		return
	shot_reason = reason
	weapon.fire_gun(target, shooter)
	if(!point_of_no_return)
		qdel(src)

///Shooter canceled their shot, either by dropping/equipping their weapon, leaving sight/range, or clicking on the alert
/datum/component/gunpoint/proc/cancel()
	SIGNAL_HANDLER

	var/mob/living/shooter = parent
	shooter.visible_message(span_danger("[shooter] breaks [shooter.p_their()] aim on [target]!"), \
		span_danger("You are no longer aiming [weapon] at [target]."), ignored_mobs = target)
	to_chat(target, span_userdanger("[shooter] breaks [shooter.p_their()] aim on you!"))
	qdel(src)

/datum/component/gunpoint/proc/flinch(mob/living/source, damage_amount, damagetype, def_zone, blocked, wound_bonus, bare_wound_bonus, sharpness, attack_direction, attacking_item)
	SIGNAL_HANDLER

	if(attack_direction)
		flinch_shot()

/datum/component/gunpoint/proc/flinch_shot()
	SIGNAL_HANDLER

	if(point_of_no_return)
		return
	var/mob/living/shooter = parent
	shooter.visible_message(span_danger("[shooter] flinches!"), span_danger("You flinch!"))
	if(!prob(tier.flinch_hit_chance))
		target_dodged = TRUE
		target.visible_message(span_danger("[target] ducks out of the way!"), span_userdanger("You duck out of the way!"))
	INVOKE_ASYNC(src, PROC_REF(async_trigger_reaction), GUNPOINT_REASON_FLINCHED)

/datum/component/gunpoint/proc/guide_shot(mob/living/source, obj/projectile/shot, atom/fired_from, atom/original)
	SIGNAL_HANDLER

	if(fired_from != weapon || original != target)
		return
	if(!point_of_no_return)
		point_of_no_return = TRUE
		log_combat(source, target, "fired on", weapon, "(hold-up shot, [tier.name], [shot_reason])")
		QDEL_IN(src, weapon.fire_delay * (weapon.burst_size - 1))
	shot.speed *= 2
	if(target_dodged)
		shot.impacted[WEAKREF(target)] = TRUE
		return
	shot.original = target
	shot.homing_turn_speed = 360
	shot.set_homing_target(target)
	if(istype(shot, /obj/projectile/bullet/dart) || GUNPOINT_HARMLESS_SHOT(shot))
		return
	if(isnull(empowered_shot_time))
		empowered_shot_time = world.time
	else if(empowered_shot_time != world.time)
		return
	if(world.time < empowered_at && (istype(tier, /datum/gunpoint_tier/held_up) || target.has_status_effect(/datum/status_effect/gunpoint_nerve/frozen)))
		return
	var/damage_mult = weapon.gunpoint_multiplier(tier)
	shot.damage *= damage_mult
	shot.stamina *= damage_mult
	if(shot.wound_bonus != CANT_WOUND)
		shot.wound_bonus += damage_mult * GUNPOINT_BASE_WOUND_BONUS
		shot.bare_wound_bonus += damage_mult * GUNPOINT_BASE_WOUND_BONUS
	if(istype(tier, /datum/gunpoint_tier/execution))
		shot.def_zone = BODY_ZONE_HEAD
		shot.accuracy_falloff = 0
		shot.armour_penetration = 100
		shot.gunpoint_execute(weapon, source)
		return
	if(!disabling_shot)
		return
	disabling_shot = FALSE
	shot.accuracy_falloff = 0
	weapon.gunpoint_disable(shot, target, shot_reason)

#undef GUNPOINT_BASE_WOUND_BONUS
#undef GUNPOINT_HELD_UP_GRACE
#undef GUNPOINT_HARMLESS_SHOT
#undef GUNPOINT_MOVE_WARNING
