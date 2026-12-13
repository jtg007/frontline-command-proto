extends TestCase
## Exhaustive capability matrix, mode resolution, refusal reasons, and seat
## transition tests for ActionOwner (Contract 2).


func test_resolve_mode_priority_and_uniqueness() -> void:
	# Dead always dominates even if stale flags or menu_open are true.
	check_eq(ActionOwner.resolve_mode(false, false, false), ActionOwner.Mode.DEAD, "dead infantry")
	check_eq(ActionOwner.resolve_mode(false, true, false), ActionOwner.Mode.DEAD, "dead beats commander")
	check_eq(ActionOwner.resolve_mode(false, false, true, ActionOwner.SeatRole.DRIVER), ActionOwner.Mode.DEAD, "dead beats vehicle")
	check_eq(ActionOwner.resolve_mode(false, false, false, ActionOwner.SeatRole.NONE, ActionOwner.InfantrySlot.TOOL, true), ActionOwner.Mode.DEAD, "dead beats menu")

	# Menu lock suppresses world modes when alive.
	check_eq(ActionOwner.resolve_mode(true, false, false, ActionOwner.SeatRole.NONE, ActionOwner.InfantrySlot.WEAPON, true), ActionOwner.Mode.MENU_LOCKED, "menu locks infantry")
	check_eq(ActionOwner.resolve_mode(true, true, false, ActionOwner.SeatRole.NONE, ActionOwner.InfantrySlot.WEAPON, true), ActionOwner.Mode.MENU_LOCKED, "menu locks commander")
	check_eq(ActionOwner.resolve_mode(true, false, true, ActionOwner.SeatRole.DRIVER, ActionOwner.InfantrySlot.WEAPON, true), ActionOwner.Mode.MENU_LOCKED, "menu locks driver")

	# Commander vs vehicle seats vs infantry slots.
	check_eq(ActionOwner.resolve_mode(true, true, false), ActionOwner.Mode.COMMANDER_RTS, "commander RTS")
	check_eq(ActionOwner.resolve_mode(true, true, true), ActionOwner.Mode.COMMANDER_RTS, "commander priority over stale vehicle flag")
	check_eq(ActionOwner.resolve_mode(true, false, true, ActionOwner.SeatRole.DRIVER), ActionOwner.Mode.VEHICLE_DRIVER, "vehicle driver")
	check_eq(ActionOwner.resolve_mode(true, false, true, ActionOwner.SeatRole.GUNNER), ActionOwner.Mode.VEHICLE_GUNNER, "vehicle gunner")
	check_eq(ActionOwner.resolve_mode(true, false, true, ActionOwner.SeatRole.PASSENGER), ActionOwner.Mode.VEHICLE_PASSENGER, "vehicle passenger")
	check_eq(ActionOwner.resolve_mode(true, false, true, 5), ActionOwner.Mode.VEHICLE_PASSENGER, "extra seat index resolves passenger")
	check_eq(ActionOwner.resolve_mode(true, false, false, ActionOwner.SeatRole.NONE, ActionOwner.InfantrySlot.WEAPON), ActionOwner.Mode.INFANTRY_WEAPON, "infantry weapon")
	check_eq(ActionOwner.resolve_mode(true, false, false, ActionOwner.SeatRole.NONE, ActionOwner.InfantrySlot.TOOL), ActionOwner.Mode.INFANTRY_TOOL, "infantry tool")


