extends RefCounted
## Bounded state-space search over the real game core (spec section "checker").
## It plays the game the way a person could (interact inputs and dialogue choices), remembers every
## distinct game state it reaches, and reports what it found with a verdict for each claim:
##   PROVEN                  the search finished, nothing it cannot model is in the game: the claim is certain.
##   NOT-FOUND-WITHIN-BOUND  the search stopped at a bound before finishing: nothing found, but not a proof.
##   UNKNOWN                 the game uses something the search does not model (listed in `unmodelled`).
## A reachable thing is always PROVEN, because the search holds a play-through that reaches it (a witness).

const Core := preload("qq_core.gd")
const J := preload("qq_json.gd")

var max_states := 30000
var should_stop: Callable      # optional: returns true to stop early (the caller owns the clock; the core uses none)

var prj: RefCounted
var core: RefCounted
var nodes: Array = []        # {full, parent, act, score, room, ending, kids}
var index := {}              # state key -> node index
var unmodelled: Array = []   # reasons the search is not exact for this game
var exhausted := false
var capped_settle := 0       # number of actions whose follow-up never became stable
var rooms_seen := {}
var items_seen := {}
var awards_seen := {}
var endings_seen := {}       # ending id -> node index of first arrival
var max_score := 0
var max_score_node := 0
var explored := 0
var stats := ""
var total_ticks := 0
var settles := 0

func run(project: RefCounted) -> void:
	prj = project
	core = Core.new()
	_scan_unmodelled()
	core.start(prj, {})
	var start_list: Array = []
	_settle(core, [], {}, start_list)
	var q: Array = []
	for r in start_list:
		var n := _add(r, -1, "start")
		if n >= 0:
			q.append(n)
	var head := 0
	while head < q.size():
		if nodes.size() >= max_states or (should_stop.is_valid() and should_stop.call()):
			break
		var cur: int = q[head]
		head += 1
		explored += 1
		if nodes[cur]["ending"] != "":
			continue
		for ev in _candidates(cur):
			core.restore_full(nodes[cur]["full"])
			core.input(ev)
			core.advance(1)
			var outs: Array = []
			var action_text := "%s %s%s" % [ev["verb"], ev["target"], (" with " + ev["with"]) if ev["with"] != "" else ""]
			_settle(core, [], {}, outs)
			for r in outs:
				var picks: Array = r["picks"]
				var n := _add(r, cur, action_text + ("  (choices: %s)" % ",".join(picks.map(func(p): return str(p + 1))) if not picks.is_empty() else ""))
				if n >= 0:
					q.append(n)
				elif n == -2:
					pass
	stats = "%d expanded, %d ticks, %d settles" % [head, total_ticks, settles]
	exhausted = head >= q.size() and nodes.size() < max_states

# ------------------------------------------------------------------ what the search cannot model

func _scan_unmodelled() -> void:
	var found := {}
	var scan := func(v: Variant, self_ref: Callable):
		if typeof(v) == TYPE_DICTIONARY:
			var d: Variant = v.get("do", "")
			if typeof(d) == TYPE_STRING and d == "random":
				found["the 'random' action (outcomes depend on the random seed; one fixed seed is explored)"] = true
			if (typeof(d) == TYPE_STRING and d == "custom") or v.has("custom"):
				found["a custom action or condition (engine-specific; not modelled)"] = true
			var t: String = str(v.get("type", ""))
			if t.begins_with("region."):
				found["rules triggered by walking into or out of a region (the search does not walk)"] = true
			for k in v:
				self_ref.call(v[k], self_ref)
		elif typeof(v) == TYPE_ARRAY:
			for e in v:
				self_ref.call(e, self_ref)
	for rid in prj.rooms:
		scan.call(prj.rooms[rid].get("rules", []), scan)
	scan.call(prj.global_rules, scan)
	for d in prj.dialogues:
		scan.call(prj.dialogues[d], scan)
	unmodelled = found.keys()

# ------------------------------------------------------------------ states

