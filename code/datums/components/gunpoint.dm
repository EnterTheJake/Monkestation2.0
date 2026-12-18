/// If the projectile doesn't have a wound_bonus of CANT_WOUND, we add (this * the stage mult) to their wound_bonus and bare_wound_bonus upon triggering
#define GUNPOINT_BASE_WOUND_BONUS 5
#define GUNPOINT_TIER_HELD_UP 1
#define GUNPOINT_TIER_DEAD_TO_RIGHTS 2
#define GUNPOINT_TIER_EXECUTION 3
#define GUNPOINT_MULTS_ONE_HANDED list(2, 3, 5)
#define GUNPOINT_MULTS_TWO_HANDED list(1.5, 2, 5)
#define GUNPOINT_MULTS_SHOTGUN list(1.25, 1.5, 1.5)
#define GUNPOINT_TIER_NAMES list("held up", "dead to rights", "execution stance")
#define GUNPOINT_HIT_CHANCES list(25, 50, 75)
#define GUNPOINT_WINDUPS list(2 SECONDS, 1 SECONDS, 0.5 SECONDS)
#define GUNPOINT_HELD_UP_GRACE (60 SECONDS)
#define GUNPOINT_EXECUTION_DISMEMBERMENT 1000
#define GUNPOINT_EXECUTION_SLEEP (5 MINUTES)
#define GUNPOINT_NONLETHAL_SHOT(shot) (shot.damage_type == STAMINA || initial(shot.stamina) >= initial(shot.damage))
#define GUNPOINT_HARMLESS_SHOT(shot) (!shot.damage && !shot.stamina)
#define GUNPOINT_SIDEARM(gun) (gun.weapon_weight == WEAPON_LIGHT && gun.w_class <= WEIGHT_CLASS_NORMAL)
#define GUNPOINT_SYNDICATE(mob) (ROLE_SYNDICATE in mob.faction)
#define GUNPOINT_LIMB_THREAT list("Slip away and that shot WILL take your leg. Fight back and it WILL take your arm.", "your shot will take a leg or an arm.")
#define GUNPOINT_EXECUTION_THREAT(shooter) list("Execution stance", "[shooter] is about to EXECUTE you!", "That shot WILL kill you.")

#define GUNPOINT_REASON_FIRED "shooter fired"
#define GUNPOINT_REASON_FLED "target fled"
#define GUNPOINT_REASON_FOUGHT "target fought back"
#define GUNPOINT_REASON_FLINCHED "shooter flinched"

#define GUNPOINT_SCORE_LOST_NERVE -5
#define GUNPOINT_SCORE_BLUFF_CALLED -2
#define GUNPOINT_SCORE_DEAD_TO_RIGHTS 5


/datum/component/gunpoint
	dupe_mode = COMPONENT_DUPE_UNIQUE

	var/mob/living/target
	var/obj/item/gun/weapon

	var/tier = GUNPOINT_TIER_HELD_UP
	var/shot_reason = GUNPOINT_REASON_FIRED

	var/point_of_no_return = FALSE
	var/target_dodged = FALSE
	var/disabling_shot = FALSE
	var/empowered_shot_time
	var/empowered_at
	var/target_warning
	var/shooter_warning

