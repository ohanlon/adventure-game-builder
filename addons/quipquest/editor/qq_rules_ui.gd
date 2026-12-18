extends VBoxContainer
## "When ... If ... Then ..." rule editor. Used for room rules and global rules, and (through
## build_actions/build_condition) by the dialogue editor. No id is ever typed by the author.

const Doc := preload("qq_doc.gd")
const Ops := preload("qq_ops.gd")
const UI := preload("qq_ui.gd")

const OPS_LIST := ["==", "!=", "<", "<=", ">", ">="]
const EVENT_TYPES := [
	{"id": "interact", "label": "you do something (verb / thing)"}, {"id": "room.enter", "label": "you enter the room"},
	{"id": "room.firstEnter", "label": "you enter the room the first time"}, {"id": "room.exit", "label": "you leave the room"},
	{"id": "region.enter", "label": "someone walks into a region"}, {"id": "region.leave", "label": "someone leaves a region"},
	{"id": "timer", "label": "a timer ends"}, {"id": "dialogue.end", "label": "a conversation ends"}, {"id": "game.start", "label": "the game starts"}]
const ACTIONS := {
	"say": ["Talk", "Say line", [["who", "speaker"], ["text", "text"]]],
	"narrate": ["Talk", "Narrator says", [["text", "text"]]],
	"wait": ["Flow", "Wait", [["ms", "ms"]]],
	"if": ["Flow", "If … then … else", []],
	"set": ["Variables", "Set variable", [["var", "var"], ["value", "setvalue"]]],
	"add": ["Variables", "Add to number", [["var", "intvar"], ["amount", "int"]]],
	"random": ["Variables", "Random number", [["var", "intvar"], ["min", "int"], ["max", "int"]]],
	"giveItem": ["Items", "Give item", [["item", "item"]]],
	"removeItem": ["Items", "Take item away", [["item", "item"]]],
	"award": ["Score", "Award points", [["award", "award"]]],
	"gotoRoom": ["Room", "Go to room", [["room", "room"], ["marker", "marker_of_room"], ["transition", "enum:cut|fade|wipe_left|wipe_right|dissolve"]]],
	"walk": ["Move", "Walk", [["who", "char"], ["to", "walkto"], ["wait", "bool_true"]]],
	"face": ["Move", "Face direction", [["who", "char"], ["dir", "enum:n|ne|e|se|s|sw|w|nw"]]],
	"place": ["Move", "Place character", [["who", "char"], ["room", "room"], ["marker", "marker_of_room"]]],
	"animate": ["Move", "Play animation", [["who", "char"], ["anim", "str"], ["wait", "bool_true"]]],
	"setVisible": ["Room things", "Show / hide", [["target", "visref"], ["visible", "bool_true"]]],
	"enableHotspot": ["Room things", "Enable hotspot", [["target", "hsref"]]],
	"disableHotspot": ["Room things", "Disable hotspot", [["target", "hsref"]]],
	"enableExit": ["Room things", "Enable exit", [["target", "exref"]]],
	"disableExit": ["Room things", "Disable exit", [["target", "exref"]]],
	"setProp": ["Room things", "Change prop state", [["target", "propref"], ["state", "str"]]],
	"startDialogue": ["Talk", "Start conversation", [["dialogue", "dialogue"]]],
	"playSound": ["Sound", "Play sound", [["asset", "asset"]]],
	"playMusic": ["Sound", "Play music", [["asset", "asset"]]],
	"stopMusic": ["Sound", "Stop music", []],
	"startTimer": ["Flow", "Start timer", [["timer", "timer"], ["ms", "ms"]]],
	"cancelTimer": ["Flow", "Cancel timer", [["timer", "timer"]]],
	"lockInput": ["Flow", "Lock player input", []],
	"unlockInput": ["Flow", "Unlock player input", []],
	"fade": ["Flow", "Fade screen", [["to", "enum:black|clear"], ["ms", "ms"]]],
	"checkpoint": ["Flow", "Save checkpoint", []],
	"die": ["Ending", "Player dies", [["ending", "ending"]]],
	"endGame": ["Ending", "End the game", [["ending", "ending"]]],
	"custom": ["Advanced", "Custom action (needs engine work)", [["name", "str"]]],
}
const COND_TYPES := [
	{"id": "var", "label": "variable is"}, {"id": "has", "label": "player has item"}, {"id": "inRoom", "label": "player is in room"},
	{"id": "visited", "label": "room visited before"}, {"id": "awarded", "label": "points awarded"}, {"id": "fired", "label": "rule has run"}]

