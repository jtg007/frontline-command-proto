class_name ActionOwner
extends RefCounted
## Single source of truth for player role/seat ownership, exclusive mode resolution,
## capability queries, and plain-English refusal reasons (Contract 2).
##
## Pure, deterministic, stateless module with zero imports from net/, server/, or client/.
## Every seat/role mutation passes through the atomic transition helpers below so
## owner_conflicts == 0 and cmd_clobbers == 0 hold across server and client.

enum Mode {
	DEAD = 0,
	INFANTRY_WEAPON = 1,
	INFANTRY_TOOL = 2,
	VEHICLE_DRIVER = 3,
	VEHICLE_GUNNER = 4,
	VEHICLE_PASSENGER = 5,
	COMMANDER_RTS = 6,
	MENU_LOCKED = 7,
}

enum SeatRole { NONE = -1, DRIVER = 0, GUNNER = 1, PASSENGER = 2 }
enum InfantrySlot { WEAPON = 0, TOOL = 1 }

enum Capability {
	MOVE_ON_FOOT,
	DRIVE_VEHICLE,
	ISSUE_RTS_ORDER,
	PLACE_BLUEPRINT,
	CONSTRUCT_BLUEPRINT,
	BUY_VEHICLE,
	ENTER_VEHICLE,
	ENTER_COMMAND_SEAT,
	EXIT_SEAT,
	FIRE_WEAPON,
	USE_ENGINEER_TOOL,
	SELF_RESPAWN,
	SWITCH_TEAM,
	REACH_WAYPOINT,
}

const DISPLAY_NAMES: PackedStringArray = [
	"Dead", "Infantry", "Engineer", "Driver", "Gunner", "Passenger", "Commander", "Menu",
]


class SeatContext:
	var alive: bool = true
	var mode: Mode = Mode.INFANTRY_WEAPON
	var vehicle_id: int = 0
	var seat_index: int = SeatRole.NONE
	var active_slot: int = InfantrySlot.WEAPON
	var is_commander: bool = false
	var menu_open: bool = false


static func all_modes() -> Array[Mode]:
	return [
		Mode.DEAD, Mode.INFANTRY_WEAPON, Mode.INFANTRY_TOOL,
		Mode.VEHICLE_DRIVER, Mode.VEHICLE_GUNNER, Mode.VEHICLE_PASSENGER,
		Mode.COMMANDER_RTS, Mode.MENU_LOCKED,
	]


static func make_context(alive: bool = true) -> SeatContext:
	var ctx := SeatContext.new()
	ctx.alive = alive
	sync_context(ctx)
	return ctx


## Deterministic exclusive mode resolution (never yields two active modes at once).
## Dead state always gates before menu/role dispatch (Contract 2.1).
static func resolve_mode(
	alive: bool,
	is_commander_flag: bool,
	in_vehicle: bool,
	seat_index: int = SeatRole.DRIVER,
	active_slot: int = InfantrySlot.WEAPON,
	menu_open: bool = false
) -> Mode:
	if not alive:
		return Mode.DEAD
	if menu_open:
		return Mode.MENU_LOCKED
	if is_commander_flag:
		return Mode.COMMANDER_RTS
	if in_vehicle:
		if seat_index == SeatRole.DRIVER:
			return Mode.VEHICLE_DRIVER
		if seat_index == SeatRole.GUNNER:
			return Mode.VEHICLE_GUNNER
		return Mode.VEHICLE_PASSENGER
	return Mode.INFANTRY_TOOL if active_slot == InfantrySlot.TOOL else Mode.INFANTRY_WEAPON


## Normalizes contradictory seat fields and recomputes ctx.mode atomically.
static func sync_context(ctx: SeatContext) -> Mode:
	if not ctx.alive:
		ctx.is_commander = false
		ctx.vehicle_id = 0
		ctx.seat_index = SeatRole.NONE
	elif ctx.is_commander:
		ctx.vehicle_id = 0
		ctx.seat_index = SeatRole.NONE
	elif ctx.vehicle_id <= 0:
		ctx.vehicle_id = 0
		ctx.seat_index = SeatRole.NONE
	elif ctx.seat_index < SeatRole.DRIVER:
		ctx.seat_index = SeatRole.DRIVER
	ctx.mode = resolve_mode(
		ctx.alive, ctx.is_commander, ctx.vehicle_id != 0,
		ctx.seat_index, ctx.active_slot, ctx.menu_open
	)
	return ctx.mode


# ======================== atomic state transitions ==========================

