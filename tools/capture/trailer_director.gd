extends Node
## Plays scripted trailer shots inside the real game while Movie Maker records.
##   xvfb-run godot --rendering-driver opengl3 --resolution 1920x1080 \
##     --write-movie trailer_raw.avi --fixed-fps 30 res://tools/capture/trailer_director.tscn
## Prints "SEG <name> <start_frame> <end_frame>" so the editor script can cut shots.

var _seg_name := ""
var _seg_start := 0

func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func frame() -> int:
	return Engine.get_frames_drawn()

func seg_begin(n: String) -> void:
	_seg_name = n
	_seg_start = frame()

func seg_end() -> void:
	print("SEG ", _seg_name, " ", _seg_start, " ", frame())

func _hide_debug(bs) -> void:
	if bs and is_instance_valid(bs.win_button):
		bs.win_button.visible = false
		bs.win_button.modulate.a = 0.0

func _battle(enc_path: String, loop: int) -> Node:
	PlayerData.loop_level = loop
	GameManager.start_battle(load(enc_path))
	await wait(1.2)
	var bs = get_tree().get_first_node_in_group("battle_scene")
	_hide_debug(bs)
	## spawn on the point closest to the enemies so action starts fast
	var pts: Array = bs.battle_grid_instance.get_player_spawn_points(3)
	var best = pts[0]
	var bd := 999
	for p in pts:
		for e in bs._enemy_units:
			if is_instance_valid(e):
				var d: int = bs.battle_grid_instance.get_distance(p, e.grid_position)
				if d < bd: bd = d; best = p
	bs.confirm_player_spawn(best)
	return bs

## Trailer staging: pull enemies close to the hero and zoom the camera in.
func _stage_close(bs, zoom: float = 12.5) -> void:
	var p: Unit = bs._player_unit_node
	var g = bs.battle_grid_instance
	var cells: Array = g.get_all_active_cells()
	## put the hero just left of the arena centre so the camera frames the fight
	var mn := Vector2i(999, 999); var mx := Vector2i(-999, -999)
	for c in cells:
		mn.x = mini(mn.x, c.x); mn.y = mini(mn.y, c.y); mx.x = maxi(mx.x, c.x); mx.y = maxi(mx.y, c.y)
	var centre := Vector2i((mn.x + mx.x) / 2 - 1, (mn.y + mx.y) / 2)
	var hero_cell: Vector2i = p.grid_position
	var hd := 999
	for c in cells:
		var d: int = g.get_distance(c, centre)
		if d < hd and (g.get_object_on_cell(c) == null or g.get_object_on_cell(c) == p) and not is_instance_valid(g.get_terrain_on_cell(c)):
			hd = d; hero_cell = c
	g.remove_object_by_instance(p)
	g.place_object_on_cell(p, hero_cell, false)
	## enemies to the hero's right, spread out so sprites don't overlap
	var slots := [Vector2i(1, 0), Vector2i(2, 1), Vector2i(2, -1), Vector2i(3, 0), Vector2i(1, 2), Vector2i(1, -2)]
	var si := 0
	for e in bs._enemy_units:
		if not is_instance_valid(e): continue
		while si < slots.size():
			var c: Vector2i = p.grid_position + slots[si]; si += 1
			if g.is_cell_active(c) and g.get_object_on_cell(c) == null and not is_instance_valid(g.get_terrain_on_cell(c)):
				g.remove_object_by_instance(e)
				g.place_object_on_cell(e, c, false)
				break
	## aim the camera at the fight and zoom in
	var atmo = bs.get_node_or_null("BattleAtmosphere")
	if atmo:
		var focus: Vector3 = p.global_position + Vector3(2.5, 0, 0)
		var off: Vector3 = focus - atmo._center
		bs._cam_target_pos += Vector3(off.x, 0, off.z)
	bs._cam_target_zoom = zoom
	## re-aim enemy intents after moving them
	for e in bs._enemy_units:
		if is_instance_valid(e) and e.has_method("show_intent"):
			e.show_intent(e.unit_data.attack_damage)

func _wait_player_turn(bs, timeout := 12.0) -> void:
	var t := 0.0
	while is_instance_valid(bs) and not (bs._current_battle_state == bs.BattleState.PLAYER_TURN and not bs._is_action_processing and not bs._drawing_turn_start_hand):
		await wait(0.1)
		t += 0.1
		if t > timeout: return

