extends Control
class_name LockedOfferSlot
## Placeholder drawn in an empty shop/reward slot that the Village can unlock.
## Tells the player "there is more here — upgrade X" instead of an unexplained gap.

const NODE_NAME := "LockedOffer"

var title_text := ""
var hint_text := ""
var _t := 0.0

static func fill_empty_slots(slots: Array, unlocked_count: int, title: String, hint: String) -> void:
	for i in slots.size():
		var slot = slots[i]
		if not is_instance_valid(slot):
			continue
		var old = slot.get_node_or_null(NODE_NAME)
		if old:
			old.queue_free()
		if i < unlocked_count or not slot.is_empty():
			continue
		var lo := LockedOfferSlot.new()
		lo.name = NODE_NAME
		lo.title_text = title
		lo.hint_text = hint
		lo.mouse_filter = Control.MOUSE_FILTER_PASS
		lo.tooltip_text = hint
		lo.set_anchors_preset(Control.PRESET_FULL_RECT)
		slot.add_child(lo)
		slot.visible = true

func _ready() -> void:
	clip_contents = false
	if title_text.is_empty():
		return ## icon-only (small artifact slot)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 10)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 70)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(spacer)
	var t := Label.new()
	t.text = title_text
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_override("font", load("res://art/fonts/ui_title.tres"))
	t.add_theme_font_size_override("font_size", 22)
	t.add_theme_color_override("font_color", Color(0.85, 0.78, 0.6))
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(t)
	var h := Label.new()
	h.text = hint_text
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_theme_font_size_override("font_size", 19)
	h.add_theme_color_override("font_color", Color(0.72, 0.74, 0.8))
	h.custom_minimum_size = Vector2(10, 0)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(h)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2(6, 6), size - Vector2(12, 12))
	draw_rect(r, Color(0.04, 0.04, 0.07, 0.72), true)
	## dashed gold border
	var col := Color(0.85, 0.7, 0.35, 0.55 + 0.15 * sin(_t * 2.0))
	var dash := 12.0
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for k in 4:
		var a: Vector2 = pts[k]; var b: Vector2 = pts[k + 1]
		var L := a.distance_to(b); var d := (b - a) / L
		var s := 0.0
		while s < L:
			draw_line(a + d * s, a + d * minf(s + dash, L), col, 2.0)
			s += dash * 2.0
	## padlock
	var c := Vector2(size.x * 0.5, size.y * 0.5 - (58.0 if not title_text.is_empty() else 0.0))
	if title_text.is_empty():
		draw_set_transform(c, 0, Vector2(0.6, 0.6)); c = Vector2.ZERO
	var lock_col := Color(0.85, 0.72, 0.4, 0.9)
	draw_arc(c + Vector2(0, -8), 14, PI, TAU, 20, lock_col, 5.0)
	draw_rect(Rect2(c + Vector2(-20, -8), Vector2(40, 32)), lock_col, true)
	draw_circle(c + Vector2(0, 6), 4.5, Color(0.1, 0.08, 0.06))
