extends Control
## Draw hotspots, exits, walkable areas, holes, walk-behinds, regions and markers directly on the
## room art. All data is integer room pixels. Every change is one undoable doc transaction.

const Doc := preload("qq_doc.gd")
const Ops := preload("qq_ops.gd")
const Geo := preload("res://addons/quipquest/core/qq_geo.gd")

signal selection_changed
signal hovered(x: int, y: int)
signal tool_changed(tool: String)
signal created(kind: String, id: String)
signal prop_drawn(rect: Array)       # [x, y, w, h]: the host asks for a name, then calls Ops.add_prop

const POLY_TOOLS := ["hotspot", "exit", "walkable", "hole", "walkbehind", "region"]
const COL := {"hotspot": Color(1, 0.9, 0.2), "exit": Color(0.2, 1, 0.4), "walkable": Color(0.3, 0.6, 1.0),
	"walkbehind": Color(1, 0.3, 0.9), "region": Color(1, 0.6, 0.1), "marker": Color(1, 1, 1), "prop": Color(0.9, 0.9, 0.9), "hole": Color(1, 0.3, 0.3)}
const HANDLE := 6.0

var doc: RefCounted
var room_id := ""
var zoom := 3
var tool := "select"               # select | hotspot | exit | walkable | hole | walkbehind | region | marker | prop | walkto
var sel := {}                      # {kind, id, hole}
var sel_vertex := -1
var draw_pts: Array = []           # polygon being drawn (room px)
var mouse_px := Vector2i.ZERO
var test_path: Array = []          # result of "test walk here"
var drag: Dictionary = {}
var show_labels := true
var textures := {}

func setup(d: RefCounted) -> void:
	doc = d
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	doc.changed.connect(_on_doc_changed)

func open_room(id: String) -> void:
	room_id = id
	sel = {}
	sel_vertex = -1
	draw_pts = []
	test_path = []
	_resize()
	queue_redraw()

func set_tool(t: String) -> void:
	tool = t
	draw_pts = []
	tool_changed.emit(t)
	queue_redraw()

func set_zoom(z: int) -> void:
	zoom = clampi(z, 1, 6)
	_resize()
	queue_redraw()

func _room() -> Dictionary:
	return doc.room(room_id)

func _width() -> int:
	return _room().get("width", doc.files["game.json"]["resolution"]["width"])

func _resize() -> void:
	if room_id != "" and not _room().is_empty():
		custom_minimum_size = Vector2(_width() * zoom, doc.files["game.json"]["resolution"]["height"] * zoom)

func _on_doc_changed() -> void:
	if room_id != "" and _room().is_empty():
		room_id = ""
		sel = {}
	elif not sel.is_empty() and _selected_obj().is_empty():
		sel = {}
		sel_vertex = -1
		selection_changed.emit()
	_resize()
	queue_redraw()

func _selected_obj() -> Dictionary:
	if sel.is_empty():
		return {}
	return Ops.find(doc, room_id, sel["kind"], sel["id"])

func _to_room(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(floor(p.x / zoom)), 0, _width()), clampi(int(floor(p.y / zoom)), 0, 200))

func _to_screen(p: Array) -> Vector2:
	return Vector2(p[0] * zoom, p[1] * zoom)

# ------------------------------------------------------------------ geometry access

## Returns the live polygon (Array of [x,y]) of the selection, honouring a drag in progress.
func _poly_of(kind: String, obj: Dictionary, hole: int = -1) -> Array:
	if kind == "marker":
		return [obj["at"]]
	if kind == "prop":
		var b := Ops.prop_box(doc, obj)
		return [[b[0], b[1]], [b[0] + b[2], b[1]], [b[0] + b[2], b[1] + b[3]], [b[0], b[1] + b[3]]]
	if hole >= 0:
		return obj["holes"][hole]
	return obj["polygon"]

func _drag_poly() -> Array:
	return drag.get("poly", [])

