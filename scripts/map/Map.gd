# Soubor: scripts/map/Map.gd
# POPIS: Kompletní finální verze s dynamickým výběrem soubojů a správným zvýrazňováním.
extends Node2D

const MapNodeScene = preload("res://scenes/map/MapNode.tscn")
const ConnectionLineScene = preload("res://scenes/map/ConnectionLine.tscn")
const TutorialSpeechClass = preload("res://scenes/ui/TutorialSpeech.gd")

const VISITED_PATH_COLOR = Color.GOLD
const REACHABLE_PATH_COLOR = Color.WHITE

# Target on-screen icon size in world pixels (independent of source texture size).
const ICON_TARGET_SIZE := {
	"boss": 300.0,
	"rest": 48.0,
	"shop": 44.0,
	"event": 54.0,
	"default": 46.0,
}
const CAMERA_HORIZONTAL_PADDING := 220.0
const CAMERA_VERTICAL_PADDING := 180.0
const CAMERA_SCROLL_STEP := 90.0
const CAMERA_MAX_WIDTH_ZOOM := 1.05
# Leave room for legend + seed panel on the left so nodes don't overlap UI.
const CAMERA_LEFT_UI_MARGIN := 210.0
const CAMERA_RIGHT_UI_MARGIN := 40.0
const PULSE_REACHABLE_SCALE := Vector2(1.06, 1.06)
const PULSE_CURRENT_SCALE := Vector2(1.08, 1.08)
const HOVER_SCALE := Vector2(1.12, 1.12)
const HOVER_MODULATE := Color(1.12, 1.12, 1.02)

# --- Seznamy možných soubojů ---
# STS-style: první N normal fightů (a raná patra) berou easy pool.
const EASY_MONSTER_FIGHT_LIMIT := 3
const EASY_MONSTER_MAX_ROW := 2  # row 0..2 = první 3 patra

## Patra 3..8 = těžké rané, 9+ = těžké pozdní.
const HARD_EARLY_MAX_ROW := 8
## Patro 0 je vždy úvodní souboj (nelosuje se).
const FIRST_BATTLE_PATH := "res://data/encounters/first_battle.tres"
## Anti-repeat fallback: když dojdou nepoužité, aspoň ne posledních N odehraných.
const ENCOUNTER_RECENT_BLOCK := 2
## Váha kandidáta se stejným hlavním tagem jako minulý souboj (ostatní mají 1.0).
const SAME_TAG_WEIGHT := 1.0 / 3.0

const ENCOUNTER_POOL_PATHS := {
	EncounterData.Tier.EASY: "res://data/encounters/pools/easy_pool.tres",
	EncounterData.Tier.HARD_EARLY: "res://data/encounters/pools/hard_early_pool.tres",
	EncounterData.Tier.HARD_LATE: "res://data/encounters/pools/hard_late_pool.tres",
	EncounterData.Tier.ELITE: "res://data/encounters/pools/elite_pool.tres",
	EncounterData.Tier.BOSS: "res://data/encounters/pools/boss_pool.tres",
}

var node_textures = {
	MapNodeResource.NodeType.MONSTER: preload("res://art/sprites/map/icon/monster.png"),
	MapNodeResource.NodeType.ELITE: preload("res://art/sprites/map/icon/elite.png"),
	MapNodeResource.NodeType.EVENT: preload("res://art/sprites/map/icon/event.png"),
	MapNodeResource.NodeType.REST: preload("res://art/sprites/map/icon/campfire.png"),
	MapNodeResource.NodeType.SHOP: preload("res://art/sprites/map/icon/shop.png"),
	MapNodeResource.NodeType.TREASURE: preload("res://art/sprites/map/icon/chest.png"),
	MapNodeResource.NodeType.BOSS: preload("res://art/sprites/map/icon/boss.png")
}

var map_data: MapData
var map_nodes_visual: Dictionary = {}
var _tutorial_nodes: Dictionary = {}

var node_names = {
	MapNodeResource.NodeType.MONSTER: "ui.map.node.monster",
	MapNodeResource.NodeType.ELITE: "ui.map.node.elite",
	MapNodeResource.NodeType.EVENT: "ui.map.node.event",
	MapNodeResource.NodeType.REST: "ui.map.node.rest",
	MapNodeResource.NodeType.SHOP: "ui.map.node.shop",
	MapNodeResource.NodeType.TREASURE: "ui.map.node.treasure",
	MapNodeResource.NodeType.BOSS: "ui.map.node.boss"
}

@onready var legend_panel: Panel = $CanvasLayer/LegendPanel
@onready var legend_container = $CanvasLayer/LegendPanel/LegendContainer

@onready var generator_node = $MapGenerator
@onready var connections_container = $Connections
@onready var seed_label: Label = $CanvasLayer/SeedLabel
@onready var seed_line_edit: LineEdit = $CanvasLayer/Panel/VBoxContainer/SeedLineEdit
@onready var generate_seed_button: Button = $CanvasLayer/Panel/VBoxContainer/GenerateSeedButton
@onready var random_seed_button: Button = $CanvasLayer/Panel/VBoxContainer/RandomSeedButton
@onready var camera: Camera2D = $Camera2D
@onready var dev_console: CanvasLayer = $DevConsole