static func enter_vehicle(ctx: SeatContext, vehicle_id: int, seat_index: int = SeatRole.DRIVER) -> Mode:
	if not ctx.alive or vehicle_id <= 0:
		return sync_context(ctx)
	ctx.is_commander = false
	ctx.vehicle_id = vehicle_id
	ctx.seat_index = seat_index if seat_index >= SeatRole.DRIVER else SeatRole.DRIVER
	return sync_context(ctx)


static func switch_vehicle_seat(ctx: SeatContext, seat_index: int) -> Mode:
	if not ctx.alive or ctx.vehicle_id <= 0:
		return sync_context(ctx)
	ctx.seat_index = seat_index if seat_index >= SeatRole.DRIVER else SeatRole.DRIVER
	return sync_context(ctx)


static func exit_vehicle(ctx: SeatContext) -> Mode:
	ctx.vehicle_id = 0
	ctx.seat_index = SeatRole.NONE
	return sync_context(ctx)


static func enter_command(ctx: SeatContext) -> Mode:
	if not ctx.alive:
		return sync_context(ctx)
	ctx.vehicle_id = 0
	ctx.seat_index = SeatRole.NONE
	ctx.is_commander = true
	return sync_context(ctx)


static func leave_command(ctx: SeatContext) -> Mode:
	ctx.is_commander = false
	return sync_context(ctx)


static func leave_all_seats(ctx: SeatContext) -> Mode:
	ctx.vehicle_id = 0
	ctx.seat_index = SeatRole.NONE
	ctx.is_commander = false
	return sync_context(ctx)


static func mark_dead(ctx: SeatContext) -> Mode:
	ctx.alive = false
	ctx.vehicle_id = 0
	ctx.seat_index = SeatRole.NONE
	ctx.is_commander = false
	return sync_context(ctx)


static func mark_alive(ctx: SeatContext) -> Mode:
	ctx.alive = true
	ctx.vehicle_id = 0
	ctx.seat_index = SeatRole.NONE
	ctx.is_commander = false
	ctx.active_slot = InfantrySlot.WEAPON
	return sync_context(ctx)


static func set_infantry_slot(ctx: SeatContext, slot: int) -> Mode:
	ctx.active_slot = InfantrySlot.TOOL if slot == InfantrySlot.TOOL else InfantrySlot.WEAPON
	return sync_context(ctx)


static func set_menu_open(ctx: SeatContext, open: bool) -> Mode:
	ctx.menu_open = open
	return sync_context(ctx)


## Clears latched continuous/edge action bits cleanly at any Mode transition boundary.
static func clear_latched_inputs(buttons: int, prev_mode: Mode, next_mode: Mode) -> int:
	return 0 if prev_mode != next_mode else buttons


# ============================ mode classification ===========================

static func mode_name(mode: Mode) -> String:
	var key: Variant = Mode.find_key(mode)
	return str(key) if key != null else "UNKNOWN"


static func display_name(mode: Mode) -> String:
	var idx: int = int(mode)
	return DISPLAY_NAMES[idx] if idx >= 0 and idx < DISPLAY_NAMES.size() else "Unknown"


static func is_alive_mode(mode: Mode) -> bool:
	return mode != Mode.DEAD

static func is_on_foot(mode: Mode) -> bool:
	return mode == Mode.INFANTRY_WEAPON or mode == Mode.INFANTRY_TOOL

static func is_in_vehicle(mode: Mode) -> bool:
	return mode == Mode.VEHICLE_DRIVER or mode == Mode.VEHICLE_GUNNER or mode == Mode.VEHICLE_PASSENGER

static func is_commander(mode: Mode) -> bool:
	return mode == Mode.COMMANDER_RTS


# ============================ capability matrix =============================

static func can_move_on_foot(mode: Mode) -> bool:
	return is_on_foot(mode)

static func can_drive_vehicle(mode: Mode) -> bool:
	return mode == Mode.VEHICLE_DRIVER

static func can_issue_rts_order(mode: Mode) -> bool:
	return mode == Mode.COMMANDER_RTS

static func can_place_blueprint(mode: Mode) -> bool:
	return mode == Mode.COMMANDER_RTS

## Stage-1 compatibility: alive on-foot infantry in INFANTRY_WEAPON retains LMB/F
## blueprint construction until Stage 4 introduces explicit INFANTRY_TOOL switching.
static func can_construct_blueprint(mode: Mode) -> bool:
	return mode == Mode.INFANTRY_WEAPON or mode == Mode.INFANTRY_TOOL

static func can_buy_vehicle(mode: Mode) -> bool:
	return is_on_foot(mode)

static func can_enter_vehicle(mode: Mode) -> bool:
	return is_on_foot(mode)

static func can_enter_command_seat(mode: Mode) -> bool:
	return is_on_foot(mode)