## Everything under the point, topmost first. Clicking the same spot again steps down to what lies beneath
## (a hotspot lies over its prop, so the second click selects the prop).
func _pick_all(pt: Vector2i) -> Array:
	var out: Array = []
	var r := _room()
	for m in r.get("markers", []):
		if Vector2(m["at"][0], m["at"][1]).distance_to(Vector2(pt)) <= 5.0 / zoom * 3.0:
			out.append({"kind": "marker", "id": m["id"], "hole": -1})
	for kind in ["hotspot", "exit", "region", "walkbehind"]:
		var arr: Array = r.get(Ops.ARRAYS[kind], [])
		for i in range(arr.size() - 1, -1, -1):
			if Geo.in_polygon(pt.x, pt.y, arr[i]["polygon"]):
				out.append({"kind": kind, "id": arr[i]["id"], "hole": -1})
	var props: Array = r.get("props", [])
	for i in range(props.size() - 1, -1, -1):
		var b := Ops.prop_box(doc, props[i])
		if pt.x >= b[0] and pt.x < b[0] + b[2] and pt.y >= b[1] and pt.y < b[1] + b[3]:
			out.append({"kind": "prop", "id": props[i]["id"], "hole": -1})
	for a in r.get("walkable", []):
		var hs: Array = a.get("holes", [])
		for i in hs.size():
			if Geo.in_polygon(pt.x, pt.y, hs[i]):
				out.append({"kind": "walkable", "id": a["id"], "hole": i})
	for a in r.get("walkable", []):
		if Geo.in_polygon(pt.x, pt.y, a["polygon"]):
			out.append({"kind": "walkable", "id": a["id"], "hole": -1})
	return out

var _last_click := Vector2i(-1, -1)
var _cycle_to: Dictionary = {}     # what a click without a drag selects next, when several things overlap here

func _pick(pt: Vector2i) -> Dictionary:
	var all := _pick_all(pt)
	_cycle_to = {}
	if all.is_empty():
		return {}
	if pt == _last_click:
		for i in all.size():
			if all[i]["kind"] == sel.get("kind", "") and all[i]["id"] == sel.get("id", "") and all[i]["hole"] == sel.get("hole", -1):
				if all.size() > 1:
					_cycle_to = all[(i + 1) % all.size()]
				return all[i]
	return all[0]

func _vertex_at(screen: Vector2) -> int:
	if sel.is_empty():
		return -1
	var o := _selected_obj()
	if o.is_empty() or sel["kind"] in ["marker", "prop"]:
		return -1
	var poly: Array = _poly_of(sel["kind"], o, sel["hole"])
	for i in poly.size():
		if _to_screen(poly[i]).distance_to(screen) <= HANDLE:
			return i
	return -1

func _edge_at(screen: Vector2) -> int:
	var o := _selected_obj()
	if o.is_empty() or sel["kind"] in ["marker", "prop"]:
		return -1
	var poly: Array = _poly_of(sel["kind"], o, sel["hole"])
	for i in poly.size():
		var a := _to_screen(poly[i])
		var b := _to_screen(poly[(i + 1) % poly.size()])
		var cp := Geometry2D.get_closest_point_to_segment(screen, a, b)
		if cp.distance_to(screen) <= 4.0:
			return i
	return -1

# ------------------------------------------------------------------ input

func _gui_input(ev: InputEvent) -> void:
	if room_id == "":
		return
	if ev is InputEventMouseMotion:
		mouse_px = _to_room(ev.position)
		hovered.emit(mouse_px.x, mouse_px.y)
		if not drag.is_empty():
			_update_drag(mouse_px)
		queue_redraw()
	elif ev is InputEventMouseButton:
		grab_focus()
		if ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				_left_down(ev)
			else:
				_left_up()
		elif ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed:
			if not draw_pts.is_empty() or tool != "select":
				draw_pts = []
				set_tool("select")
			else:
				_test_walk(mouse_px)
	elif ev is InputEventKey and ev.pressed:
		match ev.keycode:
			KEY_ESCAPE:
				draw_pts = []
				drag = {}
				set_tool("select")
			KEY_ENTER, KEY_KP_ENTER:
				_finish_poly()
			KEY_BACKSPACE:
				if not draw_pts.is_empty():
					draw_pts.pop_back()
					queue_redraw()
			KEY_DELETE:
				delete_selection()

func delete_selection() -> void:
	if sel.is_empty():
		return
	if sel_vertex >= 0 and sel["kind"] != "marker":
		var o := _selected_obj()
		var poly: Array = _poly_of(sel["kind"], o, sel["hole"]).duplicate(true)
		if poly.size() > 3:
			poly.remove_at(sel_vertex)
			sel_vertex = -1
			Ops.set_poly(doc, room_id, sel["kind"], sel["id"], poly, sel["hole"])
		return
	if sel["kind"] == "walkable" and sel["hole"] >= 0:
		var id: String = sel["id"]
		var hi: int = sel["hole"]
		doc.tx("Delete hole", [doc.room_rel(room_id)], func():
			Ops.find(doc, room_id, "walkable", id)["holes"].remove_at(hi))
		sel = {}
		selection_changed.emit()
		return
	if sel["kind"] == "walkable" and _room().get("walkable", []).size() <= 1:
		return   # a room needs at least one walkable area
	Ops.delete_obj(doc, room_id, sel["kind"], sel["id"])
	sel = {}
	selection_changed.emit()