var _map_center_x: float = 0.0
var _camera_y_min: float = 0.0
var _camera_y_max: float = 0.0

func _ready():
	# Area2D node clicks need viewport picking (same as village plateau buildings).
	var vp := get_viewport()
	if vp:
		vp.physics_object_picking = true
	# Tato funkce se volá při startu scény
	generate_seed_button.pressed.connect(_on_generate_custom_seed_pressed)
	random_seed_button.pressed.connect(_on_generate_random_seed_pressed)
	dev_console.command_submitted.connect(_on_dev_command)
	_apply_seed_controls_visibility()
	_update_ui_texts()
	initialize_map()
	_setup_legend()
	_apply_loop_theme()

func _apply_seed_controls_visibility():
	var show_seed_controls = OS.is_debug_build()
	if is_instance_valid(seed_label):
		seed_label.visible = true
	if has_node("CanvasLayer/Panel"):
		$CanvasLayer/Panel.visible = show_seed_controls
	if is_instance_valid(seed_line_edit):
		seed_line_edit.visible = show_seed_controls
	if is_instance_valid(generate_seed_button):
		generate_seed_button.visible = show_seed_controls
	if is_instance_valid(random_seed_button):
		random_seed_button.visible = show_seed_controls

func _update_ui_texts():
	if generate_seed_button:
		generate_seed_button.text = tr("ui.map.generate_seed")
	if random_seed_button:
		random_seed_button.text = tr("ui.map.random_seed")

func _on_generate_random_seed_pressed():
	# Funkce pro tlačítko náhodného seedu
	GameManager.start_new_run()

func _on_generate_custom_seed_pressed():
	# Funkce pro tlačítko vlastního seedu
	var custom_seed_text = seed_line_edit.text
	
	if custom_seed_text.is_empty():
		# Pokud je pole prázdné, chová se jako tlačítko pro náhodný seed
		GameManager.start_new_run()
		print("Vstupní pole pro seed je prázdné, generuji náhodný seed.")
	elif custom_seed_text.is_valid_int():
		# POKUD je text platné celé číslo (např. "12345")
		# Převedeme ho přímo na číslo a použijeme ho
		var seed_value = custom_seed_text.to_int()
		GameManager.start_new_run(seed_value)
		print("Generuji mapu z číselného seedu: ", seed_value)
	else:
		# POKUD text není číslo (např. "ahoj svete")
		# Použijeme hash, abychom z textu dostali unikátní číslo
		var seed_value = custom_seed_text.hash()
		GameManager.start_new_run(seed_value)
		print("Generuji mapu z textového seedu (hash): ", custom_seed_text)


func initialize_map():
	_clear_map()

	if _is_tutorial_map():
		self.map_data = _build_tutorial_map()
		GameManager.current_map_data = self.map_data
	else:
		if GameManager.current_map_data == null:
			self.map_data = generator_node.generate_map(GameManager.current_seed)
			GameManager.current_map_data = self.map_data
		else:
			self.map_data = GameManager.current_map_data
	
	_resync_path_taken_with_map()
	
	seed_label.text = TranslationHelper.tr_format("ui.map.seed", {"value": GameManager.current_seed})
	seed_line_edit.text = str(GameManager.current_seed)
	
	_render_map_visuals()
	_update_highlighting()
	_setup_camera()
	_show_tutorial_coach()

func _clear_map():
	for child in get_children():
		if child is MapNode:
			child.queue_free()
	for child in connections_container.get_children():
		child.queue_free()
	map_nodes_visual.clear()
	
func _render_map_visuals():
	for node_data in map_data.all_nodes:
		var map_node_instance = MapNodeScene.instantiate()
		map_node_instance.set_data(node_data)
		if node_textures.has(node_data.type):
			var sprite = map_node_instance.get_node("Sprite2D")
			sprite.texture = node_textures[node_data.type]
			sprite.scale = _icon_scale_for_type(node_data.type, sprite.texture)
			map_node_instance.sync_collision_from_sprite()

		map_node_instance.node_clicked.connect(_on_map_node_clicked)
		
		map_node_instance.node_hovered.connect(_on_map_node_hovered)
		map_node_instance.node_exited.connect(_on_map_node_exited)
		
		add_child(map_node_instance)
		map_nodes_visual[node_data] = map_node_instance

