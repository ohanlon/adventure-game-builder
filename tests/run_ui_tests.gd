extends SceneTree
## UI logic tests: builds the editor in a SubViewport, drives the canvas with synthetic mouse and key events,
## and opens every page (forms, rules, dialogue) to make sure they build without script errors.
##   godot --path . --script tests/run_ui_tests.gd      (needs a display server; not --headless-safe for fonts)

const Editor := preload("res://addons/quipquest/editor/adventure_editor.gd")
var failures := 0
var checks := 0
var ed: Control
var frame := 0

func eq(name: String, got: Variant, want: Variant) -> void:
	checks += 1
	if got != want:
		failures += 1
		print("FAIL %s\n   got:  %s\n   want: %s" % [name, str(got), str(want)])

func _init() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 800)
	root.add_child(vp)
	ed = Editor.new()
	ed.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp.add_child(ed)

func _process(_d: float) -> bool:
	frame += 1
	if frame == 2:
		_run()
		print("%d checks, %d failed" % [checks, failures])
		quit(1 if failures > 0 else 0)
	return false

func _mouse(c: Control, x: int, y: int, pressed: bool, dbl := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.double_click = dbl
	e.position = Vector2(x, y) * c.zoom + Vector2(1, 1)
	c._gui_input(e)

func _click(c: Control, x: int, y: int) -> void:
	_mouse(c, x, y, true)
	_mouse(c, x, y, false)

func _move(c: Control, x: int, y: int) -> void:
	var e := InputEventMouseMotion.new()
	e.position = Vector2(x, y) * c.zoom + Vector2(1, 1)
	c._gui_input(e)

func _key(c: Control, k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	c._gui_input(e)

func _run() -> void:
	eq("opens project", ed.open_project("res://samples/thistlewick"), true)
	var doc = ed.doc
	# every page builds
	for page in [["game", ""], ["global_rules", ""], ["vars", ""], ["score", ""], ["endings", ""], ["assets", ""]]:
		ed._open(page[0], page[1])
		eq("page " + page[0] + " builds", ed.center.get_child_count() > 0, true)
	for kind in ["char", "item", "dialogue"]:
		for o in doc.options(kind):
			ed._open(kind, o["id"])
			eq("%s %s builds" % [kind, o["id"]], ed.center.get_child_count() > 0, true)
	for r in doc.room_ids():
		ed._open("room", r)
		var c: Control = ed.canvas
		eq("room %s canvas" % r, c != null, true)
		# select every object once so each inspector form is built
		for k in ["hotspot", "exit", "walkable", "walkbehind", "region", "marker"]:
			for o in doc.room(r).get(c.Ops.ARRAYS[k], []):
				c.sel = {"kind": k, "id": o["id"], "hole": -1}
				c.selection_changed.emit()
		ed._refresh_inspector()
	# draw a hotspot with the mouse
	ed._open("room", "hall")
	var c: Control = ed.canvas
	var before: int = doc.room("hall")["hotspots"].size()
	c.set_tool("hotspot")
	_click(c, 100, 140)
	_click(c, 130, 140)
	_click(c, 130, 170)
	_key(c, KEY_ENTER)
	eq("hotspot drawn by mouse", doc.room("hall")["hotspots"].size(), before + 1)
	var made: Dictionary = doc.room("hall")["hotspots"].back()
	eq("polygon", made["polygon"], [[100, 140], [130, 140], [130, 170]])
	eq("tool reverts to select", c.tool, "select")
	eq("new object is selected", c.sel.get("id"), made["id"])
	# drag a vertex
	_mouse(c, 130, 170, true)
	_move(c, 140, 175)
	_mouse(c, 140, 175, false)
	eq("vertex dragged", Array(doc.room("hall")["hotspots"].back()["polygon"][2]), [140, 175])
	# undo twice walks back drag then creation
	doc.undo()
	eq("undo drag", doc.room("hall")["hotspots"].back()["polygon"][2], [130, 170])
	doc.undo()
	eq("undo create", doc.room("hall")["hotspots"].size(), before)
	doc.redo()
	doc.redo()
	_click(c, 128, 150)
	_key(c, KEY_DELETE)
	eq("delete key removes selection", doc.room("hall")["hotspots"].size(), before)
	# marker tool
	c.set_tool("marker")
	_click(c, 200, 150)
	eq("marker placed", doc.room("hall")["markers"].back()["at"], [200, 150])
	# prop tool: drag a rectangle; the host would ask for a name, the test supplies one
	for cn in c.prop_drawn.get_connections():
		c.prop_drawn.disconnect(cn["callable"])
	var drawn: Array = []
	c.prop_drawn.connect(func(rect: Array): drawn.append(rect))
	c.set_tool("prop")
	_mouse(c, 30, 140, true)
	_move(c, 45, 155)
	_move(c, 60, 170)
	_mouse(c, 60, 170, false)
	eq("prop drag reports its rectangle", drawn, [[30, 140, 30, 30]])
	eq("tool reverts to select after prop", c.tool, "select")
	var pid: String = c.Ops.add_prop(doc, "hall", drawn[0], "Crate")
	eq("prop id from name", pid, "crate")
	var pr: Dictionary = c.Ops.find(doc, "hall", "prop", pid)
	eq("prop is bottom-centre of the rectangle", pr["at"], [45, 170])
	eq("prop picture has the rectangle's size", [c.Ops.prop_asset(doc, pr)["width"], c.Ops.prop_asset(doc, pr)["height"]], [30, 30])
	c.queue_redraw()
	_click(c, 45, 155)
	eq("clicking a prop selects it", [c.sel.get("kind"), c.sel.get("id")], ["prop", "crate"])
	_mouse(c, 45, 155, true)
	_move(c, 55, 160)
	_mouse(c, 55, 160, false)
	eq("dragging a prop moves it", doc.room("hall")["props"].back()["at"], [55, 175])
	doc.undo()
	eq("undo of the move", doc.room("hall")["props"].back()["at"], [45, 170])
	var look: String = c.Ops.add_prop_state(doc, "hall", pid, "Broken")
	eq("a second look is added", look, "broken")
	c.Ops.set_prop_look(doc, "hall", pid, "broken", "color", "#ff0000")
	c.Ops.set_prop_size(doc, "hall", pid, 10, 12)
	eq("resize applies to every look", [c.Ops.state_asset(doc, c.Ops.find(doc, "hall", "prop", pid), "broken")["width"], c.Ops.prop_asset(doc, c.Ops.find(doc, "hall", "prop", pid))["height"]], [10, 12])
	c.sel = {"kind": "prop", "id": pid, "hole": -1}
	c.selection_changed.emit()
	ed._refresh_inspector()
	eq("prop inspector builds", ed.inspector_box.get_child_count() > 0, true)
	_key(c, KEY_DELETE)
	eq("delete key removes the prop", c.Ops.find(doc, "hall", "prop", pid).is_empty(), true)
	# a prop under a hotspot: first click gets the hotspot, a second click on the same spot steps down to the prop
	var under: String = c.Ops.add_prop(doc, "hall", [65, 98, 20, 15], "Under duster")
	_click(c, 75, 105)
	eq("first click selects the hotspot on top", c.sel.get("kind"), "hotspot")
	for _i in 4:
		_click(c, 75, 105)       # each click on the same spot steps down through what overlaps here
		if c.sel.get("kind") == "prop":
			break
	eq("repeated clicks reach the prop beneath", [c.sel.get("kind"), c.sel.get("id")], ["prop", under])
	c.Ops.delete_obj(doc, "hall", "prop", under)
	c.sel = {}
	# problems list populated
	ed._run_problems()
	eq("problems list built", ed.problems_list.item_count > 0, true)
	# new room through the tree-path ops, then it shows in the tree