func _left_down(ev: InputEventMouseButton) -> void:
	var pt := _to_room(ev.position)
	if tool in POLY_TOOLS:
		if ev.double_click and draw_pts.size() >= 3:
			_finish_poly()
			return
		if draw_pts.size() >= 3 and _to_screen(draw_pts[0]).distance_to(ev.position) <= HANDLE:
			_finish_poly()
			return
		if draw_pts.is_empty() or draw_pts.back() != [pt.x, pt.y]:
			draw_pts.append([pt.x, pt.y])
		queue_redraw()
		return
	match tool:
		"prop":
			drag = {"mode": "newprop", "start": pt, "preview": [[pt.x, pt.y], [pt.x, pt.y]]}
		"marker":
			var id := Ops.add_marker(doc, room_id, [pt.x, pt.y], "Marker %d" % (_room().get("markers", []).size() + 1))
			sel = {"kind": "marker", "id": id, "hole": -1}
			created.emit("marker", id)
			set_tool("select")
			selection_changed.emit()
		"walkto":
			if sel.has("kind") and sel["kind"] in ["hotspot", "exit"]:
				Ops.set_obj_field(doc, room_id, sel["kind"], sel["id"], "walkTo", [pt.x, pt.y])
			set_tool("select")
		"select":
			var vi := _vertex_at(ev.position)
			if vi >= 0 and ev.shift_pressed == false:
				sel_vertex = vi
				var o := _selected_obj()
				drag = {"mode": "vertex", "idx": vi, "start": pt, "poly": _poly_of(sel["kind"], o, sel["hole"]).duplicate(true)}
				selection_changed.emit()
				return
			if not sel.is_empty() and ev.shift_pressed:
				var ei := _edge_at(ev.position)
				if ei >= 0:
					var poly: Array = _poly_of(sel["kind"], _selected_obj(), sel["hole"]).duplicate(true)
					poly.insert(ei + 1, [pt.x, pt.y])
					Ops.set_poly(doc, room_id, sel["kind"], sel["id"], poly, sel["hole"])
					return
			var hit := _pick(pt)
			var cycle := _cycle_to
			_last_click = pt
			sel = hit
			sel_vertex = -1
			if not hit.is_empty():
				var o2 := _selected_obj()
				if hit["kind"] == "marker":
					drag = {"mode": "marker", "start": pt, "at": o2["at"].duplicate(), "cycle": cycle}
				elif hit["kind"] == "prop":
					drag = {"mode": "prop", "start": pt, "at": o2["at"].duplicate(), "cycle": cycle}
				else:
					drag = {"mode": "move", "start": pt, "poly": _poly_of(hit["kind"], o2, hit["hole"]).duplicate(true), "orig": _poly_of(hit["kind"], o2, hit["hole"]).duplicate(true), "cycle": cycle}
			selection_changed.emit()
			queue_redraw()

func _update_drag(pt: Vector2i) -> void:
	var d: Vector2i = pt - drag["start"]
	match drag["mode"]:
		"vertex":
			var o := _selected_obj()
			var poly: Array = _poly_of(sel["kind"], o, sel["hole"]).duplicate(true)
			poly[drag["idx"]] = [pt.x, pt.y]
			drag["preview"] = poly
		"move":
			var out: Array = []
			for p in drag["orig"]:
				out.append([p[0] + d.x, p[1] + d.y])
			drag["preview"] = out
		"marker", "prop":
			drag["preview"] = [[drag["at"][0] + d.x, drag["at"][1] + d.y]]
		"newprop":
			drag["preview"] = [[drag["start"].x, drag["start"].y], [pt.x, pt.y]]

func _left_up() -> void:
	if drag.is_empty():
		return
	var prev: Array = drag.get("preview", [])
	var mode: String = drag["mode"]
	var cyc: Dictionary = drag.get("cycle", {})
	drag = {}
	if prev.is_empty() and not cyc.is_empty():
		sel = cyc
		selection_changed.emit()
		queue_redraw()
		return
	if mode == "newprop":
		var x0: int = mini(prev[0][0], prev[1][0])
		var y0: int = mini(prev[0][1], prev[1][1])
		var w: int = absi(prev[1][0] - prev[0][0])
		var h: int = absi(prev[1][1] - prev[0][1])
		set_tool("select")
		if w >= 2 and h >= 2:
			prop_drawn.emit([x0, y0, w, h])
		queue_redraw()
		return
	if prev.is_empty() or sel.is_empty():
		queue_redraw()
		return
	if mode == "marker":
		Ops.set_marker_at(doc, room_id, sel["id"], prev[0])
	elif mode == "prop":
		Ops.set_prop_at(doc, room_id, sel["id"], prev[0])
	else:
		Ops.set_poly(doc, room_id, sel["kind"], sel["id"], prev, sel["hole"])
		if mode == "move" and sel["kind"] == "walkable" and sel["hole"] < 0:
			pass
	queue_redraw()