// *extremely bad russian accent* no!
/datum/component/gunpoint/Initialize(mob/living/targ, obj/item/gun/wep, holdup_score = 0)
	if(!isliving(parent))
		return COMPONENT_INCOMPATIBLE

	var/mob/living/shooter = parent
	target = targ
	weapon = wep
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

	if(holdup_score < GUNPOINT_SCORE_DEAD_TO_RIGHTS)
		var/held_up_warning = "You're too nervous to call for help. Fight back or slip out of sight and you get shot."
		var/holding_up_warning = "[target] is too nervous to call for help, but isn't fully convinced."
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
	var/obj/projectile/next_shot = weapon.chambered?.loaded_projectile

	if(!GUNPOINT_SYNDICATE(shooter))
		tier = GUNPOINT_TIER_DEAD_TO_RIGHTS
		disabling_shot = TRUE
		shooter.apply_status_effect(/datum/status_effect/gunpoint_nerve/frozen)
		var/list/threat = next_shot?.gunpoint_dead_to_rights_threat(weapon, target) || GUNPOINT_LIMB_THREAT
		target_warning = "Dead to rights! Fight back or slip out of sight and you get shot. [threat[1]]"
		shooter_warning = "You have [target] dead to rights. If [target.p_they()] make[target.p_s()] a move, [threat[2]]"
		to_chat(target, "[span_userdanger(span_big("[shooter] has you DEAD TO RIGHTS!"))]\n[span_danger("You freeze up and drop everything, too scared to call for help.")]")
		to_chat(shooter, span_nicegreen("[target] freezes up and drops everything."))
		return

	tier = GUNPOINT_TIER_EXECUTION
	target.set_jitter_if_lower(20 SECONDS)
	target.set_slurring_if_lower(20 SECONDS)
	var/list/stance = next_shot?.gunpoint_execution_threat(weapon, shooter) || GUNPOINT_EXECUTION_THREAT(shooter)
	target_warning = "[stance[1]]! Fight back or slip out of sight and you get shot. [stance[3]]"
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
	if(tier != GUNPOINT_TIER_HELD_UP && target.stat != DEAD)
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
	point_of_no_return = TRUE
	shot_reason = reason

	if(weapon.fire_gun(target, shooter))
		log_combat(shooter, target, "fired on", weapon, "(hold-up shot, [GUNPOINT_TIER_NAMES[tier]], [reason])")
	QDEL_IN(src, weapon.fire_delay * (weapon.burst_size - 1))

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
	var/list/hit_chances = GUNPOINT_HIT_CHANCES
	if(!prob(hit_chances[tier]))
		target_dodged = TRUE
		target.visible_message(span_danger("[target] ducks out of the way!"), span_userdanger("You duck out of the way!"))
	INVOKE_ASYNC(src, PROC_REF(async_trigger_reaction), GUNPOINT_REASON_FLINCHED)

/datum/component/gunpoint/proc/guide_shot(mob/living/source, obj/projectile/shot, atom/fired_from, atom/original)
	SIGNAL_HANDLER

	if(fired_from != weapon || original != target)
		return
	if(!point_of_no_return)
		point_of_no_return = TRUE
		log_combat(source, target, "fired on", weapon, "(hold-up shot, [GUNPOINT_TIER_NAMES[tier]], [shot_reason])")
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
	if(world.time < empowered_at && (tier == GUNPOINT_TIER_HELD_UP || target.has_status_effect(/datum/status_effect/gunpoint_nerve/frozen)))
		return
	var/list/tier_mults = weapon.gunpoint_multipliers()
	var/damage_mult = tier_mults[tier]
	shot.damage *= damage_mult
	shot.stamina *= damage_mult
	if(shot.wound_bonus != CANT_WOUND)
		shot.wound_bonus += damage_mult * GUNPOINT_BASE_WOUND_BONUS
		shot.bare_wound_bonus += damage_mult * GUNPOINT_BASE_WOUND_BONUS
	if(tier == GUNPOINT_TIER_EXECUTION)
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

/obj/item/gun/proc/start_holdup(mob/living/user, mob/living/target, ambush = FALSE)
	if(HAS_MIND_TRAIT(target, TRAIT_NOFEAR_HOLDUPS))
		balloon_alert(user, "not intimidated!")
		return
	if(!can_see(user, target, GUNPOINT_SHOOTER_STRAY_RANGE))
		balloon_alert(user, "no line of sight!")
		return

	var/holdup_score = get_holdup_score(user, target, check_behind(user, target), is_source_facing_target(target, user), ambush)

	if(holdup_score <= GUNPOINT_SCORE_LOST_NERVE)
		user.visible_message(span_danger("[user] points [src] at [target], takes one look at [target.p_them()] and completely loses [user.p_their()] nerve!"), \
			span_userdanger("You point [src] at [target] and immediately realize this was a terrible, terrible idea."), ignored_mobs = target)
		to_chat(target, span_notice("[user] points [src] at you, then thinks better of it. Pathetic."))
		log_combat(user, target, "aimed at", src, "(hold-up failed, lost their nerve, score [holdup_score])")
		user.emote("surrender")
		return

	if(holdup_score <= GUNPOINT_SCORE_BLUFF_CALLED)
		user.visible_message(span_danger("[target] calls [user]'s bluff!"), \
			span_userdanger("[target] doesn't buy it for a second!"), ignored_mobs = target)
		to_chat(target, span_danger("You see right through [user]'s bluff. Now's your chance!"))
		user.apply_status_effect(/datum/status_effect/staggered, 3 SECONDS)
		user.changeNext_move(2 SECONDS)
		target.apply_status_effect(/datum/status_effect/speed_boost, 3 SECONDS)
		log_combat(user, target, "aimed at", src, "(hold-up failed, bluff called, score [holdup_score])")
		return

	if(!ambush)
		var/list/windups = GUNPOINT_WINDUPS
		var/windup_tier = GUNPOINT_TIER_HELD_UP
		if(holdup_score >= GUNPOINT_SCORE_DEAD_TO_RIGHTS)
			windup_tier = GUNPOINT_TIER_DEAD_TO_RIGHTS
			if(GUNPOINT_SYNDICATE(user))
				windup_tier = GUNPOINT_TIER_EXECUTION
		var/windup_time = windups[windup_tier]
		if(weapon_weight >= WEAPON_MEDIUM && !quick_holdup && !GUNPOINT_SYNDICATE(user))
			windup_time *= 2
		to_chat(target, span_userdanger("[user] is taking aim at you with [src]!"))
		user.balloon_alert(target, "taking aim at you!")
		user.apply_status_effect(/datum/status_effect/gunpoint_nerve/windup, target)
		var/aimed = do_after(user, windup_time, target, IGNORE_TARGET_LOC_CHANGE, extra_checks = CALLBACK(user, TYPE_PROC_REF(/mob/living, has_status_effect), /datum/status_effect/gunpoint_nerve/windup))
		if(!user.remove_status_effect(/datum/status_effect/gunpoint_nerve/windup) || !aimed)
			balloon_alert(user, "aim broken!")
			return

	var/datum/component/gunpoint/holdup = user.AddComponent(/datum/component/gunpoint, target, src, holdup_score)
	if(holdup)
		log_combat(user, target, "held up", src, "([GUNPOINT_TIER_NAMES[holdup.tier]], score [holdup_score])")
	if(holdup && HAS_TRAIT(target, TRAIT_STUNIMMUNE))
		holdup.async_trigger_reaction(GUNPOINT_REASON_FIRED)

