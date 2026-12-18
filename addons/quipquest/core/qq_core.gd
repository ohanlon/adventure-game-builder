extends RefCounted
## The game core: a headless, deterministic interpreter of a game project (runtime spec 1.0).
## Surface: start(), input(), advance(), take_outputs(), state_hash(), snapshot()/restore().
## No Node, Input, Time, OS or float use influences state.

const Parser := preload("qq_parser.gd")
const J := preload("qq_json.gd")
const Geo := preload("qq_geo.gd")
const Txt := preload("qq_text.gd")

const ROOM_KINDS := ["hotspot", "prop", "exit", "region", "marker"]
const EVENT_CAP := 1000

var prj: RefCounted
var lang := "en"
var s: Dictionary = {}              # the game state (spec section 4)
var tick := 0
var outputs: Array = []
var pending: Array = []             # raw inputs, handled in the next tick's input phase
var queue: Array = []               # event queue (FIFO, front insertion allowed)
var seq = null                      # foreground sequence {frames, block}
var walks: Dictionary = {}          # who -> {steps, i}
var region_mem: Dictionary = {}     # who -> Array of region ids (derived, not state)
var autosave = null
var saves: Dictionary = {}          # slot -> snapshot
var sel_verb := "walk"
var sel_item := ""
var inv_open := false
var failed := ""                    # non-empty after an unrecoverable runtime error

# ------------------------------------------------------------------ start

func start(project: RefCounted, scenario: Dictionary = {}) -> void:
	prj = project
	lang = prj.game.get("defaultLanguage", "en")
	s = {
		"room": "", "player": prj.game["player"], "vars": {}, "inventory": [], "awarded": {},
		"visited": {}, "fired": {}, "chosen": {}, "chars": {}, "hs": {}, "ex": {}, "props": {},
		"timers": {}, "fbc": {}, "music": "", "rng": maxi(1, int(prj.game.get("seed", 1))),
		"scroll": 0, "locked": false, "ending": "",
	}
	for id in prj.vars_decl:
		s["vars"][id] = prj.vars_decl[id]["initial"]
	for id in prj.chars:
		var c: Dictionary = prj.chars[id]
		var at: Array = c.get("startAt", [0, 0])
		s["chars"][id] = {"room": c.get("startRoom", ""), "at": [at[0], at[1]], "dir": "s", "visible": true}
	for rid in prj.rooms:
		for c in prj.rooms[rid].get("characters", []):
			var st: Dictionary = s["chars"][c["char"]]
			st["room"] = rid
			st["at"] = [c["at"][0], c["at"][1]]
			st["dir"] = c.get("dir", "s")
			st["visible"] = c.get("visible", true)
	var start_room: String = prj.game["startRoom"]
	var marker := ""
	if scenario.is_empty():
		queue.append({"type": "game.start"})
	else:
		start_room = scenario["room"]
		marker = scenario.get("marker", "")
		s["inventory"] = (scenario.get("inventory", []) as Array).duplicate()
		for k in scenario.get("vars", {}):
			s["vars"][k] = scenario["vars"][k]
		for a in scenario.get("awarded", []):
			s["awarded"][a] = true
		for r in scenario.get("visited", []):
			s["visited"][r] = true
	queue.append({"type": "_move", "room": start_room, "marker": marker, "transition": "cut", "noexit": true})

# ------------------------------------------------------------------ public surface

func input(ev: Dictionary) -> void:
	pending.append(ev)

func advance(n: int = 1) -> void:
	for _i in n:
		if failed != "":
			return
		_tick()

func take_outputs() -> Array:
	var o := outputs
	outputs = []
	return o

func is_idle() -> bool:
	return seq == null and queue.is_empty() and pending.is_empty() and walks.is_empty()

## True when the core needs player input (idle, waiting for a dialogue choice, or ended).
func is_waiting() -> bool:
	if failed != "":
		return true
	if s["ending"] != "":
		return true
	if is_idle():
		return true
	return seq != null and seq["block"] != null and seq["block"]["kind"] == "choice" and queue.is_empty() and pending.is_empty()

func score() -> int:
	var t := 0
	for a in s["awarded"]:
		t += prj.awards[a]["points"]
	return t

## Resolved, interpolated text for a key (for adapters).
func text(key: String) -> String:
	return _text(key)

func state_hash() -> String:
	return J.sha256_hex(J.canon(canonical()))

# ------------------------------------------------------------------ state snapshots

func snapshot() -> Dictionary:
	return s.duplicate(true)

func canonical() -> Dictionary:
	var c: Dictionary = s.duplicate(true)
	for k in ["awarded", "visited", "chosen"]:
		var keys: Array = c[k].keys()
		keys.sort()
		c[k] = keys
	return c

func restore(snap: Dictionary) -> void:
	s = snap.duplicate(true)
	seq = null
	queue.clear()
	pending.clear()
	walks.clear()
	sel_verb = "walk"
	sel_item = ""
	inv_open = false
	_recompute_regions()

## Full machine state including a running sequence (used by the search checker only; not a save format).
func save_full() -> Dictionary:
	return {"s": s.duplicate(true), "seq": seq.duplicate(true) if seq != null else null, "queue": queue.duplicate(true),
		"pending": pending.duplicate(true), "walks": walks.duplicate(true), "tick": tick}

func restore_full(f: Dictionary) -> void:
	s = f["s"].duplicate(true)
	seq = f["seq"].duplicate(true) if f["seq"] != null else null
	queue = f["queue"].duplicate(true)
	pending = f["pending"].duplicate(true)
	walks = f["walks"].duplicate(true)
	tick = f["tick"]
	outputs = []
	_recompute_regions()

func to_save(label: String = "") -> Dictionary:
	return {
		"formatVersion": "1.0.0", "gameId": prj.game["id"], "gameVersion": prj.game.get("gameVersion", ""),
		"contentHash": prj.content_hash, "tick": tick, "label": label, "state": canonical(),
	}

