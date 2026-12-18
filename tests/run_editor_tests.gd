extends SceneTree
## Editor model tests (headless): canonical round trip, undo/redo, ops, problems.
##   godot --headless --path . --script tests/run_editor_tests.gd

const Doc := preload("res://addons/quipquest/editor/qq_doc.gd")
const Canon := preload("res://addons/quipquest/editor/qq_canon.gd")
const Ops := preload("res://addons/quipquest/editor/qq_ops.gd")
const Problems := preload("res://addons/quipquest/editor/qq_problems.gd")
const J := preload("res://addons/quipquest/core/qq_json.gd")

var failures := 0
var checks := 0

func eq(name: String, got: Variant, want: Variant) -> void:
	checks += 1
	if got != want:
		failures += 1
		print("FAIL %s\n   got:  %s\n   want: %s" % [name, str(got), str(want)])

func _init() -> void:
	for proj in ["thistlewick", "mini"]:
		var doc := Doc.new()
		eq(proj + " opens", doc.open("res://samples/" + proj), true)
		var bad := 0
		for rel in doc.files:
			var disk := FileAccess.get_file_as_string("res://samples/%s/%s" % [proj, rel])
			if Canon.format(doc.files[rel]) != disk:
				bad += 1
				print("  byte mismatch in ", rel)
		eq(proj + " canonical round trip byte-identical", bad, 0)
	_test_undo()
	_test_ops()
	_test_problems()
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _fresh() -> Doc:
	var doc := Doc.new()
	doc.open("res://samples/thistlewick")
	return doc

func _test_undo() -> void:
	var doc := _fresh()
	var before := J.canon(doc.files)
	var id := Ops.new_room(doc, "Attic")
	eq("room id from name", id, "attic")
	eq("room exists", doc.room_ids().has("attic"), true)
	eq("dirty after edit", doc.is_dirty(), true)
	Ops.add_poly(doc, "attic", "hotspot", [[10, 10], [40, 10], [40, 40]], "Old trunk")
	eq("hotspot added", doc.room("attic")["hotspots"][0]["id"], "old_trunk")
	eq("hotspot name text", doc.text(doc.room("attic")["hotspots"][0]["name"]), "Old trunk")
	doc.undo()
	eq("undo removes hotspot", doc.room("attic").has("hotspots"), false)
	doc.undo()
	eq("undo removes room + asset + text", J.canon(doc.files), before)
	doc.redo()
	doc.redo()
	eq("redo restores", doc.room("attic")["hotspots"].size(), 1)
	eq("undo stack", doc.undo_stack.size(), 2)
	# a no-op edit records nothing
	var n := doc.undo_stack.size()
	Ops.set_room_field(doc, "attic", "music", "")
	eq("no-op edit not recorded", doc.undo_stack.size(), n)
	# duplicate names get unique ids
	var a := Ops.add_poly(doc, "attic", "hotspot", [[1, 1], [5, 1], [5, 5]], "Old trunk")
	eq("unique id", a, "old_trunk_2")

func _test_ops() -> void:
	var doc := _fresh()
	var kid := Ops.add_poly(doc, "hall", "region", [[1, 1], [5, 1], [5, 5]], "Rug")
	eq("region", kid, "rug")
	Ops.set_poly(doc, "hall", "region", "rug", [[1, 1], [9, 1], [9, 9]])
	eq("set poly", Ops.find(doc, "hall", "region", "rug")["polygon"][1], [9, 1])
	Ops.add_hole(doc, "hall", "floor", [[200, 140], [210, 140], [210, 150]])
	eq("hole added", Ops.find(doc, "hall", "walkable", "floor")["holes"].size(), 2)
	Ops.set_obj_text(doc, "hall", "hotspot", "portrait", "responses.look", "A lovely frown.")
	eq("response text", doc.text(Ops.find(doc, "hall", "hotspot", "portrait")["responses"]["look"]), "A lovely frown.")
	Ops.delete_obj(doc, "hall", "region", "rug")
	eq("deleted", Ops.find(doc, "hall", "region", "rug").is_empty(), true)
	var rid := Ops.new_rule(doc, doc.room_rel("hall"), func(): return doc.files[doc.room_rel("hall")]["rules"], {"type": "room.enter"}, "welcome")
	eq("rule id", rid, "welcome")
	eq("rule ids unique across the project", Ops.new_rule(doc, doc.room_rel("hall"), func(): return doc.files[doc.room_rel("hall")]["rules"], {"type": "room.enter"}, "welcome"), "welcome_2")
	var iid := Ops.new_item(doc, "Rubber Chicken", "It squeaks.")
	eq("item", [iid, doc.text(doc.item(iid)["name"])], ["rubber_chicken", "Rubber Chicken"])
	var aw := Ops.new_award(doc, "Squeezed the chicken", 7)
	eq("award", doc.awards().back()["points"], 7)
	# save to a temp dir and reload
	var tmp := "user://qq_test_project"
	_rm_rf(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)
	for rel in doc.files:
		doc.dirty[rel] = true
	doc.root = tmp
	var written := doc.save()
	eq("saved files", written.size() > 10, true)
	var doc2 := Doc.new()
	eq("reopen saved", doc2.open(tmp), true)
	eq("round trip semantic", J.canon(doc2.files), J.canon(doc.files))
	eq("award survives", doc2.awards().back()["id"], aw)
	# deleting a room removes its file on save
	Ops.delete_room(doc2, "library")
	doc2.save()
	eq("deleted file gone", FileAccess.file_exists(tmp + "/rooms/library.room.json"), false)
	_rm_rf(tmp)

func _test_problems() -> void:
	var doc := _fresh()
	var base := Problems.check(doc)
	var errs := 0
	for p in base:
		if p["sev"] == "error":
			errs += 1
	eq("sample has no errors", errs, 0)
	Ops.delete_room(doc, "kitchen")
	var after := Problems.check(doc)
	var broken := 0
	for p in after:
		if p["sev"] == "error":
			broken += 1
	eq("deleting kitchen creates broken references", broken > 0, true)
	var bad_walk := _fresh()
	Ops.set_obj_field(bad_walk, "hall", "hotspot", "portrait", "walkTo", [5, 5])
	var found := false
	for p in Problems.check(bad_walk):
		if p["code"] == "W_WALKTO":
			found = true
	eq("walk-to outside walkable flagged", found, true)

func _rm_rf(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for d in da.get_directories():
		_rm_rf(path + "/" + d)
	for f in da.get_files():
		DirAccess.remove_absolute(path + "/" + f)
	DirAccess.remove_absolute(path)
