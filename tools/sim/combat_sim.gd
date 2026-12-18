extends Node
## Projekt LOOP — automated combat simulator / artifact stress test.
##
## Plays REAL battles (the actual BattleScene, AI, artifacts, cards) with a simple
## greedy bot, much faster than real time, and writes one JSON line per battle.
##
## Run headless from the project folder:
##   godot --headless res://tools/sim/combat_sim.tscn -- out=/tmp/sim.jsonl mode=artifacts reps=2
##   godot --headless res://tools/sim/combat_sim.tscn -- out=/tmp/sim.jsonl mode=combos n=60
##   godot --headless res://tools/sim/combat_sim.tscn -- out=/tmp/sim.jsonl mode=baseline n=40
##
## Each line: {mode, artifacts, encounter, tier, won, turns, hp_end, hp_max, anomalies[], stalled, secs}
## Script errors are printed by Godot to stderr between "SIM_BATTLE_BEGIN i" / "SIM_BATTLE_END i"
## markers, so tools/sim/report.py can attribute crashes to the battle that caused them.

const TIME_SCALE := 12.0
const MAX_TURNS := 30
const BATTLE_WALL_TIMEOUT := 90.0 ## real seconds before a battle counts as soft-locked
const ACTION_TIMEOUT := 6.0 ## real seconds to wait for one card/move to resolve

const POOLS := {
	"easy": "res://data/encounters/pools/easy_pool.tres",
	"hard_early": "res://data/encounters/pools/hard_early_pool.tres",
	"hard_late": "res://data/encounters/pools/hard_late_pool.tres",
	"elite": "res://data/encounters/pools/elite_pool.tres",
	"boss": "res://data/encounters/pools/boss_pool.tres",
}
const ARTIFACT_DIRS := ["common", "uncommon", "rare", "legendary", "boss", "cursed"]
const REWARD_POOL := "res://data/cards/reward_card_pool.tres"

var out_path := "user://sim.jsonl"
var mode := "baseline"
var reps := 2
var count := 40
var seed_base := 1000
var dirs: Array = ARTIFACT_DIRS
var _out: FileAccess
var _rng := RandomNumberGenerator.new()
var _combat_over := false
var _combat_won := false
var _played := 0
var _moves := 0
var _dmg_taken := 0
var _need_block := 0
var smart := true ## block against telegraphed damage first

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() != 2: continue
		match kv[0]:
			"out": out_path = kv[1]
			"mode": mode = kv[1]
			"reps": reps = int(kv[1])
			"n": count = int(kv[1])
			"seed": seed_base = int(kv[1])
			"dirs": dirs = Array(kv[1].split(","))
			"smart": smart = kv[1] != "0"
	_rng.seed = seed_base
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://session.lock"))
	_out = FileAccess.open(out_path, FileAccess.WRITE)
	await get_tree().create_timer(0.5).timeout
	for c in get_tree().root.find_children("*", "AcceptDialog", true, false):
		c.hide()
	TurnManager.combat_ended.connect(func(won): _combat_over = true; _combat_won = won)
	Engine.time_scale = TIME_SCALE
	await _run()
	_out.close()
	print("SIM_DONE ", out_path)
	get_tree().quit()

# ---------------------------------------------------------------------------

func _all_artifacts() -> Array:
	var res: Array = []
	for d in dirs:
		var dir := "res://data/artifacts/catalog/%s/" % d
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".tres"):
				var a = load(dir + f)
				if a: res.append(a)
	return res

func _pick_encounter(tier: String) -> EncounterData:
	var pool: EncounterPool = load(POOLS[tier])
	var list := pool.encounters.filter(func(e): return e != null)
	return list[_rng.randi() % list.size()]

