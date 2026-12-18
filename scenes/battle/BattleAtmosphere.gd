extends Node3D
class_name BattleAtmosphere
## 2.5D diorama look for the battle arena.
## Builds environment (fog, glow, tonemap), lighting rig, a ruined courtyard
## around the playable grid, broken pillars with torches, floating dust and a
## distant backdrop. Purely visual: never touches grid logic or picking.
##
## Usage (BattleScene._ready, after the grid is generated):
##   var atmo := BattleAtmosphere.new(); add_child(atmo); atmo.setup(battle_grid_instance, camera_3d)

const FLOOR_ATLAS_PATH := "res://art/sprites/map/battlegrid/tileset-spriteSheet.png"
const BACKDROP_PATH := "res://art/sprites/backgrounds/bg_battle_ruined_arena.png"
const TILE_PX := 64
const CELL := 2.0

## Atlas tiles used for the courtyard ring (cracked / mossy stone).
const RING_TILES := [Vector2i(3, 0), Vector2i(2, 0), Vector2i(0, 3), Vector2i(3, 3), Vector2i(2, 3), Vector2i(3, 2), Vector2i(1, 5)]
const PILLAR_TILES := [Vector2i(3, 0), Vector2i(0, 3)]

## Perspective camera tuning. BASE_FOV is used at ortho size 20 (the default zoom).
const BASE_FOV := 30.0
const PERSPECTIVE := true

var _grid: Node3D
var _camera: Camera3D
var _rng := RandomNumberGenerator.new()
var _atlas_img: Image
var _mat_cache := {}
var _torches: Array[OmniLight3D] = []
var _torch_base: Array[float] = []
var _time := 0.0
var _center := Vector3.ZERO
var _extent := Vector2(10, 8)

var _theme: Dictionary = {}

func setup(grid: Node3D, camera: Camera3D) -> void:
	_theme = LoopThemes.current()
	_grid = grid
	_camera = camera
	_rng.seed = 7331 ## stable look; must not consume the battle's global RNG
	_compute_bounds()
	_hide_space_background()
	_build_environment()
	_build_lights()
	## Every world is built from the same textured ruins; loops change what
	## happened to them (snow, molten cracks, moss & swamp, void) — no primitive props.
	var tid := String(_theme.get("id", "ruins"))
	if tid != "void":
		_build_ground()
	_build_courtyard_ring()
	_build_pillars_and_torches()
	_dress_world(tid)
	_build_dust()
	if tid == "ruins":
		_build_backdrop()
	if PERSPECTIVE and _camera:
		_convert_camera_to_perspective()

# ---------------------------------------------------------------------------

func _compute_bounds() -> void:
	var cells: Array = _grid.get_all_active_cells() if _grid.has_method("get_all_active_cells") else []
	if cells.is_empty():
		_center = Vector3(14, 0, 9)
		return
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for c in cells:
		mn.x = min(mn.x, c.x); mn.y = min(mn.y, c.y)
		mx.x = max(mx.x, c.x); mx.y = max(mx.y, c.y)
	var gp: Vector3 = _grid.global_position
	_center = gp + Vector3((mn.x + mx.x) * 0.5 * CELL, 0, (mn.y + mx.y) * 0.5 * CELL)
	_extent = Vector2((mx.x - mn.x + 1) * CELL * 0.5, (mx.y - mn.y + 1) * CELL * 0.5)

func _hide_space_background() -> void:
	var bs := get_parent()
	if bs and bs.has_node("SpaceBackground"):
		bs.get_node("SpaceBackground").visible = false

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = _theme.bg
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _theme.ambient
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.25
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = _theme.fog
	env.fog_density = 0.018
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.08
	var we := WorldEnvironment.new()
	we.name = "AtmosphereEnvironment"
	we.environment = env
	add_child(we)

func _build_lights() -> void:
	var bs := get_parent()
	var key: DirectionalLight3D = bs.get_node_or_null("DirectionalLight3D") if bs else null
	if key == null:
		key = DirectionalLight3D.new()
		add_child(key)
	## Warm low key light from the back-left: long soft shadows toward the camera.
	key.rotation_degrees = Vector3(-42, -35, 0)
	key.light_color = _theme.key
	key.light_energy = 1.25
	key.shadow_enabled = true
	key.shadow_blur = 1.6
	key.directional_shadow_max_distance = 90.0
	## Cool rim / fill from the opposite side, no shadows.
	var fill := DirectionalLight3D.new()
	fill.name = "FillLight"
	fill.rotation_degrees = Vector3(-30, 150, 0)
	fill.light_color = _theme.fill
	fill.light_energy = 0.35
	fill.shadow_enabled = false
	add_child(fill)

