class_name LoopThemes
extends RefCounted
## Each NG+ loop is a themed "world": its own battle lighting/palette/particles,
## map tint and one enemy modifier. Loop 0 is the base game (ruins).
## Loops 5+ cycle through themes 1–4 again (number scaling keeps rising).

const THEMES := [
	{
		"id": "ruins",
		"name": "loop.theme.ruins.name", "desc": "loop.theme.ruins.desc",
		"ambient": Color(0.42, 0.45, 0.62), "fog": Color(0.09, 0.07, 0.11), "bg": Color(0.035, 0.03, 0.045),
		"key": Color(1.0, 0.82, 0.62), "fill": Color(0.45, 0.55, 1.0),
		"particles": "dust", "particle_color": Color(1.0, 0.75, 0.45),
		"map_tint": Color(1, 1, 1), "torch": Color(1.0, 0.58, 0.25),
		"modifier": "",
	},
	{
		"id": "frost",
		"name": "loop.theme.frost.name", "desc": "loop.theme.frost.desc",
		"ambient": Color(0.46, 0.52, 0.66), "fog": Color(0.08, 0.1, 0.14), "bg": Color(0.05, 0.07, 0.1),
		"key": Color(0.86, 0.92, 1.0), "fill": Color(0.6, 0.75, 1.0),
		"particles": "snow", "particle_color": Color(0.92, 0.96, 1.0),
		"map_tint": Color(0.7, 0.82, 1.0), "torch": Color(0.55, 0.8, 1.0),
		"modifier": "frost",
	},
	{
		"id": "inferno",
		"name": "loop.theme.inferno.name", "desc": "loop.theme.inferno.desc",
		"ambient": Color(0.5, 0.4, 0.38), "fog": Color(0.11, 0.05, 0.035), "bg": Color(0.08, 0.02, 0.01),
		"key": Color(1.0, 0.74, 0.55), "fill": Color(0.9, 0.4, 0.25),
		"particles": "embers", "particle_color": Color(1.0, 0.45, 0.12),
		"map_tint": Color(1.0, 0.68, 0.55), "torch": Color(1.0, 0.4, 0.12),
		"modifier": "inferno",
	},
	{
		"id": "plague",
		"name": "loop.theme.plague.name", "desc": "loop.theme.plague.desc",
		"ambient": Color(0.4, 0.43, 0.39), "fog": Color(0.055, 0.08, 0.04), "bg": Color(0.03, 0.05, 0.02),
		"key": Color(0.95, 0.97, 0.85), "fill": Color(0.45, 0.75, 0.45),
		"particles": "spores", "particle_color": Color(0.6, 1.0, 0.35),
		"map_tint": Color(0.75, 0.95, 0.65), "torch": Color(0.55, 1.0, 0.35),
		"modifier": "plague",
	},
	{
		"id": "void",
		"name": "loop.theme.void.name", "desc": "loop.theme.void.desc",
		"ambient": Color(0.46, 0.42, 0.58), "fog": Color(0.075, 0.045, 0.11), "bg": Color(0.03, 0.01, 0.05),
		"key": Color(0.92, 0.84, 1.0), "fill": Color(0.55, 0.4, 0.9),
		"particles": "void", "particle_color": Color(0.75, 0.45, 1.0),
		"map_tint": Color(0.78, 0.65, 1.0), "torch": Color(0.7, 0.4, 1.0),
		"modifier": "void",
	},
]

static func for_loop(loop_level: int) -> Dictionary:
	if loop_level <= 0:
		return THEMES[0]
	return THEMES[1 + ((loop_level - 1) % (THEMES.size() - 1))]

static func current() -> Dictionary:
	return for_loop(PlayerData.loop_level if PlayerData else 0)

static func modifier() -> String:
	return String(current().get("modifier", ""))

## Enemy-side modifier at spawn (called from Unit._apply_ng_plus_scaling).
static func apply_spawn_modifier(unit: Node) -> void:
	match modifier():
		"inferno":
			if unit.has_method("apply_status"):
				unit.call_deferred("apply_status", "monk_blessing", 2, 99)
		"void":
			unit.unit_data.movement_range = mini(unit.unit_data.movement_range + 1, 6)
			unit.current_block += 4
			unit.retained_block += 4

## Enemy-side on-hit modifier (called from Unit.attack after damage lands).
static func apply_on_hit_modifier(attacker: Node, target: Node) -> void:
	if not is_instance_valid(target) or not target.has_method("apply_status"):
		return
	match modifier():
		"frost":
			target.apply_status("chilled", 1, 2)
		"plague":
			target.apply_status("poison", 1, 99)
