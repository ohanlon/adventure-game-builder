extends RefCounted
## Inspector / page builders. Each returns a Control built from current doc data. Edits go through
## doc.tx() with `busy` set so the host does not rebuild the form under the user's cursor.

const Doc := preload("qq_doc.gd")
const Ops := preload("qq_ops.gd")
const UI := preload("qq_ui.gd")
const RulesUI := preload("qq_rules_ui.gd")

var doc: RefCounted
var busy := false
var host: Object          # main editor: provides canvas, confirm(), add_rule_for(), rebuild_soon(), select_room()

func _init(d: RefCounted, h: Object) -> void:
	doc = d
	host = h

func edit(label: String, rels: Array, fn: Callable, rebuild: bool = false) -> void:
	busy = true
	doc.tx(label, rels, fn)
	busy = false
	if rebuild:
		host.rebuild_soon()

func _title(v: Control, text: String) -> void:
	v.add_child(UI.label(text, true, Color(0.9, 0.8, 0.4)))
	v.add_child(HSeparator.new())

func _set_text(rel: String, owner_getter: Callable, field: String, value: String, prefix: String) -> void:
	edit("Edit text", [rel], func():
		var o: Dictionary = owner_getter.call()
		o[field] = doc.put_text(o.get(field, ""), value, prefix))

# ------------------------------------------------------------------ room properties

func room_form(room_id: String) -> Control:
	var rel: String = doc.room_rel(room_id)
	var r: Dictionary = doc.room(room_id)
	var v := UI.column()
	_title(v, "Room: " + doc.text(r["name"]))
	v.add_child(UI.field("Name", UI.line(doc.text(r["name"]), func(t: String):
		_set_text(rel, func(): return doc.room(room_id), "name", t, "room.%s" % room_id)
		host.refresh_tree())))
	var bgs: Array = []
	for a in doc.assets():
		if a["kind"] == "image":
			bgs.append({"id": a["id"], "label": a["id"]})
	v.add_child(UI.field("Background art", UI.picker(bgs, r["background"], func(x: String): Ops.set_room_field(doc, room_id, "background", x))))
	var bg_asset := _asset(r["background"])
	if not bg_asset.is_empty():
		var cp := ColorPickerButton.new()
		cp.color = Color(bg_asset.get("placeholder", {}).get("color", "#888888"))
		cp.custom_minimum_size.x = 60
		cp.popup_closed.connect(func():
			edit("Placeholder colour", ["assets.json"], func(): _asset(r["background"])["placeholder"]["color"] = "#" + cp.color.to_html(false)))
		v.add_child(UI.field("Placeholder colour", cp))
	v.add_child(UI.field("Width (px)", UI.spin(r.get("width", doc.files["game.json"]["resolution"]["width"]), 320, 2048, func(x: int): Ops.set_room_field(doc, room_id, "width", x if x != doc.files["game.json"]["resolution"]["width"] else null))))
	v.add_child(UI.field("Music", UI.picker(_assets_of("music"), r.get("music", ""), func(x: String): Ops.set_room_field(doc, room_id, "music", x), "(none)")))
	v.add_child(UI.field("Arrive at", UI.picker(doc.options("marker", room_id), r.get("firstEnterMarker", ""), func(x: String): Ops.set_room_field(doc, room_id, "firstEnterMarker", x), "(middle of floor)")))
	var sc: Array = r.get("scaling", [])
	if sc.size() >= 2:
		v.add_child(UI.label("Character size by depth (percent at a given y):"))
		for k in 2:
			var idx := k
			v.add_child(UI.row([UI.label("y"), UI.spin(sc[k][0], 0, 400, func(x: int): _set_scale(room_id, idx, 0, x)),
				UI.label("size %"), UI.spin(sc[k][1], 10, 400, func(x: int): _set_scale(room_id, idx, 1, x))]))
	v.add_child(HSeparator.new())
	v.add_child(UI.label("Draw with the tools above the picture. Click a shape to edit it here."))
	v.add_child(UI.button("Delete this room…", func(): host.confirm_delete("room", room_id)))
	return v

