extends "res://tools/sim/combat_sim.gd"
## Projekt LOOP — full RUN simulator (map → fights → rewards → events → shop → rest →
## treasure → boss → NG+ loops). Drives the REAL scenes through their own handlers,
## so bugs in any of them surface as SCRIPT ERRORs / softlocks.
##
##   godot --headless res://tools/sim/run_sim.tscn -- out=runs.jsonl runs=10 loops=2 seed=1
##
## Output: one JSON line per node visited ("kind":"node") and one per run ("kind":"run").
## Script errors are bracketed by "SIM_NODE <run> <loop> <row> <type>" markers in the log.

var runs := 10
var loops := 2
const SCENE_TIMEOUT := 120.0
var _run_rng := RandomNumberGenerator.new()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() != 2: continue
		match kv[0]:
			"runs": runs = int(kv[1])
			"loops": loops = int(kv[1])
	super._ready()

func _scene() -> Node:
	return GameManager.current_scene

func _scene_path() -> String:
	var s := _scene()
	return s.scene_file_path if is_instance_valid(s) else ""

func _log(rec: Dictionary) -> void:
	_out.store_line(JSON.stringify(rec))
	_out.flush()

func _run() -> void:
	for r in runs:
		await _one_run(r)

# ---------------------------------------------------------------------------

func _one_run(r: int) -> void:
	var run_seed := seed_base + r * 104729
	_run_rng.seed = run_seed
	_rng.seed = run_seed
	SaveManager.delete_saved_run()
	PlayerData.loop_level = 0
	PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
	GameManager.start_new_run(run_seed)
	await _wait_real(0.8)
	var t_scene := Time.get_ticks_msec()
	var last_path := ""
	var result := "unknown"
	var nodes := 0
	var died_at := ""
	var boss_kills := 0
	var row := -1
	var node_type := ""
	var hp_before := 0
	var gold_before := 0
	var event_id := ""
	var event_choice := -1
	while true:
		var p := _scene_path()
		if p != last_path:
			last_path = p
			t_scene = Time.get_ticks_msec()
		elif (Time.get_ticks_msec() - t_scene) / 1000.0 > SCENE_TIMEOUT:
			result = "softlock:" + p.get_file()
			break
		if p == GameManager.map_scene:
			## finalize the previous node's record
			if node_type != "":
				_log({"kind": "node", "run": r, "loop": PlayerData.loop_level, "row": row, "type": node_type,
					"hp_before": hp_before, "hp_after": PlayerData.current_hp, "max_hp": PlayerData.max_hp,
					"gold_before": gold_before, "gold_after": PlayerData.gold, "deck": PlayerData.master_deck.size(),
					"artifacts": PlayerData.artifacts.size(), "event": event_id, "event_choice": event_choice})
				node_type = ""; event_id = ""; event_choice = -1
			var picked: MapNodeResource = await _map_step()
			if picked == null:
				result = "no_reachable_node"; break
			nodes += 1
			row = picked.row
			node_type = MapNodeResource.NodeType.keys()[picked.type]
			hp_before = PlayerData.current_hp
			gold_before = PlayerData.gold
			print("SIM_NODE ", r, " ", PlayerData.loop_level, " ", row, " ", node_type)
			await _wait_real(0.5)
		elif p == GameManager.battle_scene:
			var won: bool = await _fight()
			if not won:
				died_at = "%s@L%d/r%d" % [GameManager.current_encounter.resource_path.get_file().get_basename() if GameManager.current_encounter else "?", PlayerData.loop_level, row]
		elif p == GameManager.reward_scene:
			await _do_reward()
		elif p == GameManager.event_scene:
			var ev: Array = await _do_event()
			event_id = ev[0]; event_choice = ev[1]
		elif p == GameManager.shop_scene:
			await _do_shop()
		elif p == GameManager.rest_scene:
			await _do_rest()
		elif p == GameManager.treasure_scene:
			await _do_treasure()
		elif p == GameManager.end_of_run_scene:
			var s := _scene()
			if node_type != "":
				_log({"kind": "node", "run": r, "loop": PlayerData.loop_level, "row": row, "type": node_type,
					"hp_before": hp_before, "hp_after": PlayerData.current_hp, "max_hp": PlayerData.max_hp,
					"gold_before": gold_before, "gold_after": PlayerData.gold, "deck": PlayerData.master_deck.size(),
					"artifacts": PlayerData.artifacts.size(), "event": event_id, "event_choice": event_choice})
				node_type = ""
			if s.run_was_a_victory:
				boss_kills += 1
				if boss_kills <= loops:
					print("SIM_NGPLUS ", r, " -> loop ", PlayerData.loop_level + 1)
					s._on_play_again_pressed()
					await _wait_real(0.8)
					continue
				result = "cleared_%d_loops" % boss_kills
			else:
				result = "died"
			break
		elif p == GameManager.main_menu_scene:
			result = "returned_to_menu"; break
		else:
			await _wait_real(0.2)
		await _wait_real(0.1)
	_log({"kind": "run", "run": r, "seed": run_seed, "result": result, "boss_kills": boss_kills,
		"final_loop": PlayerData.loop_level, "nodes": nodes, "died_at": died_at, "deck": PlayerData.master_deck.size(),
		"artifacts": PlayerData.artifacts.map(func(a): return a.artifact_id), "gold": PlayerData.gold,
		"max_hp": PlayerData.max_hp})
	print("SIM_RUN_END ", r, " ", result, " bosses=", boss_kills, " died_at=", died_at)
	GameManager.go_to_main_menu()
	await _wait_real(0.4)

