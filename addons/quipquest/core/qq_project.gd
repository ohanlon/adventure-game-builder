extends RefCounted
## Loads a game project folder (spec section 3) and checks references.
## No Node or engine-specific API is used apart from FileAccess/DirAccess for reading files.

const J := preload("qq_json.gd")
const Geo := preload("qq_geo.gd")

const BUILTIN_STRINGS := {
	"builtin.nothing_happens": "Nothing happens.",
	"builtin.cant_go": "You can't go that way.",
	"builtin.parse.unknown_verb": "I don't know how to \"{word}\".",
	"builtin.parse.what": "{verb} what?",
	"builtin.parse.none": "You don't see any \"{noun}\" here.",
	"builtin.parse.which": "Which do you mean: {options}?",
	"builtin.parse.second": "{verb} the {noun} on what?",
	"builtin.parse.cant": "That doesn't make sense.",
}

var root := ""
var game: Dictionary = {}
var vars_decl: Dictionary = {}    # id -> {type, initial}
var awards: Dictionary = {}       # id -> {points, text}
var score_max := 0
var endings: Dictionary = {}
var assets: Dictionary = {}
var strings: Dictionary = {}      # lang -> {key -> string}
var items: Dictionary = {}
var chars: Dictionary = {}
var rooms: Dictionary = {}
var dialogues: Dictionary = {}
var global_rules: Array = []      # in file order
var verbs: Array = []
var content_hash := ""
var errors: Array = []            # Array of String: load errors (references etc.)
var warnings: Array = []

var _hash_text := ""
var mem: Dictionary = {}          # when non-empty, files come from here (relpath -> parsed data) instead of disk

## Load from an in-memory map of relpath -> parsed JSON (used by the editor and checker).
func load_files(files: Dictionary) -> bool:
	mem = files
	return load_project("mem:")

func load_project(path: String) -> bool:
	root = path.trim_suffix("/")
	var g = _read_json("game.json")
	if g == null:
		errors.append("E_LOAD: cannot read game.json in %s" % root)
		return false
	game = g
	var fv: String = game.get("formatVersion", "")
	if not fv.begins_with("1."):
		errors.append("E_VERSION: unsupported formatVersion '%s'" % fv)
		return false
	verbs = game.get("verbs", [])
	var v = _read_json("variables.json")
	if v != null:
		for d in v["variables"]:
			vars_decl[d["id"]] = d
	var sc = _read_json("score.json")
	if sc != null:
		score_max = sc["max"]
		for a in sc["awards"]:
			awards[a["id"]] = a
	var en = _read_json("endings.json")
	if en != null:
		for e in en["endings"]:
			endings[e["id"]] = e
	var asx = _read_json("assets.json")
	if asx != null:
		for a in asx["assets"]:
			assets[a["id"]] = a
	for f in _list("text", ".json"):
		var t = _read_json("text/" + f)
		if t != null:
			strings[t["language"]] = t["strings"]
	for f in _list("items", ".item.json"):
		var d = _read_json("items/" + f)
		items[d["id"]] = d
	for f in _list("characters", ".character.json"):
		var d = _read_json("characters/" + f)
		chars[d["id"]] = d
	for f in _list("rooms", ".room.json"):
		var d = _read_json("rooms/" + f)
		rooms[d["id"]] = d
	for f in _list("dialogues", ".dialogue.json"):
		var d = _read_json("dialogues/" + f)
		dialogues[d["id"]] = d
	var order := 0
	for f in _list("rules", ".rules.json"):
		var d = _read_json("rules/" + f)
		for r in d["rules"]:
			r["_ord"] = order
			order += 1
			global_rules.append(r)
	order = 0
	for rid in rooms:
		for r in rooms[rid].get("rules", []):
			r["_ord"] = order
			r["_room"] = rid
			order += 1
	content_hash = J.sha256_hex(_hash_text)
	_validate()
	return errors.is_empty()

func _read_json(rel: String) -> Variant:
	if not mem.is_empty():
		if not mem.has(rel):
			return null
		_hash_text += rel + "\n"
		return (mem[rel] as Dictionary).duplicate(true)
	var p := root + "/" + rel
	if not FileAccess.file_exists(p):
		return null
	var txt := FileAccess.get_file_as_string(p)
	_hash_text += rel + "\n" + txt + "\n"
	var v = JSON.parse_string(txt)
	if v == null:
		errors.append("E_PARSE: %s is not valid JSON" % rel)
		return null
	return J.intify(v)

func _list(dir: String, suffix: String) -> Array:
	var out: Array = []
	if not mem.is_empty():
		for k in mem:
			if (k as String).begins_with(dir + "/") and (k as String).ends_with(suffix) and not "/" in (k as String).substr(dir.length() + 1):
				out.append((k as String).substr(dir.length() + 1))
		out.sort()
		return out
	var da := DirAccess.open(root + "/" + dir)
	if da == null:
		return out
	for f in da.get_files():
		if f.ends_with(suffix):
			out.append(f)
	out.sort()
	return out

func text_of(lang: String, key: String) -> String:
	var t: Dictionary = strings.get(lang, {})
	if t.has(key):
		return t[key]
	var dl: String = game.get("defaultLanguage", "en")
	if strings.get(dl, {}).has(key):
		return strings[dl][key]
	if BUILTIN_STRINGS.has(key):
		return BUILTIN_STRINGS[key]
	return key

# ---------------------------------------------------------------- reference validation

func _err(msg: String) -> void:
	errors.append("E_REF: " + msg)

