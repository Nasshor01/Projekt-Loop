extends Node
## Trailer v2: plays a REAL run with a visible, human-like mouse (VirtualMouse):
## main menu → character select → map clicks → battles (walk, drag cards onto
## enemies, End Turn) → rewards / event / shop / treasure / rest → … then a boss
## fight and short looks at the NG+ worlds. Prints "MARK <tag> <frame>" for editing.
##   xvfb-run godot --rendering-driver opengl3 --resolution 1920x1080 \
##     --write-movie run.avi --fixed-fps 30 res://tools/capture/trailer_run.tscn
var vm: VirtualMouse
var gm
var nodes_target := 7
var _visited_types := {}

func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func mark(tag: String) -> void:
	print("MARK ", tag, " ", Engine.get_frames_drawn())

func scene() -> Node:
	return gm.current_scene

func ctrl_center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()

func click_ctrl(c: Control, travel := 0.45) -> void:
	if is_instance_valid(c):
		await vm.click(ctrl_center(c), travel)

func _hide_dialogs() -> void:
	for c in get_tree().root.find_children("*", "ConfirmationDialog", true, false): c.hide()

# ---------------------------------------------------------------------------

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://session.lock"))
	gm = get_node("/root/GameManager")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("nodes="): nodes_target = int(a.substr(6))
	SaveManager.set_tutorial_completed(true)
	await wait(0.6)
	_hide_dialogs()
	vm = VirtualMouse.new()
	get_tree().root.add_child(vm)
	vm.pos = Vector2(1500, 900)
	gm.go_to_main_menu()
	await wait(1.2)
	mark("menu")
	await vm.move_to(Vector2(1300, 700), 0.8)
	await click_ctrl(scene().play_button, 0.7)
	await wait(1.4)
	mark("charselect")
	await vm.move_to(Vector2(900, 500), 0.7)
	await wait(0.6)
	await click_ctrl(scene().continue_button, 0.7)
	await wait(1.5)
	## a stronger-than-starter kit so the run shows variety (and survives on camera)
	for a in ["rare/molten_heart", "uncommon/embercleaver"]:
		PlayerData.add_artifact(load("res://data/artifacts/catalog/%s.tres" % a))
	var pool = load("res://data/cards/reward_card_pool.tres")
	for k in 5:
		var picks: Array = pool.pick_weighted_cards(1, 0.6, PlayerData.selected_class, PlayerData.selected_subclass, PlayerData.unlocked_cards, 0.3, 0.05)
		if not picks.is_empty():
			PlayerData.master_deck.append(PlayerData.duplicate_card_for_deck(picks[0]))
	PlayerData.change_max_hp(20)
	PlayerData.current_hp = PlayerData.max_hp
	if "reel" in OS.get_cmdline_user_args():
		await _combat_reel()
	else:
		await _run_loop()
		await _boss_fight()
		await _worlds()
	mark("end")
	get_tree().quit()

func _run_loop() -> void:
	var visited := 0
	var guard := 0
	while visited < nodes_target and guard < 400:
		guard += 1
		var p := scene().scene_file_path if scene() else ""
		if p == gm.map_scene:
			await wait(0.8)
			if await _map_step():
				visited += 1
		elif p == gm.battle_scene:
			await _fight()
		elif p == gm.reward_scene:
			await _reward()
		elif p == gm.event_scene:
			await _event()
		elif p == gm.shop_scene:
			await _shop()
		elif p == gm.rest_scene:
			await _rest()
		elif p == gm.treasure_scene:
			await _treasure()
		elif p == gm.end_of_run_scene:
			return
		await wait(0.3)
	## finish whatever node we are on
	for k in 60:
		var p2 := scene().scene_file_path if scene() else ""
		if p2 == gm.map_scene or p2 == gm.end_of_run_scene: break
		if p2 == gm.battle_scene: await _fight()
		elif p2 == gm.reward_scene: await _reward()
		elif p2 == gm.event_scene: await _event()
		elif p2 == gm.shop_scene: await _shop()
		elif p2 == gm.rest_scene: await _rest()
		elif p2 == gm.treasure_scene: await _treasure()
		await wait(0.3)

# --- map ----------------------------------------------------------------------

