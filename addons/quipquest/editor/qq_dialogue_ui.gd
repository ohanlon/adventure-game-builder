extends HBoxContainer
## Branching conversation editor: nodes on the left; lines, options, conditions and results on the right.

const Doc := preload("qq_doc.gd")
const UI := preload("qq_ui.gd")
const RulesUI := preload("qq_rules_ui.gd")

var doc: RefCounted
var dlg_id := ""
var node_id := ""
var helper: Control
var _busy := false
var _left: VBoxContainer
var _right: VBoxContainer

func setup(d: RefCounted, id: String) -> void:
	doc = d
	dlg_id = id
	var dd: Dictionary = doc.dialogue(id)
	node_id = dd["start"]
	helper = RulesUI.new()
	helper.doc = doc
	helper.rel = _rel()
	helper.room = ""
	helper.prefix = "dlg." + id
	helper.get_rules = func(): return []
	helper.on_structural = func(): _rebuild.call_deferred()
	_left = UI.column()
	_left.custom_minimum_size.x = 170
	_right = UI.column()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_left)
	add_child(VSeparator.new())
	add_child(_right)
	doc.changed.connect(func():
		if not _busy:
			_rebuild.call_deferred())
	_rebuild()

func _rel() -> String:
	return "dialogues/%s.dialogue.json" % dlg_id

func _d() -> Dictionary:
	return doc.dialogue(dlg_id)

func _node(id: String) -> Dictionary:
	for n in _d().get("nodes", []):
		if n["id"] == id:
			return n
	return {}

func _edit(label: String, fn: Callable, structural: bool = false) -> void:
	_busy = true
	doc.tx(label, [_rel()], fn)
	_busy = false
	if structural:
		_rebuild.call_deferred()

func _rebuild() -> void:
	if _d().is_empty():
		return
	if _node(node_id).is_empty():
		node_id = _d()["start"]
	UI.clear(_left)
	UI.clear(_right)
	_left.add_child(UI.label("Conversation: " + dlg_id, true, Color(0.9, 0.8, 0.4)))
	var nodes: Array = []
	for n in _d()["nodes"]:
		nodes.append({"id": n["id"], "label": n["id"]})
	_left.add_child(UI.field("Starts at", UI.picker(nodes, _d()["start"], func(x: String): _edit("Dialogue start", func(): _d()["start"] = x), "")))
	for n in _d()["nodes"]:
		var nid: String = n["id"]
		var b := Button.new()
		b.text = ("● " if nid == node_id else "  ") + nid
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			node_id = nid
			_rebuild.call_deferred())
		_left.add_child(b)
	var le := LineEdit.new()
	le.placeholder_text = "new node name"
	_left.add_child(le)
	_left.add_child(UI.button("+ Add node", func():
		if le.text.strip_edges() == "":
			return
		var nid := Doc.unique(Doc.slug(le.text), _ids())
		_edit("Add dialogue node", func(): _d()["nodes"].append({"id": nid, "do": [], "options": []}))
		node_id = nid
		_rebuild.call_deferred()))
	if _d()["nodes"].size() > 1:
		_left.add_child(UI.button("Delete this node", func():
			_edit("Delete dialogue node", func():
				var arr: Array = _d()["nodes"]
				for i in arr.size():
					if arr[i]["id"] == node_id:
						arr.remove_at(i)
						break
				if _d()["start"] == node_id:
					_d()["start"] = arr[0]["id"], true)))
	_right.add_child(UI.label("Node: " + node_id, true))
	_right.add_child(UI.label("First, these things happen (lines spoken before the choices):"))
	var nref := func(): return _node(node_id)
	_right.add_child(helper.build_actions(func(): return nref.call().get("do", []), "n_" + node_id))
	_right.add_child(UI.label("Then the player may choose:", true))
	var opts: Array = _node(node_id).get("options", [])
	for i in opts.size():
		_right.add_child(_option_panel(i))
	var ole := LineEdit.new()
	ole.placeholder_text = "text of a new choice"
	_right.add_child(UI.row([ole, UI.button("+ Add choice", func():
		if ole.text.strip_edges() == "":
			return
		var taken: Array = []
		for o in _node(node_id).get("options", []):
			taken.append(o["id"])
		var oid := Doc.unique(Doc.slug(ole.text).substr(0, 24), taken)
		var add_it := func():
			var n := _node(node_id)
			if not n.has("options"):
				n["options"] = []
			n["options"].append({"id": oid, "text": doc.put_text("", ole.text, "dlg.%s.%s" % [dlg_id, node_id]), "do": []})
		_edit("Add choice", add_it, true))]))

func _ids() -> Array:
	var out: Array = []
	for n in _d()["nodes"]:
		out.append(n["id"])
	return out

func _option_panel(i: int) -> Control:
	var o: Dictionary = _node(node_id)["options"][i]
	var oid: String = o["id"]
	var get_o := func():
		for x in _node(node_id)["options"]:
			if x["id"] == oid:
				return x
		return {}
	var box := PanelContainer.new()
	var v := UI.column()
	box.add_child(v)
	v.add_child(UI.row([UI.label("Choice %d" % (i + 1), true),
		UI.button("↑", func(): _move(i, -1)), UI.button("↓", func(): _move(i, 1)),
		UI.button("✕", func(): _edit("Delete choice", func(): _node(node_id)["options"].remove_at(i), true))]))
	v.add_child(UI.text_area(doc.text(o["text"]), func(t: String): _edit("Choice text", func():
		var x: Dictionary = get_o.call()
		x["text"] = doc.put_text(x["text"], t, "dlg.%s.%s" % [dlg_id, node_id]))))
	v.add_child(UI.check("Only offer once (remembered)", o.get("once", false), func(on: bool): _edit("Choice once", func():
		var x: Dictionary = get_o.call()
		if on:
			x["once"] = true
		else:
			x.erase("once"))))
	v.add_child(UI.label("Only if:"))
	v.add_child(helper.build_condition(o, "when", false, get_o))
	v.add_child(UI.label("Then:"))
	v.add_child(helper.build_actions(func(): return get_o.call()["do"], "o_" + oid))
	var gotos: Array = [{"id": "$end", "label": "end the conversation"}]
	for n in _d()["nodes"]:
		gotos.append({"id": n["id"], "label": "go to node: " + n["id"]})
	v.add_child(UI.field("Afterwards", UI.picker(gotos, o.get("goto", ""), func(x: String): _edit("Choice goto", func():
		var xo: Dictionary = get_o.call()
		if x == "":
			xo.erase("goto")
		else:
			xo["goto"] = x), "stay on this node")))
	return box

func _move(i: int, d: int) -> void:
	var j := i + d
	var arr: Array = _node(node_id)["options"]
	if j < 0 or j >= arr.size():
		return
	_edit("Reorder choices", func():
		var a: Array = _node(node_id)["options"]
		var t = a[i]
		a[i] = a[j]
		a[j] = t, true)
