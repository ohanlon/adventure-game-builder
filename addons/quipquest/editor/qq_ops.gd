extends RefCounted
## High-level, undoable edit operations. The UI and the headless tests call exactly these.
## Authors never type ids: ids are generated from display names (D-08).

const Doc := preload("qq_doc.gd")

const ARRAYS := {"hotspot": "hotspots", "exit": "exits", "walkable": "walkable", "walkbehind": "walkbehinds",
	"region": "regions", "marker": "markers", "prop": "props"}
const COLORS := ["#8aa6c1", "#a98a6b", "#c9c27a", "#5b5b6e", "#7fb069", "#b5838d", "#6d9dc5", "#e9c46a"]

static func _ids(arr: Array) -> Array:
	var out: Array = []
	for o in arr:
		out.append(o["id"])
	return out

static func _asset(doc: Doc, id: String, kind: String, w: int, h: int, color: String, label: String) -> void:
	var f: Dictionary = doc.files["assets.json"]
	for a in f["assets"]:
		if a["id"] == id:
			return
	var a := {"id": id, "kind": kind}
	if w > 0:
		a["width"] = w
		a["height"] = h
	a["placeholder"] = {"color": color, "label": label}
	f["assets"].append(a)

# ------------------------------------------------------------------ rooms

static func new_room(doc: Doc, name: String) -> String:
	var id := Doc.unique(Doc.slug(name), doc.room_ids())
	doc.tx("New room " + name, [doc.room_rel(id), "assets.json"], func():
		var bg := "bg_" + id
		_asset(doc, bg, "image", 320, 200, COLORS[doc.room_ids().size() % COLORS.size()], name)
		var key := doc.put_text("", name, "room.%s.name" % id)
		doc.files[doc.room_rel(id)] = {
			"formatVersion": Doc.FV, "id": id, "name": key, "background": bg,
			"walkable": [{"id": "floor", "polygon": [[20, 125], [300, 125], [300, 190], [20, 190]]}],
			"scaling": [[120, 70], [190, 110]],
		})
	return id

static func delete_room(doc: Doc, id: String) -> void:
	doc.tx("Delete room " + id, [doc.room_rel(id)], func():
		doc.files.erase(doc.room_rel(id)))

static func set_room_field(doc: Doc, room: String, field: String, value: Variant) -> void:
	doc.tx("Edit room " + field, [doc.room_rel(room)], func():
		if value == null or (typeof(value) == TYPE_STRING and value == ""):
			doc.files[doc.room_rel(room)].erase(field)
		else:
			doc.files[doc.room_rel(room)][field] = value)

# ------------------------------------------------------------------ room objects

static func find(doc: Doc, room: String, kind: String, id: String) -> Dictionary:
	for o in doc.room(room).get(ARRAYS[kind], []):
		if o["id"] == id:
			return o
	return {}

## kind: hotspot|exit|walkable|walkbehind|region. Returns the new id.
static func add_poly(doc: Doc, room: String, kind: String, poly: Array, name: String = "") -> String:
	var arr_name: String = ARRAYS[kind]
	var rel := doc.room_rel(room)
	var result := [""]
	doc.tx("Add " + kind, [rel], func():
		var r: Dictionary = doc.files[rel]
		if not r.has(arr_name):
			r[arr_name] = []
		var defaults := {"hotspot": "Hotspot", "exit": "Exit", "walkable": "Area", "walkbehind": "Behind", "region": "Region"}
		var base: String = name if name != "" else defaults[kind]
		var id := Doc.unique(Doc.slug(base), _ids(r[arr_name]))
		result[0] = id
		var o := {"id": id}
		match kind:
			"hotspot", "exit":
				o["name"] = doc.put_text("", name if name != "" else id.capitalize(), "room.%s.%s.%s.name" % [room, kind, id])
				o["polygon"] = poly
				if kind == "exit":
					var others: Array = doc.room_ids()
					others.erase(room)
					o["toRoom"] = others[0] if not others.is_empty() else room
			"walkbehind":
				o["polygon"] = poly
				var maxy := 0
				for p in poly:
					maxy = maxi(maxy, p[1])
				o["baseline"] = maxy
			_:
				o["polygon"] = poly
		r[arr_name].append(o))
	return result[0]

static func add_hole(doc: Doc, room: String, walkable_id: String, poly: Array) -> void:
	doc.tx("Add hole", [doc.room_rel(room)], func():
		var o := find(doc, room, "walkable", walkable_id)
		if not o.has("holes"):
			o["holes"] = []
		o["holes"].append(poly))

