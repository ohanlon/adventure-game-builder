extends SceneTree
## Builds samples/locked_room from nothing, using only the calls the editor makes (qq_ops.gd), in the same
## order as docs/13-tutorial-locked-room.md. The rules are pasted in as JSON (the rule editor writes exactly this).
##   godot --headless --path . --script tools/build_locked_room.gd

const Doc := preload("res://addons/quipquest/editor/qq_doc.gd")
const Ops := preload("res://addons/quipquest/editor/qq_ops.gd")
const OUT := "res://samples/locked_room"

func _init() -> void:
	var doc := Doc.new()
	Ops.blank_project(doc, "The Locked Study", "locked_room")
	doc.root = OUT

	# Tutorial part 1-2: the player and the room
	var player := Ops.new_char(doc, "Hero", true)        # "New game..." makes these two for you
	var room := Ops.new_room(doc, "First room")
	doc.tx("start", ["game.json"], func():
		doc.files["game.json"]["startRoom"] = room
		doc.files["game.json"]["player"] = player)
	doc.tx("room name", [doc.room_rel(room)], func():
		doc.put_text(doc.room(room)["name"], "Study", ""))
	doc.tx("background colour", ["assets.json"], func():
		for a in doc.files["assets.json"]["assets"]:
			if a["id"] == "bg_first_room":
				a["placeholder"]["color"] = "#4a4a5e")
	Ops.add_hole(doc, room, "floor", [[110, 148], [210, 148], [210, 182], [110, 182]])
	var start := Ops.add_marker(doc, room, [50, 165], "Start")
	Ops.set_obj_field(doc, room, "marker", start, "dir", "e")
	Ops.set_room_field(doc, room, "firstEnterMarker", start)

	# Tutorial part 3: hotspots (the things you can click)
	var spots := [
		["Left window", [[54, 54], [86, 54], [86, 86], [54, 86]], [70, 125], "The window is painted shut.", "It will not budge."],
		["Right window", [[234, 54], [266, 54], [266, 86], [234, 86]], [250, 125], "The window is painted shut.", "It will not budge."],
		["Door", [[140, 38], [180, 38], [180, 118], [140, 118]], [160, 125], "A heavy door. It is locked.", "Locked. You need a key."],
		["Table", [[110, 140], [210, 140], [210, 182], [110, 182]], [160, 188], "A sturdy wooden table.", "You cannot carry a table."],
		["Soap", [[140, 132], [160, 132], [160, 140], [140, 140]], [160, 188], "A bar of soap. It sits oddly, as if something is under it.", ""],
		["Key", [[143, 136], [157, 136], [157, 140], [143, 140]], [160, 188], "A small brass key.", ""]]
	for s in spots:
		var id := Ops.add_poly(doc, room, "hotspot", s[1], s[0])
		Ops.set_obj_field(doc, room, "hotspot", id, "walkTo", s[2])
		Ops.set_obj_text(doc, room, "hotspot", id, "responses.look", s[3])
		if s[4] != "":
			Ops.set_obj_text(doc, room, "hotspot", id, "responses.use", s[4])
	Ops.set_obj_field(doc, room, "hotspot", "key", "enabled", false)

	# Tutorial part 4: the pictures, drawn with the Prop tool (a rectangle, then a colour)
	# name, rectangle [x, y, w, h] (drag from its top-left to its bottom-right), colour, label ("" = none)
	var shapes := [
		["Left window", [54, 38, 32, 32], "#9ad0f0", "window"],
		["Right window", [234, 38, 32, 32], "#9ad0f0", "window"],
		["Door", [140, 38, 40, 80], "#6b3f1d", "door"],
		["Left leg", [114, 150, 8, 30], "#7a5229", ""],
		["Right leg", [198, 150, 8, 30], "#7a5229", ""],
		["Table", [110, 140, 100, 10], "#a0713b", ""],
		["Soap", [140, 132, 20, 8], "#f4f0d0", "soap"],
		["Key", [143, 136, 14, 4], "#ffd700", "key"]]
	for sh in shapes:
		var pid := Ops.add_prop(doc, room, sh[1], sh[0])
		Ops.set_prop_look(doc, room, pid, "default", "color", sh[2])
		Ops.set_prop_look(doc, room, pid, "default", "label", sh[3])
	Ops.set_obj_field(doc, room, "prop", "key", "visible", false)
	var open_look := Ops.add_prop_state(doc, room, "door", "Open")    # "+ Add a look..." on the door
	Ops.set_prop_look(doc, room, "door", open_look, "color", "#101010")
	Ops.set_prop_look(doc, room, "door", open_look, "label", "open")

	# Tutorial part 5: the flag and the ending
	Ops.new_var(doc, "door open", "bool", false)
	Ops.new_item(doc, "Key", "A small brass key.")
	Ops.new_ending(doc, "Free!", "win", "The door swings wide. You step out of the locked study.")
	doc.tx("no retry", ["endings.json"], func(): doc.endings()[0]["retry"] = false)

	# Tutorial part 6: rules
	var t := func(prefix: String, s: String) -> String: return doc.put_text("", s, "room.first_room.rule." + prefix)
	doc.tx("rules", [doc.room_rel(room)], func():
		doc.files[doc.room_rel(room)]["rules"] = [
			{"id": "intro", "on": {"type": "room.firstEnter"},
				"do": [{"do": "narrate", "text": t.call("intro", "You wake in a small study. The door is locked and the windows are painted shut.")}]},
			{"id": "move_soap", "on": {"type": "interact", "verb": "take", "target": "hotspot:soap"},
				"do": [{"do": "disableHotspot", "target": "hotspot:soap"},
					{"do": "setVisible", "target": "prop:soap", "visible": false},
					{"do": "setVisible", "target": "prop:key", "visible": true},
					{"do": "enableHotspot", "target": "hotspot:key"},
					{"do": "narrate", "text": t.call("soap", "You slide the soap aside. A key was hiding under it!")}]},
			{"id": "take_key", "on": {"type": "interact", "verb": "take", "target": "hotspot:key"},
				"do": [{"do": "giveItem", "item": "key"},
					{"do": "disableHotspot", "target": "hotspot:key"},
					{"do": "setVisible", "target": "prop:key", "visible": false},
					{"do": "narrate", "text": t.call("key", "You take the key.")}]},
			{"id": "unlock_door", "on": {"type": "interact", "verb": "use", "target": "hotspot:door", "with": "item:key"},
				"when": {"var": "door_open", "op": "==", "value": false},
				"do": [{"do": "set", "var": "door_open", "value": true},
					{"do": "setProp", "target": "prop:door", "state": "open"},
					{"do": "narrate", "text": t.call("open", "Open")},
					{"do": "endGame", "ending": "free"}]}])

	var written := doc.save()
	print("wrote %d files to %s" % [written.size(), OUT])
	quit()
