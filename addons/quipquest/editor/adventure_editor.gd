extends VBoxContainer
## The "Adventure" main screen: project tree, room canvas, forms, rules, dialogue, problems.
## It is a plain Control built in code so it also runs outside the Godot editor (tests, screenshots).

const Doc := preload("qq_doc.gd")
const Canon := preload("qq_canon.gd")
const Ops := preload("qq_ops.gd")
const UI := preload("qq_ui.gd")
const Forms := preload("qq_forms.gd")
const RulesUI := preload("qq_rules_ui.gd")
const DialogueUI := preload("qq_dialogue_ui.gd")
const Canvas := preload("qq_room_canvas.gd")
const Problems := preload("qq_problems.gd")
const Project := preload("../core/qq_project.gd")
const Search := preload("../core/qq_search.gd")

var doc: RefCounted
var forms: RefCounted
var canvas: Control
var tree: Tree
var center: Control
var inspector_box: VBoxContainer
var inspector_scroll: ScrollContainer
var problems_list: ItemList
var status: Label
var coords: Label
var path_edit: LineEdit
var undo_btn: Button
var redo_btn: Button
var tool_buttons := {}
var cur_page := ""
var cur_id := ""
var problems: Array = []
var _pending_rebuild := false
var _problem_timer: Timer
var _dialog_holder: Node

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_chrome()

func open_project(path: String) -> bool:
	if doc == null:
		doc = Doc.new()
		doc.changed.connect(_on_doc_changed)
		forms = Forms.new(doc, self)
	if not doc.open(path):
		_status("Could not open a game project in " + path)
		return false
	path_edit.text = path
	refresh_tree()
	var rooms: Array = doc.room_ids()
	if not rooms.is_empty():
		_open("room", doc.files["game.json"].get("startRoom", rooms[0]) if doc.room_ids().has(doc.files["game.json"].get("startRoom", "")) else rooms[0])
	_run_problems()
	_status("Opened %s" % path)
	return true

# ------------------------------------------------------------------ chrome

func _build_chrome() -> void:
	var bar := UI.row()
	path_edit = LineEdit.new()
	path_edit.custom_minimum_size.x = 280
	path_edit.text = "res://samples/thistlewick"
	bar.add_child(path_edit)
	bar.add_child(UI.button("Open", func(): open_project(path_edit.text)))
	bar.add_child(UI.button("New game…", _new_game))
	bar.add_child(UI.button("Save", save))
	bar.add_child(UI.button("Save as…", _save_as_dialog))
	undo_btn = UI.button("Undo", func(): doc.undo())
	redo_btn = UI.button("Redo", func(): doc.redo())
	bar.add_child(undo_btn)
	bar.add_child(redo_btn)
	bar.add_child(UI.button("▶ Play", func(): play({})))
	bar.add_child(UI.button("▶ Play from here…", _play_from_here_dialog))
	bar.add_child(UI.button("Check", _run_problems))
	bar.add_child(UI.button("Deep check", deep_check))
	status = UI.label("")
	bar.add_child(status)
	add_child(bar)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	tree = Tree.new()
	tree.custom_minimum_size.x = 190
	tree.hide_root = true
	tree.item_selected.connect(_on_tree_selected)
	split.add_child(tree)
	var right_split := HSplitContainer.new()
	right_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right_split)
	center = MarginContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_split.add_child(center)
	inspector_scroll = ScrollContainer.new()
	inspector_scroll.custom_minimum_size.x = 260
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inspector_box = UI.column()
	inspector_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.add_child(inspector_box)
	right_split.add_child(inspector_scroll)
	problems_list = ItemList.new()
	problems_list.custom_minimum_size.y = 150
	problems_list.item_activated.connect(_on_problem_activated)
	add_child(problems_list)
	_dialog_holder = Node.new()
	add_child(_dialog_holder)
	_problem_timer = Timer.new()
	_problem_timer.one_shot = true
	_problem_timer.wait_time = 0.6
	_problem_timer.timeout.connect(_run_problems)
	add_child(_problem_timer)