static func add_marker(doc: Doc, room: String, at: Array, name: String = "") -> String:
	var rel := doc.room_rel(room)
	var result := [""]
	doc.tx("Add marker", [rel], func():
		var r: Dictionary = doc.files[rel]
		if not r.has("markers"):
			r["markers"] = []
		var id := Doc.unique(Doc.slug(name if name != "" else "marker"), _ids(r["markers"]))
		result[0] = id
		r["markers"].append({"id": id, "at": at, "dir": "s"}))
	return result[0]

static func set_poly(doc: Doc, room: String, kind: String, id: String, poly: Array, hole_index: int = -1) -> void:
	doc.tx("Move " + kind, [doc.room_rel(room)], func():
		var o := find(doc, room, kind, id)
		if o.is_empty():
			return
		if hole_index >= 0:
			o["holes"][hole_index] = poly
		else:
			o["polygon"] = poly)

static func set_marker_at(doc: Doc, room: String, id: String, at: Array) -> void:
	doc.tx("Move marker", [doc.room_rel(room)], func():
		find(doc, room, "marker", id)["at"] = at)

static func delete_obj(doc: Doc, room: String, kind: String, id: String) -> void:
	doc.tx("Delete " + kind, [doc.room_rel(room)], func():
		var arr: Array = doc.files[doc.room_rel(room)].get(ARRAYS[kind], [])
		for i in arr.size():
			if arr[i]["id"] == id:
				arr.remove_at(i)
				break)

## Generic field edit on a room object; value null erases the key.
static func set_obj_field(doc: Doc, room: String, kind: String, id: String, field: String, value: Variant) -> void:
	doc.tx("Edit " + kind + " " + field, [doc.room_rel(room)], func():
		var o := find(doc, room, kind, id)
		if o.is_empty():
			return
		if value == null:
			o.erase(field)
		else:
			o[field] = value)

## Edit a text-key field of a room object ("name") or response map entry (field "responses.look").
static func set_obj_text(doc: Doc, room: String, kind: String, id: String, field: String, value: String) -> void:
	doc.tx("Edit text", [doc.room_rel(room)], func():
		var o := find(doc, room, kind, id)
		if o.is_empty():
			return
		if field.begins_with("responses."):
			var verb := field.get_slice(".", 1)
			if not o.has("responses"):
				o["responses"] = {}
			if value == "":
				o["responses"].erase(verb)
				if o["responses"].is_empty():
					o.erase("responses")
				return
			o["responses"][verb] = doc.put_text(o["responses"].get(verb, ""), value, "room.%s.%s.%s.%s" % [room, kind, id, verb])
		else:
			o[field] = doc.put_text(o.get(field, ""), value, "room.%s.%s.%s.%s" % [room, kind, id, field]))

# ------------------------------------------------------------------ props (the coloured shapes you see)

const PROP_COLORS := ["#a0713b", "#9ad0f0", "#f4f0d0", "#ffd700", "#6b3f1d", "#b5838d", "#7fb069", "#e9c46a"]

static func _find_asset(doc: Doc, id: String) -> Dictionary:
	for a in doc.assets():
		if a["id"] == id:
			return a
	return {}

static func state_asset(doc: Doc, p: Dictionary, state: String) -> Dictionary:
	return _find_asset(doc, p["states"].get(state, {}).get("asset", ""))

## The asset a prop currently shows (its current state's picture).
static func prop_asset(doc: Doc, p: Dictionary) -> Dictionary:
	var st: Dictionary = p["states"].get(p["state"], {})
	return _find_asset(doc, st.get("asset", ""))

## [x, y, w, h] in room pixels; `at` is the bottom-centre.
static func prop_box(doc: Doc, p: Dictionary) -> Array:
	var a := prop_asset(doc, p)
	var w: int = a.get("width", 16)
	var h: int = a.get("height", 16)
	return [p["at"][0] - w / 2, p["at"][1] - h, w, h]

## Adds a prop covering rect [x, y, w, h] with its own coloured placeholder picture. Returns the prop id.
static func add_prop(doc: Doc, room: String, rect: Array, name: String = "") -> String:
	var rel := doc.room_rel(room)
	var result := [""]
	doc.tx("Add prop", [rel, "assets.json"], func():
		var r: Dictionary = doc.files[rel]
		if not r.has("props"):
			r["props"] = []
		var base: String = name if name != "" else "Prop %d" % (r["props"].size() + 1)
		var id := Doc.unique(Doc.slug(base), _ids(r["props"]))
		var asset_id := Doc.unique(id, _ids(doc.files["assets.json"]["assets"]))
		_asset(doc, asset_id, "image", maxi(rect[2], 1), maxi(rect[3], 1), PROP_COLORS[r["props"].size() % PROP_COLORS.size()], base)
		r["props"].append({"id": id, "at": [rect[0] + rect[2] / 2, rect[1] + rect[3]], "state": "default",
			"states": {"default": {"asset": asset_id}}})
		result[0] = id)
	return result[0]