func _icon_scale_for_type(node_type: MapNodeResource.NodeType, texture: Texture2D) -> Vector2:
	if texture == null:
		return Vector2.ONE
	var tex_size := float(maxi(texture.get_width(), texture.get_height()))
	if tex_size <= 0.0:
		return Vector2.ONE
	var target := float(ICON_TARGET_SIZE["default"])
	match node_type:
		MapNodeResource.NodeType.BOSS:
			target = float(ICON_TARGET_SIZE["boss"])
		MapNodeResource.NodeType.REST:
			target = float(ICON_TARGET_SIZE["rest"])
		MapNodeResource.NodeType.SHOP:
			target = float(ICON_TARGET_SIZE["shop"])
		MapNodeResource.NodeType.EVENT:
			target = float(ICON_TARGET_SIZE["event"])
		_:
			pass
	var s := target / tex_size
	return Vector2(s, s)

func _resync_path_taken_with_map() -> void:
	if map_data == null:
		return
	_resync_map_graph_references()
	if PlayerData.path_taken.is_empty():
		return
	var resynced: Array[MapNodeResource] = []
	for old_node in PlayerData.path_taken:
		if old_node == null:
			continue
		var matched := _find_map_node_by_grid(old_node.row, old_node.column)
		if matched != null:
			resynced.append(matched)
	if resynced.is_empty():
		return
	PlayerData.path_taken.clear()
	for node in resynced:
		PlayerData.path_taken.append(node)
	PlayerData.floors_cleared = PlayerData.path_taken.size()


func _resync_map_graph_references() -> void:
	var grid_lookup: Dictionary = {}
	for node in map_data.all_nodes:
		grid_lookup[_grid_key(node.row, node.column)] = node
	for node in map_data.all_nodes:
		node.connections = _remap_node_refs(node.connections, grid_lookup)
		node.incoming_connections = _remap_node_refs(node.incoming_connections, grid_lookup)


func _grid_key(row: int, column: int) -> String:
	return "%d:%d" % [row, column]


func _remap_node_refs(refs: Array, grid_lookup: Dictionary) -> Array:
	var remapped: Array = []
	for ref in refs:
		if ref is MapNodeResource:
			var canonical: MapNodeResource = grid_lookup.get(_grid_key(ref.row, ref.column))
			if canonical != null and not remapped.has(canonical):
				remapped.append(canonical)
	return remapped


func _resolve_map_node(node: MapNodeResource) -> MapNodeResource:
	if node == null or map_data == null:
		return null
	return _find_map_node_by_grid(node.row, node.column)


func _get_reachable_nodes() -> Array:
	if map_data == null:
		return []
	var current_node := _resolve_map_node(PlayerData.get_current_node())
	if current_node == null:
		return map_data.starting_nodes
	return current_node.connections


func _is_same_map_node(a: MapNodeResource, b: MapNodeResource) -> bool:
	return a != null and b != null and a.row == b.row and a.column == b.column


func _is_node_reachable(destination_node: MapNodeResource) -> bool:
	var resolved_destination := _resolve_map_node(destination_node)
	if resolved_destination == null:
		return false
	for reachable in _get_reachable_nodes():
		if _is_same_map_node(reachable, resolved_destination):
			return true
	return false


func _find_map_node_by_grid(row: int, column: int) -> MapNodeResource:
	for node in map_data.all_nodes:
		if node.row == row and node.column == column:
			return node
	return null


func _on_map_node_clicked(clicked_node: MapNode):
	# Coop: výběr uzlu má jen host; klient jen přijímá RPC
	if _is_coop() and not MultiplayerManager.is_server():
		return
	var destination_node := _resolve_map_node(clicked_node.node_data)
	if destination_node == null:
		return
	
	if _is_tutorial_map():
		var allowed = _get_tutorial_allowed_node()
		if allowed != null and not _is_same_map_node(destination_node, allowed):
			return
	
	if not _is_node_reachable(destination_node):
		return
	
	PlayerData.path_taken.append(destination_node)
	# Loop Vesnice: +1 střep za každý dokončený floor uzel
	if has_node("/root/SaveManager"):
		SaveManager.add_shards(1)
	_update_highlighting()
	_trigger_node_action(destination_node)

func _is_coop() -> bool:
	return has_node("/root/MultiplayerManager") and GameManager.is_coop_run and MultiplayerManager.has_active_connection()

func _get_node_action_payload(node_data: MapNodeResource) -> Dictionary:
	"""Vrátí { action_type: String, encounter: EncounterData nebo null } pro coop RPC."""
	var result = { "action_type": "", "encounter": null }
	if _is_tutorial_map():
		if node_data == _tutorial_nodes.get("final"):
			result.action_type = "battle"
			result.encounter = load("res://data/encounters/tutorial_final_battle.tres") as EncounterData
		elif node_data == _tutorial_nodes.get("camp"):
			result.action_type = "rest"
		return result
	match node_data.type:
		MapNodeResource.NodeType.MONSTER:
			result.action_type = "battle"
			result.encounter = _pick_monster_encounter(node_data)
		MapNodeResource.NodeType.ELITE:
			result.action_type = "battle"
			result.encounter = _roll_encounter([EncounterData.Tier.ELITE], node_data)
		MapNodeResource.NodeType.BOSS:
			result.action_type = "battle"
			result.encounter = _roll_encounter([EncounterData.Tier.BOSS], node_data)
		MapNodeResource.NodeType.TREASURE:
			result.action_type = "treasure"
		MapNodeResource.NodeType.SHOP:
			result.action_type = "shop"
		MapNodeResource.NodeType.REST:
			result.action_type = "rest"
		MapNodeResource.NodeType.EVENT:
			result.action_type = "event"
	return result