func _build_ground() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	var ramp := Gradient.new()
	var g_lo := Color(0.035, 0.03, 0.035)
	var g_mid := Color(0.09, 0.075, 0.07)
	var g_hi := Color(0.16, 0.13, 0.12)
	match String(_theme.get("id", "")):
		"frost": g_lo = Color(0.07, 0.08, 0.11); g_mid = Color(0.16, 0.18, 0.23); g_hi = Color(0.3, 0.33, 0.4)
		"inferno": g_lo = Color(0.03, 0.02, 0.02); g_mid = Color(0.08, 0.05, 0.045); g_hi = Color(0.16, 0.09, 0.07)
		"plague": g_lo = Color(0.03, 0.05, 0.03); g_mid = Color(0.07, 0.1, 0.05); g_hi = Color(0.14, 0.17, 0.08)
	ramp.set_color(0, g_lo)
	ramp.set_color(1, g_hi)
	ramp.add_point(0.55, g_mid)
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.color_ramp = ramp
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 1.0
	mat.uv1_scale = Vector3(6, 6, 1)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	var plane := PlaneMesh.new()
	plane.size = Vector2(260, 260)
	var mi := MeshInstance3D.new()
	mi.name = "Ground"
	mi.mesh = plane
	mi.material_override = mat
	mi.position = _center + Vector3(0, -0.85, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _atlas() -> Image:
	if _atlas_img == null:
		var t: Texture2D = load(FLOOR_ATLAS_PATH)
		if t:
			_atlas_img = t.get_image()
			if _atlas_img and _atlas_img.is_compressed():
				_atlas_img.decompress()
	return _atlas_img

func _tile_material(coord: Vector2i, tint: Color) -> StandardMaterial3D:
	var key := "%s|%s" % [coord, tint.to_html()]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.95
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var img := _atlas()
	if img:
		var r := Rect2i(coord * TILE_PX, Vector2i(TILE_PX, TILE_PX))
		if Rect2i(Vector2i.ZERO, img.get_size()).encloses(r):
			mat.albedo_texture = ImageTexture.create_from_image(img.get_region(r))
	_mat_cache[key] = mat
	return mat

func _build_courtyard_ring() -> void:
	## Sunken, broken flagstones around the arena so it reads as part of a ruin.
	var active := {}
	if _grid.has_method("get_all_active_cells"):
		for c in _grid.get_all_active_cells():
			active[c] = true
	var gp: Vector3 = _grid.global_position
	var box := BoxMesh.new()
	box.size = Vector3(CELL * 0.97, 0.5, CELL * 0.97)
	var root := Node3D.new()
	root.name = "CourtyardRing"
	add_child(root)
	var cx := int(round((_center.x - gp.x) / CELL))
	var cz := int(round((_center.z - gp.z) / CELL))
	var rx := int(_extent.x / CELL) + 6
	var rz := int(_extent.y / CELL) + 6
	for z in range(cz - rz, cz + rz + 1):
		for x in range(cx - rx, cx + rx + 1):
			var cell := Vector2i(x, z)
			if active.has(cell):
				continue
			## distance (in cells) from the nearest arena cell, approximated by ellipse
			var dx := float(x - cx) / float(rx)
			var dz := float(z - cz) / float(rz)
			var d := sqrt(dx * dx + dz * dz)
			var keep_chance := clampf(1.0 - d * 1.1, 0.0, 0.85)
			if _rng.randf() > keep_chance:
				continue
			var mi := MeshInstance3D.new()
			mi.mesh = box
			var shade := lerpf(0.36, 0.14, clampf(d, 0.0, 1.0)) * _rng.randf_range(0.8, 1.05)
			mi.material_override = _tile_material(RING_TILES[_rng.randi() % RING_TILES.size()], Color(shade, shade * 0.96, shade * 0.93))
			var sink := -0.42 - d * 0.35 - _rng.randf() * 0.12
			mi.position = gp + Vector3(x * CELL, sink, z * CELL)
			mi.rotation_degrees = Vector3(_rng.randf_range(-3, 3), _rng.randi_range(0, 3) * 90.0, _rng.randf_range(-3, 3))
			root.add_child(mi)

func _build_pillars_and_torches() -> void:
	var gp: Vector3 = _grid.global_position
	var root := Node3D.new()
	root.name = "Ruins"
	add_child(root)
	var count := 10
	for i in count:
		var ang := TAU * float(i) / float(count) + _rng.randf_range(-0.2, 0.2)
		var rad_x := _extent.x + _rng.randf_range(3.5, 7.0)
		var rad_z := _extent.y + _rng.randf_range(3.5, 7.0)
		var pos := _center + Vector3(cos(ang) * rad_x, 0, sin(ang) * rad_z)
		## keep the area right in front of the camera clear so the arena stays readable
		if sin(ang) > 0.45:
			continue
		var h := _rng.randf_range(2.0, 7.5)
		var pillar := _make_pillar(h)
		pillar.position = pos + Vector3(0, -0.8, 0)
		pillar.rotation_degrees.y = _rng.randf_range(0, 90)
		root.add_child(pillar)
		if i % 2 == 0 and h > 3.0:
			_add_torch(root, pos + Vector3(0, h - 0.4, 0))
	## Two brazier lights near the arena edges for warm local light on the tiles.
	_add_torch(root, _center + Vector3(-_extent.x - 1.2, 0.8, -_extent.y * 0.4), true)
	_add_torch(root, _center + Vector3(_extent.x + 1.2, 0.8, -_extent.y * 0.4), true)

func _make_pillar(height: float) -> Node3D:
	var n := Node3D.new()
	var seg_h := 1.0
	var segs := int(ceil(height / seg_h))
	var mat := _tile_material(PILLAR_TILES[_rng.randi() % PILLAR_TILES.size()], Color(0.36, 0.33, 0.33))
	var base := BoxMesh.new()
	base.size = Vector3(2.0, 0.5, 2.0)
	var bmi := MeshInstance3D.new()
	bmi.mesh = base
	bmi.material_override = mat
	bmi.position.y = 0.25
	n.add_child(bmi)
	for s in segs:
		var w := 1.25 - s * 0.02
		var b := BoxMesh.new()
		var this_h := seg_h if s < segs - 1 else maxf(0.3, height - s * seg_h)
		b.size = Vector3(w, this_h * 0.96, w)
		var mi := MeshInstance3D.new()
		mi.mesh = b
		mi.material_override = mat
		mi.position.y = 0.5 + s * seg_h + this_h * 0.5
		## broken top: last segment tilted
		if s == segs - 1:
			mi.rotation_degrees = Vector3(_rng.randf_range(-12, 12), _rng.randf_range(0, 40), _rng.randf_range(-12, 12))
		n.add_child(mi)
	return n

func _add_torch(parent: Node3D, pos: Vector3, brazier: bool = false) -> void:
	var light := OmniLight3D.new()
	light.light_color = _theme.torch
	light.light_energy = 2.6 if brazier else 2.0
	light.omni_range = 9.0 if brazier else 7.5
	light.omni_attenuation = 1.4
	light.shadow_enabled = false
	light.position = pos + Vector3(0, 0.6, 0)
	parent.add_child(light)
	_torches.append(light)
	_torch_base.append(light.light_energy)
	if brazier:
		var bowl := CylinderMesh.new()
		bowl.top_radius = 0.45
		bowl.bottom_radius = 0.25
		bowl.height = 0.5
		var stand := CylinderMesh.new()
		stand.top_radius = 0.08
		stand.bottom_radius = 0.14
		stand.height = 1.4
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.16, 0.13, 0.12)
		m.metallic = 0.6
		m.roughness = 0.5
		var smi := MeshInstance3D.new(); smi.mesh = stand; smi.material_override = m
		smi.position = pos + Vector3(0, -0.15, 0)
		var bmi := MeshInstance3D.new(); bmi.mesh = bowl; bmi.material_override = m
		bmi.position = pos + Vector3(0, 0.6, 0)
		parent.add_child(smi); parent.add_child(bmi)
	parent.add_child(_make_fire(pos + Vector3(0, 0.75 if brazier else 0.1, 0), 1.0 if brazier else 0.7))