# --- map -------------------------------------------------------------------

func _map_step() -> MapNodeResource:
	var m := _scene()
	await _wait_real(0.3)
	var reach: Array = m._get_reachable_nodes()
	if reach.is_empty():
		return null
	var hp_pct := float(PlayerData.current_hp) / float(maxi(1, PlayerData.max_hp))
	var best: MapNodeResource = null
	var best_score := -INF
	for n in reach:
		var node: MapNodeResource = m._resolve_map_node(n)
		if node == null: continue
		var s := _run_rng.randf() * 2.0
		match node.type:
			MapNodeResource.NodeType.REST: s += 8.0 if hp_pct < 0.5 else 2.0
			MapNodeResource.NodeType.ELITE: s += 6.0 if hp_pct > 0.75 else -6.0
			MapNodeResource.NodeType.SHOP: s += 4.0 if PlayerData.gold >= 120 else 0.5
			MapNodeResource.NodeType.TREASURE: s += 7.0
			MapNodeResource.NodeType.EVENT: s += 3.5
			MapNodeResource.NodeType.MONSTER: s += 3.0 if hp_pct > 0.5 else 1.0
			MapNodeResource.NodeType.BOSS: s += 10.0
		if s > best_score:
			best_score = s; best = node
	var visual = m.map_nodes_visual.get(best)
	if visual == null:
		for k in m.map_nodes_visual.keys():
			if m._is_same_map_node(k, best): visual = m.map_nodes_visual[k]
	m._on_map_node_clicked(visual)
	return best

# --- battle ----------------------------------------------------------------

func _fight() -> bool:
	_combat_over = false
	_combat_won = false
	var t0 := Time.get_ticks_msec()
	await _wait_real(0.6)
	var bs = get_tree().get_first_node_in_group("battle_scene")
	if bs == null: return false
	var pts: Array = bs.battle_grid_instance.get_player_spawn_points(3)
	if pts.is_empty(): return false
	bs.confirm_player_spawn(pts[_run_rng.randi() % pts.size()])
	var turns := 0
	var anomalies: Array = []
	while not _combat_over:
		if (Time.get_ticks_msec() - t0) / 1000.0 > BATTLE_WALL_TIMEOUT:
			print("SIM_ANOMALY softlock_battle"); break
		if not is_instance_valid(bs): break
		if bs._current_battle_state == bs.BattleState.PLAYER_TURN and not bs._is_action_processing and not bs._drawing_turn_start_hand:
			turns += 1
			if turns > MAX_TURNS:
				print("SIM_ANOMALY turn_limit"); break
			## use cheap active artifacts like a player would
			if bs._active_artifact_ready.has("chalice") and PlayerData.current_hp > PlayerData.max_hp * 0.5:
				bs._on_active_artifact_activated("chalice")
			await _play_turn(bs, anomalies)
			_check_state(bs, anomalies)
			if _combat_over or not is_instance_valid(bs): break
			bs._on_end_turn_button_pressed()
		await _wait_real(0.05)
	for a in _dedupe(anomalies):
		print("SIM_ANOMALY ", a)
	## let GameManager move on to reward / end screen
	var t1 := Time.get_ticks_msec()
	while _scene_path() == GameManager.battle_scene and (Time.get_ticks_msec() - t1) < 15000:
		await _wait_real(0.1)
	return _combat_won

# --- non-combat nodes -------------------------------------------------------

func _card_value(c: CardData) -> float:
	var v := float(c.rarity) * 2.0 + 1.0
	if c.rarity == CardData.CardRarity.BASIC: v = 0.0
	return v + _run_rng.randf()