static func set_prop_at(doc: Doc, room: String, id: String, at: Array) -> void:
	doc.tx("Move prop", [doc.room_rel(room)], func():
		find(doc, room, "prop", id)["at"] = at)

## Resizes every state's picture of the prop together, so states never jump around.
static func set_prop_size(doc: Doc, room: String, id: String, w: int, h: int) -> void:
	doc.tx("Resize prop", [doc.room_rel(room), "assets.json"], func():
		var p := find(doc, room, "prop", id)
		for st in p["states"]:
			var a := _find_asset(doc, p["states"][st]["asset"])
			a["width"] = maxi(w, 1)
			a["height"] = maxi(h, 1))

## field: "color" or "label", on the picture of one state.
static func set_prop_look(doc: Doc, room: String, id: String, state: String, field: String, value: String) -> void:
	doc.tx("Edit prop " + field, ["assets.json"], func():
		var a := _find_asset(doc, find(doc, room, "prop", id)["states"][state]["asset"])
		if not a.has("placeholder"):
			a["placeholder"] = {}
		a["placeholder"][field] = value)

## Adds another look for the prop (e.g. "open"), copying the size of the current one.
static func add_prop_state(doc: Doc, room: String, id: String, state_name: String) -> String:
	var rel := doc.room_rel(room)
	var result := [""]
	doc.tx("Add prop state", [rel, "assets.json"], func():
		var p := find(doc, room, "prop", id)
		var sid := Doc.unique(Doc.slug(state_name), p["states"].keys())
		var cur := _find_asset(doc, p["states"][p["state"]]["asset"])
		var asset_id := Doc.unique("%s_%s" % [id, sid], _ids(doc.files["assets.json"]["assets"]))
		_asset(doc, asset_id, "image", cur.get("width", 16), cur.get("height", 16),
			PROP_COLORS[(p["states"].size() + 1) % PROP_COLORS.size()], state_name)
		p["states"][sid] = {"asset": asset_id}
		result[0] = sid)
	return result[0]

# ------------------------------------------------------------------ rules (room, global)

## Creates an empty rule in the array at `rules_path` of file `rel`; returns the new id.
static func new_rule(doc: Doc, rel: String, get_arr: Callable, event: Dictionary, label: String) -> String:
	var result := [""]
	doc.tx("New rule", [rel], func():
		var arr: Array = get_arr.call()
		var all_ids: Array = []
		for r in doc.files:
			_collect_rule_ids(doc.files[r], all_ids)
		var id := Doc.unique(Doc.slug(label), all_ids)
		result[0] = id
		arr.append({"id": id, "on": event, "do": []}))
	return result[0]

static func _collect_rule_ids(v: Variant, out: Array) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		if v.has("on") and v.has("do") and v.has("id"):
			out.append(v["id"])
		for k in v:
			_collect_rule_ids(v[k], out)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_collect_rule_ids(e, out)

# ------------------------------------------------------------------ cast and content

static func new_item(doc: Doc, name: String, look: String = "") -> String:
	var id := Doc.unique(Doc.slug(name), doc.ids_in("items"))
	doc.tx("New item " + name, ["items/%s.item.json" % id, "assets.json"], func():
		_asset(doc, "icon_" + id, "image", 24, 24, "#e0e0e0", name)
		var d := {"formatVersion": Doc.FV, "id": id, "name": doc.put_text("", name, "item.%s.name" % id), "icon": "icon_" + id}
		if look != "":
			d["responses"] = {"look": doc.put_text("", look, "item.%s.look" % id)}
		doc.files["items/%s.item.json" % id] = d)
	return id

static func new_char(doc: Doc, name: String, player: bool = false) -> String:
	var id := Doc.unique(Doc.slug(name), doc.ids_in("characters"))
	doc.tx("New character " + name, ["characters/%s.character.json" % id, "assets.json"], func():
		_asset(doc, id + "_sprite", "spritesheet", 24, 40, COLORS[doc.ids_in("characters").size() % COLORS.size()], name)
		var d := {"formatVersion": Doc.FV, "id": id, "name": doc.put_text("", name, "char.%s.name" % id)}
		if player:
			d["isPlayer"] = true
		d["speechColor"] = "#ffffff"
		d["height"] = 40
		d["walkSpeed"] = 60
		d["polygonHalfWidth"] = 10
		doc.files["characters/%s.character.json" % id] = d)
	return id