var doc: RefCounted
var rel := ""
var get_rules: Callable
var room := ""            # room scope; "" = global rules
var prefix := ""          # text-key prefix
var expanded := {}
var _busy := false
var on_structural := Callable()   # when set, called instead of rebuilding this widget (used when embedded elsewhere)

func setup(d: RefCounted, rel_: String, getter: Callable, room_id: String, text_prefix: String) -> void:
	doc = d
	rel = rel_
	get_rules = getter
	room = room_id
	prefix = text_prefix
	if not doc.changed.is_connected(_on_changed):
		doc.changed.connect(_on_changed)
	rebuild()

func _exit_tree() -> void:
	if doc != null and doc.changed.is_connected(_on_changed):
		doc.changed.disconnect(_on_changed)

func _on_changed() -> void:
	if not _busy:
		rebuild.call_deferred()

func _tx(label: String, fn: Callable, structural: bool = false) -> void:
	_busy = true
	doc.tx(label, [rel], fn)
	_busy = false
	if structural:
		if on_structural.is_valid():
			on_structural.call()
		else:
			rebuild.call_deferred()

# ------------------------------------------------------------------ rule list

func rebuild() -> void:
	if not is_inside_tree() and get_parent() == null:
		pass
	UI.clear(self)
	var head := UI.row([UI.label("Rules  (When … If … Then …)", true, Color(0.9, 0.8, 0.4)), UI.button("+ New rule", _new_rule)])
	add_child(head)
	var rules: Array = get_rules.call()
	if rules.is_empty():
		add_child(UI.label("No rules yet. A rule says what happens when the player does something."))
	for i in rules.size():
		add_child(_rule_panel(rules, i))

func _new_rule() -> void:
	var ev := {"type": "interact", "verb": "look", "target": "*"}
	var id := Ops.new_rule(doc, rel, get_rules, ev, "new rule")
	expanded[id] = true
	rebuild.call_deferred()

func _rule_panel(rules: Array, i: int) -> Control:
	var rule: Dictionary = rules[i]
	var id: String = rule["id"]
	var box := PanelContainer.new()
	var v := UI.column()
	box.add_child(v)
	var head := UI.row()
	var tog := Button.new()
	tog.text = ("▾ " if expanded.get(id, false) else "▸ ") + describe(rule)
	tog.alignment = HORIZONTAL_ALIGNMENT_LEFT
	tog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tog.clip_text = true
	tog.pressed.connect(func():
		expanded[id] = not expanded.get(id, false)
		rebuild.call_deferred())
	head.add_child(tog)
	head.add_child(UI.button("↑", func(): _move_rule(i, -1)))
	head.add_child(UI.button("↓", func(): _move_rule(i, 1)))
	head.add_child(UI.button("✕", func(): _delete_rule(i), "Delete this rule"))
	v.add_child(head)
	if expanded.get(id, false):
		v.add_child(_when_ui(rule))
		v.add_child(UI.label("IF (optional):", true))
		v.add_child(build_condition(rule, "when", false))
		v.add_child(UI.label("THEN:", true))
		v.add_child(build_actions(func(): return _rule_by_id(id)["do"], id))
		var opts := UI.row([
			UI.check("Only the first time", rule.get("once", false), func(on: bool): _set_flag(id, "once", on)),
			UI.check("Also run the next matching rule", rule.get("fallthrough", false), func(on: bool): _set_flag(id, "fallthrough", on))])
		v.add_child(opts)
		v.add_child(UI.field("Note", UI.line(rule.get("note", ""), func(t: String): _set_flag(id, "note", t)), 60))
	return box

