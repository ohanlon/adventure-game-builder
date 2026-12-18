extends RefCounted
## The editor's document model: every project file as parsed JSON, plus undo/redo.
## All edits go through tx(), which snapshots the files it touches. Nothing else mutates `files`.

const J := preload("res://addons/quipquest/core/qq_json.gd")
const Canon := preload("qq_canon.gd")

signal changed

const FV := "1.0.0"
const TOP_FILES := ["game.json", "variables.json", "score.json", "endings.json", "assets.json"]
const DIRS := {"rooms": ".room.json", "characters": ".character.json", "items": ".item.json",
	"dialogues": ".dialogue.json", "rules": ".rules.json", "text": ".json", "scenarios": ".scenario.json"}

var root := ""
var files: Dictionary = {}        # relpath -> Dictionary
var dirty: Dictionary = {}        # relpath -> true
var undo_stack: Array = []        # entries {label, before:{rel:copy|null}, after:{...}|null}
var redo_stack: Array = []
var lang := "en"

# ------------------------------------------------------------------ load / save

func open(path: String) -> bool:
	root = path.trim_suffix("/")
	files.clear()
	dirty.clear()
	undo_stack.clear()
	redo_stack.clear()
	for f in TOP_FILES:
		_load(f)
	for d in DIRS:
		var da := DirAccess.open(root + "/" + d)
		if da == null:
			continue
		var names: Array = Array(da.get_files())
		names.sort()
		for n in names:
			if (n as String).ends_with(".json"):
				_load(d + "/" + n)
	if not files.has("game.json"):
		return false
	lang = files["game.json"].get("defaultLanguage", "en")
	if not files.has(_text_rel()):
		files[_text_rel()] = {"formatVersion": FV, "language": lang, "strings": {}}
	changed.emit()
	return true

func _load(rel: String) -> void:
	var p := root + "/" + rel
	if FileAccess.file_exists(p):
		var v = J.parse(FileAccess.get_file_as_string(p))
		if typeof(v) == TYPE_DICTIONARY:
			files[rel] = v

## Writes dirty files in canonical form; deletes files removed from the model. Returns written rels.
func save() -> Array:
	var written: Array = []
	for rel in dirty.keys():
		var p: String = root + "/" + rel
		if files.has(rel):
			DirAccess.make_dir_recursive_absolute(p.get_base_dir())
			var f := FileAccess.open(p, FileAccess.WRITE)
			if f == null:
				push_error("cannot write " + p)
				continue
			f.store_string(Canon.format(files[rel]))
			f.close()
		elif FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
		written.append(rel)
	dirty.clear()
	return written

func is_dirty() -> bool:
	return not dirty.is_empty()

# ------------------------------------------------------------------ transactions (undo/redo)

func _text_rel() -> String:
	return "text/%s.json" % lang

## Run `fn` as one undoable edit touching `rels` (the text table is always included).
func tx(label: String, rels: Array, fn: Callable) -> void:
	var all: Array = rels.duplicate()
	if not all.has(_text_rel()):
		all.append(_text_rel())
	var before := {}
	for r in all:
		before[r] = (files[r] as Dictionary).duplicate(true) if files.has(r) else null
	fn.call()
	var after := {}
	var any := false
	for r in all:
		after[r] = (files[r] as Dictionary).duplicate(true) if files.has(r) else null
		if J.canon(after[r]) != J.canon(before[r]):
			any = true
			dirty[r] = true
	if not any:
		return
	undo_stack.append({"label": label, "before": before, "after": after})
	redo_stack.clear()
	changed.emit()

func can_undo() -> bool:
	return not undo_stack.is_empty()

func can_redo() -> bool:
	return not redo_stack.is_empty()

func undo_label() -> String:
	return undo_stack.back()["label"] if can_undo() else ""

func undo() -> void:
	if not can_undo():
		return
	var e: Dictionary = undo_stack.pop_back()
	_apply(e["before"])
	redo_stack.append(e)
	changed.emit()

func redo() -> void:
	if not can_redo():
		return
	var e: Dictionary = redo_stack.pop_back()
	_apply(e["after"])
	undo_stack.append(e)
	changed.emit()

func _apply(state: Dictionary) -> void:
	for r in state:
		if state[r] == null:
			files.erase(r)
		else:
			files[r] = (state[r] as Dictionary).duplicate(true)
		dirty[r] = true

# ------------------------------------------------------------------ ids and text

static func slug(name: String) -> String:
	var out := ""
	for i in name.length():
		var c := name[i].to_lower()
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
		elif out != "" and not out.ends_with("_"):
			out += "_"
	out = out.trim_suffix("_")
	if out == "":
		out = "thing"
	if out[0] >= "0" and out[0] <= "9":
		out = "x" + out
	return out.substr(0, 40)

static func unique(base: String, taken: Array) -> String:
	if not taken.has(base):
		return base
	var n := 2
	while taken.has("%s_%d" % [base, n]):
		n += 1
	return "%s_%d" % [base, n]

