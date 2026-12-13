class_name TeamIds
extends RefCounted
## Stateless canonical team identifiers shared by core utilities and higher layers.
## Lore-free neutral placeholders until V1.0 community branding.

const NONE: int = -1
const COUNT: int = 2
const BLUE: int = 0
const RED: int = 1


static func is_valid(team: int) -> bool:
	return team >= 0 and team < COUNT


static func name_of(team: int) -> String:
	match team:
		BLUE:
			return "Blue"
		RED:
			return "Red"
	return "Unassigned"


## "0"/"blue"/"1"/"red" -> team id; anything else (e.g. "auto") -> NONE.
static func parse(text: String) -> int:
	match text.strip_edges().to_lower():
		"0", "blue":
			return BLUE
		"1", "red":
			return RED
	return NONE
