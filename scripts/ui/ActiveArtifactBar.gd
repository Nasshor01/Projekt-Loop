extends VBoxContainer
class_name ActiveArtifactBar
## Non-blocking "active artifact" buttons (like potions): shown beside the hand when an
## artifact offers an optional action this turn. Click to use, ignore to skip.
## Replaces the old dimmed modal prompt for Alchemist's Tools / Crimson Chalice / All-Seeing Eye.

signal activated(mode: String)

const MODES := {
	"alchemist": {"artifact_id": "alchemists_tools", "title": "ui.artifact.alchemist.title", "body": "ui.artifact.alchemist.body"},
	"chalice": {"artifact_id": "crimson_chalice", "title": "ui.artifact.chalice.title", "body": "ui.artifact.chalice.body"},
	"eye": {"artifact_id": "all_seeing_eye", "title": "ui.artifact.eye.deny_title", "body": "ui.artifact.eye.deny_body"},
}

var _buttons := {}
var _selecting := ""
var _t := 0.0

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_ready_modes(modes: Array, selecting: String = "") -> void:
	_selecting = selecting
	for m in _buttons.keys():
		if not modes.has(m):
			_buttons[m].queue_free()
			_buttons.erase(m)
	for m in modes:
		if not _buttons.has(m):
			_buttons[m] = _make_button(m)
			add_child(_buttons[m])
	for m in _buttons:
		_buttons[m].set_meta("selecting", m == selecting)
	visible = not modes.is_empty()

func _artifact_texture(artifact_id: String) -> Texture2D:
	for a in PlayerData.artifacts:
		if a and a.artifact_id == artifact_id:
			return a.texture
	return null

func _make_button(mode: String) -> Button:
	var def: Dictionary = MODES[mode]
	var b := Button.new()
	b.custom_minimum_size = Vector2(300, 74)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tr(def.body)
	b.icon = _artifact_texture(def.artifact_id)
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 52)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "%s\n%s" % [tr(def.title), _short_hint(mode)]
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	b.pressed.connect(func(): activated.emit(mode))
	b.draw.connect(_draw_glow.bind(b))
	return b

func _short_hint(mode: String) -> String:
	match mode:
		"alchemist": return tr("ui.artifact.active.alchemist")
		"chalice": return tr("ui.artifact.active.chalice")
		"eye": return tr("ui.artifact.active.eye")
	return ""

func _process(delta: float) -> void:
	_t += delta
	for m in _buttons:
		_buttons[m].queue_redraw()

func _draw_glow(b: Button) -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	var sel: bool = b.get_meta("selecting", false)
	var col := Color(0.55, 0.85, 1.0, 0.55 + 0.4 * pulse) if sel else Color(1.0, 0.78, 0.3, 0.35 + 0.35 * pulse)
	var r := Rect2(Vector2.ZERO, b.size).grow(2)
	b.draw_rect(r, col, false, 3.0)