func _set_scale(room_id: String, k: int, c: int, val: int) -> void:
	edit("Edit scaling", [doc.room_rel(room_id)], func():
		var sc: Array = doc.room(room_id)["scaling"]
		sc[k][c] = val
		if sc[0][0] > sc[1][0]:
			var t = sc[0]
			sc[0] = sc[1]
			sc[1] = t)

func _asset(id: String) -> Dictionary:
	for a in doc.assets():
		if a["id"] == id:
			return a
	return {}

func _assets_of(kind: String) -> Array:
	var out: Array = []
	for a in doc.assets():
		if a["kind"] == kind:
			out.append({"id": a["id"], "label": a["id"]})
	return out

# ------------------------------------------------------------------ room objects

func object_form(room_id: String, kind: String, id: String, hole: int) -> Control:
	var rel: String = doc.room_rel(room_id)
	var o: Dictionary = Ops.find(doc, room_id, kind, id)
	var v := UI.column()
	if o.is_empty():
		return v
	var get_o := func(): return Ops.find(doc, room_id, kind, id)
	match kind:
		"hotspot", "exit":
			_title(v, "%s: %s" % [kind.capitalize(), doc.text(o["name"])])
			v.add_child(UI.field("Name", UI.line(doc.text(o["name"]), func(t: String):
				Ops.set_obj_text(doc, room_id, kind, id, "name", t)
				host.refresh_tree())))
			v.add_child(_aliases_field(doc.room_rel(room_id), get_o))
			if kind == "hotspot":
				v.add_child(UI.check("Enabled at start", o.get("enabled", true), func(on: bool): Ops.set_obj_field(doc, room_id, kind, id, "enabled", null if on else false)))
				v.add_child(UI.field("Reach", UI.enum_picker(["walk", "none"], o.get("reach", "walk"), func(x: String): Ops.set_obj_field(doc, room_id, kind, id, "reach", null if x == "walk" else x))))
				v.add_child(UI.field("Face", UI.enum_picker(["n", "ne", "e", "se", "s", "sw", "w", "nw"], o.get("faceDir", ""), func(x: String): Ops.set_obj_field(doc, room_id, kind, id, "faceDir", x if x != "" else null), "(unchanged)")))
				v.add_child(UI.label("Look says:"))
				v.add_child(UI.text_area(doc.text(o.get("responses", {}).get("look", "")), func(t: String): Ops.set_obj_text(doc, room_id, kind, id, "responses.look", t)))
				for verb in o.get("responses", {}):
					if verb == "look":
						continue
					var vb: String = verb
					v.add_child(UI.label("%s says:" % doc.label_of("verb", vb)))
					v.add_child(UI.text_area(doc.text(o["responses"][vb]), func(t: String): Ops.set_obj_text(doc, room_id, kind, id, "responses." + vb, t)))
				var add_verbs: Array = []
				for vd in doc.verbs():
					if vd["id"] not in ["walk", "inventory", "look"] and not o.get("responses", {}).has(vd["id"]):
						add_verbs.append({"id": vd["id"], "label": "+ response to " + doc.text(vd["name"])})
				if not add_verbs.is_empty():
					v.add_child(UI.picker(add_verbs, "", func(x: String):
						if x != "":
							Ops.set_obj_text(doc, room_id, kind, id, "responses." + x, "…")
							host.rebuild_soon(), "Add a response…"))
			else:
				v.add_child(UI.check("Enabled at start", o.get("enabled", true), func(on: bool): Ops.set_obj_field(doc, room_id, kind, id, "enabled", null if on else false)))
				var on_target := func(x: String):
					var change := func():
						var e: Dictionary = get_o.call()
						e["toRoom"] = x
						e.erase("toMarker")
					edit("Exit target", [rel], change, true)
				v.add_child(UI.field("Leads to", UI.picker(doc.options("room"), o["toRoom"], on_target)))
				v.add_child(UI.field("Arrives at", UI.picker(doc.options("marker", o["toRoom"]), o.get("toMarker", ""), func(x: String): Ops.set_obj_field(doc, room_id, kind, id, "toMarker", x if x != "" else null), "(middle of floor)")))
				v.add_child(UI.field("Transition", UI.enum_picker(["cut", "fade", "wipe_left", "wipe_right", "dissolve"], o.get("transition", "cut"), func(x: String): Ops.set_obj_field(doc, room_id, kind, id, "transition", null if x == "cut" else x))))
				v.add_child(UI.label("Locked unless (optional):"))
				var helper := RulesUI.new()
				helper.doc = doc
				helper.rel = rel
				helper.room = room_id
				helper.get_rules = func(): return doc.room(room_id).get("rules", [])
				helper.on_structural = func(): host.rebuild_soon()
				v.add_child(helper.build_condition(o, "when", false, get_o))
				v.add_child(UI.label("Message when locked:"))
				v.add_child(UI.text_area(doc.text(o.get("lockedText", "")), func(t: String):
					_set_text(rel, get_o, "lockedText", t, "room.%s.exit.%s" % [room_id, id])))
			var wt := UI.row([UI.label("Walk-to point: " + (str(o["walkTo"]) if o.has("walkTo") else "(automatic)")),
				UI.button("Set on picture", func(): host.canvas.set_tool("walkto")),
				UI.button("Clear", func(): Ops.set_obj_field(doc, room_id, kind, id, "walkTo", null))])
			v.add_child(wt)
			if kind == "hotspot":
				v.add_child(UI.button("New When/Then rule for this…", func(): host.add_rule_for(kind, id)))
		"marker":
			_title(v, "Marker: " + id)
			v.add_child(UI.field("Facing", UI.enum_picker(["n", "ne", "e", "se", "s", "sw", "w", "nw"], o.get("dir", "s"), func(x: String): Ops.set_obj_field(doc, room_id, kind, id, "dir", x))))
			v.add_child(UI.row([UI.label("x"), UI.spin(o["at"][0], 0, 2048, func(x: int): Ops.set_marker_at(doc, room_id, id, [x, o["at"][1]])),
				UI.label("y"), UI.spin(o["at"][1], 0, 200, func(x: int): Ops.set_marker_at(doc, room_id, id, [o["at"][0], x]))]))
			v.add_child(UI.label("Markers are where characters arrive. Exits and rules pick them by name."))
		"prop":
			_title(v, "Prop: " + id)
			v.add_child(UI.label("A coloured shape the player sees. It cannot be clicked: lay a hotspot over it for that."))
			v.add_child(UI.row([UI.label("x"), UI.spin(o["at"][0], 0, 2048, func(x: int): Ops.set_prop_at(doc, room_id, id, [x, get_o.call()["at"][1]])),
				UI.label("y"), UI.spin(o["at"][1], 0, 400, func(x: int): Ops.set_prop_at(doc, room_id, id, [get_o.call()["at"][0], x]))]))
			v.add_child(UI.label("x, y is the bottom-centre of the shape (its feet)."))
			var cur: Dictionary = Ops.prop_asset(doc, o)
			v.add_child(UI.row([UI.label("Width"), UI.spin(cur.get("width", 16), 1, 2048, func(x: int): Ops.set_prop_size(doc, room_id, id, x, Ops.prop_asset(doc, get_o.call()).get("height", 16))),
				UI.label("Height"), UI.spin(cur.get("height", 16), 1, 400, func(x: int): Ops.set_prop_size(doc, room_id, id, Ops.prop_asset(doc, get_o.call()).get("width", 16), x))]))
			v.add_child(UI.check("Visible at start", o.get("visible", true), func(on: bool): Ops.set_obj_field(doc, room_id, kind, id, "visible", null if on else false)))
			v.add_child(UI.label("Looks (rules switch between them with 'Change prop state'):"))
			for st in o["states"]:
				var sn: String = st
				var pa: Dictionary = Ops.state_asset(doc, o, sn)
				var cp := ColorPickerButton.new()
				cp.color = Color(pa.get("placeholder", {}).get("color", "#888888"))
				cp.custom_minimum_size.x = 40
				cp.popup_closed.connect(func(): Ops.set_prop_look(doc, room_id, id, sn, "color", "#" + cp.color.to_html(false)))
				var lbl := UI.line(pa.get("placeholder", {}).get("label", ""), func(t: String): Ops.set_prop_look(doc, room_id, id, sn, "label", t))
				lbl.custom_minimum_size.x = 90
				v.add_child(UI.row([UI.label(sn), cp, UI.label("label"), lbl]))
			v.add_child(UI.field("Starts as", UI.enum_picker(o["states"].keys(), o["state"], func(x: String): Ops.set_obj_field(doc, room_id, kind, id, "state", x))))
			v.add_child(UI.button("+ Add a look…", func():
				host._ask("New look", "name, e.g. open", func(n: String):
					Ops.add_prop_state(doc, room_id, id, n)
					host.rebuild_soon())))
		"walkbehind":
			_title(v, "Walk-behind")
			v.add_child(UI.field("Baseline y", UI.spin(o["baseline"], 0, 400, func(x: int): Ops.set_obj_field(doc, room_id, kind, id, "baseline", x))))
			v.add_child(UI.label("Characters standing above this line are drawn behind the shape."))
		"region":
			_title(v, "Region: " + id)
			v.add_child(UI.label("Use a When/Then rule with 'someone walks into a region' to react."))
		"walkable":
			_title(v, "Walkable area" + (" – hole" if hole >= 0 else ""))
			v.add_child(UI.label("Holes (red) are blocked. Pick the Hole tool to cut one."))
	v.add_child(UI.button("Delete (Del key)", func(): host.canvas.delete_selection()))
	return v