func _validate() -> void:
	if not rooms.has(game.get("startRoom", "")):
		_err("startRoom '%s' does not exist" % game.get("startRoom", ""))
	if not chars.has(game.get("player", "")):
		_err("player '%s' does not exist" % game.get("player", ""))
	var total := 0
	for a in awards.values():
		total += a["points"]
	if total != score_max:
		warnings.append("W_SCORE: awards sum to %d but score.max is %d" % [total, score_max])
	for rid in rooms:
		var r: Dictionary = rooms[rid]
		var seen := {}
		for kind in ["walkable", "hotspots", "exits", "props", "regions", "markers", "walkbehinds"]:
			for o in r.get(kind, []):
				var key: String = kind + ":" + o["id"]
				if seen.has(key):
					_err("room %s: duplicate %s" % [rid, key])
				seen[key] = true
		for a in r["walkable"]:
			for p in a["polygon"]:
				if p[0] < 0 or p[0] > Geo.COORD_LIMIT or p[1] < 0 or p[1] > Geo.COORD_LIMIT:
					_err("room %s: walkable coordinate %s outside 0..%d" % [rid, str(p), Geo.COORD_LIMIT])
		for e in r.get("exits", []):
			if not rooms.has(e["toRoom"]):
				_err("room %s exit %s: unknown room %s" % [rid, e["id"], e["toRoom"]])
			elif e.has("toMarker") and not _has_marker(e["toRoom"], e["toMarker"]):
				_err("room %s exit %s: unknown marker %s" % [rid, e["id"], e["toMarker"]])
		for c in r.get("characters", []):
			if not chars.has(c["char"]):
				_err("room %s: unknown character %s" % [rid, c["char"]])
		for rule in r.get("rules", []):
			_check_rule(rule, "room " + rid)
	for rule in global_rules:
		_check_rule(rule, "global")
	for did in dialogues:
		var d: Dictionary = dialogues[did]
		var node_ids := {}
		for n in d["nodes"]:
			node_ids[n["id"]] = true
		if not node_ids.has(d["start"]):
			_err("dialogue %s: unknown start node" % did)
		for n in d["nodes"]:
			_check_actions(n.get("do", []), "dialogue " + did)
			for o in n.get("options", []):
				_check_actions(o.get("do", []), "dialogue " + did)
				if o.has("when"):
					_check_cond(o["when"], "dialogue " + did)
				var gt: String = o.get("goto", "")
				if gt != "" and gt != "$end" and gt != "$return" and not node_ids.has(gt):
					_err("dialogue %s: option %s goes to unknown node %s" % [did, o["id"], gt])
	for cid in chars:
		pass
	var uses_custom := false
	if _uses_custom:
		uses_custom = true
	game["requiresEngineWork"] = uses_custom

var _uses_custom := false

func _has_marker(room: String, marker: String) -> bool:
	for m in rooms[room].get("markers", []):
		if m["id"] == marker:
			return true
	return false

func _check_rule(rule: Dictionary, where: String) -> void:
	var w := "%s rule %s" % [where, rule["id"]]
	if rule.has("when"):
		_check_cond(rule["when"], w)
	_check_actions(rule["do"], w)

func _check_cond(c: Dictionary, w: String) -> void:
	for k in c:
		match k:
			"all", "any":
				for x in c[k]:
					_check_cond(x, w)
			"not":
				_check_cond(c[k], w)
			"var":
				if not vars_decl.has(c[k]):
					_err("%s: unknown variable %s" % [w, c[k]])
			"has":
				if not items.has(c[k]):
					_err("%s: unknown item %s" % [w, c[k]])
			"inRoom", "visited":
				if not rooms.has(c[k]):
					_err("%s: unknown room %s" % [w, c[k]])
			"awarded":
				if not awards.has(c[k]):
					_err("%s: unknown award %s" % [w, c[k]])
			"custom":
				_uses_custom = true
				_check_custom(c[k]["name"], "condition", w)

func _check_custom(name: String, kind: String, w: String) -> void:
	for d in game.get("customActions", []):
		if d["name"] == name and d["kind"] == kind:
			return
	_err("%s: custom %s '%s' is not declared in game.json" % [w, kind, name])

func _check_actions(actions: Array, w: String) -> void:
	for a in actions:
		var kind: String = a["do"]
		match kind:
			"if":
				_check_cond(a["when"], w)
				_check_actions(a["then"], w)
				_check_actions(a.get("else", []), w)
			"set", "add", "random":
				if not vars_decl.has(a["var"]):
					_err("%s: unknown variable %s" % [w, a["var"]])
			"giveItem", "removeItem":
				if not items.has(a["item"]):
					_err("%s: unknown item %s" % [w, a["item"]])
			"award":
				if not awards.has(a["award"]):
					_err("%s: unknown award %s" % [w, a["award"]])
			"gotoRoom":
				if not rooms.has(a["room"]):
					_err("%s: unknown room %s" % [w, a["room"]])
			"startDialogue":
				if not dialogues.has(a["dialogue"]):
					_err("%s: unknown dialogue %s" % [w, a["dialogue"]])
			"die", "endGame":
				if not endings.has(a["ending"]):
					_err("%s: unknown ending %s" % [w, a["ending"]])
			"say":
				if a["who"] != "narrator" and not chars.has(a["who"]):
					_err("%s: unknown speaker %s" % [w, a["who"]])
			"walk", "face", "place", "animate":
				if not chars.has(a["who"]):
					_err("%s: unknown character %s" % [w, a["who"]])
			"custom":
				_uses_custom = true
				_check_custom(a["name"], "action", w)
