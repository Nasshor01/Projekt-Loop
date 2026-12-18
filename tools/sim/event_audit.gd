extends Node
## Event audit: applies every choice of every event N times through the real
## EventCost.apply_cost / EventReward.apply_reward code and reports average outcome.
##   godot --headless res://tools/sim/event_audit.tscn
const TRIALS := 40

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://session.lock"))
	await get_tree().create_timer(0.5).timeout
	var pool = load("res://data/events/all_events_pool.tres")
	var keys := {}
	var f := FileAccess.open("res://translations.csv", FileAccess.READ)
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() >= 3: keys[line[0]] = line[2]
	for ev in pool.events:
		print("EVT ", ev.event_id, " | floors ", ev.min_floor, "-", ev.max_floor, " | once_run=", ev.once_per_run, " once_meta=", ev.once_per_meta, " | req_gold=", ev.required_gold, " bld=", ev.required_building_id)
		for k in [ev.event_name, ev.description]:
			if not keys.has(k): print("  MISSING_TR ", k)
		for ci in ev.choices.size():
			var ch: EventChoice = ev.choices[ci]
			for k in [ch.choice_text, ch.choice_tooltip]:
				if k != "" and not keys.has(k): print("  MISSING_TR ", k)
			var acc := {"gold": 0.0, "hp": 0.0, "max_hp": 0.0, "deck": 0.0, "curses": 0.0, "artifacts": 0.0, "upgraded": 0.0, "removal": 0.0, "upgrade_pick": 0.0, "success": 0.0}
			for t in TRIALS:
				seed(t * 31 + ci)
				PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
				PlayerData.start_new_run_state()
				PlayerData.gold = 150
				PlayerData.current_hp = 35
				var b := _snap()
				var ok := true
				if ch.cost: ch.cost.apply_cost()
				if ch.success_chance < 1.0: ok = randf() <= ch.success_chance
				var log := []
				if ok and ch.reward:
					ch.reward.apply_reward(log)
					if ch.reward.pending_card_removal: acc.removal += 1
					if ch.reward.pending_card_upgrade: acc.upgrade_pick += 1
				elif not ok:
					if ch.failure_cost: ch.failure_cost.apply_cost()
					if ch.failure_reward: ch.failure_reward.apply_reward(log)
				var a := _snap()
				acc.success += 1 if ok else 0
				for k in ["gold", "hp", "max_hp", "deck", "curses", "artifacts", "upgraded"]:
					acc[k] += a[k] - b[k]
			var line := "  CH%d %-42s" % [ci, String(keys.get(ch.choice_text, ch.choice_text)).left(42)]
			for k in acc: if absf(acc[k]) > 0.001: line += " %s=%+.2f" % [k, acc[k] / TRIALS]
			print(line)
	get_tree().quit()

func _snap() -> Dictionary:
	var curses := 0
	var upg := 0
	for c in PlayerData.master_deck:
		if c.card_id.begins_with("curse") or "curse" in String(c.resource_path) or c.has_meta("is_curse"): curses += 1
		if c.is_upgraded: upg += 1
	return {"gold": PlayerData.gold, "hp": PlayerData.current_hp, "max_hp": PlayerData.max_hp, "deck": PlayerData.master_deck.size(),
		"curses": curses, "artifacts": PlayerData.artifacts.size(), "upgraded": upg}