func load_save(d: Dictionary) -> bool:
	var st: Dictionary = d["state"].duplicate(true)
	for k in ["awarded", "visited", "chosen"]:
		var m := {}
		for e in st[k]:
			m[e] = true
		st[k] = m
	restore(st)
	return true

# ------------------------------------------------------------------ output helpers

func emit(ev: String, fields: Dictionary = {}) -> void:
	var r := {"tick": tick, "ev": ev}
	for k in fields:
		r[k] = fields[k]
	outputs.append(r)

func _fail(code: String, msg: String) -> void:
	failed = code
	emit("error", {"code": code, "message": msg})
	seq = null

func _text(key: String) -> String:
	return Txt.interpolate(prj.text_of(lang, key), s["vars"])

func _ticks(ms: int) -> int:
	return (ms * 30 + 999) / 1000 if ms > 0 else 0

# ------------------------------------------------------------------ the tick

func _tick() -> void:
	_phase_input()
	_phase_sequence()
	_phase_actors()
	_phase_timers()
	tick += 1

func _phase_input() -> void:
	var batch := pending
	pending = []
	for ev in batch:
		_handle_input(ev)

func _phase_sequence() -> void:
	var guard := 0
	while failed == "":
		if seq == null:
			if queue.is_empty():
				return
			guard += 1
			if guard > EVENT_CAP:
				_fail("E_EVENT_STORM", "more than %d events in one tick" % EVENT_CAP)
				return
			var ev: Dictionary = queue.pop_front()
			var actions := _dispatch(ev)
			if actions.is_empty():
				continue
			seq = {"frames": [{"a": actions, "pc": 0}], "block": null}
		_step_seq()
		if seq != null:
			return

func _front(events: Array) -> void:
	for i in range(events.size() - 1, -1, -1):
		queue.push_front(events[i])

# ------------------------------------------------------------------ input handling (spec 6, 16)

func _accepting() -> bool:
	return is_idle() and not s["locked"] and s["ending"] == ""

func _ignore(ev: Dictionary, reason: String) -> void:
	emit("input.ignored", {"kind": ev["kind"], "reason": reason})

func _handle_input(ev: Dictionary) -> void:
	var kind: String = ev["kind"]
	match kind:
		"skip":
			if seq != null and seq["block"] != null and seq["block"].get("skip", false):
				seq["block"] = null
				emit("input", {"kind": "skip"})
			else:
				_ignore(ev, "busy")
		"chooseOption":
			if seq != null and seq["block"] != null and seq["block"]["kind"] == "choice":
				var idx: int = ev["index"]
				var f: Dictionary = seq["frames"].back()
				if idx < 0 or idx >= f["vis"].size():
					_ignore(ev, "range")
					return
				f["opt"] = f["vis"][idx]
				seq["block"] = null
				emit("input", {"kind": kind, "index": idx})
			else:
				_ignore(ev, "busy")
		"save":
			if _accepting():
				saves[ev["slot"]] = snapshot()
				emit("save", {"slot": ev["slot"], "hash": state_hash()})
			else:
				_ignore(ev, "busy")
		"restore":
			if saves.has(ev["slot"]) and (_accepting() or s["ending"] != ""):
				restore(saves[ev["slot"]])
				emit("restore", {"slot": ev["slot"], "hash": state_hash()})
			else:
				_ignore(ev, "busy")
		"retry":
			if s["ending"] != "" and autosave != null and prj.endings[s["ending"]].get("retry", true):
				restore(autosave)
				emit("restore", {"slot": 0, "hash": state_hash()})
			else:
				_ignore(ev, "ending")
		_:
			if s["ending"] != "":
				_ignore(ev, "ending")
			elif s["locked"]:
				_ignore(ev, "locked")
			elif not is_idle():
				_ignore(ev, "busy")
			else:
				_handle_player_input(ev)

func _verb_def(id: String) -> Dictionary:
	for v in prj.verbs:
		if v["id"] == id:
			return v
	return {}

func _handle_player_input(ev: Dictionary) -> void:
	var kind: String = ev["kind"]
	var echo := ev.duplicate()
	echo.erase("kind")
	echo["kind"] = kind
	emit("input", echo)
	match kind:
		"selectVerb":
			if _verb_def(ev["verb"]).is_empty():
				return
			_select_verb(ev["verb"])
		"selectItem":
			var it: String = ev.get("item", "")
			if it != "" and not s["inventory"].has(it):
				return
			sel_item = it
			if it != "":
				sel_verb = "use"
				inv_open = false
			_emit_ui()
		"interact":
			var verb: String = ev["verb"]
			var target: String = ev["target"]
			var with: String = ev.get("with", "")
			if _verb_def(verb).is_empty() or not _target_present(target) or (with != "" and not s["inventory"].has(with.trim_prefix("item:"))):
				emit("input.ignored", {"kind": kind, "reason": "absent"})
				return
			queue.append({"type": "interact", "verb": verb, "target": target, "with": with})
		"pointer":
			_pointer(ev["x"], ev["y"], ev.get("button", "left"))
		"type":
			var res: Dictionary = Parser.parse(self, ev["text"])
			if res["ok"]:
				var pe: Dictionary = res["event"]
				emit("parse", {"text": ev["text"], "verb": pe["verb"], "target": pe.get("target", ""), "with": pe.get("with", "")})
				if pe["kind"] == "selectVerb":
					_select_verb(pe["verb"])
				else:
					queue.append({"type": "interact", "verb": pe["verb"], "target": pe["target"], "with": pe["with"]})
			else:
				emit("parse.error", {"text": ev["text"], "key": res["key"]})
				if res["key"] != "":
					queue.append({"type": "_say_error", "key": res["key"], "args": res["args"]})