func _finish_poly() -> void:
	if draw_pts.size() < 3 or not tool in POLY_TOOLS:
		return
	var poly := draw_pts.duplicate(true)
	draw_pts = []
	var kind := tool
	if kind == "hole":
		var wid := ""
		for a in _room().get("walkable", []):
			if Geo.in_polygon(poly[0][0], poly[0][1], a["polygon"]):
				wid = a["id"]
		if wid == "":
			wid = _room()["walkable"][0]["id"]
		Ops.add_hole(doc, room_id, wid, poly)
		sel = {"kind": "walkable", "id": wid, "hole": Ops.find(doc, room_id, "walkable", wid)["holes"].size() - 1}
		created.emit("hole", wid)
	else:
		var id := Ops.add_poly(doc, room_id, kind, poly)
		sel = {"kind": kind, "id": id, "hole": -1}
		created.emit(kind, id)
	set_tool("select")
	selection_changed.emit()

func _test_walk(pt: Vector2i) -> void:
	var r := _room()
	var areas: Array = r["walkable"]
	var from: Array = [pt.x, pt.y]
	var markers: Array = r.get("markers", [])
	if not markers.is_empty():
		from = markers[0]["at"]
	else:
		from = areas[0]["polygon"][0]
	test_path = Geo.find_path(areas, Geo.snap(areas, from), Geo.snap(areas, [pt.x, pt.y]))["path"]
	queue_redraw()

# ------------------------------------------------------------------ drawing

func _asset_color(id: String, fb: Color) -> Color:
	for a in doc.assets():
		if a["id"] == id and a.has("placeholder") and a["placeholder"].has("color"):
			return Color(a["placeholder"]["color"])
	return fb

func _bg_texture(id: String) -> Texture2D:
	if textures.has(id):
		return textures[id]
	for a in doc.assets():
		if a["id"] == id and a.has("file"):
			var p: String = doc.root + "/assets/" + a["file"]
			if FileAccess.file_exists(p):
				var img := Image.load_from_file(ProjectSettings.globalize_path(p))
				if img != null:
					textures[id] = ImageTexture.create_from_image(img)
					return textures[id]
	return null