/obj/item/gun/proc/get_holdup_score(mob/living/shooter, mob/living/target, from_behind, facing, ambush = FALSE, visible_only = FALSE)
	if(target.body_position == LYING_DOWN)
		from_behind = TRUE
		facing = FALSE
	. = get_holdup_attack(shooter, from_behind, facing, ambush) - target.get_holdup_defense(facing, visible_only, chambered?.loaded_projectile?.armor_flag || BULLET)
	if(!from_behind || TIMER_COOLDOWN_RUNNING(shooter, COOLDOWN_HOLDUP_FREEZE) || TIMER_COOLDOWN_RUNNING(target, COOLDOWN_HELD_UP_GRACE) || target.has_status_effect(/datum/status_effect/grouped/heldup))
		. = min(., GUNPOINT_SCORE_DEAD_TO_RIGHTS - 1)

/obj/item/gun/proc/holdup_preview(mob/living/source, mob/living/target, list/examine_strings)
	SIGNAL_HANDLER

	if(!isliving(target) || target == source || target.stat == DEAD || source.get_active_held_item() != src)
		return
	var/list/angles = list("From the front" = FALSE, "From behind" = TRUE)
	if(target.body_position == LYING_DOWN)
		angles = list("While [target.p_theyre()] down" = TRUE)
	for(var/angle in angles)
		var/from_behind = angles[angle]
		var/holdup_score = get_holdup_score(source, target, from_behind, !from_behind, visible_only = TRUE)
		if(holdup_score <= GUNPOINT_SCORE_LOST_NERVE)
			examine_strings += span_bolddanger("[angle], pointing [src] at [target.p_them()] would be a terrible idea.")
		else if(holdup_score <= GUNPOINT_SCORE_BLUFF_CALLED)
			examine_strings += span_warning("[angle], [target.p_they()]'d see right through you.")
		else if(holdup_score < GUNPOINT_SCORE_DEAD_TO_RIGHTS)
			examine_strings += span_notice("[angle], you could probably keep [target.p_them()] in line.")
		else if(!GUNPOINT_SYNDICATE(source))
			examine_strings += span_nicegreen("[angle], [target.p_they()]'d stop dead in [target.p_their()] tracks.")
		else
			examine_strings += span_boldnicegreen("[angle], [target.p_they()]'d panic and drop everything.")
	if(TIMER_COOLDOWN_RUNNING(target, COOLDOWN_HELD_UP_GRACE))
		examine_strings += span_warning("[target.p_Theyre()] on high alert after [target.p_their()] last hold-up.")
	if(TIMER_COOLDOWN_RUNNING(source, COOLDOWN_HOLDUP_FREEZE))
		examine_strings += span_warning("You need a moment before you can pull that off again.")