func _select_verb(v: String) -> void:
	if v == "inventory":
		inv_open = not inv_open
		sel_item = ""
	else:
		if v == "walk":
			inv_open = false
		sel_item = ""
	sel_verb = v
	_emit_ui()

func _emit_ui() -> void:
	emit("ui", {"verb": sel_verb, "item": sel_item, "inventory": inv_open})

func _target_present(t: String) -> bool:
	var kind := t.get_slice(":", 0)
	var id := t.get_slice(":", 1)
	match kind:
		"item":
			return s["inventory"].has(id)
		"char":
			return prj.chars.has(id) and s["chars"][id]["room"] == s["room"] and s["chars"][id]["visible"]
		"hotspot":
			var h := _find_obj("hotspots", id)
			return not h.is_empty() and _hs_enabled(h["_room"], h)
		"exit":
			var e := _find_obj("exits", id)
			return not e.is_empty() and _ex_enabled(e["_room"], e)
		"prop":
			return not _find_obj("props", id).is_empty()
		"room":
			return id == s["room"]
	return false

## Resolve 'room/id' or 'id' (current room) in a room's array; returns a copy tagged with _room.
func _find_obj(arr_name: String, ref_id: String) -> Dictionary:
	var room: String = s["room"]
	var id := ref_id
	if "/" in ref_id:
		room = ref_id.get_slice("/", 0)
		id = ref_id.get_slice("/", 1)
	if not prj.rooms.has(room):
		return {}
	for o in prj.rooms[room].get(arr_name, []):
		if o["id"] == id:
			var c: Dictionary = o.duplicate()
			c["_room"] = room
			return c
	return {}

func _hs_enabled(room: String, h: Dictionary) -> bool:
	var k: String = room + "/" + h["id"]
	return s["hs"].get(k, h.get("enabled", true))

func _ex_enabled(room: String, e: Dictionary) -> bool:
	var k: String = room + "/" + e["id"]
	return s["ex"].get(k, e.get("enabled", true))

func _room_bands(room: String) -> Array:
	return prj.rooms[room].get("scaling", [])

func _pct_at(room: String, y: int) -> int:
	return Geo.scale_pct(_room_bands(room), y)

# -- pointer resolution (spec 6)

func _pointer(x: int, y: int, button: String) -> void:
	var ui: Dictionary = prj.game.get("ui", {})
	if button == "right":
		var ids: Array = []
		for v in prj.verbs:
			if v["id"] != "inventory":
				ids.append(v["id"])
		var i := ids.find(sel_verb)
		sel_verb = ids[(i + 1) % ids.size()]
		sel_item = ""
		inv_open = false
		_emit_ui()
		return
	var bar_h: int = ui.get("iconBarHeight", 24)
	var bar: String = ui.get("iconBar", "top")
	var cell_w: int = ui.get("iconCellWidth", 32)
	if bar == "top" and y < bar_h:
		var idx := x / cell_w
		if idx < prj.verbs.size():
			_select_verb(prj.verbs[idx]["id"])
		return
	if inv_open:
		var cols: int = ui.get("inventoryColumns", 4)
		var cell: int = ui.get("inventoryCell", 32)
		var col := x / cell
		var row := (y - bar_h) / cell
		if y >= bar_h and col < cols:
			var n: int = row * cols + col
			if n < s["inventory"].size():
				_inventory_click(s["inventory"][n])
			return
	var room: String = s["room"]
	var rx: int = x + s["scroll"]
	var target := ""
	# characters (not the player), last in ascending id order wins
	var cids: Array = prj.chars.keys()
	cids.sort()
	for cid in cids:
		var cs: Dictionary = s["chars"][cid]
		if cid == s["player"] or cs["room"] != room or not cs["visible"]:
			continue
		var cd: Dictionary = prj.chars[cid]
		var pct := _pct_at(room, cs["at"][1])
		var hw := Geo.scaled(cd.get("polygonHalfWidth", 8), pct)
		var hh := Geo.scaled(cd.get("height", 32), pct)
		if rx >= cs["at"][0] - hw and rx <= cs["at"][0] + hw and y >= cs["at"][1] - hh and y <= cs["at"][1]:
			target = "char:" + cid
	if target == "":
		for h in prj.rooms[room].get("hotspots", []):
			if _hs_enabled(room, h) and Geo.in_polygon(rx, y, h["polygon"]):
				target = "hotspot:%s/%s" % [room, h["id"]]
	if target == "":
		for e in prj.rooms[room].get("exits", []):
			if _ex_enabled(room, e) and Geo.in_polygon(rx, y, e["polygon"]):
				target = "exit:%s/%s" % [room, e["id"]]
	var verb := sel_verb
	var with := ""
	if sel_item != "":
		verb = "use"
		with = "item:" + sel_item
	if verb == "walk" and sel_item == "" and not target.begins_with("exit:"):
		target = ""
	if target == "":
		if verb == "walk" and sel_item == "":
			var areas: Array = prj.rooms[room]["walkable"]
			var pt := Geo.snap(areas, [rx, y])
			_start_seq([{"do": "walk", "who": s["player"], "to": {"at": pt}}])
		else:
			queue.append({"type": "interact", "verb": verb, "target": "room:" + room, "with": with})
			sel_item = ""
			_emit_ui()
		return
	var vd := _verb_def(verb)
	var do_walk: bool = vd.get("walkFirst", true) or target.begins_with("exit:")
	var actions: Array = []
	if do_walk and not target.begins_with("item:"):
		var wt := _approach_point(target)
		if not wt.is_empty():
			actions.append({"do": "walk", "who": s["player"], "to": {"at": wt}})
			var fd := _approach_dir(target)
			if fd != "":
				actions.append({"do": "face", "who": s["player"], "dir": fd})
	actions.append({"do": "_enqueue", "ev": {"type": "interact", "verb": verb, "target": target, "with": with}})
	if sel_item != "":
		sel_item = ""
		_emit_ui()
	_start_seq(actions)