func _make_fire(pos: Vector3, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = 28
	p.lifetime = 0.7
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.18 * size
	p.direction = Vector3.UP
	p.spread = 12.0
	p.gravity = Vector3(0, 2.2, 0)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.1
	p.scale_amount_min = 0.5 * size
	p.scale_amount_max = 0.9 * size
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1)); curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	var tc: Color = _theme.get("torch", Color(1.0, 0.58, 0.25))
	grad.set_color(0, tc.lightened(0.45))
	grad.set_color(1, Color(tc.r * 0.5, tc.g * 0.1, tc.b * 0.1, 0))
	grad.add_point(0.35, Color(tc.r, tc.g, tc.b, 0.75))
	p.color_ramp = grad
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot_texture()
	quad.material = m
	p.mesh = quad
	return p

func _soft_dot_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t

func _build_dust() -> void:
	## Ambient particles by loop theme: dust (ruins), snow, embers, spores, void motes.
	var kind := String(_theme.get("particles", "dust"))
	var col: Color = _theme.get("particle_color", Color(1.0, 0.75, 0.45))
	var p := CPUParticles3D.new()
	p.name = "Ambient_" + kind
	p.position = _center + Vector3(0, 2.5, 0)
	p.amount = 70
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(_extent.x + 6, 2.5, _extent.y + 6)
	p.direction = Vector3(0.3, 1, 0)
	p.spread = 60.0
	p.gravity = Vector3(0.05, 0.08, 0)
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.25
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.0
	var size := 0.09
	var peak := 0.35
	match kind:
		"snow":
			p.amount = 260; p.lifetime = 6.0; p.preprocess = 6.0
			p.position = _center + Vector3(0, 7.0, 0)
			p.emission_box_extents = Vector3(_extent.x + 10, 1.0, _extent.y + 10)
			p.direction = Vector3(0.25, -1, 0.1); p.spread = 12.0
			p.gravity = Vector3(0.3, -0.6, 0); p.initial_velocity_min = 0.6; p.initial_velocity_max = 1.2
			size = 0.11; peak = 0.8
		"embers":
			p.amount = 140; p.lifetime = 5.0; p.preprocess = 5.0
			p.position = _center + Vector3(0, 0.3, 0)
			p.direction = Vector3(0, 1, 0); p.spread = 25.0
			p.gravity = Vector3(0.2, 0.5, 0); p.initial_velocity_min = 0.4; p.initial_velocity_max = 1.2
			size = 0.08; peak = 0.9
		"spores":
			p.amount = 110; p.lifetime = 10.0; p.preprocess = 10.0
			p.gravity = Vector3(0.02, 0.05, 0.02); size = 0.12; peak = 0.5
		"void":
			p.amount = 90; p.lifetime = 7.0; p.preprocess = 7.0
			p.direction = Vector3(0, -1, 0); p.gravity = Vector3(0, -0.1, 0)
			size = 0.1; peak = 0.6
	var grad := Gradient.new()
	grad.set_color(0, Color(col.r, col.g, col.b, 0))
	grad.set_color(1, Color(col.r, col.g, col.b, 0))
	grad.add_point(0.3, Color(col.r, col.g, col.b, peak))
	grad.add_point(0.7, Color(col.r, col.g, col.b, peak * 0.6))
	p.color_ramp = grad
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if kind != "snow" else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot_texture()
	quad.material = m
	p.mesh = quad
	add_child(p)

