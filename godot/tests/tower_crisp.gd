## Towers next to Ocean Drive's buildings, for judging how crisp the tower sprites read against the map's pixel art:
## a 1080p window shot and a 3x close-up of a cluster of towers by the road. Needs a display:
## xvfb-run godot --path godot --rendering-driver opengl3 --resolution 1920x1080 res://tests/tower_crisp.tscn -- <out dir> [map id]
extends Node

var out := "user://tower_crisp"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	get_tree().create_timer(90).timeout.connect(func(): print("CRISP TIMEOUT"); get_tree().quit(1))
	seed(5)
	Save.meta.secret_heroes = {}
	Save.settings.style3d_test = false
	for id in Menus.FIRST_TIPS:
		Save.meta.tips[id] = true
	var main: Main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	var kinds := ["laser", "plasma", "tesla", "frost", "disc", "mortar", "shrine"]
	main.ui.menus.new_run(args[1] if args.size() > 1 else "canal")
	main.ui.menus.start_run("striker", kinds)
	for i in 10:
		await get_tree().process_frame
	var g := main.game
	var S := g.S
	S.gold = 50000
	S.lives = 999
	var cells := g.build_cells()
	var dist := {}
	for c in cells:
		dist[c] = S.map.path_dist(g.cell_pos(c.x, c.y))
	cells.sort_custom(func(a, b): return dist[a] < dist[b])
	var towers := []
	for k in kinds:
		for c in cells:
			if g.build_problem(c.x, c.y, k) == "":
				g.place_tower(c.x, c.y, k)
				towers.append(S.towers[S.towers.size() - 1])
				break
	for i in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("window.png"))
	var b: Board = main.board
	var img := b.viewport.get_texture().get_image()
	var s := img.get_width() / 960.0
	for t: Tower in towers:
		var c := Vector2(t.x * s, b.SY(t.y) * s)
		var r := Rect2i(int(c.x - 45 * s), int(c.y - 55 * s), int(90 * s), int(70 * s)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var cr := img.get_region(r)
		cr.resize(cr.get_width() * 3, cr.get_height() * 3, Image.INTERPOLATE_NEAREST)
		cr.save_png(out.path_join("tower_" + t.type + ".png"))
	# zoomed in on the first tower, as close as the wheel goes (where blur showed most)
	var t0: Tower = towers[1]
	b.zoom = 2.5
	b.cam = Vector2(t0.x, b.SY(t0.y)) * Board.PX
	b._clamp_cam()
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("window_zoom.png"))
	print("CRISP DONE")
	get_tree().quit()