func _count_path_nodes_of_type(node_type: MapNodeResource.NodeType) -> int:
	var count := 0
	for node in PlayerData.path_taken:
		if node is MapNodeResource and node.type == node_type:
			count += 1
	return count

func _pick_monster_encounter(node_data: MapNodeResource) -> EncounterData:
	"""Patro 0 = vždy first_battle. První 3 normal fighty + patra 0..2 = easy, pak hard rané / pozdní podle patra."""
	if node_data.row == 0:
		var first := load(FIRST_BATTLE_PATH) as EncounterData
		PlayerData.record_encounter(first)
		return first
	var monster_fight_index := _count_path_nodes_of_type(MapNodeResource.NodeType.MONSTER)
	var use_easy := monster_fight_index <= EASY_MONSTER_FIGHT_LIMIT or node_data.row <= EASY_MONSTER_MAX_ROW
	if use_easy:
		return _roll_encounter([EncounterData.Tier.EASY, EncounterData.Tier.HARD_EARLY], node_data)
	if node_data.row <= HARD_EARLY_MAX_ROW:
		return _roll_encounter([EncounterData.Tier.HARD_EARLY, EncounterData.Tier.HARD_LATE, EncounterData.Tier.EASY], node_data)
	return _roll_encounter([EncounterData.Tier.HARD_LATE, EncounterData.Tier.HARD_EARLY], node_data)

func _load_pool(tier: EncounterData.Tier) -> Array[EncounterData]:
	var out: Array[EncounterData] = []
	var pool_path: String = ENCOUNTER_POOL_PATHS.get(tier, "")
	if pool_path.is_empty() or not ResourceLoader.exists(pool_path):
		return out
	var pool := load(pool_path) as EncounterPool
	if pool == null:
		return out
	for enc in pool.encounters:
		if enc != null:
			out.append(enc)
	return out

func _roll_encounter(tier_order: Array, node_data: MapNodeResource) -> EncounterData:
	"""Seedované losování (stejný run + uzel = stejný fight i po Continue).
	tier_order = preferovaný pool a záložní pooly, kdyby byl prázdný.
	Anti-repeat: nepoužité v runu > ne posledních N > cokoli. Jiný hlavní tag než minulý fight má 3× větší váhu."""
	var candidates: Array = []
	var unfiltered_fallback: Array = []
	for tier in tier_order:
		var pool_all := Array(_load_pool(tier))
		if unfiltered_fallback.is_empty():
			unfiltered_fallback = pool_all
		candidates = pool_all.filter(func(e: EncounterData): return e.fits_row(node_data.row))
		if not candidates.is_empty():
			break
	if candidates.is_empty():
		candidates = unfiltered_fallback
	if candidates.is_empty():
		return null

	var used: Array = Array(PlayerData.used_encounter_ids)
	var fresh: Array = candidates.filter(func(e: EncounterData): return not used.has(e.get_encounter_id()))
	if fresh.is_empty():
		var recent: Array = used.slice(maxi(0, used.size() - ENCOUNTER_RECENT_BLOCK))
		fresh = candidates.filter(func(e: EncounterData): return not recent.has(e.get_encounter_id()))
	if fresh.is_empty():
		fresh = candidates

	var weights := PackedFloat32Array()
	for enc: EncounterData in fresh:
		var w := maxf(0.01, enc.weight)
		if not PlayerData.last_encounter_tag.is_empty() and enc.main_tag == PlayerData.last_encounter_tag:
			w *= SAME_TAG_WEIGHT
		weights.append(w)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash([str(GameManager.current_seed), node_data.row, node_data.column, PlayerData.loop_level, "encounter"])
	var picked: EncounterData = fresh[rng.rand_weighted(weights)]
	PlayerData.record_encounter(picked)
	return picked

