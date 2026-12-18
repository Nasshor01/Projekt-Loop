extends Control
class_name EnergyOrb
## Big glowing energy orb next to the hand (STS-style). Reads PlayerData.

var _t := 0.0
var _label: Label
var _last := Vector2i(-1, -1)

func _ready() -> void:
	custom_minimum_size = Vector2(130, 130)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", load("res://art/fonts/ui_title.tres"))
	_label.add_theme_font_size_override("font_size", 40)
	_label.add_theme_color_override("font_color", Color(1, 0.97, 0.88))
	_label.add_theme_color_override("font_outline_color", Color(0.15, 0.05, 0.0))
	_label.add_theme_constant_override("outline_size", 8)
	add_child(_label)

func _process(delta: float) -> void:
	_t += delta
	var cur := Vector2i(PlayerData.current_energy, PlayerData.max_energy)
	if cur != _last:
		_last = cur
		_label.text = "%d/%d" % [cur.x, cur.y]
	queue_redraw()

func _draw() -> void:
	var c := size * 0.5
	var r := size.x * 0.42
	var has_energy := PlayerData.current_energy > 0
	var core := Color(1.0, 0.62, 0.18) if has_energy else Color(0.35, 0.3, 0.3)
	var pulse := 0.5 + 0.5 * sin(_t * 2.4)
	## outer glow
	for k in 6:
		var a := (0.10 - k * 0.015) * (0.7 + 0.3 * pulse) if has_energy else 0.03
		draw_circle(c, r + 6 + k * 5, Color(core.r, core.g * 0.8, core.b * 0.5, a))
	## rim
	draw_circle(c, r + 5, Color(0.22, 0.16, 0.1))
	draw_circle(c, r + 2, Color(0.78, 0.62, 0.3))
	## body gradient (fake): stacked circles
	for k in 12:
		var f := float(k) / 11.0
		var col := core.darkened(0.55 * (1.0 - f)).lerp(Color(1, 0.95, 0.7), f * f * 0.6)
		draw_circle(c - Vector2(0, f * r * 0.18), r * (1.0 - f * 0.72), col)
	## highlight
	draw_circle(c + Vector2(-r * 0.32, -r * 0.38), r * 0.18, Color(1, 1, 1, 0.28))
