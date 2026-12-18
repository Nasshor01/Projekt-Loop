extends CanvasLayer
class_name VirtualMouse
## Human-like mouse for trailers/automation: moves the REAL cursor along eased,
## slightly curved paths and injects real mouse events (hover, press, drag,
## release), so the game reacts exactly as to a player. Draws its own cursor
## (the OS cursor isn't captured by Movie Maker).

var pos := Vector2(960, 700)
var pressed := false
var _ripples: Array = [] ## [pos, t]
var _draw_node: Control
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	layer = 128
	_rng.seed = 99
	_draw_node = Control.new()
	_draw_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_node.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_node.draw.connect(_draw_cursor)
	add_child(_draw_node)
	_send_motion(Vector2.ZERO)

func _process(delta: float) -> void:
	for r in _ripples:
		r[1] += delta
	_ripples = _ripples.filter(func(r): return r[1] < 0.45)
	_draw_node.queue_redraw()

func _send_motion(rel: Vector2) -> void:
	Input.warp_mouse(pos)
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func _send_button(down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	Input.parse_input_event(ev)

## Eased, slightly curved move (overshoot-free), like a hand guiding a mouse.
func move_to(target: Vector2, duration: float = 0.45) -> void:
	var start := pos
	var d := target - start
	var normal := Vector2(-d.y, d.x).normalized()
	var bend := _rng.randf_range(-0.12, 0.12) * d.length()
	var ctrl := start + d * 0.5 + normal * bend
	var t := 0.0
	while t < duration:
		await get_tree().process_frame
		t += get_process_delta_time()
		var k := clampf(t / duration, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k) ## smoothstep
		var a := start.lerp(ctrl, k)
		var b := ctrl.lerp(target, k)
		var np := a.lerp(b, k)
		var rel := np - pos
		pos = np
		_send_motion(rel)
	pos = target
	_send_motion(Vector2.ZERO)

func press() -> void:
	pressed = true
	_send_button(true)
	_ripples.append([pos, 0.0])

func release() -> void:
	pressed = false
	_send_button(false)

func click(at: Vector2, travel: float = 0.4) -> void:
	await move_to(at, travel)
	await get_tree().create_timer(0.08).timeout
	press()
	await get_tree().create_timer(0.07).timeout
	release()

func drag(from: Vector2, to: Vector2, grab_time: float = 0.35, travel: float = 0.6) -> void:
	await move_to(from, grab_time)
	await get_tree().create_timer(0.12).timeout
	press()
	await get_tree().create_timer(0.1).timeout
	## nudge so drag thresholds trigger, then travel
	await move_to(from + Vector2(0, -24), 0.08)
	await move_to(to, travel)
	await get_tree().create_timer(0.18).timeout
	release()

func _draw_cursor() -> void:
	var p := pos
	for r in _ripples:
		var k: float = r[1] / 0.45
		_draw_node.draw_arc(r[0], 10.0 + 34.0 * k, 0, TAU, 32, Color(1.0, 0.85, 0.45, 0.8 * (1.0 - k)), 3.0)
	var s := 1.0 if not pressed else 0.86
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 30), Vector2(8, 23), Vector2(14, 36), Vector2(20, 33), Vector2(14, 21), Vector2(24, 21)])
	for i in pts.size():
		pts[i] = p + pts[i] * s * 1.25
	var shadow := PackedVector2Array()
	for q in pts: shadow.append(q + Vector2(3, 4))
	_draw_node.draw_colored_polygon(shadow, Color(0, 0, 0, 0.45))
	_draw_node.draw_colored_polygon(pts, Color(0.98, 0.94, 0.84))
	var outline := pts.duplicate(); outline.append(pts[0])
	_draw_node.draw_polyline(outline, Color(0.35, 0.22, 0.08), 2.5, true)