func _status(t: String) -> void:
	status.text = "  " + t

func _shortcut_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.ctrl_pressed and not get_viewport().gui_get_focus_owner() is LineEdit and not get_viewport().gui_get_focus_owner() is TextEdit:
		match ev.keycode:
			KEY_Z:
				doc.undo()
				get_viewport().set_input_as_handled()
			KEY_Y:
				doc.redo()
				get_viewport().set_input_as_handled()
			KEY_S:
				save()
				get_viewport().set_input_as_handled()

# ------------------------------------------------------------------ tree

func refresh_tree() -> void:
	var keep := cur_page + ":" + cur_id
	tree.clear()
	var root := tree.create_item()
	_leaf(root, "Game settings", {"page": "game", "id": ""})
	var rooms := tree.create_item(root)
	rooms.set_text(0, "Rooms")
	for id in doc.room_ids():
		_leaf(rooms, doc.text(doc.room(id)["name"]), {"page": "room", "id": id})
	_leaf(rooms, "+ New room…", {"page": "new_room", "id": ""})
	var chars := tree.create_item(root)
	chars.set_text(0, "Characters")
	for c in doc.options("char"):
		_leaf(chars, c["label"], {"page": "char", "id": c["id"]})
	_leaf(chars, "+ New character…", {"page": "new_char", "id": ""})
	var items := tree.create_item(root)
	items.set_text(0, "Items")
	for c in doc.options("item"):
		_leaf(items, c["label"], {"page": "item", "id": c["id"]})
	_leaf(items, "+ New item…", {"page": "new_item", "id": ""})
	var dl := tree.create_item(root)
	dl.set_text(0, "Conversations")
	for c in doc.options("dialogue"):
		_leaf(dl, c["label"], {"page": "dialogue", "id": c["id"]})
	_leaf(dl, "+ New conversation…", {"page": "new_dialogue", "id": ""})
	_leaf(root, "Global rules", {"page": "global_rules", "id": ""})
	_leaf(root, "Variables", {"page": "vars", "id": ""})
	_leaf(root, "Score", {"page": "score", "id": ""})
	_leaf(root, "Endings & deaths", {"page": "endings", "id": ""})
	_leaf(root, "Art & sound", {"page": "assets", "id": ""})
	var it := tree.get_root().get_first_child()
	while it != null:
		_select_matching(it, keep)
		it = it.get_next()

func _select_matching(it: TreeItem, keep: String) -> void:
	var md = it.get_metadata(0)
	if md != null and md["page"] + ":" + md["id"] == keep:
		it.select(0)
		return
	var ch := it.get_first_child()
	while ch != null:
		_select_matching(ch, keep)
		ch = ch.get_next()

func _leaf(parent: TreeItem, text: String, md: Dictionary) -> void:
	var t := tree.create_item(parent)
	t.set_text(0, text)
	t.set_metadata(0, md)

func _on_tree_selected() -> void:
	var it := tree.get_selected()
	if it == null or it.get_metadata(0) == null:
		return
	var md: Dictionary = it.get_metadata(0)
	match md["page"]:
		"new_room":
			_ask("New room", "Room name", func(n: String): _open("room", Ops.new_room(doc, n)))
		"new_char":
			_ask("New character", "Character name", func(n: String): _open("char", Ops.new_char(doc, n)))
		"new_item":
			_ask("New item", "Item name", func(n: String): _open("item", Ops.new_item(doc, n, "Describe the item.")))
		"new_dialogue":
			_ask("New conversation", "Conversation name", func(n: String): _open("dialogue", Ops.new_dialogue(doc, n)))
		_:
			_open(md["page"], md["id"])

# ------------------------------------------------------------------ pages

