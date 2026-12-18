extends SceneTree
## Plays the tutorial game (samples/locked_room) with real pointer clicks and checks each step.
##   godot --headless --path . --script tests/run_locked_room.gd

const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")
const Search := preload("res://addons/quipquest/core/qq_search.gd")

var failures := 0
var checks := 0
var prj: RefCounted
var core: RefCounted

func eq(name: String, got: Variant, want: Variant) -> void:
	checks += 1
	if got != want:
		failures += 1
		print("FAIL %s\n   got:  %s\n   want: %s" % [name, str(got), str(want)])

func settle() -> Array:
	var out: Array = []
	for _i in 3000:
		core.advance(1)
		out.append_array(core.take_outputs())
		if core.is_waiting():
			break
	return out

func click(x: int, y: int) -> Array:
	core.input({"kind": "pointer", "x": x, "y": y, "button": "left"})
	return settle()

func verb(v: String) -> void:
	core.input({"kind": "selectVerb", "verb": v})
	settle()

func said(out: Array, key: String) -> bool:
	for o in out:
		if o["ev"] == "narrate" and o["key"] == key:
			return true
	return false

func _init() -> void:
	prj = Project.new()
	eq("project loads with no errors", prj.load_project("res://samples/locked_room"), true)
	eq("no load errors", prj.errors.size(), 0)
	core = Core.new()
	core.start(prj)
	var out := settle()
	eq("intro is narrated", said(out, "room.first_room.rule.intro.t1"), true)

	verb("use")
	out = click(160, 80)                      # the door, no key yet
	eq("locked door: no opening", said(out, "room.first_room.rule.open.t1"), false)
	eq("door still closed", core.s["vars"]["door_open"], false)

	verb("take")
	out = click(150, 136)                     # the soap
	eq("soap moved reveals key", said(out, "room.first_room.rule.soap.t1"), true)
	eq("key prop now visible", core.s["props"]["first_room/key"]["visible"], true)

	out = click(150, 138)                     # the key that was under it
	eq("key taken", said(out, "room.first_room.rule.key.t1"), true)
	eq("key is in the pocket", core.s["inventory"].has("key"), true)

	core.input({"kind": "selectItem", "item": "key"})
	settle()
	out = click(160, 80)                      # key on the door
	eq("door opens: narrator says Open", said(out, "room.first_room.rule.open.t1"), true)
	eq("narration text is Open", core.text("room.first_room.rule.open.t1"), "Open")
	eq("door_open is true", core.s["vars"]["door_open"], true)
	eq("door prop shows open state", core.s["props"]["first_room/door"]["state"], "open")
	eq("game ends with the win ending", core.s["ending"], "free")

	var s := Search.new()
	s.run(prj)
	for f in s.findings():
		print("  checker: ", f["code"], " ", f.get("verdict", ""), " ", f.get("witness", ""))

	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
