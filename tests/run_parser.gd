extends SceneTree
## Parser conformance: spec/conformance/parser/*.parser.json
##   godot --headless --path . --script tests/run_parser.gd
const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")
const Parser := preload("res://addons/quipquest/core/qq_parser.gd")
const J := preload("res://addons/quipquest/core/qq_json.gd")
const DIR := "res://spec/conformance/parser"

func _init() -> void:
	var failed := 0
	var total := 0
	for f in DirAccess.get_files_at(DIR):
		if not f.ends_with(".parser.json"):
			continue
		var suite: Dictionary = J.parse(FileAccess.get_file_as_string(DIR + "/" + f))
		var prj := Project.new()
		prj.load_project("res://" + suite["project"])
		for c in suite["cases"]:
			total += 1
			var core := Core.new()
			var sc := {"room": c["room"], "inventory": c.get("inventory", []), "vars": c.get("vars", {})}
			core.start(prj, sc)
			for _i in 200:
				core.advance(1)
				core.take_outputs()
				if core.is_waiting():
					break
			for h in c.get("disable", []):
				core.s["hs"][h] = false
			for h in c.get("enable", []):
				core.s["hs"][h] = true
			var res := Parser.parse(core, c["line"])
			var err := ""
			if c.has("expect"):
				if not res["ok"]:
					err = "failed: " + str(res)
				else:
					var e: Dictionary = res["event"]
					var want: Dictionary = c["expect"]
					if want.has("selectVerb"):
						if e["kind"] != "selectVerb" or e["verb"] != want["selectVerb"]:
							err = "got " + str(e)
					elif e["kind"] != "interact" or e["verb"] != want["verb"] or e["target"] != want["target"] or e["with"] != want["with"]:
						err = "got " + str(e)
			else:
				if res["ok"]:
					err = "should have failed, got " + str(res["event"])
				elif res["key"] != c["error"]["key"] or J.canon(res["args"]) != J.canon(c["error"]["args"]):
					err = "got " + str(res)
			if err != "":
				failed += 1
				print("FAIL ", c["name"], " (", c["line"], "): ", err)
	print("%d parser case(s), %d failed" % [total, failed])
	quit(1 if failed > 0 else 0)
