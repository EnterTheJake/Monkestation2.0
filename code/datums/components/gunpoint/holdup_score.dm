#define GUNPOINT_SCORE_LOST_NERVE -5
#define GUNPOINT_SCORE_BLUFF_CALLED -2
#define GUNPOINT_SCORE_DEAD_TO_RIGHTS 5

/obj/item/gun/proc/start_holdup(mob/living/user, mob/living/target, ambush = FALSE)
	if(!can_see(user, target, GUNPOINT_SHOOTER_STRAY_RANGE))
		balloon_alert(user, "no line of sight!")
		return

	var/holdup_score = get_holdup_score(user, target, check_behind(user, target), is_source_facing_target(target, user), ambush)
	if(HAS_MIND_TRAIT(target, TRAIT_NOFEAR_HOLDUPS))
		holdup_score = min(holdup_score, GUNPOINT_SCORE_BLUFF_CALLED)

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

	var/datum/gunpoint_tier/tier = user.get_holdup_tier(holdup_score)

	if(!ambush)
		var/windup_time = tier.windup
		if(weapon_weight >= WEAPON_MEDIUM && !quick_holdup && !HAS_MIND_TRAIT(user, TRAIT_SYNDICATE_SPEC_OPS))
			windup_time *= 2
		to_chat(target, span_userdanger("[user] is taking aim at you with [src]!"))
		user.balloon_alert(target, "taking aim at you!")
		user.apply_status_effect(/datum/status_effect/gunpoint_nerve/windup, target)
		var/aimed = do_after(user, windup_time, target, IGNORE_TARGET_LOC_CHANGE, extra_checks = CALLBACK(user, TYPE_PROC_REF(/mob/living, has_status_effect), /datum/status_effect/gunpoint_nerve/windup))
		if(!user.remove_status_effect(/datum/status_effect/gunpoint_nerve/windup) || !aimed)
			balloon_alert(user, "aim broken!")
			return

	var/datum/component/gunpoint/holdup = user.AddComponent(/datum/component/gunpoint, target, src, tier)
	if(holdup)
		log_combat(user, target, "held up", src, "([tier.name], score [holdup_score])")
	if(holdup && HAS_TRAIT(target, TRAIT_STUNIMMUNE))
		holdup.async_trigger_reaction(GUNPOINT_REASON_FIRED)

/obj/item/gun/proc/get_holdup_score(mob/living/shooter, mob/living/target, from_behind, facing, ambush = FALSE, visible_only = FALSE)
	if(target.body_position == LYING_DOWN)
		from_behind = TRUE
		facing = FALSE
	. = get_holdup_attack(shooter, from_behind, facing, ambush) - target.get_holdup_defense(facing, visible_only, chambered?.loaded_projectile?.armor_flag || BULLET)
	if(!from_behind || TIMER_COOLDOWN_RUNNING(shooter, COOLDOWN_HOLDUP_FREEZE) || target.has_status_effect(/datum/status_effect/gunpoint_grace) || target.has_status_effect(/datum/status_effect/grouped/heldup))
		. = min(., GUNPOINT_SCORE_DEAD_TO_RIGHTS - 1)

/obj/item/gun/proc/holdup_preview(mob/living/source, mob/living/target, list/examine_strings)
	SIGNAL_HANDLER

	if(!ishuman(target) || target == source || target.stat == DEAD || source.get_active_held_item() != src)
		return
	var/list/angles = list("From the front" = FALSE, "From behind" = TRUE)
	if(target.body_position == LYING_DOWN)
		angles = list("While [target.p_theyre()] down" = TRUE)
	for(var/angle in angles)
		var/from_behind = angles[angle]
		var/holdup_score = get_holdup_score(source, target, from_behind, !from_behind, visible_only = TRUE)
		var/datum/gunpoint_tier/tier = source.get_holdup_tier(holdup_score)
		if(holdup_score <= GUNPOINT_SCORE_LOST_NERVE)
			examine_strings += span_bolddanger("[angle], pointing [src] at [target.p_them()] would be a terrible idea.")
		else if(holdup_score <= GUNPOINT_SCORE_BLUFF_CALLED)
			examine_strings += span_warning("[angle], [target.p_they()]'d see right through you.")
		else if(!tier.freezes_target)
			examine_strings += span_notice("[angle], you could probably keep [target.p_them()] in line.")
		else if(tier.executes)
			examine_strings += span_boldnicegreen("[angle], [target.p_they()]'d panic and drop everything.")
		else
			examine_strings += span_nicegreen("[angle], [target.p_they()]'d stop dead in [target.p_their()] tracks.")
	if(target.has_status_effect(/datum/status_effect/gunpoint_grace))
		examine_strings += span_warning("[target.p_Theyre()] on high alert after [target.p_their()] last hold-up.")
	if(TIMER_COOLDOWN_RUNNING(source, COOLDOWN_HOLDUP_FREEZE))
		examine_strings += span_warning("You need a moment before you can pull that off again.")