func _move_toward_enemy(bs) -> void:
	var p: Unit = bs._player_unit_node
	var enemy: Unit = null
	var bd := 999
	for e in bs._enemy_units:
		if is_instance_valid(e):
			var d: int = bs.battle_grid_instance.get_distance(p.grid_position, e.grid_position)
			if d < bd: bd = d; enemy = e
	if enemy == null or bd <= 1: return
	bs.battle_grid_instance.show_movable_range(p)
	await wait(0.6)
	var best: Vector2i = p.grid_position
	var best_d := 999
	for c in bs.battle_grid_instance.get_all_active_cells():
		if bs.battle_grid_instance.is_cell_movable(c):
			var d: int = bs.battle_grid_instance.get_distance(c, enemy.grid_position)
			if d < best_d: best_d = d; best = c
	bs.battle_grid_instance.hide_movable_range()
	bs._execute_move(p, best)
	await wait(1.3)

func _play_cards(bs, max_cards: int, prefer_kill: bool = false) -> void:
	var played := 0
	for k in 8:
		if played >= max_cards: break
		var done := false
		for card in PlayerData.current_hand.duplicate():
			if card.cost > PlayerData.current_energy: continue
			var info: Dictionary = bs._collect_valid_targets_for_card(card)
			for cell in info.get("cells", []):
				var u = bs.battle_grid_instance.get_object_on_cell(cell)
				if u is Unit and u != bs._player_unit_node:
					if prefer_kill:
						u.current_health = mini(u.current_health, 4)
					## show the card being selected, then play it
					bs._on_player_hand_card_clicked(_card_ui_for(bs, card), card)
					await wait(0.7)
					bs.try_play_card(card, u, cell)
					await wait(1.4)
					played += 1
					done = true
					break
			if done: break
		if not done: break

func _card_ui_for(bs, card: CardData) -> Control:
	for c in bs.player_hand_ui_instance.find_children("*", "Control", true, false):
		if c is CardUI and c.card_data == card:
			return c
	return null

var only_battles := false

func _ready() -> void:
	only_battles = "only_battles" in OS.get_cmdline_user_args()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://session.lock"))
	await wait(0.5)
	for c in get_tree().root.find_children("*", "ConfirmationDialog", true, false): c.hide()
	var gm = get_node("/root/GameManager")

	if not only_battles:
		seg_begin("menu"); await wait(3.0); seg_end()
	PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
	if not only_battles:
		gm.go_to_character_select()
		await wait(0.6)
		seg_begin("charselect"); await wait(2.5); seg_end()
	gm.start_new_run(424242)
	await wait(1.0)
	if not only_battles:
		seg_begin("map"); await wait(3.0); seg_end()

	## --- main battle (ruins) ---
	var bs = await _battle("res://data/encounters/raging_brothers.tres", 0)
	await _wait_player_turn(bs)
	await _stage_close(bs)
	await wait(1.0)
	seg_begin("battle_turn1")
	await _play_cards(bs, 3)
	await wait(0.3)
	bs._on_end_turn_button_pressed()
	await wait(5.5)
	seg_end()
	await _wait_player_turn(bs)
	seg_begin("battle_kill")
	await _play_cards(bs, 2, true)
	await wait(2.0)
	seg_end()

	## --- worlds ---
	var worlds := [["frost", 1, "res://data/encounters/Skeleton_army.tres"], ["inferno", 2, "res://data/encounters/fire_elemental.tres"], ["plague", 3, "res://data/encounters/plague_doctor.tres"], ["void", 4, "res://data/encounters/ghost_duet.tres"]]
	for w in worlds:
		gm.go_to_main_menu()
		await wait(0.4)
		PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
		PlayerData.start_new_run_state()
		var b2 = await _battle(w[2], w[1])
		await _wait_player_turn(b2)
		await _stage_close(b2, 14.0)
		await wait(0.8)
		seg_begin("world_" + w[0])
		await _play_cards(b2, 1, w[0] == "inferno")
		b2._on_end_turn_button_pressed()
		await wait(3.6)
		seg_end()
	if only_battles:
		get_tree().quit()
		return

	## --- meta screens ---
	PlayerData.loop_level = 0
	gm.go_to_event_scene()
	await wait(1.0)
	seg_begin("event"); await wait(3.0); seg_end()
	gm.go_to_shop()
	await wait(1.0)
	seg_begin("shop"); await wait(3.0); seg_end()
	gm.go_to_village()
	await wait(1.0)
	seg_begin("village"); await wait(3.5); seg_end()
	gm.go_to_main_menu()
	await wait(0.6)
	seg_begin("menu_end"); await wait(3.0); seg_end()
	get_tree().quit()