func _build_backdrop() -> void:
	var tex: Texture2D = load(BACKDROP_PATH)
	if tex == null:
		return
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = tex
	m.albedo_color = Color(0.55, 0.5, 0.6)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.disable_receive_shadows = true
	var q := QuadMesh.new()
	var aspect := float(tex.get_width()) / float(tex.get_height())
	q.size = Vector2(150, 150 / aspect)
	var mi := MeshInstance3D.new()
	mi.name = "Backdrop"
	mi.mesh = q
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	## Far behind the arena, standing upright, base sunk into the fogged ground.
	mi.position = _center + Vector3(0, q.size.y * 0.5 - 14.0, -70)
	add_child(mi)

func _convert_camera_to_perspective() -> void:
	var fwd := -_camera.global_transform.basis.z
	## point on the ground the ortho camera was looking at
	var t := -_camera.global_position.y / fwd.y if absf(fwd.y) > 0.01 else 20.0
	var look := _camera.global_position + fwd * t
	## Slightly steeper diorama angle.
	var rot := _camera.rotation
	rot.x = deg_to_rad(-44.0)
	_camera.rotation = rot
	fwd = -_camera.global_transform.basis.z
	var half_h := _camera.size * 0.5
	var dist := half_h / tan(deg_to_rad(BASE_FOV * 0.5)) * 1.02
	## Nudge the framing so the arena sits above the card hand.
	look += Vector3(0, 0, 2.6)
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = BASE_FOV
	_camera.near = 0.5
	_camera.far = 400.0
	_camera.global_position = look - fwd * dist
	var bs := get_parent()
	if bs and "_cam_target_pos" in bs:
		bs._cam_target_pos = _camera.position
		bs._cam_target_rot_x = _camera.rotation.x

