extends SceneTree
## Headless conformance runner (spec/conformance/README.md).
##   godot --headless --path . --script tests/run_conformance.gd -- [--update] [--case name]
## Each case: spec/conformance/cases/<name>/{case.json, inputs.json, expected.trace.jsonl}

const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")
const J := preload("res://addons/quipquest/core/qq_json.gd")
const CASES := "res://spec/conformance/cases"

func _init() -> void:
	var update := false
	var only := ""
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--update":
			update = true
		elif args[i] == "--case":
			i += 1
			only = args[i]
		i += 1
	var names: Array = []
	for d in DirAccess.get_directories_at(CASES):
		if only == "" or d == only:
			names.append(d)
	names.sort()
	var failed := 0
	for n in names:
		var r := _run_case(n, update)
		print(("PASS " if r == "" else "FAIL ") + n + ("" if r == "" else "  -> " + r))
		if r != "":
			failed += 1
	print("%d case(s), %d failed" % [names.size(), failed])
	quit(1 if failed > 0 else 0)

func _run_case(name: String, update: bool) -> String:
	var dir := CASES + "/" + name
	var meta: Dictionary = J.parse(FileAccess.get_file_as_string(dir + "/case.json"))
	var inputs: Dictionary = J.parse(FileAccess.get_file_as_string(dir + "/inputs.json"))
	var prj := Project.new()
	if not prj.load_project("res://" + meta["project"]):
		return "project load errors: " + str(prj.errors)
	var core := Core.new()
	var scenario: Dictionary = {}
	if meta.has("scenario"):
		scenario = J.parse(FileAccess.get_file_as_string("res://" + meta["scenario"]))
	core.start(prj, scenario)
	var lines: Array = []
	var n := 0
	for step in inputs["steps"]:
		lines.append(J.canon({"tick": core.tick, "ev": "step", "n": n}))
		n += 1
		var err := _apply(core, step)
		if err != "":
			lines.append(J.canon({"tick": core.tick, "ev": "error", "code": "E_RUNNER", "message": err}))
			for o in core.take_outputs():
				lines.append(J.canon(o))
			break
		for o in core.take_outputs():
			lines.append(J.canon(o))
		lines.append(J.canon({"tick": core.tick, "ev": "state.hash", "hash": core.state_hash()}))
		if core.failed != "":
			break
	var text := "\n".join(lines) + "\n"
	var path := dir + "/expected.trace.jsonl"
	if update:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		return ""
	if not FileAccess.file_exists(path):
		return "no expected.trace.jsonl (run with --update, then review it by hand)"
	var exp_lines := FileAccess.get_file_as_string(path).split("\n")
	var got_lines := text.split("\n")
	for k in range(maxi(exp_lines.size(), got_lines.size())):
		var e: String = exp_lines[k] if k < exp_lines.size() else "<end>"
		var g: String = got_lines[k] if k < got_lines.size() else "<end>"
		if e != g:
			return "line %d differs\n    expected: %s\n    actual:   %s" % [k + 1, e, g]
	return ""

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
		elif step.has("type"):
			ev = {"kind": "type", "text": step["type"]}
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