func _run() -> void:
	var arts := _all_artifacts()
	var i := 0
	match mode:
		"artifacts":
			## Paired test: every artifact plays the SAME fights (same seed + encounter)
			## as a no-artifact baseline, so the delta is the artifact's real impact.
			var tiers := ["hard_early", "hard_late", "elite"]
			var fights: Array = []
			for r in reps:
				var tier: String = tiers[r % tiers.size()]
				var er := RandomNumberGenerator.new(); er.seed = seed_base + r * 31
				var pool: EncounterPool = load(POOLS[tier])
				var list := pool.encounters.filter(func(e): return e != null)
				fights.append([tier, list[er.randi() % list.size()], seed_base + r * 7919])
			for f in fights:
				await _battle(i, [], f[0], 6, f[1], f[2]); i += 1
			for a in arts:
				for f in fights:
					await _battle(i, [a], f[0], 6, f[1], f[2]); i += 1
		"combos":
			## Random 3–6 artifact loadouts (the "crazy stuff" nobody tested).
			for k in count:
				var pick: Array = []
				var n := _rng.randi_range(3, 6)
				var shuffled := arts.duplicate()
				for s in range(shuffled.size() - 1, 0, -1):
					var j := _rng.randi_range(0, s)
					var t = shuffled[s]; shuffled[s] = shuffled[j]; shuffled[j] = t
				pick = shuffled.slice(0, n)
				var tier: String = ["hard_early", "hard_late", "elite", "boss"][k % 4]
				await _battle(i, pick, tier, 8); i += 1
		_:
			## No artifacts: baseline difficulty per encounter tier.
			var tiers := ["easy", "hard_early", "hard_late", "elite", "boss"]
			for k in count:
				var tier: String = tiers[k % tiers.size()]
				await _battle(i, [], tier, [0, 3, 6, 8, 10][k % tiers.size()]); i += 1

func _setup_player(artifacts: Array, extra_cards: int) -> void:
	PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
	PlayerData.start_new_run_state()
	## Simulate a mid-run deck: add reward cards the way the game rolls them.
	var pool = load(REWARD_POOL)
	for k in extra_cards:
		var picks: Array = pool.pick_weighted_cards(3, 0.3, PlayerData.selected_class, PlayerData.selected_subclass, PlayerData.unlocked_cards, 0.12, 0.03)
		if not picks.is_empty():
			PlayerData.master_deck.append(PlayerData.duplicate_card_for_deck(picks[_rng.randi() % picks.size()]))
	for a in artifacts:
		PlayerData.add_artifact(a)
	PlayerData.current_hp = PlayerData.max_hp

func _battle(idx: int, artifacts: Array, tier: String, extra_cards: int, forced_enc: EncounterData = null, forced_seed: int = -1) -> void:
	var t0 := Time.get_ticks_msec()
	GameManager.current_seed = forced_seed if forced_seed >= 0 else seed_base + idx * 7919
	seed(GameManager.current_seed)
	_rng.seed = GameManager.current_seed
	_setup_player(artifacts, extra_cards)
	seed(GameManager.current_seed)
	var enc: EncounterData = forced_enc if forced_enc else _pick_encounter(tier)
	var names: Array = artifacts.map(func(a): return String(a.resource_path.get_file().get_basename()))
	print("SIM_BATTLE_BEGIN ", idx, " ", enc.resource_path.get_file(), " ", names)
	_combat_over = false
	_combat_won = false
	_played = 0
	_moves = 0
	var anomalies: Array = []
	GameManager.start_battle(enc)
	await _wait_real(0.6)
	var bs = get_tree().get_first_node_in_group("battle_scene")
	var turns := 0
	var stalled := false
	if bs == null:
		anomalies.append("battle_scene_missing")
	else:
		var pts: Array = bs.battle_grid_instance.get_player_spawn_points(3)
		if pts.is_empty():
			anomalies.append("no_spawn_points")
		else:
			bs.confirm_player_spawn(pts[0])
		while not _combat_over:
			if (Time.get_ticks_msec() - t0) / 1000.0 > BATTLE_WALL_TIMEOUT:
				stalled = true; anomalies.append("softlock_timeout"); break
			if not is_instance_valid(bs):
				break
			if bs._current_battle_state == bs.BattleState.PLAYER_TURN and not bs._is_action_processing and not bs._drawing_turn_start_hand:
				turns += 1
				if turns > MAX_TURNS:
					stalled = true; anomalies.append("turn_limit"); break
				await _play_turn(bs, anomalies)
				_check_state(bs, anomalies)
				if _combat_over or not is_instance_valid(bs): break
				bs._on_end_turn_button_pressed()
			await _wait_real(0.05)
	var hp_end: int = PlayerData.current_hp
	if is_instance_valid(bs) and is_instance_valid(bs._player_unit_node):
		hp_end = bs._player_unit_node.current_health
	var rec := {
		"i": idx, "mode": mode, "tier": tier, "encounter": enc.resource_path.get_file().get_basename(),
		"artifacts": names, "deck": PlayerData.master_deck.size(), "won": _combat_won and not stalled,
		"turns": turns, "played": _played, "moves": _moves, "hp_end": hp_end, "hp_max": PlayerData.max_hp,
		"anomalies": _dedupe(anomalies), "stalled": stalled, "secs": (Time.get_ticks_msec() - t0) / 1000.0,
	}
	_out.store_line(JSON.stringify(rec))
	_out.flush()
	print("SIM_BATTLE_END ", idx, " won=", rec.won, " turns=", turns, " anomalies=", rec.anomalies)
	## Leave the battle cleanly whatever happened.
	GameManager.go_to_main_menu()
	await _wait_real(0.3)