func _pts(poly: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		out.append(_to_screen(p))
	return out

func _outline(poly: Array, col: Color, w: float = 1.5) -> void:
	var pts := _pts(poly)
	pts.append(pts[0])
	draw_polyline(pts, col, w)

func _draw() -> void:
	if room_id == "" or doc == null or _room().is_empty():
		return
	var r := _room()
	var size_px := Vector2(_width() * zoom, 200 * zoom)
	var tex := _bg_texture(r["background"])
	if tex != null:
		draw_texture_rect(tex, Rect2(Vector2.ZERO, size_px), false)
	else:
		draw_rect(Rect2(Vector2.ZERO, size_px), _asset_color(r["background"], Color(0.3, 0.3, 0.35)))
		draw_string(ThemeDB.fallback_font, Vector2(8, 22), doc.text(r["name"]) + "  (placeholder art)", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.5))
	var live := _live_polys()
	for a in r.get("walkable", []):
		var pa: Array = live.get("walkable/" + a["id"] + "/-1", a["polygon"])
		draw_colored_polygon(_pts(pa), Color(COL["walkable"], 0.22))
		_outline(pa, COL["walkable"], 1.0)
		var hs: Array = a.get("holes", [])
		for i in hs.size():
			var ph: Array = live.get("walkable/%s/%d" % [a["id"], i], hs[i])
			draw_colored_polygon(_pts(ph), Color(0.25, 0.1, 0.1, 0.8))
			_outline(ph, COL["hole"], 1.0)
	_draw_props(r)
	for kind in ["walkbehind", "region", "exit", "hotspot"]:
		for o in r.get(Ops.ARRAYS[kind], []):
			var po: Array = live.get("%s/%s/-1" % [kind, o["id"]], o["polygon"])
			draw_colored_polygon(_pts(po), Color(COL[kind], 0.2))
			_outline(po, COL[kind])
			var label: String = doc.text(o.get("name", "")) if o.has("name") else (o["id"] + (" ▾%d" % o["baseline"] if kind == "walkbehind" else ""))
			if show_labels:
				draw_string(ThemeDB.fallback_font, _to_screen(po[0]) + Vector2(3, 12), "%s: %s" % [kind, label], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.9))
			if o.has("walkTo"):
				var w := _to_screen(o["walkTo"])
				draw_circle(w, 4, Color(0.2, 1, 0.3))
				draw_line(w, _to_screen(po[0]), Color(0.2, 1, 0.3, 0.4), 1.0)
			if kind == "walkbehind":
				draw_line(Vector2(0, o["baseline"] * zoom), Vector2(size_px.x, o["baseline"] * zoom), Color(COL[kind], 0.5), 1.0)
	for m in r.get("markers", []):
		var at: Array = live.get("marker/%s/-1" % m["id"], [m["at"]])[0]
		var sp := _to_screen(at)
		draw_circle(sp, 5, COL["marker"])
		draw_circle(sp, 3, Color.BLACK)
		draw_string(ThemeDB.fallback_font, sp + Vector2(7, 4), m["id"], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	# selection emphasis and handles
	if not sel.is_empty() and not _selected_obj().is_empty():
		var o := _selected_obj()
		var key := "%s/%s/%d" % [sel["kind"], sel["id"], sel["hole"]]
		var poly: Array = live.get(key, _poly_of(sel["kind"], o, sel["hole"]))
		if sel["kind"] == "prop":
			var b := _prop_box_live(o)
			draw_rect(Rect2(Vector2(b[0], b[1]) * zoom, Vector2(b[2], b[3]) * zoom), Color.WHITE, false, 2.5)
		elif sel["kind"] != "marker":
			_outline(poly, Color.WHITE, 2.5)
			for i in poly.size():
				var hp := _to_screen(poly[i])
				draw_rect(Rect2(hp - Vector2(HANDLE / 2, HANDLE / 2), Vector2(HANDLE, HANDLE)), Color.RED if i == sel_vertex else Color.WHITE)
		else:
			draw_arc(_to_screen(poly[0]), 9, 0, TAU, 20, Color.WHITE, 2.0)
	# polygon in progress
	if not draw_pts.is_empty():
		var col: Color = COL.get(tool, Color.WHITE)
		var pts := _pts(draw_pts)
		pts.append(Vector2(mouse_px.x * zoom, mouse_px.y * zoom))
		draw_polyline(pts, col, 2.0)
		for p in draw_pts:
			draw_circle(_to_screen(p), 3, col)
	if drag.get("mode", "") == "newprop":
		var pv: Array = drag["preview"]
		var rc := Rect2(Vector2(mini(pv[0][0], pv[1][0]), mini(pv[0][1], pv[1][1])) * zoom, Vector2(absi(pv[1][0] - pv[0][0]), absi(pv[1][1] - pv[0][1])) * zoom)
		draw_rect(rc, Color(COL["prop"], 0.35))
		draw_rect(rc, COL["prop"], false, 2.0)
	if not test_path.is_empty():
		draw_polyline(_pts(test_path), Color(1, 1, 1), 2.0)
		for p in test_path:
			draw_circle(_to_screen(p), 3, Color(1, 1, 1))

func _live_polys() -> Dictionary:
	var out := {}
	if drag.is_empty() or not drag.has("preview") or sel.is_empty():
		return out
	if sel["kind"] != "prop":
		out["%s/%s/%d" % [sel["kind"], sel["id"], sel["hole"]]] = drag["preview"]
	return out

## Box of a prop, following a drag in progress.
func _prop_box_live(p: Dictionary) -> Array:
	var b := Ops.prop_box(doc, p)
	if drag.get("mode", "") == "prop" and drag.has("preview") and sel.get("id", "") == p["id"]:
		b[0] = drag["preview"][0][0] - b[2] / 2
		b[1] = drag["preview"][0][1] - b[3]
	return b

func _draw_props(r: Dictionary) -> void:
	for p in r.get("props", []):
		var b := _prop_box_live(p)
		var a := Ops.prop_asset(doc, p)
		var hidden: bool = p.get("visible", true) == false
		var col := _asset_color(a.get("id", ""), Color.GRAY)
		var rc := Rect2(Vector2(b[0], b[1]) * zoom, Vector2(b[2], b[3]) * zoom)
		draw_rect(rc, Color(col, 0.35 if hidden else 1.0))
		if hidden:
			draw_rect(rc, Color(1, 1, 1, 0.5), false, 1.0)
		var label: String = a.get("placeholder", {}).get("label", "")
		if label != "" and show_labels:
			draw_string(ThemeDB.fallback_font, rc.position + Vector2(2, 11), label + (" (hidden)" if hidden else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0, 0, 0, 0.8))