func strings() -> Dictionary:
	return files[_text_rel()]["strings"]

func text(key: String) -> String:
	return strings().get(key, "") if key != "" else ""

## Inside a tx: set an existing key or create one with the given prefix; returns the key.
func put_text(key: String, value: String, prefix: String) -> String:
	if key == "":
		var n := 1
		while strings().has("%s.t%d" % [prefix, n]):
			n += 1
		key = "%s.t%d" % [prefix, n]
	strings()[key] = value
	return key

# ------------------------------------------------------------------ listing (for pickers)

func ids_in(dir: String) -> Array:
	var out: Array = []
	var suffix: String = DIRS.get(dir, ".json")
	for rel in files:
		if (rel as String).begins_with(dir + "/") and (rel as String).ends_with(suffix):
			out.append(files[rel]["id"])
	out.sort()
	return out

func room_ids() -> Array:
	return ids_in("rooms")

func room(id: String) -> Dictionary:
	return files.get("rooms/%s.room.json" % id, {})

func room_rel(id: String) -> String:
	return "rooms/%s.room.json" % id

func item(id: String) -> Dictionary:
	return files.get("items/%s.item.json" % id, {})

func character(id: String) -> Dictionary:
	return files.get("characters/%s.character.json" % id, {})

func dialogue(id: String) -> Dictionary:
	return files.get("dialogues/%s.dialogue.json" % id, {})

func variables() -> Array:
	return files.get("variables.json", {}).get("variables", [])

func var_def(id: String) -> Dictionary:
	for v in variables():
		if v["id"] == id:
			return v
	return {}

func awards() -> Array:
	return files.get("score.json", {}).get("awards", [])

func endings() -> Array:
	return files.get("endings.json", {}).get("endings", [])

func assets() -> Array:
	return files.get("assets.json", {}).get("assets", [])

func verbs() -> Array:
	return files["game.json"].get("verbs", [])

## Options for a picker: Array of {id, label}.
func options(kind: String, room_id: String = "") -> Array:
	var out: Array = []
	match kind:
		"room":
			for id in room_ids():
				out.append({"id": id, "label": text(room(id).get("name", "")) if room(id).get("name", "") != "" else id})
		"item":
			for id in ids_in("items"):
				out.append({"id": id, "label": text(item(id)["name"])})
		"char":
			for id in ids_in("characters"):
				out.append({"id": id, "label": text(character(id)["name"])})
		"dialogue":
			for id in ids_in("dialogues"):
				out.append({"id": id, "label": id})
		"var":
			for v in variables():
				out.append({"id": v["id"], "label": "%s (%s)" % [v["id"], v["type"]]})
		"award":
			for a in awards():
				out.append({"id": a["id"], "label": "%s (+%d)" % [text(a["text"]), a["points"]]})
		"ending":
			for e in endings():
				out.append({"id": e["id"], "label": "%s (%s)" % [text(e["title"]), e["kind"]]})
		"asset":
			for a in assets():
				out.append({"id": a["id"], "label": "%s [%s]" % [a["id"], a["kind"]]})
		"verb":
			for v in verbs():
				out.append({"id": v["id"], "label": text(v["name"])})
		"marker":
			for m in room(room_id).get("markers", []):
				out.append({"id": m["id"], "label": m["id"]})
		"hotspot":
			for h in room(room_id).get("hotspots", []):
				out.append({"id": h["id"], "label": text(h["name"])})
		"exit":
			for e in room(room_id).get("exits", []):
				out.append({"id": e["id"], "label": text(e["name"])})
		"timer":
			var seen := {}
			for r in files:
				_find_timers(files[r], seen)
			for k in seen:
				out.append({"id": k, "label": k})
			out.sort_custom(func(a, b): return a["id"] < b["id"])
	return out

func _find_timers(v: Variant, seen: Dictionary) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		if v.has("timer") and typeof(v["timer"]) == TYPE_STRING:
			seen[v["timer"]] = true
		for k in v:
			_find_timers(v[k], seen)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_find_timers(e, seen)

func label_of(kind: String, id: String, room_id: String = "") -> String:
	for o in options(kind, room_id):
		if o["id"] == id:
			return o["label"]
	return id

## Everything that mentions `id` as a value in a field named like the kind (for delete warnings).
func usages(id: String) -> Array:
	var out: Array = []
	for rel in files:
		if (rel as String).begins_with("text/"):
			continue
		_scan(files[rel], id, rel, out)
	return out

func _scan(v: Variant, id: String, rel: String, out: Array) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		for k in v:
			if typeof(v[k]) == TYPE_STRING and k != "id" and (v[k] == id or (v[k] as String).ends_with(":" + id) or (v[k] as String).ends_with("/" + id)):
				out.append("%s (%s)" % [rel, k])
			else:
				_scan(v[k], id, rel, out)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_scan(e, id, rel, out)