# ------------------------------------------------------------------ items and characters

## "Other words the player may type" for the text parser; stored as a plain word list.
func _aliases_field(rel: String, get_o: Callable) -> Control:
	var cur: Array = get_o.call().get("aliases", [])
	var f := UI.field("Typed as", UI.line(", ".join(cur), func(t: String):
		var words: Array = []
		for w in t.split(","):
			if w.strip_edges() != "":
				words.append(w.strip_edges())
		edit("Parser words", [rel], func():
			var o: Dictionary = get_o.call()
			if words.is_empty():
				o.erase("aliases")
			else:
				o["aliases"] = words)))
	f.tooltip_text = "Other words the text parser accepts for this, separated by commas."
	return f

func item_form(id: String) -> Control:
	var rel := "items/%s.item.json" % id
	var it: Dictionary = doc.item(id)
	var v := UI.column()
	_title(v, "Item: " + doc.text(it["name"]))
	v.add_child(UI.field("Name", UI.line(doc.text(it["name"]), func(t: String):
		_set_text(rel, func(): return doc.item(id), "name", t, "item.%s" % id)
		host.refresh_tree())))
	var icons: Array = _assets_of("image")
	v.add_child(UI.field("Icon art", UI.picker(icons, it["icon"], func(x: String): edit("Item icon", [rel], func(): doc.item(id)["icon"] = x))))
	v.add_child(_aliases_field(rel, func(): return doc.item(id)))
	v.add_child(UI.label("Look says:"))
	v.add_child(UI.text_area(doc.text(it.get("responses", {}).get("look", "")), func(t: String):
		edit("Item look text", [rel], func():
			var d: Dictionary = doc.item(id)
			if not d.has("responses"):
				d["responses"] = {}
			d["responses"]["look"] = doc.put_text(d["responses"].get("look", ""), t, "item.%s.look" % id))))
	v.add_child(UI.button("Delete item…", func(): host.confirm_delete("item", id)))
	return v

