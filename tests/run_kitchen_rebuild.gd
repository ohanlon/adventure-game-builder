extends SceneTree
## Acceptance test for phase 3: delete Kitchen, rebuild it using only the editor's ops (the same calls the
## UI makes), then replay the winning playthrough and compare progress against the original.
##   godot --headless --path . --script tests/run_kitchen_rebuild.gd

const Doc := preload("res://addons/quipquest/editor/qq_doc.gd")
const Ops := preload("res://addons/quipquest/editor/qq_ops.gd")
const Problems := preload("res://addons/quipquest/editor/qq_problems.gd")
const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")
const J := preload("res://addons/quipquest/core/qq_json.gd")

var failures := 0
var checks := 0

func eq(name: String, got: Variant, want: Variant) -> void:
	checks += 1
	if got != want:
		failures += 1
		print("FAIL %s\n   got:  %s\n   want: %s" % [name, str(got), str(want)])

func _init() -> void:
	var doc := Doc.new()
	doc.open("res://samples/thistlewick")
	var inputs: Dictionary = J.parse(FileAccess.get_file_as_string("res://spec/conformance/cases/sample_win/inputs.json"))
	var want := _play(doc.files, inputs)
	eq("original wins with 50 points", want["score"], 50)
	var k: Dictionary = J.parse(J.canon(doc.room("kitchen")))   # deep copy of the original room

	Ops.delete_room(doc, "kitchen")
	var probs := Problems.check(doc)
	var broken := 0
	for p in probs:
		if p["sev"] == "error":
			broken += 1
	eq("deleting Kitchen is reported as broken references", broken > 0, true)

	# --- rebuild: every call below is something the editor UI does
	eq("new room slugs to the old id", Ops.new_room(doc, "Kitchen"), "kitchen")
	Ops.set_room_field(doc, "kitchen", "firstEnterMarker", k["firstEnterMarker"])
	for m in k["markers"]:
		var id := Ops.add_marker(doc, "kitchen", m["at"], m["id"].replace("_", " "))
		eq("marker id " + id, id, m["id"])
		Ops.set_obj_field(doc, "kitchen", "marker", id, "dir", m["dir"])
	for h in k["hotspots"]:
		var id := Ops.add_poly(doc, "kitchen", "hotspot", h["polygon"], h["id"].capitalize())
		eq("hotspot id " + id, id, h["id"])
		Ops.set_obj_field(doc, "kitchen", "hotspot", id, "walkTo", h["walkTo"])
		Ops.set_obj_text(doc, "kitchen", "hotspot", id, "responses.look", doc.text(h["responses"]["look"]))
	for e in k["exits"]:
		var id := Ops.add_poly(doc, "kitchen", "exit", e["polygon"], e["id"].replace("_", " "))
		eq("exit id " + id, id, e["id"])
		Ops.set_obj_field(doc, "kitchen", "exit", id, "toRoom", e["toRoom"])
		Ops.set_obj_field(doc, "kitchen", "exit", id, "toMarker", e["toMarker"])
		Ops.set_obj_field(doc, "kitchen", "exit", id, "walkTo", e["walkTo"])
	# rules: the rule editor writes exactly this JSON; here it is pasted in one edit
	doc.tx("Rebuild kitchen rules", [doc.room_rel("kitchen")], func():
		doc.files[doc.room_rel("kitchen")]["rules"] = k["rules"])

	var still := 0
	for p in Problems.check(doc):
		if p["sev"] == "error":
			still += 1
	eq("no errors after rebuild", still, 0)
	var got := _play(doc.files, inputs)
	eq("rebuilt game: same score", got["score"], want["score"])
	eq("rebuilt game: same awards and endings, in order", got["events"], want["events"])
	eq("rebuilt game: same room path", got["rooms"], want["rooms"])
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _play(files: Dictionary, inputs: Dictionary) -> Dictionary:
	var prj := Project.new()
	if not prj.load_files(files):
		return {"score": -1, "events": [str(prj.errors)], "rooms": []}
	var core := Core.new()
	core.start(prj, {})
	var events: Array = []
	var rooms: Array = []
	var score := 0
	for step in inputs["steps"]:
		_apply(core, step)
		for o in core.take_outputs():
			match o["ev"]:
				"room.enter": rooms.append(o["room"])
				"score": 
					events.append("score:" + str(o.get("award", o)))
					score = int(o.get("total", score))
				"ending": events.append("ending:" + str(o.get("ending", o.get("id", ""))))
	return {"score": score, "events": events, "rooms": rooms}

func _apply(core: RefCounted, step: Dictionary) -> String:
	if step.has("advance"):
		core.advance(step["advance"])
	elif step.has("untilIdle"):
		for _i in step["untilIdle"]:
			if core.is_waiting():
				return ""
			core.advance(1)
		if not core.is_waiting():
			return "untilIdle: not idle after %d ticks" % step["untilIdle"]
	else:
		var ev: Dictionary = {}
		if step.has("pointer"):
			ev = {"kind": "pointer", "x": step["pointer"]["x"], "y": step["pointer"]["y"], "button": step["pointer"].get("button", "left")}
		elif step.has("selectVerb"):
			ev = {"kind": "selectVerb", "verb": step["selectVerb"]}
		elif step.has("selectItem"):
			ev = {"kind": "selectItem", "item": step["selectItem"] if step["selectItem"] != null else ""}
		elif step.has("interact"):
			ev = {"kind": "interact", "verb": step["interact"]["verb"], "target": step["interact"]["target"], "with": step["interact"].get("with", "")}
		elif step.has("chooseOption"):
			ev = {"kind": "chooseOption", "index": step["chooseOption"]}
		elif step.has("skip"):
			ev = {"kind": "skip"}
		elif step.has("save"):
			ev = {"kind": "save", "slot": step["save"]}
		elif step.has("restore"):
			ev = {"kind": "restore", "slot": step["restore"]}
		elif step.has("retry"):
			ev = {"kind": "retry"}
		else:
			return "unknown step " + str(step)
		core.input(ev)
		core.advance(1)
	return ""
