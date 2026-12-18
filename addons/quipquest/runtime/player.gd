extends Node2D
## Godot adapter: draws what the core says and feeds it raw input. It decides nothing about
## game logic (spec section 1). Placeholder art is used wherever an asset file is missing.
##
## Keys: F1 debug overlay | F5 save | F9 load | Space skip text | R retry (when dead) | Esc quit
## Run another game:  godot --path . -- --game=res://samples/mini

const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")
const Geo := preload("res://addons/quipquest/core/qq_geo.gd")
const Txt := preload("res://addons/quipquest/core/qq_text.gd")
const J := preload("res://addons/quipquest/core/qq_json.gd")

const TICK := 1.0 / 30.0
const SAVE_PATH := "user://quipquest_save1.json"

var prj: RefCounted
var core: RefCounted
var acc := 0.0
var font: Font
var debug := false
var shot_path := ""
var scenario_path := ""
var frames := 0
var script_inputs: Array = []     # optional scripted inputs from --demo (used for screenshots)

# text currently on screen
var text_box: Dictionary = {}     # {lines, rect, who, until}
var options: Array = []           # [{id,key}]
var msg := ""                     # transient status message
var typing := false               # text parser line being typed (games with ui.parser = true; Enter to start)
var typed := ""
var textures := {}                # asset id -> Texture2D (loaded from file when present)

func _ready() -> void:
	font = ThemeDB.fallback_font
	var game_path: String = ProjectSettings.get_setting("quipquest/game_path", "res://samples/thistlewick")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--game="):
			game_path = a.substr(7)
		elif a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--scenario="):
			scenario_path = a.substr(11)
	prj = Project.new()
	if not prj.load_project(game_path):
		push_error("Cannot load game: " + str(prj.errors))
		get_tree().quit(1)
		return
	for w in prj.warnings:
		print(w)
	core = Core.new()
	var scenario: Dictionary = {}
	if scenario_path != "" and FileAccess.file_exists(scenario_path):
		scenario = J.parse(FileAccess.get_file_as_string(scenario_path))
	core.start(prj, scenario)
	_load_textures(game_path)
	DisplayServer.window_set_title(prj.text_of("en", prj.game["title"]))

func _load_textures(root: String) -> void:
	for id in prj.assets:
		var a: Dictionary = prj.assets[id]
		if a.has("file") and a["kind"] in ["image", "spritesheet"]:
			var p: String = root + "/assets/" + a["file"]
			if FileAccess.file_exists(p):
				var img := Image.load_from_file(ProjectSettings.globalize_path(p))
				if img != null:
					textures[id] = ImageTexture.create_from_image(img)

func _process(delta: float) -> void:
	if core == null:
		return
	acc += delta
	var guard := 0
	while acc >= TICK and guard < 10:
		acc -= TICK
		guard += 1
		core.advance(1)
		_consume_outputs()
	queue_redraw()
	frames += 1
	if shot_path != "" and frames == 90:
		get_viewport().get_texture().get_image().save_png(shot_path)
		get_tree().quit()

func _consume_outputs() -> void:
	for o in core.take_outputs():
		match o["ev"]:
			"say", "narrate":
				text_box = {"lines": o["lines"], "rect": o["rect"], "who": o["who"], "until": o["tick"] + o["ticks"]}
			"dialogue.options":
				options = o["options"]
			"dialogue.chosen", "dialogue.end", "restore":
				options = []
				text_box = {}
			"input":
				if o.get("kind") == "skip":
					text_box = {}
			"ending":
				text_box = {}
				options = []
			"error":
				msg = "ERROR " + str(o.get("code"))
	if not text_box.is_empty() and core.tick >= text_box["until"]:
		text_box = {}

# ------------------------------------------------------------------ input