func char_form(id: String) -> Control:
	var rel := "characters/%s.character.json" % id
	var c: Dictionary = doc.character(id)
	var v := UI.column()
	_title(v, "Character: " + doc.text(c["name"]))
	var is_player: bool = doc.files["game.json"]["player"] == id
	v.add_child(UI.field("Name", UI.line(doc.text(c["name"]), func(t: String):
		_set_text(rel, func(): return doc.character(id), "name", t, "char.%s" % id)
		host.refresh_tree())))
	v.add_child(_aliases_field(rel, func(): return doc.character(id)))
	v.add_child(UI.check("This is the player character", is_player, func(on: bool):
		if on:
			edit("Set player", ["game.json", rel], func(): doc.files["game.json"]["player"] = id, true)))
	var cp := ColorPickerButton.new()
	cp.color = Color(c.get("speechColor", "#ffffff"))
	cp.custom_minimum_size.x = 60
	cp.popup_closed.connect(func(): edit("Speech colour", [rel], func(): doc.character(id)["speechColor"] = "#" + cp.color.to_html(false)))
	v.add_child(UI.field("Speech colour", cp))
	v.add_child(UI.field("Height (px)", UI.spin(c.get("height", 40), 8, 200, func(x: int): edit("Character height", [rel], func(): doc.character(id)["height"] = x))))
	v.add_child(UI.field("Walk speed", UI.spin(c.get("walkSpeed", 60), 10, 300, func(x: int): edit("Walk speed", [rel], func(): doc.character(id)["walkSpeed"] = x))))
	if not is_player:
		v.add_child(UI.field("Starts in", UI.picker(doc.options("room"), c.get("startRoom", ""), func(x: String):
			edit("Character start room", [rel], func():
				var d: Dictionary = doc.character(id)
				if x == "":
					d.erase("startRoom")
					d.erase("startAt")
				else:
					d["startRoom"] = x
					if not d.has("startAt"):
						d["startAt"] = [160, 150]), "(nowhere)")))
		if c.has("startRoom"):
			var at: Array = c.get("startAt", [160, 150])
			v.add_child(UI.row([UI.label("x"), UI.spin(at[0], 0, 2048, func(x: int): edit("Character position", [rel], func(): doc.character(id)["startAt"] = [x, at[1]])),
				UI.label("y"), UI.spin(at[1], 0, 200, func(x: int): edit("Character position", [rel], func(): doc.character(id)["startAt"] = [at[0], x]))]))
	v.add_child(UI.label("Look says:"))
	v.add_child(UI.text_area(doc.text(c.get("responses", {}).get("look", "")), func(t: String):
		edit("Character look text", [rel], func():
			var d: Dictionary = doc.character(id)
			if not d.has("responses"):
				d["responses"] = {}
			d["responses"]["look"] = doc.put_text(d["responses"].get("look", ""), t, "char.%s.look" % id))))
	v.add_child(UI.button("Delete character…", func(): host.confirm_delete("char", id)))
	return v