static func can_exit_vehicle(mode: Mode) -> bool:
	return is_in_vehicle(mode)

static func can_leave_command_seat(mode: Mode) -> bool:
	return mode == Mode.COMMANDER_RTS

static func can_exit_seat(mode: Mode) -> bool:
	return is_in_vehicle(mode) or mode == Mode.COMMANDER_RTS

static func can_fire_weapon(mode: Mode) -> bool:
	return mode == Mode.INFANTRY_WEAPON or mode == Mode.VEHICLE_GUNNER

static func can_use_engineer_tool(mode: Mode) -> bool:
	return mode == Mode.INFANTRY_TOOL

static func can_self_respawn(mode: Mode) -> bool:
	return is_on_foot(mode) or is_in_vehicle(mode)

static func can_switch_team(mode: Mode) -> bool:
	return mode != Mode.MENU_LOCKED

static func can_reach_waypoint(mode: Mode) -> bool:
	return is_on_foot(mode) or is_in_vehicle(mode)


static func allows(mode: Mode, cap: Capability) -> bool:
	match cap:
		Capability.MOVE_ON_FOOT: return can_move_on_foot(mode)
		Capability.DRIVE_VEHICLE: return can_drive_vehicle(mode)
		Capability.ISSUE_RTS_ORDER: return can_issue_rts_order(mode)
		Capability.PLACE_BLUEPRINT: return can_place_blueprint(mode)
		Capability.CONSTRUCT_BLUEPRINT: return can_construct_blueprint(mode)
		Capability.BUY_VEHICLE: return can_buy_vehicle(mode)
		Capability.ENTER_VEHICLE: return can_enter_vehicle(mode)
		Capability.ENTER_COMMAND_SEAT: return can_enter_command_seat(mode)
		Capability.EXIT_SEAT: return can_exit_seat(mode)
		Capability.FIRE_WEAPON: return can_fire_weapon(mode)
		Capability.USE_ENGINEER_TOOL: return can_use_engineer_tool(mode)
		Capability.SELF_RESPAWN: return can_self_respawn(mode)
		Capability.SWITCH_TEAM: return can_switch_team(mode)
		Capability.REACH_WAYPOINT: return can_reach_waypoint(mode)
	return false


# ========================= plain-English refusals ===========================

static func refusal_reason(mode: Mode, cap: Capability) -> String:
	if allows(mode, cap):
		return ""
	if mode == Mode.MENU_LOCKED:
		return "Close the menu first (press Esc)."
	match cap:
		Capability.ISSUE_RTS_ORDER:
			return "Only the Commander can place waypoints. Walk to your Command Vehicle and press C."
		Capability.PLACE_BLUEPRINT:
			return "Only the Commander can place buildings. Walk to your Command Vehicle and press C."
		Capability.BUY_VEHICLE:
			if mode == Mode.DEAD:
				return "You can't buy a tank while dead."
			if mode == Mode.COMMANDER_RTS:
				return "Leave the Commander seat first (press C)."
			return "Leave your current vehicle first (press E)."
		Capability.ENTER_VEHICLE:
			if mode == Mode.DEAD:
				return "You can't do that while dead."
			if mode == Mode.COMMANDER_RTS:
				return "Leave the Commander seat first (press C)."
			return "Leave your current vehicle first (press E)."
		Capability.ENTER_COMMAND_SEAT:
			if mode == Mode.DEAD:
				return "You can't do that while dead."
			if mode == Mode.COMMANDER_RTS:
				return "You are already in the Commander seat."
			return "Leave the vehicle first (press E)."
		Capability.SELF_RESPAWN:
			if mode == Mode.COMMANDER_RTS:
				return "Leave the Commander seat first (press C)."
			return "You are already dead — respawning shortly."
		Capability.EXIT_SEAT:
			return "You can't do that while dead." if mode == Mode.DEAD else "You are not in a seat."
		Capability.FIRE_WEAPON:
			if mode == Mode.INFANTRY_TOOL:
				return "Switch to your weapon before firing."
			if mode == Mode.VEHICLE_DRIVER:
				return "Switch to the gunner seat to fire."
			if mode == Mode.VEHICLE_PASSENGER:
				return "Passengers cannot fire vehicle weapons."
		Capability.USE_ENGINEER_TOOL:
			if mode == Mode.INFANTRY_WEAPON:
				return "Equip your Engineer tool first."
	if mode == Mode.DEAD:
		return "You can't do that while dead."
	if mode == Mode.COMMANDER_RTS:
		return "Leave the Commander seat first (press C)."
	if is_in_vehicle(mode):
		return "Leave the vehicle first (press E)."
	return "Action not available in current mode."
