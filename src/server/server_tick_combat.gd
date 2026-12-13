class_name ServerTickCombat
extends RefCounted
## Tick Phase 4 (Contract 1): deterministic combat pipeline hook.
##
## Deliberate zero-behavior-change placeholder in Stage 1B so the 7-phase
## orchestrator pipeline in ServerGame is already final before Stage 3 lands
## lag-compensated hitscan, turret WeaponHeat, ballistic shells, and 4-side armor.


static func step(_state: ServerState, _delta: float) -> void:
	pass