func test_capability_matrix_every_mode() -> void:
	# Exact expected capabilities for every single ActionOwner.Mode.
	# Keys match ActionOwner.Mode; values are the exact set of permitted Capability enum ints.
	var expected: Dictionary[ActionOwner.Mode, Array] = {
		ActionOwner.Mode.DEAD: [
			ActionOwner.Capability.SWITCH_TEAM,
		],
		ActionOwner.Mode.INFANTRY_WEAPON: [
			ActionOwner.Capability.MOVE_ON_FOOT,
			ActionOwner.Capability.CONSTRUCT_BLUEPRINT,
			ActionOwner.Capability.BUY_VEHICLE,
			ActionOwner.Capability.ENTER_VEHICLE,
			ActionOwner.Capability.ENTER_COMMAND_SEAT,
			ActionOwner.Capability.FIRE_WEAPON,
			ActionOwner.Capability.SELF_RESPAWN,
			ActionOwner.Capability.SWITCH_TEAM,
			ActionOwner.Capability.REACH_WAYPOINT,
		],
		ActionOwner.Mode.INFANTRY_TOOL: [
			ActionOwner.Capability.MOVE_ON_FOOT,
			ActionOwner.Capability.CONSTRUCT_BLUEPRINT,
			ActionOwner.Capability.BUY_VEHICLE,
			ActionOwner.Capability.ENTER_VEHICLE,
			ActionOwner.Capability.ENTER_COMMAND_SEAT,
			ActionOwner.Capability.USE_ENGINEER_TOOL,
			ActionOwner.Capability.SELF_RESPAWN,
			ActionOwner.Capability.SWITCH_TEAM,
			ActionOwner.Capability.REACH_WAYPOINT,
		],
		ActionOwner.Mode.VEHICLE_DRIVER: [
			ActionOwner.Capability.DRIVE_VEHICLE,
			ActionOwner.Capability.EXIT_SEAT,
			ActionOwner.Capability.SELF_RESPAWN,
			ActionOwner.Capability.SWITCH_TEAM,
			ActionOwner.Capability.REACH_WAYPOINT,
		],
		ActionOwner.Mode.VEHICLE_GUNNER: [
			ActionOwner.Capability.EXIT_SEAT,
			ActionOwner.Capability.FIRE_WEAPON,
			ActionOwner.Capability.SELF_RESPAWN,
			ActionOwner.Capability.SWITCH_TEAM,
			ActionOwner.Capability.REACH_WAYPOINT,
		],
		ActionOwner.Mode.VEHICLE_PASSENGER: [
			ActionOwner.Capability.EXIT_SEAT,
			ActionOwner.Capability.SELF_RESPAWN,
			ActionOwner.Capability.SWITCH_TEAM,
			ActionOwner.Capability.REACH_WAYPOINT,
		],
		ActionOwner.Mode.COMMANDER_RTS: [
			ActionOwner.Capability.ISSUE_RTS_ORDER,
			ActionOwner.Capability.PLACE_BLUEPRINT,
			ActionOwner.Capability.EXIT_SEAT,
			ActionOwner.Capability.SWITCH_TEAM,
		],
		ActionOwner.Mode.MENU_LOCKED: [],
	}

	var all_caps: Array[ActionOwner.Capability] = [
		ActionOwner.Capability.MOVE_ON_FOOT,
		ActionOwner.Capability.DRIVE_VEHICLE,
		ActionOwner.Capability.ISSUE_RTS_ORDER,
		ActionOwner.Capability.PLACE_BLUEPRINT,
		ActionOwner.Capability.CONSTRUCT_BLUEPRINT,
		ActionOwner.Capability.BUY_VEHICLE,
		ActionOwner.Capability.ENTER_VEHICLE,
		ActionOwner.Capability.ENTER_COMMAND_SEAT,
		ActionOwner.Capability.EXIT_SEAT,
		ActionOwner.Capability.FIRE_WEAPON,
		ActionOwner.Capability.USE_ENGINEER_TOOL,
		ActionOwner.Capability.SELF_RESPAWN,
		ActionOwner.Capability.SWITCH_TEAM,
		ActionOwner.Capability.REACH_WAYPOINT,
	]

	check_eq(ActionOwner.all_modes().size(), expected.size(), "all_modes covers every expected mode")
	for mode: ActionOwner.Mode in ActionOwner.all_modes():
		var allowed_list: Array = expected[mode]
		var m_name: String = ActionOwner.mode_name(mode)
		for cap: ActionOwner.Capability in all_caps:
			var want: bool = allowed_list.has(cap)
			var got: bool = ActionOwner.allows(mode, cap)
			var c_name: String = str(ActionOwner.Capability.find_key(cap))
			check_eq(got, want, "%s capability %s" % [m_name, c_name])
			var reason: String = ActionOwner.refusal_reason(mode, cap)
			if want:
				check_eq(reason, "", "%s allowed %s has empty refusal" % [m_name, c_name])
			else:
				check(reason.length() >= 10, "%s denied %s provides plain-English reason" % [m_name, c_name])