func _trigger_node_action(node_data: MapNodeResource):
	var payload = _get_node_action_payload(node_data)
	# Coop: host pošle klientovi stejný krok (node_index, action_type, encounter_path)
	if _is_coop() and MultiplayerManager.is_server():
		var node_index = map_data.all_nodes.find(node_data)
		if node_index >= 0:
			var encounter_path = payload.encounter.resource_path if is_instance_valid(payload.encounter) else ""
			MultiplayerManager.rpc("receive_coop_node_action", node_index, payload.action_type, encounter_path)

	var encounter_to_start: EncounterData = payload.encounter
	if _is_tutorial_map() and node_data == _tutorial_nodes.get("final"):
		if encounter_to_start:
			GameManager.tutorial_step = GameManager.TUTORIAL_STEP_FINAL_BATTLE
		else:
			printerr("Tutorial encounter missing.")
		_save_camera_scroll_y()
		GameManager.start_battle(encounter_to_start)
		return
	elif _is_tutorial_map() and node_data == _tutorial_nodes.get("camp"):
		GameManager.tutorial_step = GameManager.TUTORIAL_STEP_CAMP_UPGRADE
		_save_camera_scroll_y()
		GameManager.go_to_rest_scene()
		return

	match node_data.type:
		MapNodeResource.NodeType.TREASURE:
			GameManager.show_treasure_node()
			return
		MapNodeResource.NodeType.SHOP:
			_save_camera_scroll_y()
			GameManager.go_to_shop()
			return
		MapNodeResource.NodeType.REST:
			_save_camera_scroll_y()
			GameManager.go_to_rest_scene()
			return
		MapNodeResource.NodeType.EVENT:
			GameManager.go_to_event_scene()
			return
		_:
			pass

	# Bitva (MONSTER / ELITE / BOSS) nebo neznámý typ
	if is_instance_valid(encounter_to_start):
		_save_camera_scroll_y()
		GameManager.start_battle(encounter_to_start)
	else:
		if node_data.type != MapNodeResource.NodeType.MONSTER and node_data.type != MapNodeResource.NodeType.ELITE and node_data.type != MapNodeResource.NodeType.BOSS:
			print("Akce typu '%s' zatím není implementována." % MapNodeResource.NodeType.keys()[node_data.type])
		else:
			printerr("Nepodařilo se načíst data souboje pro typ: ", MapNodeResource.NodeType.keys()[node_data.type])
		_update_highlighting()

func _show_tutorial_coach() -> void:
	if not _is_tutorial_map():
		return
	var line_id := "tutorial.map_camp"
	if GameManager.tutorial_step == GameManager.TUTORIAL_STEP_MAP_FINAL:
		line_id = "tutorial.map_final"
	TutorialSpeechClass.mount_line($CanvasLayer, line_id, true)

func _is_tutorial_map() -> bool:
	if not has_node("/root/GameManager"):
		return false
	return GameManager.tutorial_active and (
		GameManager.tutorial_step == GameManager.TUTORIAL_STEP_MAP_CAMP
		or GameManager.tutorial_step == GameManager.TUTORIAL_STEP_MAP_FINAL
	)

func _build_tutorial_map() -> MapData:
	_tutorial_nodes.clear()
	var data = MapData.new()
	var start_node = MapNodeResource.new()
	var camp_node = MapNodeResource.new()
	var final_node = MapNodeResource.new()
	
	start_node.type = MapNodeResource.NodeType.EVENT
	camp_node.type = MapNodeResource.NodeType.REST
	final_node.type = MapNodeResource.NodeType.MONSTER
	
	start_node.row = 0
	start_node.column = 0
	camp_node.row = 1
	camp_node.column = 0
	final_node.row = 2
	final_node.column = 0
	
	var _spacing_x = generator_node.vis_x_spacing if is_instance_valid(generator_node) else 128
	var spacing_y = generator_node.vis_y_spacing if is_instance_valid(generator_node) else 80
	start_node.position = Vector2(0, 0)
	camp_node.position = Vector2(0, -spacing_y)
	final_node.position = Vector2(0, -spacing_y * 2)
	
	start_node.connections = [camp_node]
	camp_node.incoming_connections = [start_node]
	camp_node.connections = [final_node]
	final_node.incoming_connections = [camp_node]
	
	data.all_nodes = [start_node, camp_node, final_node]
	data.starting_nodes = [start_node]
	data.boss_node = final_node
	
	_tutorial_nodes["start"] = start_node
	_tutorial_nodes["camp"] = camp_node
	_tutorial_nodes["final"] = final_node
	
	var previous_path: Array = PlayerData.path_taken.duplicate()
	PlayerData.path_taken.clear()
	
	for old_node in previous_path:
		if not is_instance_valid(old_node):
			continue
		for new_node in [start_node, camp_node, final_node]:
			if old_node.row == new_node.row and old_node.column == new_node.column:
				PlayerData.path_taken.append(new_node)
				break
	
	if PlayerData.path_taken.is_empty():
		PlayerData.path_taken.append(start_node)
	elif GameManager.tutorial_step == GameManager.TUTORIAL_STEP_MAP_FINAL:
		# Ensure Camp is marked visited after returning from Camp
		if PlayerData.path_taken.size() == 1 and PlayerData.path_taken[0] == start_node:
			PlayerData.path_taken.append(camp_node)
	
	return data

func _get_tutorial_allowed_node() -> MapNodeResource:
	if not _is_tutorial_map():
		return null
	if GameManager.tutorial_step == GameManager.TUTORIAL_STEP_MAP_CAMP:
		return _tutorial_nodes.get("camp")
	if GameManager.tutorial_step == GameManager.TUTORIAL_STEP_MAP_FINAL:
		return _tutorial_nodes.get("final")
	return null