# ------------------------------------------------------------------ project-wide pages

func game_form() -> Control:
	var g: Dictionary = doc.files["game.json"]
	var v := UI.column()
	_title(v, "Game settings")
	v.add_child(UI.field("Title", UI.line(doc.text(g["title"]), func(t: String): _set_text("game.json", func(): return doc.files["game.json"], "title", t, "game"))))
	v.add_child(UI.field("Starts in room", UI.picker(doc.options("room"), g["startRoom"], func(x: String): edit("Start room", ["game.json"], func(): doc.files["game.json"]["startRoom"] = x))))
	v.add_child(UI.field("Player", UI.picker(doc.options("char"), g["player"], func(x: String): edit("Player", ["game.json"], func(): doc.files["game.json"]["player"] = x))))
	v.add_child(UI.label("Screen: %d × %d pixels" % [g["resolution"]["width"], g["resolution"]["height"]]))
	v.add_child(UI.check("Let players type commands (text parser; press Enter in the game)", g.get("ui", {}).get("parser", false), func(on: bool):
		edit("Text parser", ["game.json"], func(): doc.files["game.json"]["ui"]["parser"] = on)))
	v.add_child(UI.label("Words the text parser accepts for each verb (comma separated):", true))
	for vd in g["verbs"]:
		var vid: String = vd["id"]
		v.add_child(UI.field(doc.text(vd["name"]), UI.line(", ".join(vd.get("synonyms", [])), func(t: String):
			var words: Array = []
			for w in t.split(","):
				if w.strip_edges() != "":
					words.append(w.strip_edges())
			edit("Verb words", ["game.json"], func():
				for d in doc.files["game.json"]["verbs"]:
					if d["id"] == vid:
						if words.is_empty():
							d.erase("synonyms")
						else:
							d["synonyms"] = words))))
	v.add_child(UI.label("Default answers (used when nothing else handles a verb):", true))
	for verb in g.get("fallbacks", {}):
		var vb: String = verb
		var keys: Array = g["fallbacks"][vb]
		v.add_child(UI.label(("when you use two things" if vb == "use_with" else doc.label_of("verb", vb)) + ":"))
		for k in keys.size():
			var idx := k
			v.add_child(UI.text_area(doc.text(keys[idx]), func(t: String):
				edit("Default answer", ["game.json"], func(): doc.files["game.json"]["fallbacks"][vb][idx] = doc.put_text(doc.files["game.json"]["fallbacks"][vb][idx], t, "fb.%s" % vb)), 1))
		v.add_child(UI.button("+ another answer for " + vb, func():
			edit("Add default answer", ["game.json"], func():
				doc.files["game.json"]["fallbacks"][vb].append(doc.put_text("", "…", "fb.%s" % vb)), true)))
	return v