func _rule_by_id(id: String) -> Dictionary:
	for r in get_rules.call():
		if r["id"] == id:
			return r
	return {}

func _set_flag(id: String, key: String, value: Variant) -> void:
	_tx("Edit rule " + key, func():
		var r := _rule_by_id(id)
		if value == false or value == "":
			r.erase(key)
		else:
			r[key] = value)

func _move_rule(i: int, d: int) -> void:
	var j := i + d
	if j < 0 or j >= get_rules.call().size():
		return
	_tx("Reorder rule", func():
		var a: Array = get_rules.call()
		var t = a[i]
		a[i] = a[j]
		a[j] = t, true)

func _delete_rule(i: int) -> void:
	_tx("Delete rule", func(): get_rules.call().remove_at(i), true)

func describe(rule: Dictionary) -> String:
	var on: Dictionary = rule["on"]
	var s := ""
	match on["type"]:
		"interact":
			var verb: String = "any verb" if on["verb"] == "*" else doc.label_of("verb", on["verb"])
			s = "WHEN you %s %s" % [verb, _target_label(on["target"])]
			if on.get("with", "") != "":
				s += " with %s" % ("any item" if on["with"] == "*" else _target_label(on["with"]))
		"region.enter", "region.leave":
			s = "WHEN %s region %s" % ["entering" if on["type"] == "region.enter" else "leaving", on.get("region", "?")]
		"timer":
			s = "WHEN timer %s ends" % on.get("timer", "?")
		"dialogue.end":
			s = "WHEN conversation %s ends" % on.get("dialogue", "?")
		_:
			s = "WHEN " + String(on["type"]).replace(".", " ")
	if rule.has("when"):
		s += "  IF …"
	s += "   → %d action%s" % [rule["do"].size(), "" if rule["do"].size() == 1 else "s"]
	if rule.get("note", "") != "":
		s += "   (%s)" % rule["note"]
	return s

func _target_label(t: String) -> String:
	if t == "*":
		return "anything"
	var kind := t.get_slice(":", 0)
	var id := t.get_slice(":", 1)
	var r := room
	if "/" in id:
		r = id.get_slice("/", 0)
		id = id.get_slice("/", 1)
	match kind:
		"item":
			return "the " + doc.label_of("item", id)
		"char":
			return doc.label_of("char", id)
		"hotspot", "exit":
			return "the " + doc.label_of(kind, id, r)
		"room":
			return "the room"
	return t

# ------------------------------------------------------------------ WHEN

func _targets() -> Array:
	var out: Array = [{"id": "*", "label": "(anything)"}]
	var rooms: Array = [room] if room != "" else doc.room_ids()
	if room != "":
		out.append({"id": "room:" + room, "label": "The room itself (floor)"})
	for rid in rooms:
		for h in doc.room(rid).get("hotspots", []):
			out.append({"id": ("hotspot:%s" % h["id"]) if room != "" else "hotspot:%s/%s" % [rid, h["id"]], "label": "Hotspot: %s%s" % [doc.text(h["name"]), "" if room != "" else " (%s)" % rid]})
		for e in doc.room(rid).get("exits", []):
			out.append({"id": ("exit:%s" % e["id"]) if room != "" else "exit:%s/%s" % [rid, e["id"]], "label": "Exit: %s%s" % [doc.text(e["name"]), "" if room != "" else " (%s)" % rid]})
	for c in doc.options("char"):
		out.append({"id": "char:" + c["id"], "label": "Character: " + c["label"]})
	for it in doc.options("item"):
		out.append({"id": "item:" + it["id"], "label": "Item: " + it["label"]})
	return out

func _set_on(id: String, key: String, value: Variant) -> void:
	_tx("Edit rule event", func():
		var on: Dictionary = _rule_by_id(id)["on"]
		if value == null or (typeof(value) == TYPE_STRING and value == ""):
			on.erase(key)
		else:
			on[key] = value)