func _kill_node_pulse(visual_node: MapNode) -> void:
	if visual_node.has_meta("pulse_tween"):
		var old_tween: Tween = visual_node.get_meta("pulse_tween")
		if is_instance_valid(old_tween):
			old_tween.kill()
		visual_node.remove_meta("pulse_tween")


func _kill_node_hover(visual_node: MapNode) -> void:
	if visual_node.has_meta("hover_tween"):
		var old_tween: Tween = visual_node.get_meta("hover_tween")
		if is_instance_valid(old_tween):
			old_tween.kill()
		visual_node.remove_meta("hover_tween")


func _start_node_pulse(visual_node: MapNode, max_scale: Vector2, half_period: float) -> void:
	_kill_node_pulse(visual_node)
	visual_node.scale = Vector2.ONE
	var pulse_tween := create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	pulse_tween.tween_property(visual_node, "scale", max_scale, half_period)
	pulse_tween.tween_property(visual_node, "scale", Vector2.ONE, half_period)
	visual_node.set_meta("pulse_tween", pulse_tween)


func _get_node_visual_flags(node_data: MapNodeResource) -> Dictionary:
	var current_node := _resolve_map_node(PlayerData.get_current_node())
	var reachable_nodes: Array = _get_reachable_nodes()
	var is_current := _is_same_map_node(node_data, current_node)
	var is_in_path := false
	for visited in PlayerData.path_taken:
		if _is_same_map_node(visited, node_data):
			is_in_path = true
			break
	var is_reachable := false
	for reachable in reachable_nodes:
		if _is_same_map_node(reachable, node_data):
			is_reachable = true
			break
	return {
		"is_current": is_current,
		"is_in_path": is_in_path,
		"is_reachable": is_reachable,
		"is_clickable": is_reachable,
	}


func _apply_node_visual_state(visual_node: MapNode, flags: Dictionary) -> void:
	_kill_node_hover(visual_node)
	_kill_node_pulse(visual_node)
	visual_node.scale = Vector2.ONE

	var is_current: bool = flags.get("is_current", false)
	var is_in_path: bool = flags.get("is_in_path", false)
	var is_reachable: bool = flags.get("is_reachable", false)
	var is_clickable: bool = flags.get("is_clickable", false)

	visual_node.set_interactive(is_clickable)

	if is_current:
		visual_node.z_index = 12
		visual_node.modulate = Color(1.0, 0.95, 0.75)
		_start_node_pulse(visual_node, PULSE_CURRENT_SCALE, 0.9)
	elif is_reachable:
		visual_node.z_index = 10
		visual_node.modulate = Color.WHITE
		_start_node_pulse(visual_node, PULSE_REACHABLE_SCALE, 1.1)
	elif is_in_path:
		visual_node.z_index = 2
		visual_node.modulate = Color(0.55, 0.55, 0.55)
	else:
		visual_node.z_index = 0
		visual_node.modulate = Color(0.3, 0.3, 0.3)


func _refresh_single_node_visual(map_node: MapNode) -> void:
	if map_node == null or map_node.node_data == null:
		return
	if not map_nodes_visual.has(map_node.node_data):
		return
	_apply_node_visual_state(map_node, _get_node_visual_flags(map_node.node_data))


func _update_highlighting():
	# Smažeme staré čáry, abychom je překreslili s novými barvami.
	for child in connections_container.get_children():
		child.queue_free()

	var current_node := _resolve_map_node(PlayerData.get_current_node())
	var reachable_nodes: Array = _get_reachable_nodes()

	# Projdeme všechny vizuální uzly a nastavíme jim nový vzhled.
	for node_data in map_nodes_visual:
		var visual_node: MapNode = map_nodes_visual[node_data]
		_apply_node_visual_state(visual_node, _get_node_visual_flags(node_data))

	# Znovu vykreslíme spojnice (tato část zůstává stejná).
	for from_node_data in map_data.all_nodes:
		if not map_nodes_visual.has(from_node_data): continue
		for to_node_data in from_node_data.connections:
			if not map_nodes_visual.has(to_node_data): continue
			
			var from_visual = map_nodes_visual[from_node_data]
			var to_visual = map_nodes_visual[to_node_data]
			
			var line = ConnectionLineScene.instantiate()
			line.setup(from_visual, to_visual)
			
			var is_visited_path := false
			for visited in PlayerData.path_taken:
				if _is_same_map_node(visited, from_node_data):
					for visited_to in PlayerData.path_taken:
						if _is_same_map_node(visited_to, to_node_data):
							is_visited_path = true
							break
				if is_visited_path:
					break
			var is_reachable_path := false
			if _is_same_map_node(from_node_data, current_node):
				for reachable in reachable_nodes:
					if _is_same_map_node(reachable, to_node_data):
						is_reachable_path = true
						break
			
			if is_visited_path:
				line.default_color = VISITED_PATH_COLOR
				line.width = 6.0
			elif is_reachable_path:
				line.default_color = REACHABLE_PATH_COLOR
				line.width = 5.0

			connections_container.add_child(line)