func _unhandled_input(ev: InputEvent) -> void:
	if core == null:
		return
	if ev is InputEventMouseButton and ev.pressed:
		var p: Vector2 = get_global_mouse_position()
		var x := int(p.x)
		var y := int(p.y)
		if not options.is_empty() and ev.button_index == MOUSE_BUTTON_LEFT:
			var idx := (y - (200 - options.size() * 10 - 2)) / 10
			if idx >= 0 and idx < options.size():
				core.input({"kind": "chooseOption", "index": idx})
			return
		if not text_box.is_empty() and ev.button_index == MOUSE_BUTTON_LEFT:
			core.input({"kind": "skip"})
			return
		if core.s["ending"] != "":
			return
		core.input({"kind": "pointer", "x": x, "y": y, "button": "left" if ev.button_index == MOUSE_BUTTON_LEFT else "right"})
	elif typing and ev is InputEventKey and ev.pressed:
		match ev.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				if typed.strip_edges() != "":
					core.input({"kind": "type", "text": typed})
				typing = false
				typed = ""
			KEY_ESCAPE:
				typing = false
				typed = ""
			KEY_BACKSPACE:
				typed = typed.substr(0, typed.length() - 1)
			_:
				if ev.unicode >= 32 and typed.length() < 40:
					typed += char(ev.unicode)
		queue_redraw()
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				if prj.game.get("ui", {}).get("parser", false) and options.is_empty() and core.s["ending"] == "":
					typing = true
			KEY_F1:
				debug = not debug
			KEY_SPACE:
				core.input({"kind": "skip"})
			KEY_R:
				core.input({"kind": "retry"})
			KEY_F5:
				core.input({"kind": "save", "slot": 1})
				core.advance(1)
				_consume_outputs()
				var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
				if f != null:
					f.store_string(J.canon(core.to_save("quicksave")))
					msg = "Saved"
			KEY_F9:
				if FileAccess.file_exists(SAVE_PATH):
					core.load_save(J.parse(FileAccess.get_file_as_string(SAVE_PATH)))
					text_box = {}
					options = []
					msg = "Restored"
			KEY_ESCAPE:
				get_tree().quit()

# ------------------------------------------------------------------ drawing

func _asset_color(id: String, fallback: Color) -> Color:
	var a: Dictionary = prj.assets.get(id, {})
	var c: String = a.get("placeholder", {}).get("color", "")
	return Color(c) if c != "" else fallback

func _asset_label(id: String) -> String:
	return prj.assets.get(id, {}).get("placeholder", {}).get("label", id)