func _key(c: RefCounted) -> String:
	var k: Dictionary = c.canonical()
	for id in k["chars"]:
		k["chars"][id].erase("at")
		k["chars"][id].erase("dir")
	var fired: Array = k["fired"].keys()   # only "has it ever fired" is observable by conditions
	fired.sort()
	k["fired"] = fired
	for f in ["fbc", "rng", "scroll", "locked", "music"]:
		k.erase(f)
	k["inventory"] = (k["inventory"] as Array).duplicate()
	(k["inventory"] as Array).sort()
	return JSON.stringify(k, "", true).md5_text()

## Returns the node index, or -1 when the state was already known.
func _add(r: Dictionary, parent: int, act: String) -> int:
	var k: String = r["key"]
	if index.has(k):
		if parent >= 0:
			nodes[index[k]]["in"].append(parent)
		return -1
	var m: Dictionary = r["meta"]
	var n := {"full": r["full"], "parent": parent, "act": act, "score": m["score"], "room": m["room"],
		"ending": m["ending"], "in": [parent] if parent >= 0 else []}
	if n["ending"] != "":
		n["full"] = {}
	nodes.append(n)
	var idx := nodes.size() - 1
	index[k] = idx
	for room in m["visited"]:
		rooms_seen[room] = true
	rooms_seen[m["room"]] = true
	for it in m["inventory"]:
		items_seen[it] = true
	for a in m["awarded"]:
		awards_seen[a] = true
	if n["ending"] != "" and not endings_seen.has(n["ending"]):
		endings_seen[n["ending"]] = idx
	if m["score"] > max_score:
		max_score = m["score"]
		max_score_node = idx
	return idx

# ------------------------------------------------------------------ playing

## Runs until the game needs input. Dialogue choices fork: every outcome is appended to `out`.
func _settle(c: RefCounted, picks: Array, seen: Dictionary, out: Array) -> void:
	settles += 1
	var n := 0
	while true:
		if c.failed != "":
			capped_settle += 1
			return
		if c.s["ending"] != "":
			break
		if c.is_waiting() and (c.s["timers"].is_empty() or _at_choice(c)):
			break
		# jump over a plain wait (speech, pause) when nothing else is moving: nothing observable happens in it
		if c.seq != null and c.seq["block"] != null and c.seq["block"]["kind"] == "until" and c.walks.is_empty() \
				and c.s["timers"].is_empty() and c.queue.is_empty() and c.pending.is_empty():
			var left: int = c.seq["block"]["t"] - c.tick - 1
			if left > 0:
				c.tick += left
		c.advance(1)
		total_ticks += 1
		c.outputs.clear()
		if c.seq != null and c.seq["block"] != null and c.seq["block"].get("skip", false):
			c.input({"kind": "skip"})
		n += 1
		if n > 6000:
			capped_settle += 1
			return
	if _at_choice(c):
		var pos: Array = []
		for f in c.seq["frames"]:
			pos.append([f.get("pc", 0), f.get("dlg", ""), f.get("node", ""), f.get("phase", "")])
		var k := _key(c) + JSON.stringify(pos).md5_text()
		if seen.has(k):
			return
		seen[k] = true
		var full: Dictionary = c.save_full()
		var count: int = c.seq["frames"].back()["vis"].size()
		for i in count:
			c.restore_full(full)
			c.input({"kind": "chooseOption", "index": i})
			c.advance(1)
			var p2 := picks.duplicate()
			p2.append(i)
			_settle(c, p2, seen, out)
		return
	out.append({"full": c.save_full(), "picks": picks, "key": _key(c), "meta": {
		"score": c.score(), "room": c.s["room"], "ending": c.s["ending"], "visited": c.s["visited"].keys(),
		"inventory": c.s["inventory"].duplicate(), "awarded": c.s["awarded"].keys()}})

func _at_choice(c: RefCounted) -> bool:
	return c.seq != null and c.seq["block"] != null and c.seq["block"]["kind"] == "choice" and c.queue.is_empty() and c.pending.is_empty()