func _dedupe(a: Array) -> Array:
	var seen := {}
	for x in a: seen[x] = true
	return seen.keys()

func _wait_real(sec: float) -> void:
	## timers are scaled by Engine.time_scale; convert so "sec" means wall-clock
	await get_tree().create_timer(sec * Engine.time_scale).timeout

func _wait_action_done(bs) -> void:
	var t := Time.get_ticks_msec()
	await _wait_real(0.03)
	while is_instance_valid(bs) and bs._is_action_processing and (Time.get_ticks_msec() - t) < ACTION_TIMEOUT * 1000:
		await _wait_real(0.03)

# ---------------------------------------------------------------------------
# Greedy bot
# ---------------------------------------------------------------------------

func _nearest_enemy(bs) -> Unit:
	var p: Unit = bs._player_unit_node
	var best: Unit = null
	var bd := 9999
	for e in bs._enemy_units:
		if is_instance_valid(e) and e.current_health > 0:
			var d: int = bs.battle_grid_instance.get_distance(p.grid_position, e.grid_position)
			if d < bd: bd = d; best = e
	return best

func _incoming_damage(bs) -> int:
	## Sum of telegraphed attack numbers from enemies that can reach the player this round.
	var p: Unit = bs._player_unit_node
	if not is_instance_valid(p): return 0
	var total := 0
	for e in bs._enemy_units:
		if not is_instance_valid(e) or e.current_health <= 0: continue
		var reach: int = int(e.unit_data.movement_range) + int(e.unit_data.attack_range) + 1
		if bs.battle_grid_instance.get_distance(p.grid_position, e.grid_position) > reach and int(e.unit_data.attack_range) <= 1:
			continue
		for it in e.current_intents:
			var st := String(it.get("short_text", ""))
			if st.is_valid_int(): total += int(st)
	return total

func _card_priority(card: CardData) -> int:
	var p := 0
	var blocks := false
	for e in card.effects:
		if e != null and e.effect_type == CardEffectData.EffectType.GAIN_BLOCK: blocks = true
	if smart and _need_block > 0 and blocks:
		p += 100
	for e in card.effects:
		if e == null: continue
		match e.effect_type:
			CardEffectData.EffectType.DEAL_DAMAGE, CardEffectData.EffectType.DEAL_DAMAGE_FROM_BLOCK, CardEffectData.EffectType.DEAL_DOUBLE_DAMAGE_FROM_BLOCK:
				p += 30
			CardEffectData.EffectType.APPLY_STATUS, CardEffectData.EffectType.DRAW_CARDS, CardEffectData.EffectType.GAIN_ENERGY:
				p += 40 ## setup first
			CardEffectData.EffectType.GAIN_BLOCK:
				p += 10
			_:
				p += 15
	return p - card.cost