func _txt(pos: Vector2, s: String, col: Color = Color.WHITE, size: int = 8) -> void:
	draw_string_outline(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color.BLACK)
	draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _draw() -> void:
	if core == null:
		return
	var s: Dictionary = core.s
	if s["ending"] != "":
		_draw_ending(prj.endings[s["ending"]])
		return
	var room: String = s["room"]
	if room == "":
		return
	if typing:
		_txt(Vector2(4, 197), "> " + typed + ("_" if (frames / 15) % 2 == 0 else " "), Color(1, 1, 0.6))
	var r: Dictionary = prj.rooms[room]
	var scroll: int = s["scroll"]
	draw_set_transform(Vector2(-scroll, 0))
	var bg: String = r["background"]
	var bgw: int = prj.assets.get(bg, {}).get("width", 320)
	if textures.has(bg):
		draw_texture(textures[bg], Vector2.ZERO)
	else:
		draw_rect(Rect2(0, 0, maxi(bgw, r.get("width", 320)), 200), _asset_color(bg, Color(0.3, 0.3, 0.3)))
		_txt(Vector2(8, 50), _asset_label(bg) + "  (placeholder)", Color(1, 1, 1, 0.6))
		draw_polyline(_poly_pts(r["walkable"][0]["polygon"], true), Color(1, 1, 1, 0.12), 1.0)
	# drawables sorted by baseline (spec 11.6)
	var items: Array = []
	for p in r.get("props", []):
		var ps: Dictionary = core._prop_state(room, p)
		if ps["visible"]:
			items.append([p.get("baseline", p["at"][1]), 1, "prop", p])
	for wb in r.get("walkbehinds", []):
		items.append([wb["baseline"], 2, "wb", wb])
	for cid in prj.chars:
		var cs: Dictionary = s["chars"][cid]
		if cs["room"] == room and cs["visible"]:
			items.append([cs["at"][1], 0, "char", cid])
	items.sort_custom(func(a, b):
		if a[0] != b[0]: return a[0] < b[0]
		return a[1] < b[1])
	for it in items:
		match it[2]:
			"prop":
				var p: Dictionary = it[3]
				var st: String = core._prop_state(room, p)["state"]
				var asset: String = p["states"][st]["asset"]
				var a: Dictionary = prj.assets.get(asset, {})
				var w: int = a.get("width", 16)
				var h: int = a.get("height", 16)
				var rc := Rect2(p["at"][0] - w / 2, p["at"][1] - h, w, h)
				if textures.has(asset):
					draw_texture_rect(textures[asset], rc, false)
				else:
					draw_rect(rc, _asset_color(asset, Color.GRAY))
					_txt(rc.position + Vector2(1, 8), _asset_label(asset), Color.WHITE, 6)
			"wb":
				# placeholder overlay: re-paint the polygon in the background colour
				draw_colored_polygon(_poly_pts(it[3]["polygon"], false), _asset_color(bg, Color.GRAY).darkened(0.25))
			"char":
				var cid: String = it[3]
				var cs: Dictionary = s["chars"][cid]
				var cd: Dictionary = prj.chars[cid]
				var pct := Geo.scale_pct(r.get("scaling", []), cs["at"][1])
				var h := Geo.scaled(cd.get("height", 32), pct)
				var w := Geo.scaled(cd.get("polygonHalfWidth", 8) * 2, pct)
				var rc := Rect2(cs["at"][0] - w / 2, cs["at"][1] - h, w, h)
				var tex_id: String = cid + "_sprite"
				draw_rect(rc, _asset_color(tex_id, Color.WHITE))
				_txt(rc.position + Vector2(0, -2), prj.text_of("en", cd["name"]).get_slice(" ", 0), Color(1, 1, 1, 0.9), 6)
	if debug:
		_draw_debug(r)
	draw_set_transform(Vector2.ZERO)
	_draw_ui()

func _poly_pts(poly: Array, close: bool) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in poly:
		pts.append(Vector2(p[0], p[1]))
	if close:
		pts.append(Vector2(poly[0][0], poly[0][1]))
	return pts

func _draw_debug(r: Dictionary) -> void:
	for a in r["walkable"]:
		draw_polyline(_poly_pts(a["polygon"], true), Color(0.3, 0.6, 1), 1.0)
		for h in a.get("holes", []):
			draw_polyline(_poly_pts(h, true), Color(1, 0.3, 0.3), 1.0)
	for h in r.get("hotspots", []):
		draw_polyline(_poly_pts(h["polygon"], true), Color(1, 1, 0.2) if core._hs_enabled(core.s["room"], h) else Color(0.5, 0.5, 0.2), 1.0)
	for e in r.get("exits", []):
		draw_polyline(_poly_pts(e["polygon"], true), Color(0.2, 1, 0.3), 1.0)
	for g in r.get("regions", []):
		draw_polyline(_poly_pts(g["polygon"], true), Color(1, 0.6, 0.1), 1.0)

