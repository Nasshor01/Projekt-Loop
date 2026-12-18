extends Node
## Renders one battle screenshot per NG+ world (loops 0-4).
##   xvfb-run godot --rendering-driver opengl3 res://tools/capture/loop_worlds.tscn -- out=/tmp/loop_
var out := "/tmp/loop_"
func shot(n):
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + n + ".png"); print("SHOT ", n)
func wait(s): await get_tree().create_timer(s).timeout
func _ready():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://session.lock"))
	await wait(0.8)
	for c in get_tree().root.find_children("*", "ConfirmationDialog", true, false): c.hide()
	PlayerData.initialize_player(load("res://data/classes/Tank.tres"), load("res://data/classes/Paladin.tres"))
	GameManager.start_new_run(12345)
	await wait(1.0)
	for L in [0, 1, 2, 3, 4]:
		PlayerData.loop_level = L
		GameManager.start_battle(load("res://data/encounters/orc_banner.tres"))
		await wait(2.0)
		var bs = get_tree().get_first_node_in_group("battle_scene")
		bs.confirm_player_spawn(bs.battle_grid_instance.get_player_spawn_points(3)[0])
		await wait(4.0); await shot("%d_battle" % L)
	get_tree().quit()