func _on_map_node_hovered(map_node: MapNode) -> void:
	if not map_node.input_pickable:
		return
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	_kill_node_pulse(map_node)
	_kill_node_hover(map_node)
	var hover_tween := create_tween().set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	hover_tween.tween_property(map_node, "scale", HOVER_SCALE, 0.12)
	hover_tween.parallel().tween_property(map_node, "modulate", HOVER_MODULATE, 0.12)
	map_node.set_meta("hover_tween", hover_tween)


func _on_map_node_exited(map_node: MapNode) -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_kill_node_hover(map_node)
	_refresh_single_node_visual(map_node)


func _exit_tree() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _get_map_bounds() -> Rect2:
	var map_rect = Rect2(map_nodes_visual.values()[0].position, Vector2.ZERO)
	for node in map_nodes_visual.values():
		map_rect = map_rect.expand(node.position)
	return map_rect

func _get_focus_node_y() -> float:
	var current_node = PlayerData.get_current_node()
	if current_node != null and map_nodes_visual.has(current_node):
		return map_nodes_visual[current_node].position.y
	if map_data != null and not map_data.starting_nodes.is_empty():
		var start_node = map_data.starting_nodes[0]
		if map_nodes_visual.has(start_node):
			return map_nodes_visual[start_node].position.y
	return _get_map_bounds().get_center().y

func _save_camera_scroll_y() -> void:
	GameManager.saved_camera_position = Vector2(_map_center_x, camera.position.y)
	GameManager.saved_camera_zoom = camera.zoom
	GameManager.has_saved_camera_state = true

func _clamp_camera_y() -> void:
	camera.position.x = _map_center_x
	camera.position.y = clampf(camera.position.y, _camera_y_min, _camera_y_max)

func _setup_camera():
	if map_nodes_visual.is_empty():
		return

	var map_rect := _get_map_bounds()
	_map_center_x = map_rect.get_center().x

	var screen_size := get_viewport_rect().size
	var available_width := maxf(screen_size.x - CAMERA_LEFT_UI_MARGIN - CAMERA_RIGHT_UI_MARGIN, 1.0)
	var fit_width := maxf(map_rect.size.x + CAMERA_HORIZONTAL_PADDING * 2.0, 1.0)
	var zoom_x := available_width / fit_width
	if _is_tutorial_map():
		zoom_x = minf(zoom_x, 0.8)
	else:
		zoom_x = minf(zoom_x, CAMERA_MAX_WIDTH_ZOOM)
	camera.zoom = Vector2(zoom_x, zoom_x)

	# Shift view so the map is centered in the free area right of the legend.
	var ui_shift_world := (CAMERA_LEFT_UI_MARGIN - CAMERA_RIGHT_UI_MARGIN) * 0.5 / zoom_x
	_map_center_x = map_rect.get_center().x - ui_shift_world

	var half_view_h := (screen_size.y * 0.5) / zoom_x
	_camera_y_min = map_rect.position.y - CAMERA_VERTICAL_PADDING + half_view_h
	_camera_y_max = map_rect.end.y + CAMERA_VERTICAL_PADDING - half_view_h
	if _camera_y_min > _camera_y_max:
		var mid_y := map_rect.get_center().y
		_camera_y_min = mid_y
		_camera_y_max = mid_y

	var target_y: float
	if GameManager.has_saved_camera_state:
		target_y = GameManager.saved_camera_position.y
	else:
		target_y = _get_focus_node_y()

	camera.position = Vector2(_map_center_x, target_y)
	_clamp_camera_y()

	# Lock horizontal pan; allow vertical travel within map bounds.
	var half_view_w := (screen_size.x * 0.5) / zoom_x
	camera.limit_left = int(_map_center_x - half_view_w)
	camera.limit_right = int(_map_center_x + half_view_w)
	camera.limit_top = int(map_rect.position.y - CAMERA_VERTICAL_PADDING)
	camera.limit_bottom = int(map_rect.end.y + CAMERA_VERTICAL_PADDING)