/obj/item/gun/proc/get_holdup_attack(mob/living/shooter, from_behind, facing, ambush = FALSE)
	var/static/list/attack_traits = list(
		TRAIT_GUNPOINT_AIM_ASSIST = 1,
		TRAIT_GUNPOINT_COLD_BLOODED = 1,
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
	if(iscarbon(shooter))
		var/mob/living/carbon/carbon_shooter = shooter
		var/obj/item/bodypart/gun_hand = carbon_shooter.get_holding_bodypart_of_item(src)
		if(length(gun_hand?.wounds))
			. -= 1

	if(suppressed)
		. += 2
	if(GUNPOINT_SIDEARM(src))
		. += 1
	if(HAS_MIND_TRAIT(shooter, TRAIT_SYNDICATE_SPEC_OPS))
		. += 3
	else if(weapon_weight == WEAPON_HEAVY && !HAS_TRAIT(shooter, TRAIT_GUNPOINT_STEADY_ARMS))
		. -= 3
	if(!HAS_TRAIT(shooter, TRAIT_GUNPOINT_COORDINATED_HANDS))
		for(var/obj/item/gun/other_gun in shooter.get_held_items())
			if(other_gun != src)
				. -= 1

	if(from_behind)
		. += 2

	. -= min(round(shooter.get_drunk_amount() / 30), 2)
	if(shooter.alpha <= 50)
		. += 3
	if(facing)
		. -= 2

/mob/living/proc/get_holdup_tier(holdup_score)
	if(holdup_score < GUNPOINT_SCORE_DEAD_TO_RIGHTS)
		return GLOB.gunpoint_tiers[/datum/gunpoint_tier/held_up]
	if(HAS_MIND_TRAIT(src, TRAIT_SYNDICATE_SPEC_OPS))
		return GLOB.gunpoint_tiers[/datum/gunpoint_tier/execution]
	return GLOB.gunpoint_tiers[/datum/gunpoint_tier/dead_to_rights]

/mob/living/proc/get_holdup_defense(facing, visible_only = FALSE, armor_flag = BULLET)
	var/static/list/visible_traits = list(
		TRAIT_DWARF = 1,
		TRAIT_GUNPOINT_COLD_BLOODED = 1,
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
	if(is_blind())
		. -= 2
	if(getarmor(BODY_ZONE_CHEST, armor_flag) >= 50)
		. += 2
	if(body_position == LYING_DOWN || HAS_TRAIT(src, TRAIT_RESTRAINED) || HAS_TRAIT_FROM(src, TRAIT_INCAPACITATED, STAMINA))
		. -= 3

	if(health < maxHealth * 0.5)
		. -= 1

	var/list/defense_modifiers = list()
	SEND_SIGNAL(src, COMSIG_LIVING_GET_HOLDUP_DEFENSE, defense_modifiers, facing, visible_only)
	. += counterlist_sum(defense_modifiers)

	if(visible_only)
		return
	for(var/trait in hidden_traits)
		if(HAS_TRAIT(src, trait))
			. += hidden_traits[trait]
	if(HAS_MIND_TRAIT(src, TRAIT_SYNDICATE_SPEC_OPS))
		. += 3
	if(mob_mood?.sanity_level == SANITY_LEVEL_INSANE)
		. += 1

/mob/living/carbon/get_holdup_defense(facing, visible_only = FALSE, armor_flag = BULLET)
	. = ..()
	if(length(all_wounds) && health >= maxHealth * 0.5)
		. -= 1

#undef GUNPOINT_SCORE_LOST_NERVE
#undef GUNPOINT_SCORE_BLUFF_CALLED
#undef GUNPOINT_SCORE_DEAD_TO_RIGHTS