func _open(page: String, id: String) -> void:
	cur_page = page
	cur_id = id
	if canvas != null and is_instance_valid(canvas) and canvas.doc != null and canvas.doc.changed.is_connected(canvas._on_doc_changed):
		pass
	UI.clear(center)
	UI.clear(inspector_box)
	canvas = null
	tool_buttons.clear()
	inspector_scroll.visible = page == "room"
	match page:
		"room":
			_build_room_page(id)
		"dialogue":
			var d := DialogueUI.new()
			d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			d.setup(doc, id)
			_scrolled(d)
		"global_rules":
			_build_global_rules()
		_:
			var page_ctl: Control
			match page:
				"game": page_ctl = forms.game_form()
				"char": page_ctl = forms.char_form(id)
				"item": page_ctl = forms.item_form(id)
				"vars": page_ctl = forms.variables_form()
				"score": page_ctl = forms.score_form()
				"endings": page_ctl = forms.endings_form()
				"assets": page_ctl = forms.assets_form()
				_: page_ctl = UI.label("")
			_scrolled(page_ctl)

func _scrolled(c: Control) -> void:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)
	center.add_child(sc)

func _build_global_rules() -> void:
	var rel := ""
	for r in doc.files:
		if (r as String).begins_with("rules/"):
			rel = r
			break
	if rel == "":
		rel = "rules/global.rules.json"
		doc.files[rel] = {"formatVersion": Doc.FV, "rules": []}
		doc.dirty[rel] = true
	var ru := RulesUI.new()
	ru.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var r2 := rel
	ru.setup(doc, rel, func(): return doc.files[r2]["rules"], "", "rules")
	_scrolled(ru)

func _build_room_page(room_id: String) -> void:
	var v := VSplitContainer.new()
	center.add_child(v)
	var top := UI.column()
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(top)
	var tools := UI.row()
	var grp := ButtonGroup.new()
	for t in [["select", "Select / move"], ["hotspot", "Hotspot"], ["exit", "Exit"], ["walkable", "Walkable"], ["hole", "Hole"],
			["walkbehind", "Walk-behind"], ["region", "Region"], ["marker", "Marker"], ["prop", "Prop"]]:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		b.button_group = grp
		b.button_pressed = t[0] == "select"
		var tn: String = t[0]
		b.pressed.connect(func(): canvas.set_tool(tn))
		tools.add_child(b)
		tool_buttons[tn] = b
	tools.add_child(UI.button("−", func(): canvas.set_zoom(canvas.zoom - 1)))
	tools.add_child(UI.label("zoom"))
	tools.add_child(UI.button("+", func(): canvas.set_zoom(canvas.zoom + 1)))
	coords = UI.label("x,y")
	tools.add_child(coords)
	top.add_child(tools)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas = Canvas.new()
	canvas.setup(doc)
	canvas.open_room(room_id)
	canvas.selection_changed.connect(_refresh_inspector)
	canvas.prop_drawn.connect(func(rect: Array):
		_ask("New prop", "name, e.g. Door", func(n: String):
			var pid := Ops.add_prop(doc, room_id, rect, n)
			canvas.sel = {"kind": "prop", "id": pid, "hole": -1}
			canvas.queue_redraw()
			_refresh_inspector()))
	canvas.hovered.connect(func(x: int, y: int): coords.text = "  %d, %d" % [x, y])
	canvas.tool_changed.connect(func(t: String):
		if tool_buttons.has(t):
			tool_buttons[t].button_pressed = true
		elif tool_buttons.has("select"):
			tool_buttons["select"].button_pressed = true)
	sc.add_child(canvas)
	top.add_child(sc)
	var bottom := ScrollContainer.new()
	bottom.custom_minimum_size.y = 150
	bottom.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var ru := RulesUI.new()
	ru.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rel: String = doc.room_rel(room_id)
	ru.setup(doc, rel, func():
		var r: Dictionary = doc.room(room_id)
		if not r.has("rules"):
			r["rules"] = []
		return r["rules"], room_id, "room.%s" % room_id)
	bottom.add_child(ru)
	v.add_child(bottom)
	_refresh_inspector()

