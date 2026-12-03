## Building into a spot boxed in by towers on a diamond-grid map: with towers on the left, bottom and right of a
## diamond, the top spot is still pickable and buildable (the tall bodies of the towers in front used to cover it).
## Run: godot --headless --path godot res://tests/placement_cluster.tscn -- [map]
extends Node

var game: Game
var fails := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var map_id: String = args[0] if args.size() > 0 else "plaza"
	game = Game.new()
	add_child(game)
	game.new_run(map_id)
	game.start_run(DB.hero_order[0], Array(DB.tower_order).slice(0, 5))
	var S := game.S
	S.gold = 99999
	var m := S.map
	_check("the map has a diamond build grid", game.free_build() and m.snap_lattice)
	var type: String = DB.tower_order[0]
	var open := {}
	for c in game.snap_cells():
		open[c] = true
	# a diamond of four open spots: top T, left T-b, right T+a, bottom T+a-b (b points up-right, a down-right)
	var feet := { top = Vector2.ZERO }
	var found := false
	for c in game.snap_cells():
		var t_foot: Vector2 = game.cell_pos(c.x, c.y) + Vector2(0, Game.FOOT_DY)
		var ij: Vector2 = m.lattice_ij(t_foot)
		var cells := {}
		var ok := true
		var offs := { top = Vector2(0, 0), left = Vector2(0, -1), right = Vector2(1, 0), bottom = Vector2(1, -1) }
		for side in offs:
			var k := [side, offs[side]]
			var f: Vector2 = m.lattice_pt(roundf(ij.x) + k[1].x, roundf(ij.y) + k[1].y)
			var cc := game.snap_cell(f.x, f.y - Game.FOOT_DY)
			if not open.has(cc) or game.build_problem(cc.x, cc.y, type) != "":
				ok = false
				break
			cells[k[0]] = cc
			feet[k[0]] = f
		if ok:
			found = true
			feet["cells"] = cells
			break
	_check("found a diamond of four open spots", found)
	if not found:
		_done()
		return
	var cells: Dictionary = feet.cells
	for side in ["left", "bottom", "right"]:
		S.build = type
		game.place_tower(cells[side].x, cells[side].y, type)
	_check("towers stand on the left, bottom and right", S.towers.size() == 3)
	# every point over the top spot's diamond (inside 80% of it) picks the top spot while placing
	S.build = type
	var top: Vector2 = feet.top
	var misses := 0
	var n := 0
	for u in range(-4, 5):
		for v in range(-4, 5):
			var g: Vector2 = top + m.snap_a * (u / 10.0) + m.snap_b * (v / 10.0) # a ground point on the top diamond
			n += 1
			if game.cell_at(g.x, g.y) != cells.top:
				misses += 1
	_check("pointing anywhere on the boxed-in top spot picks it (%d of %d missed)" % [misses, n], misses == 0)
	_check("the top spot is buildable: " + game.build_problem(cells.top.x, cells.top.y, type), game.build_problem(cells.top.x, cells.top.y, type) == "")
	# a click there builds it (hero right beside it so it's in range)
	S.hero.x = top.x
	S.hero.y = top.y + 40
	game.handle_click(top.x, top.y)
	_check("a click on the top spot built a fourth tower", S.towers.size() == 4 and game.tower_at(cells.top.x, cells.top.y) != null)
	# not placing: pointing at a tower's body still picks that tower
	S.build = ""
	var bt: Tower = game.tower_at(cells.bottom.x, cells.bottom.y)
	_check("pointing at a tower's body picks it when not placing", game.cell_at(bt.x, bt.y - 30) == Vector2i(bt.c, bt.r))
	# placing: pointing at a tower's own spot picks the tower, so the click selects it instead of building
	S.build = type
	var lf: Vector2 = feet.left
	_check("pointing at a tower's own spot while placing picks the tower", game.cell_at(lf.x, lf.y) == cells.left)
	_done()


func _done() -> void:
	print("PLACEMENT CLUSTER %s" % ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)


func _check(what: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1