func _inventory_click(item: String) -> void:
	if sel_item != "":
		var w := sel_item
		sel_item = ""
		inv_open = false
		_emit_ui()
		queue.append({"type": "interact", "verb": "use", "target": "item:" + item, "with": "item:" + w})
	elif sel_verb == "look":
		queue.append({"type": "interact", "verb": "look", "target": "item:" + item, "with": ""})
	else:
		sel_item = item
		sel_verb = "use"
		inv_open = false
		_emit_ui()

func _approach_point(target: String) -> Array:
	var room: String = s["room"]
	var areas: Array = prj.rooms[room]["walkable"]
	var kind := target.get_slice(":", 0)
	var id := target.get_slice(":", 1)
	var o: Dictionary
	match kind:
		"hotspot":
			o = _find_obj("hotspots", id)
			if o.get("reach", "walk") == "none":
				return []
		"exit":
			o = _find_obj("exits", id)
		"char":
			var cs: Dictionary = s["chars"][id]
			return Geo.snap(areas, [cs["at"][0] - 20, cs["at"][1]])
		_:
			return []
	if o.has("walkTo"):
		return Geo.snap(areas, o["walkTo"])
	var cx := 0
	var cy := 0
	for p in o["polygon"]:
		cx += p[0]
		cy += p[1]
	return Geo.snap(areas, [cx / o["polygon"].size(), cy / o["polygon"].size()])

func _approach_dir(target: String) -> String:
	if target.begins_with("hotspot:"):
		return _find_obj("hotspots", target.get_slice(":", 1)).get("faceDir", "")
	return ""

func _prop_state(room: String, p: Dictionary) -> Dictionary:
	var ov: Dictionary = s["props"].get(room + "/" + p["id"], {})
	return {"state": ov.get("state", p["state"]), "visible": ov.get("visible", p.get("visible", true))}

# ------------------------------------------------------------------ conditions (spec 7)