func test_mutual_exclusion_invariants() -> void:
	# No single mode may combine mutually exclusive ownership targets.
	for mode: ActionOwner.Mode in ActionOwner.all_modes():
		var m_name: String = ActionOwner.mode_name(mode)
		check(not (ActionOwner.can_move_on_foot(mode) and ActionOwner.can_drive_vehicle(mode)), "%s cannot walk and drive" % m_name)
		check(not (ActionOwner.can_move_on_foot(mode) and ActionOwner.can_issue_rts_order(mode)), "%s cannot walk and issue RTS orders" % m_name)
		check(not (ActionOwner.can_drive_vehicle(mode) and ActionOwner.can_construct_blueprint(mode)), "%s cannot drive and construct" % m_name)
		check(not (ActionOwner.can_drive_vehicle(mode) and ActionOwner.can_buy_vehicle(mode)), "%s cannot drive and buy tank" % m_name)
		check(not (ActionOwner.can_issue_rts_order(mode) and ActionOwner.can_construct_blueprint(mode)), "%s cannot be RTS and construct" % m_name)
		check(not (ActionOwner.can_fire_weapon(mode) and ActionOwner.can_use_engineer_tool(mode)), "%s cannot fire weapon and use engineer tool" % m_name)
		check(not (ActionOwner.is_on_foot(mode) and ActionOwner.is_in_vehicle(mode)), "%s cannot be on foot and in vehicle" % m_name)
		check(not (ActionOwner.is_commander(mode) and ActionOwner.is_in_vehicle(mode)), "%s cannot be commander and in vehicle" % m_name)


