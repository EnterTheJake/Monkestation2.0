/obj/item/implant/stealth
	name = "S3 implant"
	desc = "Allows you to be hidden in plain sight."
	actions_types = list(/datum/action/item_action/agent_box)

/obj/item/implanter/stealth
	name = "implanter (stealth)"
	imp_type = /obj/item/implant/stealth

//Box Object

/obj/structure/closet/cardboard/agent
	name = "inconspicious box"
	desc = "It's so normal that you didn't notice it before."
	icon_state = "agentbox"
	max_integrity = 1 // "This dumb box shouldn't take more than one hit to make it vanish."
	move_speed_multiplier = 0.5
	enable_door_overlay = FALSE
	COOLDOWN_DECLARE(ambush_cooldown)

/obj/structure/closet/cardboard/agent/Initialize(mapload)
	. = ..()
	go_invisible()

/obj/structure/closet/cardboard/agent/proc/go_invisible()
	animate(src, alpha = 0, time = 20)

/obj/structure/closet/cardboard/agent/after_open(mob/living/user)
	. = ..()
	qdel(src)

/obj/structure/closet/cardboard/agent/process()
	alpha = max(0, alpha - 50)

/obj/structure/closet/cardboard/agent/proc/reveal()
	alpha = 255
	COOLDOWN_START(src, ambush_cooldown, 10 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(go_invisible)), 10, TIMER_OVERRIDE|TIMER_UNIQUE)

/obj/structure/closet/cardboard/agent/Bump(atom/A)
	. = ..()
	if(istype(A, /obj/machinery/door))
		for(var/mob/mob_in_box in contents)
			A.Bumped(mob_in_box)
	if(isliving(A))
		reveal()

/obj/structure/closet/cardboard/agent/Entered(atom/movable/arrived, atom/old_loc, list/atom/old_locs)
	. = ..()
	if(isliving(arrived))
		RegisterSignal(arrived, COMSIG_MOB_CLICKON, PROC_REF(ambush))

/obj/structure/closet/cardboard/agent/Exited(atom/movable/gone, direction)
	. = ..()
	UnregisterSignal(gone, COMSIG_MOB_CLICKON)

/obj/structure/closet/cardboard/agent/proc/ambush(mob/living/source, mob/living/clicked_on, list/modifiers)
	SIGNAL_HANDLER

	if(!(source.istate & ISTATE_SECONDARY))
		return
	if(!istype(clicked_on) || clicked_on == source)
		return
	if(HAS_MIND_TRAIT(clicked_on, TRAIT_NOFEAR_HOLDUPS) || source.GetComponent(/datum/component/gunpoint))
		return
	var/obj/item/gun/held_gun = source.get_active_held_item()
	if(!istype(held_gun) || !held_gun.can_hold_up || !IN_GIVEN_RANGE(source, clicked_on, GUNPOINT_SHOOTER_STRAY_RANGE))
		return
	if(COOLDOWN_FINISHED(src, ambush_cooldown))
		INVOKE_ASYNC(held_gun, TYPE_PROC_REF(/obj/item/gun, start_holdup), source, clicked_on, TRUE)
		INVOKE_ASYNC(src, PROC_REF(open), source, TRUE)
		return COMSIG_MOB_CANCEL_CLICKON
	INVOKE_ASYNC(src, PROC_REF(open), source, TRUE)
	INVOKE_ASYNC(held_gun, TYPE_PROC_REF(/obj/item/gun, start_holdup), source, clicked_on)
	return COMSIG_MOB_CANCEL_CLICKON

/obj/structure/closet/cardboard/agent/Bumped(atom/movable/A)
	. = ..()
	if(isliving(A))
		reveal()