func _process(delta: float) -> void:
	_time += delta
	for i in _torches.size():
		var l := _torches[i]
		if is_instance_valid(l):
			var f := sin(_time * 9.0 + i * 1.7) * 0.08 + sin(_time * 23.0 + i * 3.1) * 0.05
			l.light_energy = _torch_base[i] * (1.0 + f)
	## Keep ortho-style zoom working with the perspective camera.
	if PERSPECTIVE and _camera and _camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		_camera.fov = clampf(BASE_FOV * _camera.size / 20.0, 10.0, 60.0)


# ===========================================================================
# Themed worlds (NG+ loops): each gets its own props, not just a colour grade.
# All procedural meshes — no new art assets needed.
# ===========================================================================

func _ring_positions(count: int, min_pad: float, max_pad: float, keep_front_clear: bool = true) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in count:
		var ang := TAU * float(i) / float(count) + _rng.randf_range(-0.25, 0.25)
		if keep_front_clear and sin(ang) > 0.45:
			continue
		var rx := _extent.x + _rng.randf_range(min_pad, max_pad)
		var rz := _extent.y + _rng.randf_range(min_pad, max_pad)
		out.append(_center + Vector3(cos(ang) * rx, 0, sin(ang) * rz))
	return out

func _mat(col: Color, rough: float = 0.8, metal: float = 0.0, emit: Color = Color.BLACK, emit_e: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _spike(h: float, r: float, mat: Material, sides: int = 6) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = mat
	mi.position.y = h * 0.5
	return mi

func _cluster(at: Vector3, mat: Material, n: int, hmin: float, hmax: float, rmin: float, rmax: float, sides: int = 6) -> Node3D:
	var root := Node3D.new()
	root.position = at
	for k in n:
		var sp := _spike(_rng.randf_range(hmin, hmax), _rng.randf_range(rmin, rmax), mat, sides)
		var holder := Node3D.new()
		holder.position = Vector3(_rng.randf_range(-0.9, 0.9), -0.6, _rng.randf_range(-0.9, 0.9))
		holder.rotation_degrees = Vector3(_rng.randf_range(-22, 22), _rng.randf_range(0, 360), _rng.randf_range(-22, 22))
		holder.add_child(sp)
		root.add_child(holder)
	return root

# --- Frozen Wastes ---------------------------------------------------------
func _build_frost_props() -> void:
	var root := Node3D.new(); root.name = "FrostProps"; add_child(root)
	var ice := _mat(Color(0.55, 0.8, 1.0), 0.08, 0.2, Color(0.35, 0.65, 1.0), 0.9, 0.82)
	var ice_dark := _mat(Color(0.35, 0.55, 0.85), 0.1, 0.3, Color(0.2, 0.45, 0.9), 0.5, 0.9)
	var snow := _mat(Color(0.62, 0.68, 0.78), 1.0)
	for pos in _ring_positions(12, 3.0, 8.0):
		if _rng.randf() < 0.6:
			root.add_child(_cluster(pos, ice if _rng.randf() < 0.6 else ice_dark, _rng.randi_range(3, 6), 2.0, 6.5, 0.35, 0.9))
			var l := OmniLight3D.new()
			l.light_color = Color(0.5, 0.8, 1.0); l.light_energy = 1.2; l.omni_range = 6.0
			l.position = pos + Vector3(0, 1.8, 0)
			root.add_child(l)
		## snow drift
		var drift := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 1.0; sph.height = 2.0
		drift.mesh = sph
		drift.material_override = snow
		drift.scale = Vector3(_rng.randf_range(1.5, 3.0), _rng.randf_range(0.35, 0.7), _rng.randf_range(1.2, 2.5))
		drift.position = pos + Vector3(_rng.randf_range(-1.5, 1.5), -0.75, _rng.randf_range(-1.5, 1.5))
		root.add_child(drift)
	## frozen pillar stumps with snow caps
	for pos in _ring_positions(5, 2.5, 5.0):
		var p := _make_pillar(_rng.randf_range(1.5, 3.5))
		p.position = pos + Vector3(0, -0.8, 0)
		root.add_child(p)
		var cap := MeshInstance3D.new()
		var cs := SphereMesh.new(); cs.radius = 0.8; cs.height = 0.6
		cap.mesh = cs; cap.material_override = snow
		var top := 0.0
		for c in p.get_children():
			if c is MeshInstance3D: top = maxf(top, c.position.y + 0.5)
		cap.position = pos + Vector3(0, top - 0.75, 0)
		root.add_child(cap)

# --- Burning Realm ---------------------------------------------------------
func _lava_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded;
uniform float t_scale = 1.0;
float h(vec2 p){ return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5); }
float n(vec2 p){ vec2 i=floor(p); vec2 f=fract(p); f=f*f*(3.0-2.0*f);
	return mix(mix(h(i),h(i+vec2(1,0)),f.x), mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x), f.y); }