func test_lifecycle_transitions_and_input_latch_clearing() -> void:
	# Spawn -> Infantry Weapon -> Tool -> Tank Driver -> Gunner -> Passenger -> Exit -> Commander -> Death -> Respawn
	var ctx: ActionOwner.SeatContext = ActionOwner.make_context(true)
	check_eq(ctx.mode, ActionOwner.Mode.INFANTRY_WEAPON, "spawn defaults to INFANTRY_WEAPON")
	check(ActionOwner.can_move_on_foot(ctx.mode) and ActionOwner.can_buy_vehicle(ctx.mode), "spawned infantry can walk and buy")

	# Switch weapon <-> engineer tool
	var prev: ActionOwner.Mode = ctx.mode
	var next: ActionOwner.Mode = ActionOwner.set_infantry_slot(ctx, ActionOwner.InfantrySlot.TOOL)
	check_eq(next, ActionOwner.Mode.INFANTRY_TOOL, "equipping tool switches to INFANTRY_TOOL")
	check_eq(ActionOwner.clear_latched_inputs(3, prev, next), 0, "mode change clears latched buttons")
	check_eq(ActionOwner.clear_latched_inputs(3, next, next), 3, "same mode keeps buttons intact")
	check(ActionOwner.can_use_engineer_tool(ctx.mode) and not ActionOwner.can_fire_weapon(ctx.mode), "tool mode blocks weapon fire")

	# Enter tank as driver -> switch gunner -> switch passenger -> exit
	ActionOwner.enter_vehicle(ctx, 7, ActionOwner.SeatRole.DRIVER)
	check_eq(ctx.mode, ActionOwner.Mode.VEHICLE_DRIVER, "entered driver seat")
	check_eq(ctx.vehicle_id, 7, "vehicle_id tracked")
	check(ActionOwner.can_drive_vehicle(ctx.mode) and not ActionOwner.can_move_on_foot(ctx.mode), "driver drives, does not walk")

	ActionOwner.switch_vehicle_seat(ctx, ActionOwner.SeatRole.GUNNER)
	check_eq(ctx.mode, ActionOwner.Mode.VEHICLE_GUNNER, "switched to gunner seat")
	check(ActionOwner.can_fire_weapon(ctx.mode) and not ActionOwner.can_drive_vehicle(ctx.mode), "gunner fires, does not drive")

	ActionOwner.switch_vehicle_seat(ctx, ActionOwner.SeatRole.PASSENGER)
	check_eq(ctx.mode, ActionOwner.Mode.VEHICLE_PASSENGER, "switched to passenger seat")
	check(ActionOwner.can_exit_seat(ctx.mode) and not ActionOwner.can_fire_weapon(ctx.mode), "passenger can exit, cannot fire")

	ActionOwner.exit_vehicle(ctx)
	check_eq(ctx.vehicle_id, 0, "vehicle_id cleared on exit")
	check_eq(ctx.mode, ActionOwner.Mode.INFANTRY_TOOL, "returns to active infantry slot on exit")

	# Enter Commander seat -> Menu lock -> Close menu -> Death -> Respawn
	ActionOwner.enter_command(ctx)
	check_eq(ctx.mode, ActionOwner.Mode.COMMANDER_RTS, "took commander seat")
	check(ActionOwner.can_issue_rts_order(ctx.mode) and ActionOwner.can_place_blueprint(ctx.mode), "commander issues orders and blueprints")
	check(not ActionOwner.can_self_respawn(ctx.mode), "commander cannot self-respawn without leaving CV")

	ActionOwner.set_menu_open(ctx, true)
	check_eq(ctx.mode, ActionOwner.Mode.MENU_LOCKED, "opening menu locks RTS actions")
	check(not ActionOwner.can_issue_rts_order(ctx.mode) and not ActionOwner.can_exit_seat(ctx.mode), "menu blocks all world actions")

	ActionOwner.set_menu_open(ctx, false)
	check_eq(ctx.mode, ActionOwner.Mode.COMMANDER_RTS, "closing menu restores COMMANDER_RTS")

	ActionOwner.mark_dead(ctx)
	check_eq(ctx.mode, ActionOwner.Mode.DEAD, "death forces DEAD mode")
	check(not ctx.is_commander and ctx.vehicle_id == 0, "death clears commander and vehicle seats")
	check_eq(ActionOwner.enter_vehicle(ctx, 7), ActionOwner.Mode.DEAD, "dead player cannot enter vehicle")
	check_eq(ActionOwner.enter_command(ctx), ActionOwner.Mode.DEAD, "dead player cannot take command")

	ActionOwner.mark_alive(ctx)
	check_eq(ctx.mode, ActionOwner.Mode.INFANTRY_WEAPON, "respawn resets cleanly to INFANTRY_WEAPON")


func test_refusal_messages_match_stage1_contracts() -> void:
	check(ActionOwner.refusal_reason(ActionOwner.Mode.INFANTRY_WEAPON, ActionOwner.Capability.ISSUE_RTS_ORDER).begins_with("Only the Commander"), "waypoint refusal text")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.INFANTRY_WEAPON, ActionOwner.Capability.PLACE_BLUEPRINT).begins_with("Only the Commander"), "building refusal text")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.DEAD, ActionOwner.Capability.BUY_VEHICLE).contains("dead"), "dead buy refusal")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.COMMANDER_RTS, ActionOwner.Capability.BUY_VEHICLE).contains("Commander"), "commander buy refusal")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.VEHICLE_DRIVER, ActionOwner.Capability.BUY_VEHICLE).contains("vehicle"), "driver buy refusal")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.COMMANDER_RTS, ActionOwner.Capability.SELF_RESPAWN).contains("Commander"), "commander respawn refusal")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.VEHICLE_DRIVER, ActionOwner.Capability.ENTER_COMMAND_SEAT).contains("vehicle"), "driver take-command refusal")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.COMMANDER_RTS, ActionOwner.Capability.ENTER_VEHICLE).contains("Commander"), "commander enter-vehicle refusal")
	check(ActionOwner.refusal_reason(ActionOwner.Mode.MENU_LOCKED, ActionOwner.Capability.MOVE_ON_FOOT).contains("menu"), "menu lock refusal")