func _try_play_one(bs, anomalies: Array) -> bool:
	var hand: Array = PlayerData.current_hand.duplicate()
	hand.sort_custom(func(a, b): return _card_priority(a) > _card_priority(b))
	for card in hand:
		if card == null or card.is_unplayable(): continue
		var cost: int = ArtifactManager.get_card_cost(card, null) if ArtifactManager.has_method("get_card_cost") else card.cost
		if cost > PlayerData.current_energy: continue
		var info: Dictionary = bs._collect_valid_targets_for_card(card)
		var cells: Array = info.get("cells", [])
		if cells.is_empty(): continue
		## prefer a cell holding the lowest-HP enemy, else the player, else first
		var cell: Vector2i = cells[0]
		var target: Node3D = null
		var best_hp := 99999
		for c in cells:
			var u = bs.battle_grid_instance.get_object_on_cell(c)
			if u is Unit and u != bs._player_unit_node and u.current_health < best_hp:
				best_hp = u.current_health; cell = c; target = u
		if target == null:
			var u0 = bs.battle_grid_instance.get_object_on_cell(cell)
			target = u0 if u0 is Node3D else bs._player_unit_node
		var hand_before := PlayerData.current_hand.size()
		var energy_before := PlayerData.current_energy
		bs._selected_card_data = card
		bs.try_play_card(card, target, cell)
		await _wait_action_done(bs)
		if is_instance_valid(bs) and bs._is_action_processing:
			anomalies.append("card_stuck:" + card.card_id)
			bs._is_action_processing = false
		if PlayerData.current_hand.size() == hand_before and PlayerData.current_energy == energy_before:
			continue ## rejected silently, try next card
		_played += 1
		return true
	return false

func _try_move(bs) -> bool:
	var p: Unit = bs._player_unit_node
	if not is_instance_valid(p) or not p.can_move(): return false
	var enemy := _nearest_enemy(bs)
	if enemy == null: return false
	if bs.battle_grid_instance.get_distance(p.grid_position, enemy.grid_position) <= 1: return false
	bs.battle_grid_instance.show_movable_range(p)
	var best := Vector2i(-999, -999)
	var bd := 9999
	for c in bs.battle_grid_instance.get_all_active_cells():
		if bs.battle_grid_instance.is_cell_movable(c):
			var d: int = bs.battle_grid_instance.get_distance(c, enemy.grid_position)
			if d < bd: bd = d; best = c
	bs.battle_grid_instance.hide_movable_range()
	if best == Vector2i(-999, -999) or best == p.grid_position: return false
	bs._execute_move(p, best)
	_moves += 1
	await _wait_action_done(bs)
	await _wait_real(0.1)
	return true

func _play_turn(bs, anomalies: Array) -> void:
	var actions := 0
	var moved := false
	while actions < 14 and not _combat_over and is_instance_valid(bs) and bs._current_battle_state == bs.BattleState.PLAYER_TURN:
		_need_block = 0
		if smart and is_instance_valid(bs._player_unit_node):
			_need_block = _incoming_damage(bs) - int(bs._player_unit_node.current_block)
		var played: bool = await _try_play_one(bs, anomalies)
		if played:
			actions += 1
			continue
		if not moved:
			moved = true
			if await _try_move(bs):
				actions += 1
				continue
		break
	if actions >= 14:
		anomalies.append("action_cap")

func _check_state(bs, anomalies: Array) -> void:
	if not is_instance_valid(bs): return
	var p: Unit = bs._player_unit_node
	if is_instance_valid(p):
		if p.current_health > PlayerData.max_hp + 1: anomalies.append("hp_over_max")
		if p.current_block > 200: anomalies.append("block_over_200")
		for k in p.active_statuses.keys():
			var v = p.active_statuses[k]
			var val: int = int(v.get("value", 0)) if v is Dictionary else int(v)
			if absi(val) > 60: anomalies.append("status_runaway:" + String(k))
	if PlayerData.current_energy > 15: anomalies.append("energy_over_15")
	if PlayerData.current_hand.size() > 12: anomalies.append("hand_over_12")
	if PlayerData.max_hp > 200: anomalies.append("max_hp_over_200")
	for e in bs._enemy_units:
		if is_instance_valid(e) and e.current_health > e.unit_data.max_health * 3:
			anomalies.append("enemy_hp_runaway")