func _when_ui(rule: Dictionary) -> Control:
	var id: String = rule["id"]
	var on: Dictionary = rule["on"]
	var v := UI.column([UI.label("WHEN:", true)])
	v.add_child(UI.picker(EVENT_TYPES, on["type"], func(t: String):
		var ev := {"type": t}
		match t:
			"interact":
				ev = {"type": "interact", "verb": "look", "target": "*"}
			"region.enter", "region.leave":
				var rg: Array = doc.room(room).get("regions", [])
				ev["region"] = rg[0]["id"] if not rg.is_empty() else ""
			"timer":
				var ts: Array = doc.options("timer")
				ev["timer"] = ts[0]["id"] if not ts.is_empty() else ""
			"dialogue.end":
				var ds: Array = doc.options("dialogue")
				ev["dialogue"] = ds[0]["id"] if not ds.is_empty() else ""
		_tx("Change rule event", func(): _rule_by_id(id)["on"] = ev, true)))
	match on["type"]:
		"interact":
			var verbs: Array = [{"id": "*", "label": "(any verb)"}]
			verbs.append_array(doc.options("verb"))
			v.add_child(UI.field("Verb", UI.picker(verbs, on["verb"], func(x: String): _set_on(id, "verb", x))))
			v.add_child(UI.field("Thing", UI.picker(_targets(), on["target"], func(x: String): _set_on(id, "target", x))))
			var withs: Array = [{"id": "*", "label": "(any item)"}]
			for it in doc.options("item"):
				withs.append({"id": "item:" + it["id"], "label": it["label"]})
			v.add_child(UI.field("…with item", UI.picker(withs, on.get("with", ""), func(x: String): _set_on(id, "with", x), "(nothing held)")))
		"region.enter", "region.leave":
			var rgs: Array = []
			for g in doc.room(room).get("regions", []):
				rgs.append({"id": g["id"], "label": g["id"]})
			v.add_child(UI.field("Region", UI.picker(rgs, on.get("region", ""), func(x: String): _set_on(id, "region", x))))
		"timer":
			v.add_child(UI.field("Timer", _timer_picker(on.get("timer", ""), func(x: String): _set_on(id, "timer", x))))
		"dialogue.end":
			v.add_child(UI.field("Conversation", UI.picker(doc.options("dialogue"), on.get("dialogue", ""), func(x: String): _set_on(id, "dialogue", x))))
	return v

func _timer_picker(current: String, on_pick: Callable) -> Control:
	var holder := HBoxContainer.new()
	var opts: Array = doc.options("timer")
	opts.append({"id": "__new__", "label": "(new timer…)"})
	holder.add_child(UI.picker(opts, current, func(x: String):
		if x == "__new__":
			UI.clear(holder)
			var le := UI.line("", func(t: String):
				var tid := Doc.slug(t)
				on_pick.call(tid))
			le.placeholder_text = "name the timer, press Enter"
			le.custom_minimum_size.x = 160
			holder.add_child(le)
			le.grab_focus()
		else:
			on_pick.call(x)))
	return holder

# ------------------------------------------------------------------ IF (conditions)

## Edits `owner[key]` as: nothing, one condition, or all-of several. `required` keeps an empty all-of instead of erasing.
func build_condition(owner: Variant, key: String, required: bool, owner_getter: Callable = Callable()) -> Control:
	var v := UI.column()
	var getter: Callable = owner_getter if owner_getter.is_valid() else func(): return _rule_by_id(owner["id"])
	var cond = owner.get(key, null)
	var rows: Variant = _rows_of(cond)
	if rows == null:
		v.add_child(UI.label("Complex condition (any-of / nested). Editing it here is not supported yet."))
		v.add_child(UI.button("Replace with simple conditions", func():
			_tx("Reset condition", func(): getter.call()[key] = {"all": []}, true)))
		return v
	var write := func(new_rows: Array, structural: bool):
		_tx("Edit condition", func():
			var o: Dictionary = getter.call()
			if new_rows.is_empty():
				if required:
					o[key] = {"all": []}
				else:
					o.erase(key)
			elif new_rows.size() == 1:
				o[key] = new_rows[0]
			else:
				o[key] = {"all": new_rows}, structural)
	for i in rows.size():
		v.add_child(_cond_row(rows, i, write))
	v.add_child(UI.button("+ condition", func():
		var nr: Array = rows.duplicate(true)
		nr.append(_default_cond())
		write.call(nr, true)))
	return v