static func new_dialogue(doc: Doc, name: String) -> String:
	var id := Doc.unique(Doc.slug(name), doc.ids_in("dialogues"))
	doc.tx("New dialogue " + name, ["dialogues/%s.dialogue.json" % id], func():
		doc.files["dialogues/%s.dialogue.json" % id] = {"formatVersion": Doc.FV, "id": id, "start": "start",
			"nodes": [{"id": "start", "do": [], "options": []}]})
	return id

static func new_var(doc: Doc, name: String, type: String, initial: Variant) -> String:
	var id := Doc.unique(Doc.slug(name), _ids(doc.variables()))
	doc.tx("New variable " + name, ["variables.json"], func():
		doc.files["variables.json"]["variables"].append({"id": id, "type": type, "initial": initial}))
	return id

static func new_award(doc: Doc, text: String, points: int) -> String:
	var id := Doc.unique(Doc.slug(text), _ids(doc.awards()))
	doc.tx("New award", ["score.json"], func():
		doc.files["score.json"]["awards"].append({"id": id, "points": points, "text": doc.put_text("", text, "award.%s" % id)}))
	return id

static func sync_score_max(doc: Doc) -> void:
	doc.tx("Set score maximum", ["score.json"], func():
		var t := 0
		for a in doc.awards():
			t += a["points"]
		doc.files["score.json"]["max"] = t)

static func new_ending(doc: Doc, title: String, kind: String, body: String) -> String:
	var id := Doc.unique(Doc.slug(title), _ids(doc.endings()))
	doc.tx("New ending", ["endings.json"], func():
		var e := {"id": id, "kind": kind, "title": doc.put_text("", title, "ending.%s.title" % id), "text": doc.put_text("", body, "ending.%s.text" % id)}
		if kind != "win":
			e["retry"] = true
		doc.files["endings.json"]["endings"].append(e))
	return id

static func new_asset(doc: Doc, id_name: String, kind: String) -> String:
	var id := Doc.unique(Doc.slug(id_name), _ids(doc.assets()))
	doc.tx("New asset", ["assets.json"], func():
		_asset(doc, id, kind, 320 if kind == "image" else 0, 200 if kind == "image" else 0, "#888888", id_name))
	return id

## Creates a new, empty project folder structure in memory (caller opens/saves it).
static func blank_project(doc: Doc, title: String, game_id: String) -> void:
	doc.files.clear()
	doc.dirty.clear()
	doc.undo_stack.clear()
	doc.redo_stack.clear()
	doc.files["game.json"] = {
		"formatVersion": Doc.FV, "id": game_id, "title": "game.title", "gameVersion": "0.1.0", "defaultLanguage": "en", "languages": ["en"],
		"resolution": {"width": 320, "height": 200}, "startRoom": "", "player": "", "seed": 1,
		"verbs": [
			{"id": "walk", "name": "verb.walk", "walkFirst": false}, {"id": "look", "name": "verb.look", "walkFirst": false},
			{"id": "use", "name": "verb.use", "needsSecond": true}, {"id": "talk", "name": "verb.talk"},
			{"id": "take", "name": "verb.take"}, {"id": "inventory", "name": "verb.inventory", "walkFirst": false}],
		"fallbacks": {"look": ["fb.look.1"], "use": ["fb.use.1"], "take": ["fb.take.1"], "talk": ["fb.talk.1"], "use_with": ["fb.usewith.1"]},
		"ui": {"textMaxWidth": 200, "textMargin": 4, "textTicksPerChar": 2, "textMinTicks": 45, "iconBar": "top", "iconBarHeight": 24, "iconCellWidth": 32, "inventoryColumns": 4, "inventoryCell": 32}}
	doc.files["variables.json"] = {"formatVersion": Doc.FV, "variables": []}
	doc.files["score.json"] = {"formatVersion": Doc.FV, "max": 0, "awards": []}
	doc.files["endings.json"] = {"formatVersion": Doc.FV, "endings": []}
	doc.files["assets.json"] = {"formatVersion": Doc.FV, "assets": []}
	doc.files["text/en.json"] = {"formatVersion": Doc.FV, "language": "en", "strings": {
		"game.title": title, "verb.walk": "Walk", "verb.look": "Look", "verb.use": "Use", "verb.talk": "Talk", "verb.take": "Take",
		"verb.inventory": "Items", "fb.look.1": "Nothing special.", "fb.use.1": "That doesn't work.", "fb.take.1": "You can't take that.",
		"fb.talk.1": "No answer.", "fb.usewith.1": "Those don't go together."}}
	for f in doc.files:
		doc.dirty[f] = true