/obj/item/gun/proc/get_holdup_attack(mob/living/shooter, from_behind, facing, ambush = FALSE)
	var/static/list/attack_traits = list(
		TRAIT_GUNPOINT_AIM_ASSIST = 1,
		TRAIT_UNKNOWN = 2,
		TRAIT_NICE_SHOT = 1,
		TRAIT_EVIL = 1,
		TRAIT_POOR_AIM = -1,
		TRAIT_CLUMSY = -2,
	)
	. = 0
	for(var/trait in attack_traits)
		if(HAS_TRAIT(shooter, trait))
			. += attack_traits[trait]
	if(ambush)
		. += 5
	var/mob/living/carbon/carbon_shooter = shooter
	if(iscarbon(shooter) && length(carbon_shooter.get_holding_bodypart_of_item(src)?.wounds))
		. -= 1

	if(suppressed)
		. += 2
	if(GUNPOINT_SIDEARM(src))
		. += 1
	if(GUNPOINT_SYNDICATE(shooter))
		. += 3
	else if(weapon_weight == WEAPON_HEAVY && !HAS_TRAIT(shooter, TRAIT_GUNPOINT_STEADY_ARMS))
		. -= 3
	if(!HAS_TRAIT(shooter, TRAIT_GUNPOINT_COORDINATED_HANDS))
		for(var/obj/item/gun/other_gun in shooter.get_held_items())
			if(other_gun != src)
				. -= 1

	if(from_behind)
		. += 2
	if(islizard(shooter))
		. += 1

	. -= min(round(shooter.get_drunk_amount() / 30), 2)
	if(shooter.alpha <= 50)
		. += 3
	if(facing)
		. -= 2

/mob/living/proc/get_holdup_defense(facing, visible_only = FALSE, armor_flag = BULLET)
	var/static/list/visible_traits = list(
		TRAIT_DWARF = 1,
		TRAIT_GIANT = -1,
	)
	var/static/list/hidden_traits = list(
		TRAIT_FEARLESS = 3,
		TRAIT_MINDSHIELD = 1,
		TRAIT_ANXIOUS = -1,
		TRAIT_GUNPOINT_STEELED_NERVES = 2,
	)
	. = 0
	for(var/trait in visible_traits)
		if(HAS_TRAIT(src, trait))
			. += visible_traits[trait]
	if(get_drunk_amount() > 30)
		. += 1
	if(islizard(src))
		. += 1
	if(is_blind())
		. -= 2
	if(getarmor(BODY_ZONE_CHEST, armor_flag) >= 50)
		. += 2
	if(body_position == LYING_DOWN || HAS_TRAIT(src, TRAIT_RESTRAINED) || HAS_TRAIT_FROM(src, TRAIT_INCAPACITATED, STAMINA))
		. -= 3

	if(facing)
		for(var/obj/item/shield/held_shield in held_items)
			. += 2

	if(health < maxHealth * 0.5)
		. -= 1

	if(visible_only)
		return
	for(var/trait in hidden_traits)
		if(HAS_TRAIT(src, trait))
			. += hidden_traits[trait]
	if(GUNPOINT_SYNDICATE(src))
		. += 3
	if(mob_mood?.sanity_level == SANITY_LEVEL_INSANE)
		. += 1
	if(GET_ACTIVE_MARTIAL_ART(src))
		. += 2

/mob/living/carbon/get_holdup_defense(facing, visible_only = FALSE, armor_flag = BULLET)
	. = ..()
	if(length(all_wounds) && health >= maxHealth * 0.5)
		. -= 1
	if(!visible_only && dna?.check_mutation(/datum/mutation/mindreader))
		. += 2

/obj/item/gun/proc/gunpoint_multipliers()
	if(chambered?.pellets > 1)
		return GUNPOINT_MULTS_SHOTGUN
	if(weapon_weight >= WEAPON_MEDIUM)
		return GUNPOINT_MULTS_TWO_HANDED
	return GUNPOINT_MULTS_ONE_HANDED

/obj/item/gun/ballistic/shotgun/gunpoint_multipliers()
	return GUNPOINT_MULTS_SHOTGUN