func _unhandled_input(event: InputEvent):
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit:
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.position.y -= CAMERA_SCROLL_STEP / camera.zoom.y
			_clamp_camera_y()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.position.y += CAMERA_SCROLL_STEP / camera.zoom.y
			_clamp_camera_y()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var drag_vertical: bool = (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0 \
			or (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0
		if drag_vertical:
			camera.position.y -= event.relative.y / camera.zoom.y
			_clamp_camera_y()
			get_viewport().set_input_as_handled()

func _on_dev_command(command: String, args: Array):
	match command:
		"goto":
			_execute_goto_command(args)
		_:
			dev_console.log_error("Neznámý příkaz: '%s'" % command)

# Logika pro příkaz GOTO
func _execute_goto_command(args: Array):
	if args.is_empty() or not args[0].begins_with("f"):
		dev_console.log_error("Použití: goto f<číslo_patra>")
		return
	
	var floor_str = args[0].substr(1)
	if not floor_str.is_valid_int():
		dev_console.log_error("Neplatné číslo patra: '%s'" % floor_str)
		return
	
	var target_floor = floor_str.to_int()
	
	# Speciální případ pro start (patro 0)
	if target_floor == 0:
		PlayerData.path_taken.clear()
		_update_highlighting()
		dev_console.log_success("Přesun na start (patro 0).")
		return

	# Najdeme VŠECHNY uzly na cílovém patře
	var target_floor_nodes: Array[MapNodeResource] = []
	for node in map_data.all_nodes:
		if node.row == target_floor:
			target_floor_nodes.append(node)
			
	if target_floor_nodes.is_empty():
		dev_console.log_error("Na patře %d nebyly nalezeny žádné uzly." % target_floor)
		return
		
	# Vytvoříme dočasný "master" uzel, který není na mapě vidět.
	var dummy_node = MapNodeResource.new()
	# Řekneme mu, že se z něj dá dostat na VŠECHNY uzly na cílovém patře.
	dummy_node.connections = target_floor_nodes
	
	# Nastavíme cestu hráče tak, jako by byl POUZE na tomto dočasném uzlu.
	PlayerData.path_taken.clear()
	PlayerData.path_taken.append(dummy_node)
	
	# Překreslíme mapu. Funkce _update_highlighting si teď přečte cesty
	# z našeho dočasného uzlu a rozsvítí všechny cílové uzly.
	_update_highlighting()
	
	dev_console.log_success("Přesun dokončen. Můžeš si vybrat jakýkoliv uzel na patře %d." % target_floor)


func _setup_legend():
	# Smažeme staré položky
	for child in legend_container.get_children():
		child.queue_free()
	
	# Počkáme jeden frame, aby se změny projevily
	await get_tree().process_frame

	# Projdeme všechny typy uzlů (VČETNĚ BOSSE!)
	for node_type in node_names:
		var row = HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 40)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		
		var icon = TextureRect.new()
		icon.texture = node_textures[node_type]
		icon.custom_minimum_size = Vector2(32, 32)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		
		var label = Label.new()
		label.text = tr(node_names[node_type])
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		
		row.add_child(icon)
		row.add_child(label)
		row.add_theme_constant_override("separation", 8)
		
		legend_container.add_child(row)
	
	await get_tree().process_frame
	_fit_legend_panel()

func _fit_legend_panel() -> void:
	if not is_instance_valid(legend_panel) or not is_instance_valid(legend_container):
		return
	
	var panel_width := maxf(220.0, legend_container.get_combined_minimum_size().x + 28.0)
	var content_height: float = legend_container.get_combined_minimum_size().y + 16.0
	var viewport_height := get_viewport_rect().size.y
	var panel_top := maxf(88.0, (viewport_height - content_height) * 0.5)
	
	legend_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	legend_panel.custom_minimum_size = Vector2(panel_width, content_height)
	legend_panel.size = Vector2(panel_width, content_height)
	legend_panel.offset_left = 16.0
	legend_panel.offset_top = panel_top
	legend_panel.offset_right = 16.0 + panel_width
	legend_panel.offset_bottom = panel_top + content_height
	legend_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	legend_container.position = Vector2(10.0, 8.0)
	legend_container.size = Vector2(panel_width - 20.0, content_height - 16.0)
	legend_container.mouse_filter = Control.MOUSE_FILTER_IGNORE


## NG+ loops are themed worlds: tint the map and announce the loop's modifier.
func _apply_loop_theme() -> void:
	var theme := LoopThemes.current()
	var bg := get_node_or_null("BgLayer/Background") as CanvasItem
	if bg:
		bg.modulate = theme.get("map_tint", Color.WHITE)
	if PlayerData.loop_level <= 0 or not PlayerData.path_taken.is_empty():
		return
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.06, 0.88)
	sb.border_color = Color(theme.get("particle_color", Color.WHITE))
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 48; sb.content_margin_right = 48
	sb.content_margin_top = 22; sb.content_margin_bottom = 22
	box.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	box.add_child(vb)
	var t := Label.new()
	t.text = TranslationHelper.tr_format("loop.banner", {"n": PlayerData.loop_level, "name": tr(theme.name)})
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_override("font", load("res://art/fonts/ui_title.tres"))
	t.add_theme_font_size_override("font_size", 54)
	t.add_theme_color_override("font_color", Color(theme.get("particle_color", Color.WHITE)).lightened(0.3))
	vb.add_child(t)
	var d := Label.new()
	d.text = tr(theme.desc)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.add_theme_font_size_override("font_size", 30)
	vb.add_child(d)
	layer.add_child(box)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	await get_tree().process_frame
	box.position = Vector2((1920 - box.size.x) * 0.5, 380)
	box.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(box, "modulate:a", 1.0, 0.5)
	tw.tween_interval(3.5)
	tw.tween_property(box, "modulate:a", 0.0, 0.8)
	tw.tween_callback(layer.queue_free)