## Every interaction that matches a rule (or an implicit exit) in this state. Built from the rules'
## own patterns, so a wildcard rule is the only thing that fans out.
func _candidates(idx: int) -> Array:
	core.restore_full(nodes[idx]["full"])
	var room: String = core.s["room"]
	var inv: Array = core.s["inventory"]
	var all_targets: Array = []
	for h in prj.rooms[room].get("hotspots", []):
		all_targets.append("hotspot:%s/%s" % [room, h["id"]])
	for e in prj.rooms[room].get("exits", []):
		all_targets.append("exit:%s/%s" % [room, e["id"]])
	for cid in prj.chars:
		all_targets.append("char:" + cid)
	for it in inv:
		all_targets.append("item:" + it)
	all_targets.append("room:" + room)
	var all_verbs: Array = []
	for v in prj.verbs:
		all_verbs.append(v["id"])
	var seen := {}
	var out: Array = []
	var rules: Array = (prj.rooms[room].get("rules", []) as Array) + prj.global_rules
	for r in rules:
		var on: Dictionary = r["on"]
		if on["type"] != "interact":
			continue
		var verbs: Array = all_verbs if on["verb"] == "*" else [on["verb"]]
		var targets: Array = all_targets
		if on["target"] != "*":
			targets = [core._norm_target(on["target"], room)]
		var withs: Array = [""]
		var w: String = on.get("with", "")
		if w == "*":
			withs = inv.map(func(i): return "item:" + i)
		elif w != "":
			withs = [w]
		for v in verbs:
			for t in targets:
				for wi in withs:
					_try(v, t, wi, room, seen, out)
	for t in all_targets:
		if t.begins_with("exit:"):
			_try("walk", t, "", room, seen, out)
	return out

func _try(v: String, t: String, w: String, room: String, seen: Dictionary, out: Array) -> void:
	var key := v + "|" + t + "|" + w
	if seen.has(key):
		return
	seen[key] = true
	if not core._target_present(t) or (w != "" and not core.s["inventory"].has(w.trim_prefix("item:"))):
		return
	var hit: bool = not core._collect({"type": "interact", "verb": v, "target": t, "with": w}, room).is_empty()
	if not hit and w != "" and t.begins_with("item:") and w.begins_with("item:"):
		hit = not core._collect({"type": "interact", "verb": v, "target": w, "with": t}, room).is_empty()
	if not hit and v == "walk" and t.begins_with("exit:") and w == "":
		hit = true
	if hit:
		out.append({"kind": "interact", "verb": v, "target": t, "with": w})

# ------------------------------------------------------------------ answers

func path_to(idx: int) -> Array:
	var p: Array = []
	var i := idx
	while i >= 0:
		p.push_front(nodes[i]["act"])
		i = nodes[i]["parent"]
	p.pop_front()
	return p

## Verdict for a claim that something is NEVER reachable (it was not found).
func never_verdict() -> String:
	if not unmodelled.is_empty():
		return "UNKNOWN"
	if capped_settle > 0:
		return "NOT-FOUND-WITHIN-BOUND"
	return "PROVEN" if exhausted else "NOT-FOUND-WITHIN-BOUND"

## States from which no winning ending can be reached (only meaningful when exhausted).
func stuck_states() -> Array:
	var wins := {}
	for n in nodes.size():
		if nodes[n]["ending"] != "" and prj.endings[nodes[n]["ending"]]["kind"] == "win":
			wins[n] = true
	var can := {}
	var work: Array = wins.keys()
	for w in work:
		can[w] = true
	var i := 0
	while i < work.size():
		for p in nodes[work[i]]["in"]:
			if p >= 0 and not can.has(p):
				can[p] = true
				work.append(p)
		i += 1
	var out: Array = []
	for n in nodes.size():
		if nodes[n]["ending"] == "" and not can.has(n):
			out.append(n)
	return out