func variables_form() -> Control:
	var v := UI.column()
	_title(v, "Variables (flags and counters the rules can use)")
	for d in doc.variables():
		var vid: String = d["id"]
		var h := UI.row([UI.label(vid), UI.label("(" + d["type"] + ")")])
		var init = d["initial"]
		if d["type"] == "bool":
			h.add_child(UI.check("starts true", init == true, func(on: bool): _set_var_initial(vid, on)))
		elif d["type"] == "int":
			h.add_child(UI.spin(init, -9999, 9999, func(x: int): _set_var_initial(vid, x)))
		else:
			h.add_child(UI.line(str(init), func(x: String): _set_var_initial(vid, x)))
		h.add_child(UI.button("✕", func(): host.confirm_delete("var", vid)))
		v.add_child(h)
	var name_le := LineEdit.new()
	name_le.placeholder_text = "new variable name"
	var type_pick := UI.enum_picker(["bool", "int", "string"], "bool", func(_x): pass)
	v.add_child(UI.row([name_le, type_pick, UI.button("Add", func():
		if name_le.text.strip_edges() == "":
			return
		var t: String = type_pick.get_item_text(type_pick.selected)
		busy = true
		Ops.new_var(doc, name_le.text, t, false if t == "bool" else (0 if t == "int" else ""))
		busy = false
		host.rebuild_soon())]))
	return v

func _set_var_initial(id: String, val: Variant) -> void:
	edit("Variable start value", ["variables.json"], func(): doc.var_def(id)["initial"] = val)

func score_form() -> Control:
	var v := UI.column()
	_title(v, "Score")
	var total := 0
	for a in doc.awards():
		total += a["points"]
		var aid: String = a["id"]
		v.add_child(UI.row([UI.line(doc.text(a["text"]), func(t: String): edit("Award text", ["score.json"], func():
			var aw := _award(aid)
			aw["text"] = doc.put_text(aw["text"], t, "award.%s" % aid))),
			UI.spin(a["points"], 1, 999, func(x: int): edit("Award points", ["score.json"], func(): _award(aid)["points"] = x, true)),
			UI.button("✕", func(): host.confirm_delete("award", aid))]))
	var le := LineEdit.new()
	le.placeholder_text = "what the player did"
	var sp := UI.spin(5, 1, 999, func(_x): pass)
	v.add_child(UI.row([le, sp, UI.button("Add award", func():
		if le.text.strip_edges() == "":
			return
		busy = true
		Ops.new_award(doc, le.text, int(sp.value))
		busy = false
		host.rebuild_soon())]))
	var mx: int = doc.files["score.json"]["max"]
	v.add_child(UI.label("Awards add up to %d.  Maximum shown to the player: %d." % [total, mx], false, Color(1, 0.6, 0.6) if total != mx else Color(0.6, 1, 0.6)))
	if total != mx:
		v.add_child(UI.button("Set maximum to %d" % total, func():
			busy = true
			Ops.sync_score_max(doc)
			busy = false
			host.rebuild_soon()))
	return v