func _map_step() -> bool:
	var m := scene()
	var reach: Array = m._get_reachable_nodes()
	if reach.is_empty(): return false
	var hp := float(PlayerData.current_hp) / PlayerData.max_hp
	var best = null
	var bs := -INF
	for n in reach:
		var node = m._resolve_map_node(n)
		var t: int = node.type
		var s := 0.0
		if not _visited_types.has(t): s += 5.0
		match t:
			MapNodeResource.NodeType.ELITE: s += 3.0 if hp > 0.6 else -8.0
			MapNodeResource.NodeType.REST: s += 4.0 if hp < 0.5 else 0.0
			MapNodeResource.NodeType.TREASURE: s += 4.0
			MapNodeResource.NodeType.SHOP: s += 3.0
			MapNodeResource.NodeType.EVENT: s += 3.5
			MapNodeResource.NodeType.MONSTER: s += 2.0
		if s > bs: bs = s; best = node
	var vis = m.map_nodes_visual.get(best)
	if vis == null: return false
	## hover a couple of options first, like a player deciding
	for n in reach.slice(0, 2):
		var v2 = m.map_nodes_visual.get(m._resolve_map_node(n))
		if v2: await vm.move_to(v2.get_global_transform_with_canvas().origin, 0.45); await wait(0.25)
	mark("map_click_" + MapNodeResource.NodeType.keys()[best.type])
	await vm.click(vis.get_global_transform_with_canvas().origin, 0.4)
	_visited_types[best.type] = true
	await wait(1.2)
	if scene() and scene().scene_file_path == gm.map_scene:
		m._on_map_node_clicked(vis) ## fallback if the click missed
		await wait(1.0)
	return true

# --- battle -------------------------------------------------------------------

func _bs():
	return get_tree().get_first_node_in_group("battle_scene")

## Picking ray-casts to the floor (y = 0), so aim at the unit's TILE, not its sprite.
func _unit_screen(bs, u: Node3D) -> Vector2:
	return bs.camera_3d.unproject_position(bs.battle_grid_instance.get_world_position_for_cell(u.grid_position))

func _cell_screen(bs, c: Vector2i) -> Vector2:
	return bs.camera_3d.unproject_position(bs.battle_grid_instance.get_world_position_for_cell(c))

func _player_ready(bs) -> bool:
	return is_instance_valid(bs) and bs._current_battle_state == bs.BattleState.PLAYER_TURN and not bs._is_action_processing and not bs._drawing_turn_start_hand

func _fight(max_turns := 9) -> void:
	await wait(1.2)
	var bs = _bs()
	if bs == null: return
	if is_instance_valid(bs.win_button): bs.win_button.visible = false
	mark("battle_start")
	## spawn: click the spawn tile closest to the enemies
	var pts: Array = bs.battle_grid_instance.get_player_spawn_points(3)
	var best = pts[0]; var bd := 999
	for p in pts:
		for e in bs._enemy_units:
			if is_instance_valid(e):
				var d: int = bs.battle_grid_instance.get_distance(p, e.grid_position)
				if d < bd: bd = d; best = p
	await vm.click(_cell_screen(bs, best), 0.6)
	await wait(0.5)
	if bs._current_battle_state == bs.BattleState.AWAITING_PLAYER_SPAWN:
		bs.confirm_player_spawn(best)
	for turn in max_turns:
		var t := 0.0
		Engine.time_scale = 1.6 ## enemy turns play a bit faster (fewer frames to render)
		while not _player_ready(bs):
			await wait(0.1); t += 0.1
			if not is_instance_valid(bs) or scene() == null or scene().scene_file_path != gm.battle_scene: return
			if t > 25.0: return
		Engine.time_scale = 1.0
		mark("player_turn")
		await _player_turn(bs)
		if not is_instance_valid(bs) or scene().scene_file_path != gm.battle_scene: return
		if bs._current_battle_state == bs.BattleState.PLAYER_TURN:
			mark("end_turn")
			await click_ctrl(bs.end_turn_button, 0.5)
			await wait(0.4)
			if bs._current_battle_state == bs.BattleState.PLAYER_TURN:
				bs._on_end_turn_button_pressed()
	## battle may still be resolving
	for k in 80:
		if scene() == null or scene().scene_file_path != gm.battle_scene: break
		await wait(0.2)