func _rows_of(cond: Variant) -> Variant:
	if cond == null:
		return []
	var c: Dictionary = cond
	if c.has("all"):
		for a in c["all"]:
			if not _is_atom(a):
				return null
		return (c["all"] as Array).duplicate(true)
	return [c.duplicate(true)] if _is_atom(c) else null

func _is_atom(c: Dictionary) -> bool:
	if c.has("not"):
		return _is_atom(c["not"]) and not c["not"].has("not")
	return c.has("var") or c.has("has") or c.has("inRoom") or c.has("visited") or c.has("awarded") or c.has("fired")

func _default_cond() -> Dictionary:
	var vs: Array = doc.variables()
	if not vs.is_empty():
		return {"var": vs[0]["id"], "op": "==", "value": true if vs[0]["type"] == "bool" else (0 if vs[0]["type"] == "int" else "")}
	var items: Array = doc.options("item")
	if not items.is_empty():
		return {"has": items[0]["id"]}
	return {"inRoom": doc.room_ids()[0]}

func _cond_row(rows: Array, i: int, write: Callable) -> Control:
	var atom: Dictionary = rows[i]
	var negated: bool = atom.has("not")
	var core: Dictionary = atom["not"] if negated else atom
	var h := UI.row()
	var commit := func(new_core: Dictionary, neg: bool, structural: bool):
		var nr: Array = rows.duplicate(true)
		nr[i] = {"not": new_core} if neg else new_core
		write.call(nr, structural)
	h.add_child(UI.check("NOT", negated, func(on: bool): commit.call(core, on, false)))
	var type := "var"
	for t in ["var", "has", "inRoom", "visited", "awarded", "fired"]:
		if core.has(t):
			type = t
	h.add_child(UI.picker(COND_TYPES, type, func(t: String):
		var nc := {}
		match t:
			"var":
				nc = _default_cond() if _default_cond().has("var") else {"var": "", "op": "==", "value": true}
			"has":
				nc = {"has": (doc.options("item")[0]["id"] if not doc.options("item").is_empty() else "")}
			"inRoom", "visited":
				nc = {t: doc.room_ids()[0]}
			"awarded":
				nc = {"awarded": (doc.awards()[0]["id"] if not doc.awards().is_empty() else "")}
			"fired":
				nc = {"fired": ""}
		commit.call(nc, negated, true)))
	match type:
		"var":
			h.add_child(UI.picker(doc.options("var"), core["var"], func(x: String):
				var d: Dictionary = doc.var_def(x)
				commit.call({"var": x, "op": "==", "value": true if d.get("type", "") == "bool" else (0 if d.get("type", "") == "int" else "")}, negated, true)))
			h.add_child(UI.enum_picker(OPS_LIST, core["op"], func(x: String):
				var nc: Dictionary = core.duplicate()
				nc["op"] = x
				commit.call(nc, negated, false)))
			var t: String = doc.var_def(core["var"]).get("type", "bool")
			var setv := func(val: Variant):
				var nc2: Dictionary = core.duplicate()
				nc2["value"] = val
				commit.call(nc2, negated, false)
			if t == "bool":
				h.add_child(UI.enum_picker(["true", "false"], "true" if core["value"] == true else "false", func(x: String): setv.call(x == "true")))
			elif t == "int":
				h.add_child(UI.spin(core["value"] if typeof(core["value"]) == TYPE_INT else 0, -9999, 9999, func(x: int): setv.call(x)))
			else:
				h.add_child(UI.line(str(core["value"]), func(x: String): setv.call(x)))
		"has":
			h.add_child(UI.picker(doc.options("item"), core["has"], func(x: String): commit.call({"has": x}, negated, false)))
		"inRoom", "visited":
			h.add_child(UI.picker(doc.options("room"), core[type], func(x: String): commit.call({type: x}, negated, false)))
		"awarded":
			h.add_child(UI.picker(doc.options("award"), core["awarded"], func(x: String): commit.call({"awarded": x}, negated, false)))
		"fired":
			var rs: Array = []
			for r in get_rules.call():
				rs.append({"id": r["id"], "label": describe(r)})
			h.add_child(UI.picker(rs, core["fired"], func(x: String): commit.call({"fired": x}, negated, false)))
	h.add_child(UI.button("✕", func():
		var nr: Array = rows.duplicate(true)
		nr.remove_at(i)
		write.call(nr, true)))
	return h