## Plain-language findings: [{sev, code, msg, verdict, witness}]
func findings() -> Array:
	var out: Array = []
	var nv := never_verdict()
	var scope := "" if exhausted else " (stopped after %d states; the game has more)" % nodes.size()
	for u in unmodelled:
		out.append({"sev": "info", "code": "S_UNMODELLED", "msg": "The search does not model %s, so claims that something can never happen are UNKNOWN." % u, "verdict": "UNKNOWN", "witness": []})
	if capped_settle > 0:
		out.append({"sev": "warning", "code": "S_NO_SETTLE", "msg": "%d action(s) never reached a point where the player could act again (a timer loop or a script that never ends). The search skipped what follows them." % capped_settle, "verdict": "UNKNOWN", "witness": []})
	var have_win := false
	for id in endings_seen:
		if prj.endings[id]["kind"] == "win":
			have_win = true
	if not have_win:
		out.append({"sev": "error", "code": "S_NO_WIN", "msg": "No winning ending was reached by any play-through%s." % scope, "verdict": nv, "witness": []})
	for rid in prj.rooms:
		if not rooms_seen.has(rid):
			out.append({"sev": "error", "code": "S_ROOM_UNREACHABLE", "msg": "Room '%s' can never be entered%s." % [_rname(rid), scope], "verdict": nv, "witness": [], "room": rid})
	for iid in prj.items:
		if not items_seen.has(iid):
			out.append({"sev": "error", "code": "S_ITEM_UNOBTAINABLE", "msg": "The item '%s' can never be picked up%s." % [_iname(iid), scope], "verdict": nv, "witness": []})
	for aid in prj.awards:
		if not awards_seen.has(aid):
			out.append({"sev": "error", "code": "S_AWARD_UNREACHABLE", "msg": "The points for '%s' (%d) can never be earned%s." % [_text(prj.awards[aid].get("text", aid)), prj.awards[aid]["points"], scope], "verdict": nv, "witness": []})
	for eid in prj.endings:
		if not endings_seen.has(eid):
			out.append({"sev": "warning", "code": "S_ENDING_UNREACHABLE", "msg": "The ending '%s' can never happen%s." % [_text(prj.endings[eid].get("title", eid)), scope], "verdict": nv, "witness": []})
	if prj.score_max > 0:
		if max_score >= prj.score_max:
			out.append({"sev": "info", "code": "S_SCORE_OK", "msg": "A play-through that scores the full %d points exists." % prj.score_max, "verdict": "PROVEN", "witness": path_to(max_score_node)})
		else:
			out.append({"sev": "error", "code": "S_SCORE_SHORT", "msg": "The best score found is %d of the declared %d%s." % [max_score, prj.score_max, scope], "verdict": nv, "witness": path_to(max_score_node)})
	for id in endings_seen:
		if prj.endings[id]["kind"] == "win":
			out.append({"sev": "info", "code": "S_WIN_OK", "msg": "Winning is possible: ending '%s' (shortest play-through found: %d steps)." % [_text(prj.endings[id].get("title", id)), path_to(endings_seen[id]).size()], "verdict": "PROVEN", "witness": path_to(endings_seen[id])})
			break
	if exhausted and have_win:
		var st := stuck_states()
		if not st.is_empty():
			var first: int = st[0]
			for s in st:
				if path_to(s).size() < path_to(first).size():
					first = s
			var verdict := "PROVEN" if unmodelled.is_empty() and capped_settle == 0 else "UNKNOWN"
			out.append({"sev": "error", "code": "S_SOFTLOCK", "msg": "%d game state(s) exist from which the game can no longer be won (you are stuck without dying). The shortest way in is shown." % st.size(), "verdict": verdict, "witness": path_to(first)})
		else:
			out.append({"sev": "info", "code": "S_NO_SOFTLOCK", "msg": "From every state the search reached, a win is still possible (no unwinnable states).", "verdict": "PROVEN" if unmodelled.is_empty() and capped_settle == 0 else "UNKNOWN", "witness": []})
	out.append({"sev": "info", "code": "S_SUMMARY", "msg": "Searched %d distinct game states%s." % [nodes.size(), " (complete)" if exhausted else " (incomplete: bound reached)"], "verdict": "", "witness": []})
	return out

func _text(key: String) -> String:
	return prj.text_of(prj.game.get("defaultLanguage", "en"), key)

func _rname(id: String) -> String:
	return _text(prj.rooms[id].get("name", id))

func _iname(id: String) -> String:
	return _text(prj.items[id].get("name", id))
