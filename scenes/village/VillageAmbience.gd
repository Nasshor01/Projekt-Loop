extends Node2D
class_name VillageAmbience
## Evening mood for the village hub: dusk tint, warm lights at every ruin,
## a central campfire with embers, fireflies and slow drifting fog.
## Lives under VillageWorld/Plateau (layout pixel space 512×343, scaled 4×).

const FIRE_POS := Vector2(205, 212)

var _lights: Array[PointLight2D] = []
var _base_energy: Array[float] = []
var _t := 0.0

func _ready() -> void:
	z_index = 0
	var mod := CanvasModulate.new()
	mod.color = Color(0.46, 0.46, 0.6)
	get_parent().get_parent().add_child.call_deferred(mod)
	_build_ground_details()
	_build_fog()
	_add_campfire(FIRE_POS)
	var buildings := get_parent().get_node_or_null("Buildings")
	if buildings:
		for slot in buildings.get_children():
			if slot is Node2D:
				_add_light(slot.position + Vector2(0, 4), Color(1.0, 0.72, 0.42), 0.55, 0.55)
	_build_fireflies()

func _radial_tex(size: int = 256) -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = size
	t.height = size
	return t

func _add_light(pos: Vector2, col: Color, energy: float, scale_f: float) -> PointLight2D:
	var l := PointLight2D.new()
	l.texture = _radial_tex()
	l.position = pos
	l.color = col
	l.energy = energy
	l.texture_scale = scale_f
	l.blend_mode = Light2D.BLEND_MODE_ADD
	add_child(l)
	_lights.append(l)
	_base_energy.append(energy)
	return l

func _add_campfire(pos: Vector2) -> void:
	_add_light(pos, Color(1.0, 0.6, 0.28), 1.25, 1.1)
	## stone ring + logs drawn as a tiny procedural sprite
	var ring := _CampfireRing.new()
	ring.position = pos
	add_child(ring)
	var p := CPUParticles2D.new()
	p.position = pos + Vector2(0, -1)
	p.amount = 40
	p.lifetime = 0.9
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 2.0
	p.direction = Vector2.UP
	p.spread = 18
	p.gravity = Vector2(0, -18)
	p.initial_velocity_min = 4
	p.initial_velocity_max = 10
	p.scale_amount_min = 1.6
	p.scale_amount_max = 3.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 0.9, 0.5, 1))
	grad.set_color(1, Color(0.6, 0.08, 0.02, 0))
	grad.add_point(0.4, Color(1, 0.5, 0.1, 0.9))
	p.color_ramp = grad
	var light_mat := CanvasItemMaterial.new()
	light_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	light_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	p.material = light_mat
	add_child(p)
	## sparks drifting high
	var s := p.duplicate() as CPUParticles2D
	s.amount = 10
	s.lifetime = 2.4
	s.scale_amount_min = 0.4
	s.scale_amount_max = 0.8
	s.initial_velocity_min = 8
	s.initial_velocity_max = 16
	s.spread = 35
	add_child(s)

func _build_fireflies() -> void:
	var p := CPUParticles2D.new()
	p.position = Vector2(256, 200)
	p.amount = 34
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(230, 90)
	p.direction = Vector2(1, -0.3)
	p.spread = 180
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 1
	p.initial_velocity_max = 4
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.6
	var grad := Gradient.new()
	grad.set_color(0, Color(0.9, 1, 0.5, 0))
	grad.set_color(1, Color(0.9, 1, 0.5, 0))
	grad.add_point(0.2, Color(0.95, 1, 0.55, 0.9))
	grad.add_point(0.5, Color(0.7, 0.9, 0.35, 0.2))
	grad.add_point(0.75, Color(0.95, 1, 0.55, 0.9))
	p.color_ramp = grad
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	p.material = m
	add_child(p)

func _build_fog() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.006
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.width = 512
	tex.height = 256
	tex.seamless = true
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec4 tint : source_color = vec4(0.42, 0.44, 0.58, 1.0);
uniform float strength = 0.16;
void fragment() {
	vec2 uv = UV * vec2(1.6, 1.0);
	float n1 = texture(noise_tex, uv + vec2(TIME * 0.006, 0.0)).r;
	float n2 = texture(noise_tex, uv * 1.7 + vec2(-TIME * 0.009, TIME * 0.002)).r;
	float n = smoothstep(0.42, 0.85, n1 * 0.6 + n2 * 0.5);
	float band = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.6, UV.y);
	COLOR = vec4(tint.rgb, n * band * strength);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("noise_tex", tex)
	var r := ColorRect.new()
	r.material = mat
	r.position = Vector2(-60, 80)
	r.size = Vector2(632, 300)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)

func _build_ground_details() -> void:
	var d := _GroundDetails.new()
	d.fire = FIRE_POS
	var buildings := get_parent().get_node_or_null("Buildings")
	if buildings:
		for slot in buildings.get_children():
			if slot is Node2D:
				d.targets.append(slot.position)
	add_child(d)

func _process(delta: float) -> void:
	_t += delta
	for i in _lights.size():
		var f := sin(_t * 7.0 + i * 2.1) * 0.06 + sin(_t * 17.0 + i) * 0.04
		_lights[i].energy = _base_energy[i] * (1.0 + f)


class _CampfireRing extends Node2D:
	func _draw() -> void:
		var stone := Color(0.2, 0.19, 0.2)
		for k in 10:
			var a := TAU * k / 10.0
			draw_circle(Vector2(cos(a) * 5.0, sin(a) * 2.6 + 1.0), 0.9, stone)
		draw_line(Vector2(-4, 1), Vector2(4, -1), Color(0.3, 0.18, 0.1), 1.6)
		draw_line(Vector2(-4, -1), Vector2(4, 1.5), Color(0.26, 0.15, 0.08), 1.6)


## Worn dirt paths from the campfire to each ruin + scattered stones and dry grass.
class _GroundDetails extends Node2D:
	var fire := Vector2.ZERO
	var targets: Array[Vector2] = []
	func _draw() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 99
		var path_col := Color(0.16, 0.11, 0.08, 0.55)
		var edge_col := Color(0.1, 0.07, 0.05, 0.35)
		for t in targets:
			var a := fire
			var b := t + Vector2(0, 6)
			var steps := int(a.distance_to(b) / 3.0)
			var perp := (b - a).orthogonal().normalized()
			var bend := rng.randf_range(-14, 14)
			for k in steps + 1:
				var f := float(k) / float(maxi(steps, 1))
				var p := a.lerp(b, f) + perp * sin(f * PI) * bend
				draw_circle(p, 3.2, edge_col)
				draw_circle(p + Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6)), 2.2, path_col)
		## pebbles and dry grass tufts across the plateau (kept off the paths' ends)
		for k in 260:
			var p := Vector2(rng.randf_range(20, 492), rng.randf_range(165, 335))
			if p.distance_to(fire) < 14: continue
			if rng.randf() < 0.55:
				var g := Color(0.42, 0.38, 0.22, 0.8).darkened(rng.randf_range(0, 0.4))
				for j in 3:
					var dx := rng.randf_range(-1.6, 1.6)
					draw_line(p, p + Vector2(dx, -rng.randf_range(1.8, 3.6)), g, 0.7)
			else:
				var c := Color(0.3, 0.28, 0.27).darkened(rng.randf_range(0, 0.35))
				var r := rng.randf_range(0.6, 1.6)
				draw_circle(p + Vector2(0.4, 0.4), r, Color(0, 0, 0, 0.35))
				draw_circle(p, r, c)