func _award(id: String) -> Dictionary:
	for a in doc.awards():
		if a["id"] == id:
			return a
	return {}

func endings_form() -> Control:
	var v := UI.column()
	_title(v, "Endings and death screens")
	for e in doc.endings():
		var eid: String = e["id"]
		v.add_child(UI.label("%s (%s)" % [doc.text(e["title"]), e["kind"]], true))
		v.add_child(UI.field("Kind", UI.enum_picker(["death", "failure", "win"], e["kind"], func(x: String): edit("Ending kind", ["endings.json"], func(): _ending(eid)["kind"] = x))))
		v.add_child(UI.field("Title", UI.line(doc.text(e["title"]), func(t: String): edit("Ending title", ["endings.json"], func():
			var en := _ending(eid)
			en["title"] = doc.put_text(en["title"], t, "ending.%s.title" % eid)))))
		v.add_child(UI.text_area(doc.text(e["text"]), func(t: String): edit("Ending text", ["endings.json"], func():
			var en := _ending(eid)
			en["text"] = doc.put_text(en["text"], t, "ending.%s.text" % eid)), 3))
		v.add_child(UI.check("Offer instant retry", e.get("retry", true), func(on: bool): edit("Ending retry", ["endings.json"], func(): _ending(eid)["retry"] = on)))
		v.add_child(UI.button("Delete this ending…", func(): host.confirm_delete("ending", eid)))
		v.add_child(HSeparator.new())
	var le := LineEdit.new()
	le.placeholder_text = "new ending title"
	var kp := UI.enum_picker(["death", "failure", "win"], "death", func(_x): pass)
	v.add_child(UI.row([le, kp, UI.button("Add", func():
		if le.text.strip_edges() == "":
			return
		busy = true
		Ops.new_ending(doc, le.text, kp.get_item_text(kp.selected), "Describe what happened.")
		busy = false
		host.rebuild_soon())]))
	return v

func _ending(id: String) -> Dictionary:
	for e in doc.endings():
		if e["id"] == id:
			return e
	return {}

func assets_form() -> Control:
	var v := UI.column()
	_title(v, "Art and sound")
	v.add_child(UI.label("Anything without a file shows as a coloured placeholder, so the game is playable before art exists."))
	for a in doc.assets():
		var aid: String = a["id"]
		var h := UI.row([UI.label("%s [%s]" % [aid, a["kind"]])])
		h.custom_minimum_size.x = 300
		var cp := ColorPickerButton.new()
		cp.color = Color(a.get("placeholder", {}).get("color", "#888888"))
		cp.custom_minimum_size.x = 40
		cp.popup_closed.connect(func(): edit("Placeholder colour", ["assets.json"], func():
			var asset := _asset(aid)
			if not asset.has("placeholder"):
				asset["placeholder"] = {}
			asset["placeholder"]["color"] = "#" + cp.color.to_html(false)))
		h.add_child(cp)
		h.add_child(UI.line(a.get("file", ""), func(t: String): edit("Asset file", ["assets.json"], func():
			var asset := _asset(aid)
			if t == "":
				asset.erase("file")
			else:
				asset["file"] = t), "file in assets/ (blank = placeholder)"))
		v.add_child(h)
	return v