func _do_reward() -> void:
	var s := _scene()
	await _wait_real(0.6)
	if s != _scene(): return
	if not s.artifact_rewards.is_empty():
		s._on_artifact_selected(s.artifact_rewards[0])
		await _wait_real(0.3)
	if s != _scene() or not is_instance_valid(s): return
	if not s.card_choices.is_empty() and not s._card_resolved:
		## a real player takes a card most of the time and skips when the deck is already thick
		var best: CardData = null
		for c in s.card_choices:
			if best == null or _card_value(c) > _card_value(best): best = c
		if PlayerData.master_deck.size() < 22 or best.rarity >= CardData.CardRarity.RARE:
			s._on_card_clicked(best)
		else:
			s._on_skip_pressed()
	elif s == _scene():
		s._on_skip_pressed()
	await _wait_real(0.4)

func _do_event() -> Array:
	var s := _scene()
	var t := Time.get_ticks_msec()
	while (s.current_event == null) and (Time.get_ticks_msec() - t) < 5000:
		await _wait_real(0.1)
	if s.current_event == null:
		print("SIM_ANOMALY event_never_loaded")
		GameManager.event_completed()
		return ["<none>", -1]
	await _wait_real(0.3)
	var ev: EventData = s.current_event
	var enabled: Array = []
	for i in ev.choices.size():
		var btn = s.choice_buttons[i] if i < s.choice_buttons.size() else null
		if btn == null or not btn.disabled:
			enabled.append(i)
	if enabled.is_empty():
		print("SIM_ANOMALY event_no_enabled_choice ", ev.event_id)
		GameManager.event_completed()
		return [ev.event_id, -1]
	var choice: int = enabled[_run_rng.randi() % enabled.size()]
	s._on_choice_made(choice)
	await _wait_real(0.6)
	## resolve follow-ups (card removal / upgrade screens), then continue
	for k in 4:
		if s != _scene() or not is_instance_valid(s): break
		if s.pending_card_removal:
			s._on_continue_pressed(); await _wait_real(0.4)
			var worst: CardData = null
			for c in PlayerData.master_deck:
				if worst == null or _card_value(c) < _card_value(worst): worst = c
			s._on_removal_card_clicked(worst); await _wait_real(0.4)
		elif s.pending_card_upgrade:
			s._on_continue_pressed(); await _wait_real(0.4)
			for c in PlayerData.master_deck:
				if not c.is_upgraded and is_instance_valid(c.upgraded_version):
					s._on_upgrade_card_clicked(c); break
			await _wait_real(0.4)
		else:
			s._on_continue_pressed(); await _wait_real(0.5)
			break
	return [ev.event_id, choice]

func _do_shop() -> void:
	var s := _scene()
	await _wait_real(0.8)
	var items: Array = s._all_shop_items()
	items.sort_custom(func(a, b): return a.purchase_cost < b.purchase_cost)
	## removal first if we can afford it and still have something to spare
	if PlayerData.gold >= s.get_card_removal_cost() + 60:
		for c in PlayerData.master_deck:
			if c.rarity == CardData.CardRarity.BASIC:
				s._on_card_selected_for_removal(c)
				break
		await _wait_real(0.3)
	for it in items:
		if not is_instance_valid(it) or it.is_purchased: continue
		var is_art: bool = it.item_data is ArtifactsData
		if (is_art or _run_rng.randf() < 0.6) and PlayerData.gold >= it.purchase_cost:
			s._on_item_purchased(it.item_data, it)
			await _wait_real(0.2)
	GameManager.leave_shop()
	await _wait_real(0.4)

func _do_rest() -> void:
	var s := _scene()
	await _wait_real(0.6)
	if float(PlayerData.current_hp) < PlayerData.max_hp * 0.65:
		s._on_heal_pressed()
	else:
		s._on_upgrade_pressed()
		await _wait_real(0.3)
		var done := false
		for c in PlayerData.master_deck:
			if not c.is_upgraded and is_instance_valid(c.upgraded_version):
				s._on_card_selected_for_upgrade(c); done = true; break
		if not done and _scene() == s:
			s._on_leave_pressed()
	await _wait_real(0.4)

func _do_treasure() -> void:
	var s := _scene()
	await _wait_real(0.8)
	var uis: Array = s._iter_artifact_uis()
	if uis.is_empty():
		s._on_skip_pressed()
	else:
		var ui = uis[_run_rng.randi() % uis.size()]
		s._on_artifact_chosen(ui.get_artifact_data())
	await _wait_real(0.4)