func _nearest_enemy(bs) -> Unit:
	var p: Unit = bs._player_unit_node
	var best: Unit = null; var bd := 999
	for e in bs._enemy_units:
		if is_instance_valid(e) and e.current_health > 0:
			var d: int = bs.battle_grid_instance.get_distance(p.grid_position, e.grid_position)
			if d < bd: bd = d; best = e
	return best

func _any_attack_has_target(bs) -> bool:
	for c in PlayerData.current_hand:
		if c.cost > PlayerData.current_energy: continue
		for ef in c.effects:
			if ef and ef.effect_type == CardEffectData.EffectType.DEAL_DAMAGE:
				var cells: Array = bs._collect_valid_targets_for_card(c).get("cells", [])
				for cell in cells:
					var u = bs.battle_grid_instance.get_object_on_cell(cell)
					if u is Unit and u != bs._player_unit_node: return true
	return false

func _walk(bs) -> void:
	var p: Unit = bs._player_unit_node
	if not p.can_move(): return
	var e := _nearest_enemy(bs)
	if e == null: return
	if bs.battle_grid_instance.get_distance(p.grid_position, e.grid_position) <= 1: return
	mark("walk")
	await vm.click(_unit_screen(bs, p), 0.5)
	await wait(0.45)
	var best: Vector2i = p.grid_position; var bd := 999
	for c in bs.battle_grid_instance.get_all_active_cells():
		if bs.battle_grid_instance.is_cell_movable(c):
			var d: int = bs.battle_grid_instance.get_distance(c, e.grid_position)
			if d < bd: bd = d; best = c
	if best == p.grid_position:
		bs._reset_player_selection(); return
	await vm.click(_cell_screen(bs, best), 0.45)
	var t := 0.0
	while bs._is_action_processing and t < 4.0:
		await wait(0.1); t += 0.1
	await wait(0.3)

func _card_ui(bs, card: CardData) -> Control:
	for c in bs.player_hand_ui_instance.find_children("*", "Control", true, false):
		if c is CardUI and c.card_data == card: return c
	return null

func _player_turn(bs) -> void:
	if not _any_attack_has_target(bs):
		await _walk(bs)
	var plays := 0
	for k in 6:
		if not _player_ready(bs): break
		var played := false
		var hand: Array = PlayerData.current_hand.duplicate()
		## attacks first, then everything else
		hand.sort_custom(func(a, b): return _is_attack(a) and not _is_attack(b))
		for card in hand:
			if card.is_unplayable() or ArtifactManager.get_card_cost(card, null) > PlayerData.current_energy: continue
			var cells: Array = bs._collect_valid_targets_for_card(card).get("cells", [])
			if cells.is_empty(): continue
			var target_pt := Vector2.ZERO
			var picked := false
			var low := 99999
			for cell in cells:
				var u = bs.battle_grid_instance.get_object_on_cell(cell)
				if u is Unit and u != bs._player_unit_node and u.current_health < low:
					low = u.current_health; target_pt = _unit_screen(bs, u); picked = true
			if not picked:
				var u0 = bs.battle_grid_instance.get_object_on_cell(cells[0])
				target_pt = _unit_screen(bs, u0) if u0 is Unit else _cell_screen(bs, cells[0])
			var cu := _card_ui(bs, card)
			if cu == null: continue
			var e0 := PlayerData.current_energy
			var h0 := PlayerData.current_hand.size()
			mark("card_" + card.card_id)
			await vm.drag(ctrl_center(cu), target_pt, 0.45, 0.55)
			var t := 0.0
			await wait(0.2)
			while bs._is_action_processing and t < 5.0:
				await wait(0.1); t += 0.1
			await wait(0.35)
			if PlayerData.current_energy != e0 or PlayerData.current_hand.size() != h0:
				played = true; plays += 1
				break
		if not played: break
		if scene() == null or scene().scene_file_path != gm.battle_scene: return
		## after attacking, maybe step closer for the next card
		if not _any_attack_has_target(bs) and PlayerData.current_energy > 0:
			await _walk(bs)

func _is_attack(c: CardData) -> bool:
	for ef in c.effects:
		if ef and ef.effect_type == CardEffectData.EffectType.DEAL_DAMAGE: return true
	return false

# --- rewards & nodes ----------------------------------------------------------