/obj/item/gun/proc/gunpoint_disable(obj/projectile/shot, mob/living/target, shot_reason)
	if(GUNPOINT_NONLETHAL_SHOT(shot))
		shot.slur = max(shot.slur, 5 SECONDS)
		shot.eyeblur = max(shot.eyeblur, 5 SECONDS)
		shot.stamina += 70
		ADD_TRAIT(shot, TRAIT_DISORIENTING_SHOT, REF(src))
		return
	ADD_TRAIT(shot, TRAIT_CRIPPLING_SHOT, REF(src))
	shot.def_zone = BODY_ZONE_CHEST
	if(shot.damage_type == BURN)
		return
	switch(shot_reason)
		if(GUNPOINT_REASON_FIRED)
			if(GUNPOINT_SIDEARM(src))
				shot.def_zone = BODY_ZONE_HEAD
		if(GUNPOINT_REASON_FLED)
			shot.def_zone = target.get_random_valid_zone(blacklisted_parts = GLOB.all_body_zones - GLOB.leg_zones, even_weights = TRUE) || BODY_ZONE_CHEST
		else
			shot.def_zone = target.get_random_valid_zone(blacklisted_parts = GLOB.all_body_zones - GLOB.arm_zones, even_weights = TRUE) || BODY_ZONE_CHEST

/obj/item/gun/ballistic/shotgun/gunpoint_disable(obj/projectile/shot, mob/living/target, shot_reason)
	if(GUNPOINT_NONLETHAL_SHOT(shot))
		return ..()
	ADD_TRAIT(shot, TRAIT_CRIPPLING_SHOT, REF(src))
	ADD_TRAIT(shot, TRAIT_CRIPPLING_BLAST, REF(src))
	shot.def_zone = BODY_ZONE_CHEST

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
		return list("That shot WILL leave you reeling and empty-handed.", "your shot will leave [target.p_them()] reeling and empty-handed.")
	if(istype(weapon, /obj/item/gun/ballistic/shotgun))
		return list("That blast WILL tear you open and send you flying.", "your blast will tear [target.p_them()] open and send [target.p_them()] flying.")
	if(damage_type == BURN)
		return list("That shot WILL burn your chest to the bone.", "your shot will burn [target.p_their()] chest to the bone.")
	if(GUNPOINT_SIDEARM(weapon))
		return list(GUNPOINT_LIMB_THREAT[1], "your shot will take a leg or an arm. Shoot first and it goes through [target.p_their()] throat.")
	return GUNPOINT_LIMB_THREAT

/obj/projectile/bullet/dart/gunpoint_dead_to_rights_threat(obj/item/gun/weapon, mob/living/target)
	return list("That dart WILL find you.", "your dart will find [target.p_them()].")

/obj/projectile/proc/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	if(GUNPOINT_NONLETHAL_SHOT(src))
		return list("Lights out", "[shooter] is about to PUT YOU DOWN!", "That shot WILL knock you out cold.")
	if(istype(weapon, /obj/item/gun/ballistic/shotgun))
		return list("Blown away", "[shooter] is about to BLOW YOU APART!", "That blast WILL blow you to pieces.")
	return GUNPOINT_EXECUTION_THREAT(shooter)

/obj/projectile/bullet/dart/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return list("Bullseye", "[shooter] has a dart with your name on it!", "That dart WILL find you.")

/obj/projectile/bullet/rocket/gunpoint_execution_threat(obj/item/gun/weapon, mob/living/shooter)
	return list("Shooting star", "[shooter] is about to SEND YOU FLYING!", "That rocket WILL carry you off and blow you sky-high.")

#undef GUNPOINT_BASE_WOUND_BONUS
#undef GUNPOINT_TIER_HELD_UP
#undef GUNPOINT_TIER_DEAD_TO_RIGHTS
#undef GUNPOINT_TIER_EXECUTION
#undef GUNPOINT_MULTS_ONE_HANDED
#undef GUNPOINT_MULTS_TWO_HANDED
#undef GUNPOINT_MULTS_SHOTGUN
#undef GUNPOINT_TIER_NAMES
#undef GUNPOINT_HIT_CHANCES
#undef GUNPOINT_WINDUPS
#undef GUNPOINT_HELD_UP_GRACE
#undef GUNPOINT_EXECUTION_DISMEMBERMENT
#undef GUNPOINT_EXECUTION_SLEEP
#undef GUNPOINT_NONLETHAL_SHOT
#undef GUNPOINT_HARMLESS_SHOT
#undef GUNPOINT_SIDEARM
#undef GUNPOINT_SYNDICATE
#undef GUNPOINT_LIMB_THREAT
#undef GUNPOINT_EXECUTION_THREAT
#undef GUNPOINT_REASON_FIRED
#undef GUNPOINT_REASON_FLED
#undef GUNPOINT_REASON_FOUGHT
#undef GUNPOINT_REASON_FLINCHED
#undef GUNPOINT_SCORE_LOST_NERVE
#undef GUNPOINT_SCORE_BLUFF_CALLED
#undef GUNPOINT_SCORE_DEAD_TO_RIGHTS
