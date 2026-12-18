extends Node
## AI capture harness: renders key screens to PNG. Run:
## xvfb-run godot --rendering-driver opengl3 res://tools/capture/capture.tscn -- out=/path/prefix_
var out := "/tmp/shot_"
func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", name)
func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://session.lock"))
	await wait(1.0)
	for c in get_tree().root.find_children("*", "ConfirmationDialog", true, false):
		c.hide()
	var gm = get_node("/root/GameManager")
	gm.go_to_character_select()
	await wait(1.5); await shot("01_charselect")
	PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
	gm.start_new_run(12345)
	await wait(2.0); await shot("02_map")
	gm.start_battle(load("res://data/encounters/orc_banner.tres"))
	await wait(2.5)
	var bs = get_tree().get_first_node_in_group("battle_scene")
	var pts = bs.battle_grid_instance.get_player_spawn_points(3)
	bs.confirm_player_spawn(pts[0])
	await wait(5.0); await shot("03_battle")
	for u in get_tree().get_nodes_in_group("units"):
		var b = u.get_node_or_null("BlobShadow")
		print("UNIT ", u.name, " blob=", b != null, " gpos=", u.global_position, " scale=", u.scale, " vis=", b.is_visible_in_tree() if b else false)
	# hover first card in hand to show it enlarged
	var hand = bs.player_hand_ui_instance
	var cards = hand.find_children("*", "Control", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("CardUI.gd"))
	if cards.size() > 0:
		var c = cards[min(2, cards.size()-1)]
		bs._on_card_right_clicked(c.card_data)
		await wait(1.0); await shot("04_battle_tooltip")
	gm._prepare_battle_rewards()
	gm._change_scene(gm.reward_scene)
	await wait(2.0); await shot("04c_reward")
	gm.go_to_village()
	await wait(2.0); await shot("05_village")
	var vs = gm.current_scene
	if vs and vs.has_method("_on_slot_clicked"):
		vs._on_slot_clicked("library")
		await wait(0.8); await shot("05b_village_library")
	gm.go_to_event_scene()
	await wait(2.0); await shot("07_event")
	gm.go_to_shop()
	await wait(2.0); await shot("06_shop")
	get_tree().quit()