func _refresh_inspector() -> void:
	if cur_page != "room" or canvas == null:
		return
	UI.clear(inspector_box)
	if canvas.sel.is_empty():
		inspector_box.add_child(forms.room_form(cur_id))
	else:
		inspector_box.add_child(forms.object_form(cur_id, canvas.sel["kind"], canvas.sel["id"], canvas.sel.get("hole", -1)))

func add_rule_for(kind: String, id: String) -> void:
	var rel: String = doc.room_rel(cur_id)
	var ev := {"type": "interact", "verb": "use", "target": "%s:%s" % [kind, id]}
	Ops.new_rule(doc, rel, func():
		var r: Dictionary = doc.room(cur_id)
		if not r.has("rules"):
			r["rules"] = []
		return r["rules"], ev, "rule " + id)
	_status("Rule added at the end of this room's rules list.")

# ------------------------------------------------------------------ change handling

func _on_doc_changed() -> void:
	undo_btn.disabled = not doc.can_undo()
	redo_btn.disabled = not doc.can_redo()
	undo_btn.tooltip_text = doc.undo_label()
	_status(("● unsaved changes" if doc.is_dirty() else "saved"))
	_problem_timer.start()
	if not forms.busy:
		rebuild_soon()

func rebuild_soon() -> void:
	if _pending_rebuild:
		return
	_pending_rebuild = true
	_do_rebuild.call_deferred()

func _do_rebuild() -> void:
	_pending_rebuild = false
	if cur_page == "room" and canvas != null:
		_refresh_inspector()
	elif cur_page not in ["room", "dialogue", "global_rules"]:
		_open(cur_page, cur_id)
	refresh_tree_keep()

func refresh_tree_keep() -> void:
	var sel := tree.get_selected()
	var scroll := tree.get_scroll()
	refresh_tree()
	tree.scroll_to_item(tree.get_selected()) if tree.get_selected() != null and scroll.y == 0 else null

# ------------------------------------------------------------------ problems

func _run_problems() -> void:
	problems = Problems.check(doc)
	_show_problems()

func _show_problems() -> void:
	var rank := {"error": 0, "warning": 1, "info": 2}
	var buckets: Array = [[], [], []]
	for p in problems:
		buckets[rank[p["sev"]]].append(p)
	problems = buckets[0] + buckets[1] + buckets[2]   # errors first, original order kept inside each group
	problems_list.clear()
	var errs := 0
	var warns := 0
	for p in problems:
		var mark: String = {"error": "✖ ", "warning": "▲ ", "info": "ⓘ "}[p["sev"]]
		var tag: String = (" [%s]" % p["verdict"]) if p.get("verdict", "") != "" else ""
		problems_list.add_item(mark + p["msg"] + tag)
		var w: Array = p.get("witness", [])
		if not w.is_empty():
			var steps: Array = []
			for i in w.size():
				steps.append("%d. %s" % [i + 1, w[i]])
			problems_list.set_item_tooltip(problems_list.item_count - 1, "A play-through that shows this:\n" + "\n".join(steps))
		match p["sev"]:
			"error": errs += 1
			"warning": warns += 1
	if problems.is_empty():
		problems_list.add_item("✔ No structural problems found. Press Deep check to search for unwinnable games.")
	_status("%d errors, %d warnings" % [errs, warns])

## Plays the game by search (reachability, winnability, soft-locks). Blocks the editor for up to ~20 seconds.
func deep_check() -> void:
	problems = Problems.check(doc)
	var prj := Project.new()
	if not prj.load_files(doc.files):
		_show_problems()
		_status("Fix the errors above first: the game does not load.")
		return
	_status("Searching… (up to 20 seconds)")
	await get_tree().process_frame
	var s := Search.new()
	var t0 := Time.get_ticks_msec()
	s.should_stop = func(): return Time.get_ticks_msec() - t0 > 20000
	s.run(prj)
	for f in s.findings():
		var p: Dictionary = f.duplicate()
		for k in ["room", "kind", "id"]:
			if not p.has(k):
				p[k] = ""
		problems.append(p)
	_show_problems()