func _reward() -> void:
	await wait(1.2)
	var s := scene()
	if s == null or s.scene_file_path != gm.reward_scene: return
	mark("reward")
	var arts: Array = s._iter_reward_artifact_uis()
	if not arts.is_empty():
		await click_ctrl(arts[0], 0.6)
		await wait(0.8)
	var cards: Array = s._iter_reward_card_uis()
	if not cards.is_empty():
		for c in cards: ## look over the choices
			await vm.move_to(ctrl_center(c), 0.35); await wait(0.3)
		var best = cards[0]
		for c in cards:
			if c.card_data.rarity > best.card_data.rarity and c.card_data.rarity != CardData.CardRarity.BASIC: best = c
		await click_ctrl(best, 0.35)
		await wait(1.0)
	if scene() == s:
		s._on_skip_pressed()
	await wait(0.8)

func _event() -> void:
	await wait(1.5)
	var s := scene()
	if s == null or s.current_event == null: return
	mark("event")
	var btns: Array = s.choice_buttons
	var pick := -1
	for i in btns.size():
		if not btns[i].disabled and s.current_event.choices[i].reward != null:
			pick = i; break
	if pick < 0: pick = 0
	for b in btns.slice(0, 2):
		await vm.move_to(ctrl_center(b), 0.35); await wait(0.35)
	await click_ctrl(btns[pick], 0.35)
	await wait(1.5)
	for k in 3:
		if scene() != s: break
		if s.pending_card_removal or s.pending_card_upgrade:
			await click_ctrl(s.continue_button, 0.5)
			await wait(0.8)
			var cards: Array = s.card_removal_viewer.find_children("*", "Control", true, false).filter(func(x): return x is CardUI and x.is_visible_in_tree())
			if not cards.is_empty():
				await click_ctrl(cards[0], 0.5)
				await wait(0.6)
			if s.pending_card_removal: s._on_removal_card_clicked(PlayerData.master_deck[0])
			if s.pending_card_upgrade:
				for c in PlayerData.master_deck:
					if not c.is_upgraded and is_instance_valid(c.upgraded_version): s._on_upgrade_card_clicked(c); break
			await wait(0.6)
		else:
			await click_ctrl(s.continue_button, 0.5)
			await wait(1.0)
	if scene() == s: gm.event_completed()

func _shop() -> void:
	await wait(1.4)
	var s := scene()
	mark("shop")
	var items: Array = s._all_shop_items()
	for it in items.slice(0, 3):
		await vm.move_to(ctrl_center(it), 0.4); await wait(0.35)
	for it in items:
		if not it.is_purchased and it.purchase_cost <= PlayerData.gold:
			await click_ctrl(it, 0.4)
			await wait(0.8)
			if not it.is_purchased: s._on_item_purchased(it.item_data, it)
			break
	await wait(0.6)
	await click_ctrl(s.leave_button, 0.6)
	await wait(1.0)
	if scene() == s: gm.leave_shop()

func _rest() -> void:
	await wait(1.4)
	var s := scene()
	mark("rest")
	if PlayerData.current_hp < PlayerData.max_hp * 0.7:
		await click_ctrl(s.heal_button, 0.6)
	else:
		await click_ctrl(s.upgrade_button, 0.6)
		await wait(1.0)
		var cards: Array = s.card_pile_viewer.find_children("*", "Control", true, false).filter(func(x): return x is CardUI and x.is_visible_in_tree())
		if not cards.is_empty():
			await click_ctrl(cards[0], 0.5)
	await wait(1.2)
	if scene() == s: s._on_leave_pressed()

func _treasure() -> void:
	await wait(1.4)
	var s := scene()
	mark("treasure")
	var uis: Array = s._iter_artifact_uis()
	for u in uis:
		await vm.move_to(ctrl_center(u), 0.35); await wait(0.4)
	if not uis.is_empty():
		await click_ctrl(uis[uis.size() - 1], 0.35)
	await wait(1.2)
	if scene() == s: s._on_skip_pressed()

# --- boss & worlds ------------------------------------------------------------

func _boss_fight() -> void:
	gm.go_to_main_menu()
	await wait(0.4)
	PlayerData.current_hp = PlayerData.max_hp
	PlayerData.loop_level = 0
	gm.start_battle(load("res://data/encounters/boss_battle.tres"))
	mark("boss")
	await _fight(3)