# ------------------------------------------------------------------ THEN (actions)

## `get_arr` returns the live action array. `rule_id` is used only for text-key naming.
func build_actions(get_arr: Callable, rule_id: String) -> Control:
	var v := UI.column()
	var arr: Array = get_arr.call()
	for i in arr.size():
		v.add_child(_action_row(get_arr, i, rule_id))
	v.add_child(_add_action_picker(get_arr))
	return v

func _add_action_picker(get_arr: Callable) -> Control:
	var mb := MenuButton.new()
	mb.text = "+ Add action ▾"
	var pm := mb.get_popup()
	var groups := {}
	for t in ACTIONS:
		var g: String = ACTIONS[t][0]
		if not groups.has(g):
			var sub := PopupMenu.new()
			sub.name = g
			groups[g] = sub
			pm.add_child(sub)
			pm.add_submenu_item(g, g)
		var sub2: PopupMenu = groups[g]
		sub2.add_item(ACTIONS[t][1])
		sub2.set_item_metadata(sub2.item_count - 1, t)
	for g in groups:
		var sp: PopupMenu = groups[g]
		sp.index_pressed.connect(func(idx: int):
			var t: String = sp.get_item_metadata(idx)
			_tx("Add action", func(): get_arr.call().append(_default_action(t)), true))
	return mb

func _default_action(t: String) -> Dictionary:
	var a := {"do": t}
	for f in ACTIONS[t][2]:
		match f[1]:
			"speaker":
				a[f[0]] = "narrator"
			"text":
				a[f[0]] = ""
			"ms":
				a[f[0]] = 1000 if t == "startTimer" else (0 if t == "fade" else 500)
			"int":
				a[f[0]] = 1 if f[0] != "min" else 1
				if f[0] == "max":
					a[f[0]] = 3
			"bool_true":
				pass
			"var", "intvar":
				var vs: Array = doc.variables()
				var want := "int" if f[1] == "intvar" else ""
				for d in vs:
					if want == "" or d["type"] == want:
						a[f[0]] = d["id"]
						break
				if not a.has(f[0]):
					a[f[0]] = ""
			"setvalue":
				var d2: Dictionary = doc.var_def(a.get("var", ""))
				a[f[0]] = true if d2.get("type", "bool") == "bool" else (0 if d2.get("type") == "int" else "")
			"item":
				var its: Array = doc.options("item")
				a[f[0]] = its[0]["id"] if not its.is_empty() else ""
			"award":
				a[f[0]] = doc.awards()[0]["id"] if not doc.awards().is_empty() else ""
			"room":
				a[f[0]] = doc.room_ids()[0]
			"char":
				a[f[0]] = doc.options("char")[0]["id"] if not doc.options("char").is_empty() else ""
			"dialogue":
				a[f[0]] = doc.options("dialogue")[0]["id"] if not doc.options("dialogue").is_empty() else ""
			"ending":
				a[f[0]] = doc.endings()[0]["id"] if not doc.endings().is_empty() else ""
			"asset", "timer", "str", "hsref", "exref", "propref", "visref":
				a[f[0]] = ""
			"walkto":
				a[f[0]] = {"at": [160, 150]}
			"marker_of_room":
				pass
			_:
				if (f[1] as String).begins_with("enum:"):
					a[f[0]] = (f[1] as String).substr(5).split("|")[0]
	if t == "if":
		a = {"do": "if", "when": {"all": []}, "then": []}
	return a