func _on_problem_activated(i: int) -> void:
	if i >= problems.size():
		return
	var p: Dictionary = problems[i]
	if p["room"] != "" and doc.room_ids().has(p["room"]):
		_open("room", p["room"])
		refresh_tree()
		if p["kind"] != "" and canvas != null:
			canvas.sel = {"kind": p["kind"], "id": p["id"], "hole": -1}
			canvas.queue_redraw()
			_refresh_inspector()

# ------------------------------------------------------------------ dialogs

func _ask(title: String, caption: String, on_ok: Callable) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = title
	var le := LineEdit.new()
	le.placeholder_text = caption
	le.custom_minimum_size.x = 260
	dlg.add_child(le)
	dlg.confirmed.connect(func():
		if le.text.strip_edges() != "":
			on_ok.call(le.text.strip_edges())
		dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	_dialog_holder.add_child(dlg)
	dlg.popup_centered()
	le.grab_focus()

func confirm_delete(kind: String, id: String) -> void:
	var uses: Array = doc.usages(id)
	var msg := "Delete %s '%s'?" % [kind, id]
	if not uses.is_empty():
		msg += "\n\nStill referenced in:\n" + "\n".join(uses.slice(0, 8))
		if uses.size() > 8:
			msg += "\n… and %d more" % (uses.size() - 8)
	msg += "\n\n(You can undo this.)"
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = msg
	dlg.confirmed.connect(func():
		delete_thing(kind, id)
		dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	_dialog_holder.add_child(dlg)
	dlg.popup_centered()

func delete_thing(kind: String, id: String) -> void:
	match kind:
		"room":
			Ops.delete_room(doc, id)
			cur_page = ""
			refresh_tree()
			var rs: Array = doc.room_ids()
			if not rs.is_empty():
				_open("room", rs[0])
		"item":
			doc.tx("Delete item", ["items/%s.item.json" % id], func(): doc.files.erase("items/%s.item.json" % id))
			_open("game", "")
		"char":
			doc.tx("Delete character", ["characters/%s.character.json" % id], func(): doc.files.erase("characters/%s.character.json" % id))
			_open("game", "")
		"var":
			doc.tx("Delete variable", ["variables.json"], func():
				var arr: Array = doc.files["variables.json"]["variables"]
				for i in arr.size():
					if arr[i]["id"] == id:
						arr.remove_at(i)
						break)
		"award":
			doc.tx("Delete award", ["score.json"], func():
				var arr: Array = doc.files["score.json"]["awards"]
				for i in arr.size():
					if arr[i]["id"] == id:
						arr.remove_at(i)
						break)
		"ending":
			doc.tx("Delete ending", ["endings.json"], func():
				var arr: Array = doc.files["endings.json"]["endings"]
				for i in arr.size():
					if arr[i]["id"] == id:
						arr.remove_at(i)
						break)

# ------------------------------------------------------------------ file operations

func save() -> void:
	var w: Array = doc.save()
	_status("Saved %d file(s)" % w.size())

func _save_as_dialog() -> void:
	_ask("Save project as", "folder, e.g. res://my_game", func(p: String): save_as(p))

func save_as(path: String) -> void:
	var src: String = doc.root
	doc.root = path.trim_suffix("/")
	for rel in doc.files:
		doc.dirty[rel] = true
	doc.save()
	_copy_dir(src + "/assets", doc.root + "/assets")
	path_edit.text = doc.root
	_status("Saved a copy to " + doc.root)

func _copy_dir(from: String, to: String) -> void:
	var da := DirAccess.open(from)
	if da == null:
		return
	DirAccess.make_dir_recursive_absolute(to)
	for f in da.get_files():
		DirAccess.copy_absolute(from + "/" + f, to + "/" + f)
	for d in da.get_directories():
		_copy_dir(from + "/" + d, to + "/" + d)

func _new_game() -> void:
	_ask("New game", "title of your game", func(title: String):
		doc = Doc.new()
		doc.changed.connect(_on_doc_changed)
		forms = Forms.new(doc, self)
		Ops.blank_project(doc, title, Doc.slug(title))
		var player := Ops.new_char(doc, "Hero", true)
		var room := Ops.new_room(doc, "First room")
		doc.files["game.json"]["startRoom"] = room
		doc.files["game.json"]["player"] = player
		doc.root = "res://games/" + Doc.slug(title)
		path_edit.text = doc.root
		doc.dirty["game.json"] = true
		refresh_tree()
		_open("room", room)
		_status("New game started. Use Save to write it to " + doc.root))

# ------------------------------------------------------------------ play

## Writes the in-memory project to user://qq_preview and launches the runtime on it.
func play(scenario: Dictionary) -> int:
	var dir := "user://qq_preview"
	DirAccess.make_dir_recursive_absolute(dir)
	_clear_preview(dir)
	for rel in doc.files:
		var p: String = dir + "/" + rel
		DirAccess.make_dir_recursive_absolute(p.get_base_dir())
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string(Canon.format(doc.files[rel]))
		f.close()
	_copy_dir(doc.root + "/assets", dir + "/assets")
	var args: Array = ["--path", ProjectSettings.globalize_path("res://"), "--", "--game=" + dir]
	if not scenario.is_empty():
		var f2 := FileAccess.open(dir + "/scenario.json", FileAccess.WRITE)
		f2.store_string(Canon.format(scenario))
		f2.close()
		args.append("--scenario=" + dir + "/scenario.json")
	var pid := OS.create_instance(args)
	_status("Started the game (process %d)" % pid)
	return pid

func _clear_preview(dir: String) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for d in da.get_directories():
		_clear_preview(dir + "/" + d)
		DirAccess.remove_absolute(dir + "/" + d)
	for f in da.get_files():
		DirAccess.remove_absolute(dir + "/" + f)

func _play_from_here_dialog() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Play from here"
	dlg.ok_button_text = "Play"
	var v := UI.column()
	var state := {"room": cur_id if cur_page == "room" else doc.files["game.json"]["startRoom"], "marker": "", "items": [], "vars": {}}
	var marker_holder := HBoxContainer.new()
	var fill_markers := func():
		UI.clear(marker_holder)
		marker_holder.add_child(UI.picker(doc.options("marker", state["room"]), state["marker"], func(x: String): state["marker"] = x, "(room default)"))
	v.add_child(UI.field("Room", UI.picker(doc.options("room"), state["room"], func(x: String):
		state["room"] = x
		state["marker"] = ""
		fill_markers.call())))
	fill_markers.call()
	v.add_child(UI.field("Arrive at", marker_holder))
	v.add_child(UI.label("Player is carrying:", true))
	for it in doc.options("item"):
		var iid: String = it["id"]
		v.add_child(UI.check(it["label"], false, func(on: bool):
			if on:
				state["items"].append(iid)
			else:
				state["items"].erase(iid)))
	v.add_child(UI.label("Flags that are already true:", true))
	for d in doc.variables():
		if d["type"] == "bool":
			var vid: String = d["id"]
			v.add_child(UI.check(vid, false, func(on: bool): state["vars"][vid] = on))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(380, 360)
	sc.add_child(v)
	dlg.add_child(sc)
	dlg.confirmed.connect(func():
		var scen := {"formatVersion": Doc.FV, "room": state["room"]}
		if state["marker"] != "":
			scen["marker"] = state["marker"]
		scen["inventory"] = state["items"]
		scen["vars"] = state["vars"]
		play(scen)
		dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	_dialog_holder.add_child(dlg)
	dlg.popup_centered()
