## Turret towers tracking enemies along the road, turning to the exact angle of their target: a run of zoomed
## frames of a group of towers by the road during a wave, for a clip. Needs a display:
## xvfb-run godot --path godot --rendering-driver opengl3 --resolution 1920x1080 res://tests/tower_aim.tscn -- <out dir> [map id]
extends Node

var out := "user://tower_aim"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	get_tree().create_timer(240).timeout.connect(func(): print("AIM TIMEOUT"); get_tree().quit(1))
	seed(3)
	Save.meta.secret_heroes = {}
	Save.settings.style3d_test = false
	for id in Menus.FIRST_TIPS:
		Save.meta.tips[id] = true
	var main: Main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	var kinds := ["plasma", "laser", "disc", "arcane", "mortar"]
	main.ui.menus.new_run(args[1] if args.size() > 1 else "canal")
	main.ui.menus.start_run("striker", kinds)
	for i in 10:
		await get_tree().process_frame
	var g := main.game
	var S := g.S
	S.gold = 50000
	S.lives = 999
	S.hero.x = -400 # out of the way, so the towers do the shooting
	var cells := g.build_cells()
	# a group of towers around one spot a little way down the road
	var at := S.map.pos_at(S.map.path_len * 0.3)
	cells.sort_custom(func(a, b): return g.cell_pos(a.x, a.y).distance_to(at) < g.cell_pos(b.x, b.y).distance_to(at))
	var towers := []
	for k in ["plasma", "laser", "disc", "plasma"]:
		for c in cells:
			if g.build_problem(c.x, c.y, k) == "":
				g.place_tower(c.x, c.y, k)
				towers.append(S.towers[S.towers.size() - 1])
				break
	g.modal.connect(func(kind, _d):
		if kind == "level_up":
			(func():
				main.ui.close_modal()
				g.pick_offer(0)).call_deferred())
	var b: Board = main.board
	var mid := Vector2.ZERO
	for t: Tower in towers:
		mid += Vector2(t.x, b.SY(t.y))
	mid /= towers.size()
	b.zoom = 2.2
	b.cam = mid * Board.PX
	b._clamp_cam()
	g.start_wave()
	for k in 10:
		g.spawn("brute", S.map.path_len * (0.05 + k * 0.035))
	var n := 0
	for i in 900:
		await get_tree().process_frame
		if i > 60 and i % 4 == 0 and n < 60:
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.get_region(Rect2i(560, 240, 800, 600)).save_png(out.path_join("f_%03d.png" % n))
			n += 1
		if n >= 60:
			break
		if i % 40 == 0:
			for t: Tower in towers:
				var v = t.get_meta("view") if t.has_meta("view") else null
				var e = t.last_target
				var tgt := "none"
				if e != null and not e.dead:
					var sv := Vector2(e.x - t.x, b.SY(e.y) - b.SY(t.y))
					tgt = "%.0f" % rad_to_deg(atan2(sv.x, sv.y / sin(deg_to_rad(Merge3D.PITCH))))
				print("%s view %s yaw %s target %s hit %s" % [t.type, v.get_class() if v else "-", ("%.0f" % rad_to_deg(v.yaw)) if v and "yaw" in v else "-", tgt, t.hit_at])
	print("AIM DONE frames=%d" % n)
	get_tree().quit()