func _action_row(get_arr: Callable, i: int, rule_id: String) -> Control:
	var a: Dictionary = get_arr.call()[i]
	var t: String = a["do"]
	var panel := PanelContainer.new()
	var v := UI.column()
	panel.add_child(v)
	var h := UI.row()
	var all: Array = []
	for k in ACTIONS:
		all.append({"id": k, "label": "%s: %s" % [ACTIONS[k][0], ACTIONS[k][1]]})
	var kind_pick := UI.picker(all, t, func(nt: String):
		_tx("Change action", func(): get_arr.call()[i] = _default_action(nt), true))
	kind_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_pick.custom_minimum_size.x = 200
	h.add_child(kind_pick)
	h.add_child(UI.button("↑", func(): _move_action(get_arr, i, -1)))
	h.add_child(UI.button("↓", func(): _move_action(get_arr, i, 1)))
	h.add_child(UI.button("✕", func(): _tx("Delete action", func(): get_arr.call().remove_at(i), true)))
	v.add_child(h)
	var set_f := func(k: String, val: Variant, structural: bool = false):
		_tx("Edit action", func():
			var act: Dictionary = get_arr.call()[i]
			if val == null:
				act.erase(k)
			else:
				act[k] = val, structural)
	if t == "if":
		v.add_child(build_condition(a, "when", true, func(): return get_arr.call()[i]))
		v.add_child(UI.label("then:"))
		v.add_child(_indent(build_actions(func(): return get_arr.call()[i]["then"], rule_id)))
		v.add_child(UI.label("else:"))
		v.add_child(_indent(build_actions(func():
			var act: Dictionary = get_arr.call()[i]
			if not act.has("else"):
				act["else"] = []
			return act["else"], rule_id)))
		return panel
	for f in ACTIONS[t][2]:
		var w := _arg_widget(a, f[0], f[1], set_f, rule_id)
		if w != null:
			v.add_child(UI.field(_arg_caption(f[0]), w, 90))
	return panel

func _arg_caption(k: String) -> String:
	return {"who": "Who", "text": "Text", "ms": "Milliseconds", "var": "Variable", "value": "Value", "item": "Item", "award": "Award",
		"room": "Room", "marker": "Arrive at", "transition": "Transition", "to": "To", "wait": "Wait until done", "dir": "Direction",
		"target": "Target", "visible": "Visible", "state": "State", "dialogue": "Conversation", "asset": "Sound/Music", "timer": "Timer",
		"ending": "Ending", "name": "Name", "amount": "Amount", "min": "Minimum", "max": "Maximum", "anim": "Animation"}.get(k, k.capitalize())

func _indent(c: Control) -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_child(c)
	return m

func _move_action(get_arr: Callable, i: int, d: int) -> void:
	var j := i + d
	if j < 0 or j >= get_arr.call().size():
		return
	_tx("Reorder action", func():
		var a: Array = get_arr.call()
		var t = a[i]
		a[i] = a[j]
		a[j] = t, true)

