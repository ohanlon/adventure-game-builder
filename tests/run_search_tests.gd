extends SceneTree
## Checker (state search) tests. A tiny hand-built game where every answer is known, plus the sample.
##   godot --headless --path . --script tests/run_search_tests.gd

const Doc := preload("res://addons/quipquest/editor/qq_doc.gd")
const Ops := preload("res://addons/quipquest/editor/qq_ops.gd")
const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Search := preload("res://addons/quipquest/core/qq_search.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")

var failures := 0
var checks := 0

func eq(name: String, got: Variant, want: Variant) -> void:
	checks += 1
	if got != want:
		failures += 1
		print("FAIL %s\n   got:  %s\n   want: %s" % [name, str(got), str(want)])

func _codes(s: RefCounted) -> Dictionary:
	var m := {}
	for f in s.findings():
		m[f["code"]] = f
	return m

func _tiny(with_lever: bool) -> Dictionary:
	var doc := Doc.new()
	Ops.blank_project(doc, "Tiny", "tiny")
	var player := Ops.new_char(doc, "Hero", true)
	var room := Ops.new_room(doc, "Cell")
	Ops.new_room(doc, "Vault")                      # no exit leads here
	Ops.new_item(doc, "Gold", "Shiny.")             # never given
	Ops.new_award(doc, "Found a button", 10)
	Ops.new_award(doc, "Impossible", 5)             # never awarded
	Ops.sync_score_max(doc)
	Ops.new_ending(doc, "You win", "win", "Hooray.")
	Ops.new_var(doc, "jammed", "bool", false)
	doc.tx("setup", ["game.json"], func():
		doc.files["game.json"]["startRoom"] = room
		doc.files["game.json"]["player"] = player)
	Ops.add_poly(doc, room, "hotspot", [[100, 60], [140, 60], [140, 90]], "Button")
	Ops.add_poly(doc, room, "hotspot", [[200, 60], [240, 60], [240, 90]], "Lever")
	var rules: Array = [{"id": "press", "on": {"type": "interact", "verb": "use", "target": "hotspot:button"},
		"when": {"var": "jammed", "op": "==", "value": false},
		"do": [{"do": "award", "award": "found_a_button"}, {"do": "endGame", "ending": "you_win"}]}]
	if with_lever:
		rules.append({"id": "pull", "on": {"type": "interact", "verb": "use", "target": "hotspot:lever"},
			"do": [{"do": "set", "var": "jammed", "value": true}]})
	doc.tx("rules", [doc.room_rel(room)], func(): doc.files[doc.room_rel(room)]["rules"] = rules)
	return doc.files

func _search(files: Dictionary) -> RefCounted:
	var prj := Project.new()
	prj.load_files(files)
	var s := Search.new()
	s.run(prj)
	return s

func _init() -> void:
	var s := _search(_tiny(false))
	var c := _codes(s)
	eq("tiny: search finishes", s.exhausted, true)
	eq("tiny: nothing unmodelled", s.unmodelled.size(), 0)
	eq("tiny: win is reachable", c.has("S_WIN_OK"), true)
	eq("tiny: win witness", c["S_WIN_OK"]["witness"], ["use hotspot:cell/button"])
	eq("tiny: vault unreachable, proven", c["S_ROOM_UNREACHABLE"]["verdict"], "PROVEN")
	eq("tiny: gold unobtainable, proven", c["S_ITEM_UNOBTAINABLE"]["verdict"], "PROVEN")
	eq("tiny: unreachable award, proven", c["S_AWARD_UNREACHABLE"]["verdict"], "PROVEN")
	eq("tiny: score cannot reach declared max, proven", c["S_SCORE_SHORT"]["verdict"], "PROVEN")
	eq("tiny: no soft-lock", c.has("S_NO_SOFTLOCK"), true)
	var s2 := _search(_tiny(true))
	var c2 := _codes(s2)
	eq("lever: soft-lock found", c2.has("S_SOFTLOCK"), true)
	eq("lever: soft-lock proven", c2["S_SOFTLOCK"]["verdict"], "PROVEN")
	eq("lever: witness is pulling the lever", c2["S_SOFTLOCK"]["witness"], ["use hotspot:cell/lever"])
	# a bound turns "proven" into "not found within bound"
	var prj := Project.new()
	prj.load_files(_tiny(true))
	var s3 := Search.new()
	s3.max_states = 2
	s3.run(prj)
	eq("bound: not exhausted", s3.exhausted, false)
	eq("bound: negative claims downgraded", s3.never_verdict(), "NOT-FOUND-WITHIN-BOUND")
	# the sample: complete search, full score and a win both proven by witness
	var prj2 := Project.new()
	prj2.load_project("res://samples/thistlewick")
	var s4 := Search.new()
	s4.run(prj2)
	var c4 := _codes(s4)
	eq("sample: search complete", s4.exhausted, true)
	eq("sample: full score proven", c4["S_SCORE_OK"]["verdict"], "PROVEN")
	eq("sample: win proven", c4["S_WIN_OK"]["verdict"], "PROVEN")
	eq("sample: no unreachable rooms or items", c4.has("S_ROOM_UNREACHABLE") or c4.has("S_ITEM_UNOBTAINABLE"), false)
	eq("sample: honest about regions and random", s4.unmodelled.size(), 2)
	# replay the sample's win witness in a fresh core, as a player would: it really wins
	var core := Core.new()
	core.start(prj2, {})
	_run_idle(core)
	for step in c4["S_WIN_OK"]["witness"]:
		var picks: Array = []
		var txt: String = step
		if "  (choices: " in txt:
			var parts := txt.split("  (choices: ")
			txt = parts[0]
			for n in parts[1].trim_suffix(")").split(","):
				picks.append(int(n) - 1)
		var w := txt.split(" with ")
		var vt := w[0].split(" ", false, 1)
		core.input({"kind": "interact", "verb": vt[0], "target": vt[1], "with": w[1] if w.size() > 1 else ""})
		core.advance(1)
		for p in picks:
			_run_idle(core)
			core.input({"kind": "chooseOption", "index": p})
			core.advance(1)
		_run_idle(core)
	eq("sample: witness replays to the win ending", core.s["ending"], "win_trousers")
	eq("sample: witness replays to full score", core.score(), 50)
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _run_idle(core: RefCounted) -> void:
	for _i in 20000:
		if core.is_waiting() and core.s["timers"].is_empty():
			return
		core.advance(1)
		core.outputs.clear()
		if core.seq != null and core.seq["block"] != null and core.seq["block"].get("skip", false):
			core.input({"kind": "skip"})
		if core.seq != null and core.seq["block"] != null and core.seq["block"]["kind"] == "choice":
			return