void fragment(){
	vec2 uv = UV * 6.0;
	float v = n(uv + vec2(TIME*0.15, TIME*0.05)) * 0.6 + n(uv*2.3 - vec2(TIME*0.1, 0.0)) * 0.4;
	vec3 hot = vec3(1.0, 0.75, 0.25);
	vec3 mid = vec3(0.95, 0.28, 0.04);
	vec3 crust = vec3(0.18, 0.04, 0.02);
	vec3 c = mix(crust, mid, smoothstep(0.35, 0.6, v));
	c = mix(c, hot, smoothstep(0.7, 0.9, v));
	ALBEDO = c * 1.6;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m

func _build_inferno_props() -> void:
	var root := Node3D.new(); root.name = "InfernoProps"; add_child(root)
	var obsidian := _mat(Color(0.06, 0.04, 0.05), 0.15, 0.4)
	var lava := _lava_material()
	## lava pools sunk into the ground around the arena
	for pos in _ring_positions(9, 3.0, 9.0, false):
		if pos.z > _center.z + _extent.y + 1.0 and abs(pos.x - _center.x) < _extent.x:
			continue
		var pool := MeshInstance3D.new()
		var pm := PlaneMesh.new(); pm.size = Vector2(_rng.randf_range(3.0, 6.0), _rng.randf_range(2.5, 5.0))
		pool.mesh = pm
		pool.material_override = lava
		pool.position = pos + Vector3(0, -0.8, 0)
		pool.rotation_degrees.y = _rng.randf_range(0, 180)
		pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(pool)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.45, 0.15); l.light_energy = 2.2; l.omni_range = 7.0
		l.position = pos + Vector3(0, 0.4, 0)
		root.add_child(l)
		_torches.append(l); _torch_base.append(l.light_energy)
	## obsidian spikes
	for pos in _ring_positions(14, 2.5, 8.0):
		root.add_child(_cluster(pos, obsidian, _rng.randi_range(2, 5), 1.5, 5.5, 0.4, 1.0, 5))
	## rising heat embers from the pools are handled by the ambient "embers" particles