func _draw_ui() -> void:
	var ui: Dictionary = prj.game.get("ui", {})
	var bar_h: int = ui.get("iconBarHeight", 24)
	var cell_w: int = ui.get("iconCellWidth", 32)
	draw_rect(Rect2(0, 0, 320, bar_h), Color(0.08, 0.08, 0.15, 0.92))
	var i := 0
	for v in prj.verbs:
		var sel: bool = v["id"] == core.sel_verb
		draw_rect(Rect2(i * cell_w + 1, 2, cell_w - 2, bar_h - 4), Color(0.9, 0.7, 0.2) if sel else Color(0.25, 0.25, 0.4))
		_txt(Vector2(i * cell_w + 3, 15), prj.text_of("en", v["name"]), Color.BLACK if sel else Color.WHITE, 8)
		i += 1
	_txt(Vector2(prj.verbs.size() * cell_w + 6, 15), "Score: %d of %d" % [core.score(), prj.score_max], Color(1, 0.9, 0.4), 8)
	# inventory panel
	if core.inv_open:
		var cols: int = ui.get("inventoryColumns", 4)
		var cell: int = ui.get("inventoryCell", 32)
		var n: int = core.s["inventory"].size()
		draw_rect(Rect2(0, bar_h, cols * cell, maxi(1, (n + cols - 1) / cols) * cell), Color(0.1, 0.1, 0.2, 0.92))
		for k in n:
			var item: String = core.s["inventory"][k]
			var ic: String = prj.items[item]["icon"]
			var rc := Rect2((k % cols) * cell + 4, bar_h + (k / cols) * cell + 4, cell - 8, cell - 8)
			draw_rect(rc, _asset_color(ic, Color.GRAY))
			_txt(rc.position + Vector2(0, 8), item.substr(0, 5), Color.BLACK, 6)
	# status line: verb, selected item, hover target
	var m: Vector2 = get_global_mouse_position()
	var status: String = prj.text_of("en", core._verb_def(core.sel_verb).get("name", ""))
	if core.sel_item != "":
		status += " " + prj.text_of("en", prj.items[core.sel_item]["name"]) + " on"
	var hov := _hover_name(int(m.x), int(m.y))
	if hov != "":
		status += " " + hov
	_txt(Vector2(4, 197), status, Color.WHITE, 8)
	# speech / narration
	if not text_box.is_empty():
		var rc: Array = text_box["rect"]
		var col := Color(1, 1, 0.6)
		if text_box["who"] != "narrator":
			col = Color(prj.chars[text_box["who"]].get("speechColor", "#ffffff"))
		else:
			draw_rect(Rect2(rc[0] - 3, rc[1] - 2, rc[2] + 6, rc[3] + 4), Color(0, 0, 0, 0.75))
		var ly := 0
		for line in text_box["lines"]:
			_txt(Vector2(rc[0], rc[1] + 7 + ly * 9), line, col, 8)
			ly += 1
	# dialogue options
	if not options.is_empty():
		var top := 200 - options.size() * 10 - 2
		draw_rect(Rect2(0, top - 1, 320, options.size() * 10 + 3), Color(0, 0, 0, 0.8))
		var k := 0
		for o in options:
			_txt(Vector2(4, top + 8 + k * 10), "%d. %s" % [k + 1, core.text(o["key"])], Color(0.7, 0.9, 1), 8)
			k += 1
	if msg != "":
		_txt(Vector2(200, 197), msg, Color(0.6, 1, 0.6), 8)

func _hover_name(x: int, y: int) -> String:
	if y < 24 or core.s["room"] == "":
		return ""
	var room: String = core.s["room"]
	var rx: int = x + core.s["scroll"]
	for h in prj.rooms[room].get("hotspots", []):
		if core._hs_enabled(room, h) and Geo.in_polygon(rx, y, h["polygon"]):
			return prj.text_of("en", h["name"])
	for e in prj.rooms[room].get("exits", []):
		if core._ex_enabled(room, e) and Geo.in_polygon(rx, y, e["polygon"]):
			return prj.text_of("en", e["name"])
	return ""

func _draw_ending(e: Dictionary) -> void:
	var img: String = e.get("image", "")
	draw_rect(Rect2(0, 0, 320, 200), _asset_color(img, Color(0.1, 0.1, 0.1)))
	_txt(Vector2(100, 40), core.text(e["title"]), Color(1, 1, 0.5), 12)
	var ly := 0
	for line in Txt.wrap(core.text(e["text"]), 240):
		_txt(Vector2(40, 70 + ly * 10), line, Color.WHITE, 8)
		ly += 1
	var hint := "Press R to try again" if e.get("retry", true) else "Thanks for playing"
	_txt(Vector2(100, 170), hint + "   (Esc quits)", Color(0.8, 0.8, 0.8), 8)
	if e["kind"] == "win":
		_txt(Vector2(100, 150), "Final score: %d of %d" % [core.score(), prj.score_max], Color(1, 0.9, 0.4), 8)
