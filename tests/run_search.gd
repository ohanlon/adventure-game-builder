extends SceneTree
## Runs the state search on a project and prints the findings.
##   godot --headless --path . --script tests/run_search.gd -- res://samples/thistlewick
const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Search := preload("res://addons/quipquest/core/qq_search.gd")
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var prj := Project.new()
	prj.load_project(args[0] if args.size() > 0 else "res://samples/thistlewick")
	var s := Search.new()
	if args.size() > 1: s.max_states = int(args[1])
	var t := Time.get_ticks_msec()
	s.run(prj)
	print(s.stats)
	print("time ms: ", Time.get_ticks_msec() - t)
	for f in s.findings():
		print("[%s/%s] %s %s" % [f["sev"], f["verdict"], f["msg"], ("\n      " + "\n      ".join(f["witness"])) if not f["witness"].is_empty() and f["code"] in ["S_SOFTLOCK"] else ""])
	quit()