# --- Plague Marsh ----------------------------------------------------------
func _swamp_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode specular_schlick_ggx;
void fragment(){
	vec2 uv = UV * 10.0;
	float r = sin(uv.x*3.0 + TIME*0.8) * 0.5 + sin(uv.y*2.6 - TIME*0.6) * 0.5;
	ALBEDO = vec3(0.025, 0.04, 0.02) + vec3(0.01, 0.02, 0.008) * r;
	ROUGHNESS = 0.55;
	METALLIC = 0.0;
	EMISSION = vec3(0.015, 0.04, 0.01) * (0.6 + 0.4 * r);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m

func _make_dead_tree(h: float) -> Node3D:
	var n := Node3D.new()
	var bark := _mat(Color(0.12, 0.1, 0.08), 1.0)
	var trunk := MeshInstance3D.new()
	var c := CylinderMesh.new(); c.top_radius = 0.12; c.bottom_radius = 0.35; c.height = h; c.radial_segments = 6
	trunk.mesh = c; trunk.material_override = bark; trunk.position.y = h * 0.5
	n.add_child(trunk)
	for k in _rng.randi_range(3, 5):
		var b := MeshInstance3D.new()
		var bc := CylinderMesh.new(); bc.top_radius = 0.02; bc.bottom_radius = 0.1; bc.height = _rng.randf_range(1.0, 2.2); bc.radial_segments = 5
		b.mesh = bc; b.material_override = bark
		var holder := Node3D.new()
		holder.position.y = h * _rng.randf_range(0.5, 0.95)
		holder.rotation_degrees = Vector3(_rng.randf_range(35, 70), _rng.randf_range(0, 360), 0)
		b.position.y = bc.height * 0.5
		holder.add_child(b)
		n.add_child(holder)
	return n

func _make_mushroom(h: float) -> Node3D:
	var n := Node3D.new()
	var stem := MeshInstance3D.new()
	var c := CylinderMesh.new(); c.top_radius = 0.12 * h; c.bottom_radius = 0.18 * h; c.height = h; c.radial_segments = 8
	stem.mesh = c; stem.material_override = _mat(Color(0.75, 0.72, 0.6), 0.9); stem.position.y = h * 0.5
	n.add_child(stem)
	var cap := MeshInstance3D.new()
	var s := SphereMesh.new(); s.radius = 0.55 * h; s.height = 0.5 * h; s.is_hemisphere = true
	cap.mesh = s
	cap.material_override = _mat(Color(0.22, 0.38, 0.14), 0.6, 0.0, Color(0.4, 0.9, 0.25), 0.45)
	cap.position.y = h
	n.add_child(cap)
	var l := OmniLight3D.new()
	l.light_color = Color(0.5, 1.0, 0.35); l.light_energy = 0.5 * h; l.omni_range = 2.0 + h
	l.position.y = h + 0.3
	n.add_child(l)
	return n

func _build_plague_props() -> void:
	var root := Node3D.new(); root.name = "PlagueProps"; add_child(root)
	var water := MeshInstance3D.new()
	var wm := PlaneMesh.new(); wm.size = Vector2(160, 160)
	water.mesh = wm
	water.material_override = _swamp_material()
	water.position = _center + Vector3(0, -0.62, 0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(water)
	for pos in _ring_positions(9, 3.5, 9.0):
		var t := _make_dead_tree(_rng.randf_range(3.5, 7.0))
		t.position = pos + Vector3(0, -0.7, 0)
		t.rotation_degrees = Vector3(_rng.randf_range(-6, 6), _rng.randf_range(0, 360), _rng.randf_range(-6, 6))
		root.add_child(t)
	for pos in _ring_positions(14, 1.5, 6.0, false):
		if pos.z > _center.z + _extent.y and abs(pos.x - _center.x) < _extent.x * 0.8:
			continue
		var m := _make_mushroom(_rng.randf_range(0.5, 1.6))
		m.position = pos + Vector3(0, -0.6, 0)
		root.add_child(m)

# --- The Void --------------------------------------------------------------
func _build_void_world() -> void:
	## Arena floats in an endless starfield; broken islands drift around it.
	var bs := get_parent()
	if bs and bs.has_node("SpaceBackground"):
		var sb: Node3D = bs.get_node("SpaceBackground")
		sb.visible = true
		sb.position.y = -14.0
	var root := Node3D.new(); root.name = "VoidProps"; add_child(root)
	var rock := _mat(Color(0.16, 0.13, 0.2), 0.9)
	var crystal := _mat(Color(0.7, 0.4, 1.0), 0.1, 0.3, Color(0.65, 0.3, 1.0), 1.6, 0.85)
	## underside of the arena: a rocky root hanging into the void
	var under := _cluster(_center + Vector3(0, -1.6, 0), rock, 7, 3.0, 7.0, 1.5, 3.0, 7)
	under.rotation_degrees.x = 180
	root.add_child(under)
	for pos in _ring_positions(10, 4.0, 14.0):
		var isle := Node3D.new()
		isle.position = pos + Vector3(0, _rng.randf_range(-4.0, 2.5), 0)
		var base := MeshInstance3D.new()
		var b := BoxMesh.new(); b.size = Vector3(_rng.randf_range(1.5, 3.5), 0.7, _rng.randf_range(1.5, 3.0))
		base.mesh = b; base.material_override = _tile_material(RING_TILES[_rng.randi() % RING_TILES.size()], Color(0.45, 0.4, 0.55))
		isle.add_child(base)
		var hang := _cluster(Vector3(0, 0.1, 0), rock, 3, 1.0, 3.0, 0.6, 1.2, 6)
		hang.rotation_degrees.x = 180
		isle.add_child(hang)
		if _rng.randf() < 0.6:
			isle.add_child(_cluster(Vector3(0, 0.9, 0), crystal, _rng.randi_range(2, 4), 0.8, 2.4, 0.2, 0.45))
		root.add_child(isle)
		_floaters.append(isle)
		_floater_base.append(isle.position.y)
		var l := OmniLight3D.new()
		l.light_color = Color(0.7, 0.4, 1.0); l.light_energy = 1.0; l.omni_range = 5.0
		l.position = Vector3(0, 1.5, 0)
		isle.add_child(l)

var _floaters: Array[Node3D] = []
var _floater_base: Array[float] = []

func _physics_process(_d: float) -> void:
	for i in _floaters.size():
		if is_instance_valid(_floaters[i]):
			_floaters[i].position.y = _floater_base[i] + sin(_time * 0.6 + i * 1.3) * 0.35
			_floaters[i].rotation.y += 0.002 * (1 if i % 2 == 0 else -1)


const THEME_OVERLAY_SHADER := preload("res://art/shaders/world_theme_overlay.gdshader")

func _overlay(mode: int, strength: float = 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = THEME_OVERLAY_SHADER
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("strength", strength)
	return m

func _apply_overlay_recursive(n: Node, mat: Material) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).material_override is StandardMaterial3D:
		(n as MeshInstance3D).material_overlay = mat
	for c in n.get_children():
		_apply_overlay_recursive(c, mat)

func _dress_world(tid: String) -> void:
	var ring := get_node_or_null("CourtyardRing")
	var ruins := get_node_or_null("Ruins")
	match tid:
		"frost":
			var snow := _overlay(1)
			for r in [ring, ruins]:
				if r: _apply_overlay_recursive(r, snow)
			## light dusting on the arena edges' sunken tiles only (arena stays readable)
		"inferno":
			var lava := _overlay(2)
			for r in [ring, ruins]:
				if r: _apply_overlay_recursive(r, lava)
			_build_lava_pools()
		"plague":
			var moss := _overlay(3)
			for r in [ring, ruins]:
				if r: _apply_overlay_recursive(r, moss)
			_build_swamp_water()
		"void":
			var rift := _overlay(4)
			for r in [ring, ruins]:
				if r: _apply_overlay_recursive(r, rift)
			_make_ruins_float(ring, ruins)

func _build_lava_pools() -> void:
	var root := Node3D.new(); root.name = "LavaPools"; add_child(root)
	var lava := _lava_material()
	for pos in _ring_positions(7, 4.0, 9.0):
		var pool := MeshInstance3D.new()
		var pm := PlaneMesh.new(); pm.size = Vector2(_rng.randf_range(2.5, 4.5), _rng.randf_range(2.0, 3.5))
		pool.mesh = pm
		pool.material_override = lava
		pool.position = pos + Vector3(0, -0.82, 0)
		pool.rotation_degrees.y = _rng.randi_range(0, 3) * 90.0
		pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(pool)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.45, 0.15); l.light_energy = 1.8; l.omni_range = 6.0
		l.position = pos + Vector3(0, 0.3, 0)
		root.add_child(l)
		_torches.append(l); _torch_base.append(l.light_energy)

func _build_swamp_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "SwampWater"
	var wm := PlaneMesh.new(); wm.size = Vector2(160, 160)
	water.mesh = wm
	water.material_override = _swamp_material()
	water.position = _center + Vector3(0, -0.66, 0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

func _make_ruins_float(ring: Node, ruins: Node) -> void:
	## The courtyard has broken apart: stones drift in the void around the arena.
	var bs := get_parent()
	if bs and bs.has_node("SpaceBackground"):
		var sb: Node3D = bs.get_node("SpaceBackground")
		sb.visible = true
		sb.position.y = -16.0
	for r in [ring, ruins]:
		if r == null: continue
		for c in r.get_children():
			if c is Node3D:
				var n := c as Node3D
				var dist := Vector2(n.position.x - _center.x, n.position.z - _center.z).length()
				n.position.y += -0.4 - _rng.randf_range(0.0, 1.2) - dist * 0.08
				n.rotation_degrees += Vector3(_rng.randf_range(-8, 8), 0, _rng.randf_range(-8, 8))
				_floaters.append(n)
				_floater_base.append(n.position.y)