func _worlds() -> void:
	var worlds := [["frost", 1, "res://data/encounters/Skeleton_army.tres"], ["inferno", 2, "res://data/encounters/raging_brothers.tres"], ["plague", 3, "res://data/encounters/plague_doctor.tres"], ["void", 4, "res://data/encounters/ghost_duet.tres"]]
	for w in worlds:
		gm.go_to_main_menu()
		await wait(0.4)
		PlayerData.loop_level = w[1]
		PlayerData.current_hp = PlayerData.max_hp
		gm.start_battle(load(w[2]))
		mark("world_" + w[0])
		await _fight(1)


# --- combat reel: close-quarters staged fights, still played with the mouse ----

func _stage_close(bs, zoom: float) -> void:
	var p: Unit = bs._player_unit_node
	var g = bs.battle_grid_instance
	var cells: Array = g.get_all_active_cells()
	var mn := Vector2i(999, 999); var mx := Vector2i(-999, -999)
	for c in cells:
		mn.x = mini(mn.x, c.x); mn.y = mini(mn.y, c.y); mx.x = maxi(mx.x, c.x); mx.y = maxi(mx.y, c.y)
	var centre := Vector2i((mn.x + mx.x) / 2 - 1, (mn.y + mx.y) / 2)
	var hero_cell: Vector2i = p.grid_position; var hd := 999
	for c in cells:
		var d: int = g.get_distance(c, centre)
		if d < hd and (g.get_object_on_cell(c) == null or g.get_object_on_cell(c) == p) and not is_instance_valid(g.get_terrain_on_cell(c)):
			hd = d; hero_cell = c
	g.remove_object_by_instance(p)
	g.place_object_on_cell(p, hero_cell, false)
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
	var atmo = bs.get_node_or_null("BattleAtmosphere")
	if atmo:
		var off: Vector3 = (p.global_position + Vector3(2.5, 0, 0)) - atmo._center
		bs._cam_target_pos += Vector3(off.x, 0, off.z)
	bs._cam_target_zoom = zoom
	for e in bs._enemy_units:
		if is_instance_valid(e) and e.has_method("show_intent"):
			e.show_intent(e.unit_data.attack_damage)

func _reel_fight(enc: String, loop: int, tag: String) -> void:
	gm.go_to_main_menu()
	await wait(0.3)
	PlayerData.loop_level = loop
	PlayerData.current_hp = PlayerData.max_hp
	gm.start_battle(load(enc))
	await wait(1.0)
	var bs = _bs()
	if is_instance_valid(bs.win_button): bs.win_button.visible = false
	var pts: Array = bs.battle_grid_instance.get_player_spawn_points(3)
	bs.confirm_player_spawn(pts[0])
	var t := 0.0
	while not _player_ready(bs) and t < 15.0:
		await wait(0.1); t += 0.1
	_stage_close(bs, 12.5)
	await wait(1.2)
	mark("reel_" + tag)
	for turn in 2:
		t = 0.0
		Engine.time_scale = 1.4
		while not _player_ready(bs) and t < 20.0:
			await wait(0.1); t += 0.1
			if scene() == null or scene().scene_file_path != gm.battle_scene: return
		Engine.time_scale = 1.0
		if turn == 1:
			## finishing blow on camera: soften the nearest enemy so the next hit kills
			var e := _nearest_enemy(bs)
			if e: e.current_health = mini(e.current_health, 5)
		mark("reel_turn")
		await _player_turn(bs)
		if scene() == null or scene().scene_file_path != gm.battle_scene: return
		if turn == 0 and bs._current_battle_state == bs.BattleState.PLAYER_TURN:
			mark("reel_end_turn")
			await click_ctrl(bs.end_turn_button, 0.5)
			await wait(0.4)
			if bs._current_battle_state == bs.BattleState.PLAYER_TURN:
				bs._on_end_turn_button_pressed()
	await wait(1.6)
	mark("reel_done")

func _combat_reel() -> void:
	gm.start_new_run(777)
	await wait(0.8)
	var fights := [["res://data/encounters/orc_banner.tres", 0, "ruins"], ["res://data/encounters/boss_battle.tres", 0, "boss"],
		["res://data/encounters/Skeleton_army.tres", 1, "frost"], ["res://data/encounters/raging_brothers.tres", 2, "inferno"],
		["res://data/encounters/plague_doctor.tres", 3, "plague"], ["res://data/encounters/ghost_duet.tres", 4, "void"]]
	for f in fights:
		await _reel_fight(f[0], f[1], f[2])