func _arg_widget(a: Dictionary, key: String, kind: String, set_f: Callable, rule_id: String) -> Control:
	var cur = a.get(key, null)
	match kind:
		"speaker":
			var opts: Array = [{"id": "narrator", "label": "Narrator"}]
			opts.append_array(doc.options("char"))
			return UI.picker(opts, str(cur), func(x: String): set_f.call(key, x))
		"text":
			return UI.text_area(doc.text(str(cur)) if cur != null else "", func(txt: String):
				_tx("Edit text", func():
					var act := _find_action(a)
					act[key] = doc.put_text(str(act.get(key, "")), txt, "%s.%s" % [prefix, rule_id])))
		"ms", "int":
			return UI.spin(int(cur) if cur != null else 0, -99999 if kind == "int" else 0, 600000, func(x: int): set_f.call(key, x))
		"bool_true":
			return UI.check("", cur if cur != null else true, func(on: bool): set_f.call(key, on))
		"var", "intvar":
			var vo: Array = []
			for d in doc.variables():
				if kind == "var" or d["type"] == "int":
					vo.append({"id": d["id"], "label": "%s (%s)" % [d["id"], d["type"]]})
			return UI.picker(vo, str(cur), func(x: String):
				_tx("Edit action", func():
					var act := _find_action(a)
					act[key] = x
					if act.has("value"):
						var dd: Dictionary = doc.var_def(x)
						act["value"] = true if dd.get("type", "bool") == "bool" else (0 if dd.get("type") == "int" else ""), true))
		"setvalue":
			var d: Dictionary = doc.var_def(str(a.get("var", "")))
			var t: String = d.get("type", "bool")
			if t == "bool":
				return UI.enum_picker(["true", "false"], "true" if cur == true else "false", func(x: String): set_f.call(key, x == "true"))
			if t == "int":
				return UI.spin(cur if typeof(cur) == TYPE_INT else 0, -99999, 99999, func(x: int): set_f.call(key, x))
			return UI.line(str(cur), func(x: String): set_f.call(key, x))
		"item":
			return UI.picker(doc.options("item"), str(cur), func(x: String): set_f.call(key, x))
		"award":
			return UI.picker(doc.options("award"), str(cur), func(x: String): set_f.call(key, x))
		"room":
			return UI.picker(doc.options("room"), str(cur), func(x: String):
				_tx("Edit action", func():
					var act := _find_action(a)
					act[key] = x
					act.erase("marker"), true))
		"marker_of_room":
			var rid: String = str(a.get("room", room))
			return UI.picker(doc.options("marker", rid), str(cur) if cur != null else "", func(x: String): set_f.call(key, x if x != "" else null), "(room default)")
		"char":
			return UI.picker(doc.options("char"), str(cur), func(x: String): set_f.call(key, x))
		"dialogue":
			return UI.picker(doc.options("dialogue"), str(cur), func(x: String): set_f.call(key, x))
		"ending":
			return UI.picker(doc.options("ending"), str(cur), func(x: String): set_f.call(key, x))
		"asset":
			return UI.picker(doc.options("asset"), str(cur), func(x: String): set_f.call(key, x))
		"timer":
			return _timer_picker(str(cur), func(x: String): set_f.call(key, x))
		"str":
			return UI.line(str(cur) if cur != null else "", func(x: String): set_f.call(key, x))
		"hsref", "exref":
			var k := "hotspot" if kind == "hsref" else "exit"
			var o: Array = []
			var rooms: Array = [room] if room != "" else doc.room_ids()
			for rid2 in rooms:
				for it in doc.options(k, rid2):
					o.append({"id": ("%s:%s" % [k, it["id"]]) if room != "" else "%s:%s/%s" % [k, rid2, it["id"]], "label": it["label"] + ("" if room != "" else " (%s)" % rid2)})
			return UI.picker(o, str(cur), func(x: String): set_f.call(key, x))
		"propref", "visref":
			var o2: Array = []
			if kind == "visref":
				for c in doc.options("char"):
					o2.append({"id": "char:" + c["id"], "label": "Character: " + c["label"]})
			for p in doc.room(room).get("props", []):
				o2.append({"id": "prop:" + p["id"], "label": "Prop: " + p["id"]})
			return UI.picker(o2, str(cur), func(x: String): set_f.call(key, x))
		"walkto":
			var o3: Array = []
			for m in doc.options("marker", room):
				o3.append({"id": "marker:" + m["id"], "label": "Marker: " + m["label"]})
			for hh in doc.options("hotspot", room):
				o3.append({"id": "hotspot:" + hh["id"], "label": "Hotspot: " + hh["label"]})
			var cur_id := ""
			if typeof(cur) == TYPE_DICTIONARY:
				if cur.has("marker"):
					cur_id = "marker:" + cur["marker"]
				elif cur.has("hotspot"):
					cur_id = "hotspot:" + cur["hotspot"]
			return UI.picker(o3, cur_id, func(x: String): set_f.call(key, {x.get_slice(":", 0): x.get_slice(":", 1)}))
	if kind.begins_with("enum:"):
		return UI.enum_picker(kind.substr(5).split("|"), str(cur) if cur != null else "", func(x: String): set_f.call(key, x), "" if cur != null else "(default)")
	return null

## Re-find an action dictionary after a rebuild-free edit: actions are live references, so identity is stable.
func _find_action(a: Dictionary) -> Dictionary:
	return a