func _val(v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		return s["vars"][v["var"]]
	return v

func cond(c: Dictionary) -> bool:
	if c.has("all"):
		for x in c["all"]:
			if not cond(x):
				return false
		return true
	if c.has("any"):
		for x in c["any"]:
			if cond(x):
				return true
		return false
	if c.has("not"):
		return not cond(c["not"])
	if c.has("var"):
		var a = s["vars"][c["var"]]
		var b = _val(c["value"])
		match c["op"]:
			"==": return a == b
			"!=": return a != b
			"<": return a < b
			"<=": return a <= b
			">": return a > b
			">=": return a >= b
		return false
	if c.has("has"):
		return s["inventory"].has(c["has"])
	if c.has("inRoom"):
		return s["room"] == c["inRoom"]
	if c.has("visited"):
		return s["visited"].has(c["visited"])
	if c.has("awarded"):
		return s["awarded"].has(c["awarded"])
	if c.has("fired"):
		return s["fired"].get(c["fired"], 0) > 0
	if c.has("chosen"):
		var x: Dictionary = c["chosen"]
		return s["chosen"].has("%s/%s/%s" % [x["dialogue"], x["node"], x["option"]])
	if c.has("charIn"):
		return s["chars"][c["charIn"]["char"]]["room"] == c["charIn"]["room"]
	if c.has("custom"):
		for d in prj.game.get("customActions", []):
			if d["name"] == c["custom"]["name"]:
				emit("custom", {"name": d["name"], "args": c["custom"].get("args", {}), "kind": "condition"})
				return d.get("stubResult", false)
		return false
	return true

# ------------------------------------------------------------------ rule resolution (spec 9)

func _norm_target(t: String, room: String) -> String:
	if t == "*" or not ":" in t:
		return t
	var kind := t.get_slice(":", 0)
	var id := t.get_slice(":", 1)
	if kind in ROOM_KINDS and not "/" in id and room != "":
		return "%s:%s/%s" % [kind, room, id]
	return t

func _on_matches(on: Dictionary, ev: Dictionary, rule_room: String) -> int:
	## Returns -1 for no match, else the specificity (interact only).
	if on["type"] != ev["type"]:
		return -1
	match on["type"]:
		"interact":
			var spec := 0
			if on["verb"] != "*":
				if on["verb"] != ev["verb"]:
					return -1
				spec += 1
			var t := _norm_target(on["target"], rule_room)
			if t != "*":
				if t != ev["target"]:
					return -1
				spec += 1
			var w: String = on.get("with", "")
			var ew: String = ev.get("with", "")
			if w == "":
				if ew != "":
					return -1
			elif w == "*":
				if ew == "":
					return -1
			else:
				if w != ew:
					return -1
				spec += 1
			return spec
		"region.enter", "region.leave":
			if on["region"] != ev["region"]:
				return -1
			if on.has("who") and on["who"] != ev["who"]:
				return -1
		"timer":
			if on["timer"] != ev["timer"]:
				return -1
		"dialogue.end":
			if on["dialogue"] != ev["dialogue"]:
				return -1
	return 0

func _collect(ev: Dictionary, room: String) -> Array:
	var found: Array = []   # [scope, -spec, ord, rule]
	var scopes: Array = []
	if room != "" and prj.rooms.has(room):
		scopes.append([0, prj.rooms[room].get("rules", []), room])
	scopes.append([1, prj.global_rules, ""])
	for sc in scopes:
		for r in sc[1]:
			var spec := _on_matches(r["on"], ev, sc[2])
			if spec < 0:
				continue
			if r.get("once", false) and s["fired"].get(r["id"], 0) > 0:
				continue
			if r.has("when") and not cond(r["when"]):
				continue
			found.append([sc[0], -spec, r["_ord"], r])
	found.sort_custom(func(a, b):
		if a[0] != b[0]: return a[0] < b[0]
		if a[1] != b[1]: return a[1] < b[1]
		return a[2] < b[2])
	return found

func _run_rules(found: Array, first_only: bool) -> Array:
	var actions: Array = []
	for f in found:
		var r: Dictionary = f[3]
		s["fired"][r["id"]] = s["fired"].get(r["id"], 0) + 1
		emit("rule.fired", {"rule": r["id"], "scope": "room" if f[0] == 0 else "global"})
		actions.append_array(r["do"])
		if first_only and not r.get("fallthrough", false):
			break
	return actions

func _dispatch(ev: Dictionary) -> Array:
	var t: String = ev["type"]
	match t:
		"interact":
			return _dispatch_interact(ev)
		"_move":
			var n := 0 if ev.get("transition", "cut") == "cut" else 15
			return [{"do": "_wait", "n": n}, {"do": "_domove", "room": ev["room"], "marker": ev.get("marker", ""), "noexit": ev.get("noexit", false)}, {"do": "_wait", "n": n}]
		"_autosave":
			return [{"do": "_autosave"}]
		"_say_error":
			return [{"do": "narrate", "text": ev["key"], "args": ev["args"]}]
		"room.exit":
			emit("room.exit", {"room": s["room"]})
			return _run_rules(_collect(ev, s["room"]), false)
	var found := _collect(ev, s["room"])
	return _run_rules(found, false)

func _dispatch_interact(ev: Dictionary) -> Array:
	var verb: String = ev["verb"]
	var target: String = ev["target"]
	var with: String = ev.get("with", "")
	var found := _collect(ev, s["room"])
	var e := ev
	if found.is_empty() and with != "" and target.begins_with("item:") and with.begins_with("item:"):
		e = {"type": "interact", "verb": verb, "target": with, "with": target}
		found = _collect(e, s["room"])
	var base := {"verb": e["verb"], "target": e["target"]}
	if e.get("with", "") != "":
		base["with"] = e["with"]
	if not found.is_empty():
		var rec := base.duplicate()
		rec["via"] = "rule:" + found[0][3]["id"]
		emit("interaction", rec)
		return _run_rules(found, true)
	var kind := target.get_slice(":", 0)
	var id := target.get_slice(":", 1)
	# implicit exit
	if kind == "exit" and verb == "walk" and with == "":
		var ex := _find_obj("exits", id)
		var rec2 := base.duplicate()
		rec2["via"] = "implicit_exit"
		emit("interaction", rec2)
		if ex.has("when") and not cond(ex["when"]):
			return [{"do": "narrate", "text": ex.get("lockedText", "builtin.cant_go")}]
		return [{"do": "gotoRoom", "room": ex["toRoom"], "marker": ex.get("toMarker", ""), "transition": ex.get("transition", "cut")}]
	# per-target response
	if with == "":
		var resp := ""
		match kind:
			"hotspot":
				resp = _find_obj("hotspots", id).get("responses", {}).get(verb, "")
			"item":
				resp = prj.items.get(id, {}).get("responses", {}).get(verb, "")
			"char":
				resp = prj.chars.get(id, {}).get("responses", {}).get(verb, "")
		if resp != "":
			var rec3 := base.duplicate()
			rec3["via"] = "response"
			emit("interaction", rec3)
			return [{"do": "narrate", "text": resp}]
	# fallbacks
	var fkey := "use_with" if with != "" else verb
	var chain: Array = []
	if kind == "hotspot":
		var h := _find_obj("hotspots", id)
		chain.append(["hotspot:" + h.get("_room", "") + "/" + id, h.get("fallbacks", {})])
	chain.append(["room:" + s["room"], prj.rooms[s["room"]].get("fallbacks", {})])
	chain.append(["game", prj.game.get("fallbacks", {})])
	for c in chain:
		if c[1].has(fkey) and not (c[1][fkey] as Array).is_empty():
			var lst: Array = c[1][fkey]
			var ck: String = c[0] + "|" + fkey
			var n: int = s["fbc"].get(ck, 0)
			s["fbc"][ck] = n + 1
			var rec4 := base.duplicate()
			rec4["via"] = "fallback:" + ck
			emit("interaction", rec4)
			return [{"do": "narrate", "text": lst[n % lst.size()]}]
	var rec5 := base.duplicate()
	rec5["via"] = "builtin"
	emit("interaction", rec5)
	return [{"do": "narrate", "text": "builtin.nothing_happens"}]

# ------------------------------------------------------------------ sequences (spec 7, 8)

func _start_seq(actions: Array) -> void:
	seq = {"frames": [{"a": actions, "pc": 0}], "block": null}
	_step_seq()

func _released(b: Dictionary) -> bool:
	match b["kind"]:
		"until":
			return tick >= b["t"]
		"walk":
			return not walks.has(b["who"])
		"choice":
			return false
	return true

func _step_seq() -> void:
	while seq != null and failed == "":
		var b = seq["block"]
		if b != null:
			if _released(b):
				seq["block"] = null
			else:
				return
		if seq["frames"].is_empty():
			seq = null
			return
		var f: Dictionary = seq["frames"].back()
		if f.has("dlg"):
			_step_dialogue(f)
			continue
		if f["pc"] >= f["a"].size():
			seq["frames"].pop_back()
			continue
		var a: Dictionary = f["a"][f["pc"]]
		f["pc"] += 1
		_exec(a)

func _block_until(n: int, skip: bool = false) -> void:
	if n > 0:
		seq["block"] = {"kind": "until", "t": tick + n, "skip": skip}

func _qual(ref: String) -> String:
	## 'kind:id' -> id part, current room filled in for room-scoped kinds.
	var id := ref.get_slice(":", 1)
	var kind := ref.get_slice(":", 0)
	if kind in ROOM_KINDS and not "/" in id:
		return s["room"] + "/" + id
	return id

func _exec(a: Dictionary) -> void:
	var kind: String = a["do"]
	match kind:
		"say":
			_speak(a["who"], a["text"])
		"narrate":
			_speak("narrator", a["text"], a.get("args", {}))
		"wait":
			_block_until(_ticks(a["ms"]))
		"_wait":
			_block_until(a["n"])
		"if":
			var branch: Array = a["then"] if cond(a["when"]) else a.get("else", [])
			if not branch.is_empty():
				seq["frames"].append({"a": branch, "pc": 0})
		"set":
			var old = s["vars"][a["var"]]
			var nv = _val(a["value"])
			s["vars"][a["var"]] = nv
			emit("var.set", {"var": a["var"], "old": old, "new": nv})
		"add":
			var old2: int = s["vars"][a["var"]]
			var nv2 := clampi(old2 + a["amount"], -2147483647, 2147483647)
			s["vars"][a["var"]] = nv2
			emit("var.set", {"var": a["var"], "old": old2, "new": nv2})
		"random":
			var old3 = s["vars"][a["var"]]
			var nv3: int = a["min"] + _rng(a["max"] - a["min"] + 1)
			s["vars"][a["var"]] = nv3
			emit("var.set", {"var": a["var"], "old": old3, "new": nv3})
		"giveItem":
			if not s["inventory"].has(a["item"]):
				s["inventory"].append(a["item"])
				emit("inv.add", {"item": a["item"]})
		"removeItem":
			if s["inventory"].has(a["item"]):
				s["inventory"].erase(a["item"])
				emit("inv.remove", {"item": a["item"]})
				if sel_item == a["item"]:
					sel_item = ""
		"award":
			if not s["awarded"].has(a["award"]):
				s["awarded"][a["award"]] = true
				emit("score", {"award": a["award"], "points": prj.awards[a["award"]]["points"], "total": score()})
		"gotoRoom":
			seq["frames"].clear()
			_front([
				{"type": "room.exit"},
				{"type": "_move", "room": a["room"], "marker": a.get("marker", ""), "transition": a.get("transition", "cut")},
			])
		"_domove":
			_do_move(a["room"], a["marker"], a["noexit"])
		"_autosave":
			autosave = snapshot()
			emit("checkpoint", {"slot": 0, "hash": state_hash()})
		"checkpoint":
			autosave = snapshot()
			emit("checkpoint", {"slot": 0, "hash": state_hash()})
		"_enqueue":
			_front([a["ev"]])
		"walk":
			_walk(a)
		"face":
			s["chars"][a["who"]]["dir"] = a["dir"]
			emit("face", {"who": a["who"], "dir": a["dir"]})
		"place":
			_place(a)
		"animate":
			var anim: Dictionary = prj.chars[a["who"]].get("animations", {}).get(a["anim"], {})
			var n := 0
			if anim.has("frames") and anim.has("fps"):
				n = (anim["frames"] * 30 + anim["fps"] - 1) / anim["fps"]
			emit("anim", {"who": a["who"], "anim": a["anim"], "ticks": n})
			if a.get("wait", true):
				_block_until(n)
		"setVisible":
			var tk: String = a["target"].get_slice(":", 0)
			var tid := _qual(a["target"])
			if tk == "char":
				s["chars"][tid]["visible"] = a["visible"]
			elif tk == "prop":
				var ov: Dictionary = s["props"].get(tid, {})
				ov["visible"] = a["visible"]
				s["props"][tid] = ov
			emit("visible", {"target": a["target"], "value": a["visible"]})
		"enableHotspot", "disableHotspot":
			var key := _qual(a["target"])
			var val: bool = kind == "enableHotspot"
			var h := _find_obj("hotspots", key)
			if h.get("enabled", true) == val:
				s["hs"].erase(key)
			else:
				s["hs"][key] = val
			emit("hotspot.enabled", {"target": "hotspot:" + key, "value": val})
		"enableExit", "disableExit":
			var key2 := _qual(a["target"])
			var val2: bool = kind == "enableExit"
			var e := _find_obj("exits", key2)
			if e.get("enabled", true) == val2:
				s["ex"].erase(key2)
			else:
				s["ex"][key2] = val2
			emit("exit.enabled", {"target": "exit:" + key2, "value": val2})
		"setProp":
			var pk := _qual(a["target"])
			var ov2: Dictionary = s["props"].get(pk, {})
			ov2["state"] = a["state"]
			s["props"][pk] = ov2
			emit("prop.state", {"target": "prop:" + pk, "state": a["state"]})
		"startDialogue":
			emit("dialogue.start", {"dialogue": a["dialogue"]})
			var d: Dictionary = prj.dialogues[a["dialogue"]]
			seq["frames"].append({"dlg": a["dialogue"], "node": a.get("node", d["start"]), "phase": "enter", "vis": [], "opt": null})
		"playSound":
			emit("sound", {"asset": a["asset"]})
		"playMusic":
			s["music"] = a["asset"]
			emit("music", {"asset": a["asset"], "loop": a.get("loop", true)})
		"stopMusic":
			s["music"] = ""
			emit("music", {"stop": true})
		"startTimer":
			var tk2: int = _ticks(a["ms"])
			s["timers"][a["timer"]] = tk2
			emit("timer.start", {"timer": a["timer"], "ticks": tk2})
		"cancelTimer":
			if s["timers"].has(a["timer"]):
				s["timers"].erase(a["timer"])
				emit("timer.cancel", {"timer": a["timer"]})
		"lockInput":
			s["locked"] = true
		"unlockInput":
			s["locked"] = false
		"fade":
			var fn := _ticks(a.get("ms", 0))
			emit("fade", {"to": a["to"], "ticks": fn})
			_block_until(fn)
		"die", "endGame":
			s["ending"] = a["ending"]
			s["locked"] = true
			emit("ending", {"ending": a["ending"], "kind": prj.endings[a["ending"]]["kind"]})
			queue.clear()
			walks.clear()
			seq = null
		"custom":
			var found := false
			for d2 in prj.game.get("customActions", []):
				if d2["name"] == a["name"] and d2["kind"] == "action":
					found = true
					emit("custom", {"name": a["name"], "args": a.get("args", {}), "kind": "action"})
					if d2.get("blocking", false):
						_block_until(1)
			if not found:
				_fail("E_CUSTOM", "undeclared custom action " + a["name"])
		_:
			_fail("E_ACTION", "unknown action " + kind)

# -- dialogue (spec 15)

func _step_dialogue(f: Dictionary) -> void:
	var d: Dictionary = prj.dialogues[f["dlg"]]
	var node: Dictionary = {}
	for n in d["nodes"]:
		if n["id"] == f["node"]:
			node = n
	match f["phase"]:
		"enter":
			emit("dialogue.node", {"dialogue": f["dlg"], "node": f["node"]})
			f["phase"] = "options"
			seq["frames"].append({"a": node.get("do", []), "pc": 0})
		"options":
			var vis: Array = []
			for o in node.get("options", []):
				if o.get("once", false) and s["chosen"].has("%s/%s/%s" % [f["dlg"], f["node"], o["id"]]):
					continue
				if o.has("when") and not cond(o["when"]):
					continue
				vis.append(o)
			if vis.is_empty():
				_end_dialogue(f)
				return
			f["vis"] = vis
			var lst: Array = []
			for o in vis:
				lst.append({"id": o["id"], "key": o["text"]})
			emit("dialogue.options", {"dialogue": f["dlg"], "node": f["node"], "options": lst})
			f["phase"] = "chosen"
			seq["block"] = {"kind": "choice"}
		"chosen":
			var o: Dictionary = f["opt"]
			s["chosen"]["%s/%s/%s" % [f["dlg"], f["node"], o["id"]]] = true
			emit("dialogue.chosen", {"dialogue": f["dlg"], "node": f["node"], "option": o["id"], "index": f["vis"].find(o)})
			f["phase"] = "after"
			seq["frames"].append({"a": o.get("do", []), "pc": 0})
		"after":
			var o2: Dictionary = f["opt"]
			var gt: String = o2.get("goto", "")
			if gt == "$end" or gt == "$return":
				_end_dialogue(f)
			else:
				if gt != "":
					f["node"] = gt
				f["phase"] = "enter"

func _end_dialogue(f: Dictionary) -> void:
	seq["frames"].pop_back()
	emit("dialogue.end", {"dialogue": f["dlg"]})
	_front([{"type": "dialogue.end", "dialogue": f["dlg"]}])

# -- speech (spec 10)

func _speak(who: String, key: String, args: Dictionary = {}) -> void:
	var ui: Dictionary = prj.game.get("ui", {})
	var maxw: int = ui.get("textMaxWidth", 200)
	var margin: int = ui.get("textMargin", 4)
	var text := _text(key)
	if not args.is_empty():
		var merged: Dictionary = s["vars"].duplicate()
		merged.merge(args, true)
		text = Txt.interpolate(prj.text_of(lang, key), merged)
	var lines := Txt.wrap(text, maxw)
	var bs := Txt.box_size(lines)
	var w: int = bs[0]
	var h: int = bs[1]
	var sw: int = prj.game["resolution"]["width"]
	var inset: int = ui.get("iconBarHeight", 24) if ui.get("iconBar", "top") == "top" else 0
	var rect: Array
	if who == "narrator":
		rect = [(sw - w) / 2, inset + margin, w, h]
	else:
		var cs: Dictionary = s["chars"][who]
		var pct := _pct_at(s["room"], cs["at"][1]) if cs["room"] == s["room"] else 100
		var cx := clampi(cs["at"][0] - s["scroll"], margin + w / 2, sw - margin - w / 2)
		var bottom: int = cs["at"][1] - Geo.scaled(prj.chars[who].get("height", 32), pct) - 4
		var top := maxi(inset + margin, bottom - h)
		rect = [cx - w / 2, top, w, h]
	var ticks := maxi(ui.get("textMinTicks", 45), text.length() * ui.get("textTicksPerChar", 2))
	emit("narrate" if who == "narrator" else "say", {"who": who, "key": key, "lines": lines, "rect": rect, "ticks": ticks})
	_block_until(ticks, true)

# -- rooms (spec 14)

func _do_move(room: String, marker: String, noexit: bool) -> void:
	var first: bool = not s["visited"].has(room)
	s["room"] = room
	s["visited"][room] = true
	var r: Dictionary = prj.rooms[room]
	var mk := marker if marker != "" else r.get("firstEnterMarker", "")
	var pos: Array = []
	var dir := "s"
	for m in r.get("markers", []):
		if m["id"] == mk:
			pos = [m["at"][0], m["at"][1]]
			dir = m.get("dir", "s")
	if pos.is_empty():
		var bx0 := 1 << 30
		var bx1 := -(1 << 30)
		var by0 := 1 << 30
		var by1 := -(1 << 30)
		for p in r["walkable"][0]["polygon"]:
			bx0 = mini(bx0, p[0])
			bx1 = maxi(bx1, p[0])
			by0 = mini(by0, p[1])
			by1 = maxi(by1, p[1])
		pos = Geo.snap(r["walkable"], [(bx0 + bx1) / 2, (by0 + by1) / 2])
	var pc: Dictionary = s["chars"][s["player"]]
	pc["room"] = room
	pc["at"] = pos
	pc["dir"] = dir
	pc["visible"] = true
	var width: int = r.get("width", prj.game["resolution"]["width"])
	var sw: int = prj.game["resolution"]["width"]
	s["scroll"] = clampi(pos[0] - sw / 2, 0, maxi(0, width - sw))
	emit("room.enter", {"room": room, "marker": mk, "firstEnter": first})
	var mus: String = r.get("music", "")
	if mus != "" and mus != s["music"]:
		s["music"] = mus
		emit("music", {"asset": mus, "loop": true})
	_recompute_regions()
	var evs: Array = []
	if first:
		evs.append({"type": "room.firstEnter"})
	evs.append({"type": "room.enter"})
	evs.append({"type": "_autosave"})
	_front(evs)

func _recompute_regions() -> void:
	region_mem.clear()
	if s["room"] == "":
		return
	for cid in prj.chars:
		region_mem[cid] = _regions_at(cid)

func _regions_at(cid: String) -> Array:
	var out: Array = []
	var cs: Dictionary = s["chars"][cid]
	if cs["room"] != s["room"]:
		return out
	for rg in prj.rooms[s["room"]].get("regions", []):
		if Geo.in_polygon(cs["at"][0], cs["at"][1], rg["polygon"]):
			out.append(rg["id"])
	return out

# -- movement (spec 11)

func _place(a: Dictionary) -> void:
	var who: String = a["who"]
	var room: String = a["room"]
	var pos: Array = a.get("at", [])
	if pos.is_empty():
		for m in prj.rooms[room].get("markers", []):
			if m["id"] == a.get("marker", ""):
				pos = [m["at"][0], m["at"][1]]
	if pos.is_empty():
		_fail("E_PLACE", "place needs at or a valid marker")
		return
	var cs: Dictionary = s["chars"][who]
	cs["room"] = room
	cs["at"] = [pos[0], pos[1]]
	walks.erase(who)
	emit("place", {"who": who, "room": room, "at": cs["at"]})
	region_mem[who] = _regions_at(who)

func _walk(a: Dictionary) -> void:
	var who: String = a["who"]
	var cs: Dictionary = s["chars"][who]
	var room: String = cs["room"]
	if room != s["room"]:
		return
	var areas: Array = prj.rooms[room]["walkable"]
	var to: Dictionary = a["to"]
	var pt: Array
	if to.has("at"):
		pt = [to["at"][0], to["at"][1]]
	elif to.has("marker"):
		pt = []
		for m in prj.rooms[room].get("markers", []):
			if m["id"] == to["marker"]:
				pt = [m["at"][0], m["at"][1]]
	else:
		var h := _find_obj("hotspots", to["hotspot"])
		pt = _approach_point("hotspot:" + to["hotspot"])
		if pt.is_empty():
			pt = [h["polygon"][0][0], h["polygon"][0][1]]
	if pt.is_empty():
		_fail("E_WALK", "walk target not found")
		return
	pt = Geo.snap(areas, pt)
	var from := Geo.snap(areas, [cs["at"][0], cs["at"][1]])
	var res := Geo.find_path(areas, from, pt)
	var path: Array = res["path"]
	var steps := Geo.simulate_walk(path, prj.chars[who].get("walkSpeed", 64), _room_bands(room), cs["dir"])
	var wait: bool = a.get("wait", true)
	if steps.is_empty():
		emit("walk", {"who": who, "path": path, "arriveTick": tick, "blocked": res["blocked"]})
		return
	walks[who] = {"steps": steps, "i": 0}
	emit("walk", {"who": who, "path": path, "arriveTick": tick + steps.size() - 1, "blocked": res["blocked"]})
	if wait:
		seq["block"] = {"kind": "walk", "who": who}

func _phase_actors() -> void:
	var ids: Array = walks.keys()
	ids.sort()
	var moved: Array = []
	for who in ids:
		var w: Dictionary = walks[who]
		var st: Array = w["steps"][w["i"]]
		var cs: Dictionary = s["chars"][who]
		cs["at"] = [st[0] >> 8, st[1] >> 8]
		cs["dir"] = st[2]
		w["i"] += 1
		moved.append(who)
		if w["i"] >= w["steps"].size():
			walks.erase(who)
	# region phase
	for who in moved:
		var now := _regions_at(who)
		var before: Array = region_mem.get(who, [])
		var evs: Array = []
		for rid in before:
			if not now.has(rid):
				evs.append({"type": "region.leave", "region": rid, "who": who})
		for rid in now:
			if not before.has(rid):
				evs.append({"type": "region.enter", "region": rid, "who": who})
		region_mem[who] = now
		queue.append_array(evs)
	# scroll
	var room: String = s["room"]
	if room != "":
		var width: int = prj.rooms[room].get("width", prj.game["resolution"]["width"])
		var sw: int = prj.game["resolution"]["width"]
		var px: int = s["chars"][s["player"]]["at"][0]
		var target := clampi(px - sw / 2, 0, maxi(0, width - sw))
		var delta: int = target - s["scroll"]
		if delta != 0:
			var stepn := mini(absi(delta), maxi(1, absi(delta) / 8))
			s["scroll"] += stepn if delta > 0 else -stepn

func _phase_timers() -> void:
	var ids: Array = s["timers"].keys()
	ids.sort()
	for id in ids:
		s["timers"][id] -= 1
		if s["timers"][id] <= 0:
			s["timers"].erase(id)
			emit("timer.fire", {"timer": id})
			queue.append({"type": "timer", "timer": id})

# -- rng (spec 12)

func _rng(n: int) -> int:
	var x: int = s["rng"]
	x = (x ^ (x << 13)) & 0xFFFFFFFF
	x = (x ^ (x >> 17)) & 0xFFFFFFFF
	x = (x ^ (x << 5)) & 0xFFFFFFFF
	s["rng"] = x
	return x % n
