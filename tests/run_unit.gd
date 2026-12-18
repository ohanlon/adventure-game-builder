extends SceneTree
## Hand-computed unit tests (independent of the conformance traces, which the core itself produced).
##   godot --headless --path . --script tests/run_unit.gd

const Geo := preload("res://addons/quipquest/core/qq_geo.gd")
const Txt := preload("res://addons/quipquest/core/qq_text.gd")
const J := preload("res://addons/quipquest/core/qq_json.gd")
const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Core := preload("res://addons/quipquest/core/qq_core.gd")

var failures := 0
var checks := 0

func eq(name: String, got: Variant, want: Variant) -> void:
	checks += 1
	if got != want:
		failures += 1
		print("FAIL %s\n   got:  %s\n   want: %s" % [name, str(got), str(want)])

func _init() -> void:
	var sq := [[0, 0], [10, 0], [10, 10], [0, 10]]
	# --- numbers
	eq("isqrt 0", Geo.isqrt(0), 0)
	eq("isqrt 99", Geo.isqrt(99), 9)
	eq("isqrt 100", Geo.isqrt(100), 10)
	eq("isqrt big", Geo.isqrt(999999999999), 999999)
	eq("floor_div -7/2", Geo.floor_div(-7, 2), -4)
	eq("round_div 7/2", Geo.round_div(7, 2), 4)
	eq("round_div -7/2", Geo.round_div(-7, 2), -3)
	# --- polygon classification (0 outside, 1 boundary, 2 inside)
	eq("inside", Geo.classify(5, 5, 1, sq), 2)
	eq("edge", Geo.classify(10, 5, 1, sq), 1)
	eq("corner", Geo.classify(0, 0, 1, sq), 1)
	eq("outside", Geo.classify(11, 5, 1, sq), 0)
	eq("scaled inside", Geo.classify(25, 25, 5, sq), 2)   # (5,5) at scale 5
	# --- segments with a hole
	var areas := [{"polygon": [[0, 0], [100, 0], [100, 100], [0, 100]], "holes": [[[40, 40], [60, 40], [60, 60], [40, 60]]]}]
	eq("seg across hole invalid", Geo.segment_valid([10, 50], [90, 50], areas), false)
	eq("seg beside hole valid", Geo.segment_valid([10, 10], [90, 10], areas), true)
	eq("seg along hole edge valid", Geo.segment_valid([40, 40], [60, 40], areas), true)
	eq("seg through hole centre invalid", Geo.segment_valid([30, 70], [70, 30], areas), false)
	eq("seg touching hole corner valid", Geo.segment_valid([30, 50], [50, 30], areas), true)
	# --- paths
	var p1 := Geo.find_path(areas, [10, 50], [90, 50])
	eq("path around hole, tie goes to lowest node number", p1["path"], [[10, 50], [40, 40], [60, 40], [90, 50]])
	eq("direct path", Geo.find_path(areas, [10, 10], [90, 10])["path"], [[10, 10], [90, 10]])
	# --- two overlapping polygons form one space (segment spans both)
	var two := [{"polygon": [[0, 0], [50, 0], [50, 50], [0, 50]]}, {"polygon": [[40, 0], [100, 0], [100, 50], [40, 50]]}]
	eq("union segment", Geo.segment_valid([5, 25], [95, 25], two), true)
	var gap := [{"polygon": [[0, 0], [40, 0], [40, 50], [0, 50]]}, {"polygon": [[60, 0], [100, 0], [100, 50], [60, 50]]}]
	eq("gap segment", Geo.segment_valid([5, 25], [95, 25], gap), false)
	eq("gap path blocked", Geo.find_path(gap, [5, 25], [95, 25])["blocked"], true)
	# --- snap
	eq("snap inside", Geo.snap(areas, [5, 5]), [5, 5])
	eq("snap outside", Geo.snap(areas, [150, 50]), [100, 50])
	eq("snap into hole", Geo.snap(areas, [50, 45]), [50, 40])
	# --- scaling and facing
	var bands := [[100, 50], [200, 100]]
	eq("scale clamp low", Geo.scale_pct(bands, 50), 50)
	eq("scale mid", Geo.scale_pct(bands, 150), 75)
	eq("scale clamp high", Geo.scale_pct(bands, 300), 100)
	eq("scaled rounding", Geo.scaled(33, 50), 17)
	eq("dir e", Geo.dir_of(10, 1, "s"), "e")
	eq("dir se", Geo.dir_of(10, 8, "s"), "se")
	eq("dir n", Geo.dir_of(1, -10, "s"), "n")
	# --- walking: 30 px/s -> 256 fx/tick * (30*256/30=256): exactly 1 px per tick
	var steps := Geo.simulate_walk([[0, 0], [10, 0]], 30, [], "s")
	eq("walk ticks", steps.size(), 10)
	eq("walk end", [steps[9][0] >> 8, steps[9][1] >> 8], [10, 0])
	# --- text
	eq("wrap simple", Txt.wrap("aaa bbb ccc", 42), ["aaa bbb", "ccc"])           # 7 chars per line
	eq("wrap hard break", Txt.wrap("abcdefghij", 24), ["abcd", "efgh", "ij"])  # 4 chars per line
	eq("wrap newline", Txt.wrap("a\nb", 60), ["a", "b"])
	eq("interpolate", Txt.interpolate("{x} {{y}} {z}", {"x": 5}), "5 {y} {z}")
	eq("interpolate bool", Txt.interpolate("{b}", {"b": true}), "true")
	eq("box", Txt.box_size(["abc", "abcdef"]), [36, 18])
	# --- json / hash
	eq("canon sorts keys", J.canon({"b": 1, "a": [true, null, "x\n"]}), "{\"a\":[true,null,\"x\\n\"],\"b\":1}")
	eq("sha256 abc", J.sha256_hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
	eq("intify", J.intify({"a": [1.0, 2.0]}), {"a": [1, 2]})
	# --- project loading
	var prj := Project.new()
	eq("sample loads", prj.load_project("res://samples/thistlewick"), true)
	eq("sample errors", prj.errors, [])
	eq("sample score sums", prj.warnings, [])
	var mini := Project.new()
	eq("mini loads", mini.load_project("res://samples/mini"), true)
	eq("mini requires engine work", mini.game["requiresEngineWork"], true)
	eq("sample is portable", prj.game["requiresEngineWork"], false)
	var bad := Project.new()
	eq("missing project fails", bad.load_project("res://samples/nope"), false)
	# --- rng: xorshift32 from seed 1 -> 270369, then 67634689 (computed independently in Python)
	var c := Core.new()
	c.start(mini)
	eq("rng 1", c._rng(1 << 31), 270369)
	eq("rng 2", c._rng(1 << 31), 67634689)
	# --- determinism and save round trip
	var h1 := _play_start("res://samples/thistlewick")
	var h2 := _play_start("res://samples/thistlewick")
	eq("same inputs same hash", h1, h2)
	var core := Core.new()
	core.start(prj)
	core.advance(300)
	var hash_before := core.state_hash()
	var save := core.to_save("t")
	var text := J.canon(save)
	var parsed: Dictionary = J.parse(text)
	var core2 := Core.new()
	core2.start(prj)
	core2.load_save(parsed)
	eq("save round trip hash", core2.state_hash(), hash_before)
	# --- core purity lint
	for f in DirAccess.get_files_at("res://addons/quipquest/core"):
		if not f.ends_with(".gd"):
			continue
		var src := FileAccess.get_file_as_string("res://addons/quipquest/core/" + f)
		for line in src.split("\n"):
			var code := line.split("#")[0]
			for bad_word in ["randf", "randi(", "Time.", "OS.", "Input.", "extends Node", "get_tree", "await "]:
				if bad_word in code:
					failures += 1
					print("FAIL purity: %s uses '%s': %s" % [f, bad_word, code.strip_edges()])
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _play_start(path: String) -> String:
	var p := Project.new()
	p.load_project(path)
	var core := Core.new()
	core.start(p)
	core.advance(400)
	core.input({"kind": "interact", "verb": "take", "target": "hotspot:hall/duster", "with": ""})
	core.advance(200)
	return core.state_hash()
