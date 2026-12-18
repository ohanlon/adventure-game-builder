extends RefCounted
## Text parser (spec/parser-spec.md). Turns a typed line into the same verb + object + optional second
## object the icon bar produces. Pure string logic over the core's current state; no engine API.

const STOP := ["the", "a", "an", "my", "some", "please"]
const PREPS := ["with", "on", "onto", "to", "at", "in", "into", "from", "using", "against", "under", "up", "off", "about"]
const ROOM_WORDS := ["room", "here", "around", "surroundings"]

## Lowercase, letters and digits only (apostrophes vanish), split on anything else, stop words dropped.
static func tokenize(s: String) -> Array:
	var out: Array = []
	var cur := ""
	for ch in s.to_lower().replace("'", "").replace("\u2019", ""):
		var c: String = ch
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			cur += c
		else:
			if cur != "":
				out.append(cur)
			cur = ""
	if cur != "":
		out.append(cur)
	return out.filter(func(t): return not STOP.has(t))

## -> {"ok": true, "event": {kind, verb, target, with}}
##  | {"ok": true, "event": {kind: "selectVerb", verb}}                      (inventory)
##  | {"ok": false, "key": text key, "args": {...}}                            (key "" = say nothing)
static func parse(core: RefCounted, line: String) -> Dictionary:
	var toks := tokenize(line)
	if toks.is_empty():
		return _fail("", {})
	var prj: RefCounted = core.prj
	# verb: longest vocabulary phrase at the start of the line
	var best := -1
	var best_len := 0
	var vi := 0
	for v in prj.verbs:
		for ph in _verb_phrases(core, v):
			if ph.size() > best_len and ph.size() <= toks.size() and toks.slice(0, ph.size()) == ph:
				best = vi
				best_len = ph.size()
		vi += 1
	if best < 0:
		if toks.size() == 1 and ["i", "inv", "inventory"].has(toks[0]) and not core._verb_def("inventory").is_empty():
			return {"ok": true, "event": {"kind": "selectVerb", "verb": "inventory"}}
		return _fail("builtin.parse.unknown_verb", {"word": toks[0]})
	var verb: Dictionary = prj.verbs[best]
	var vword := " ".join(toks.slice(0, best_len))
	vword = vword.substr(0, 1).to_upper() + vword.substr(1)   # shown at the start of a sentence
	if verb["id"] == "inventory":
		return {"ok": true, "event": {"kind": "selectVerb", "verb": "inventory"}}
	var rest := toks.slice(best_len)
	while not rest.is_empty() and PREPS.has(rest[0]):
		rest = rest.slice(1)
	var n1: Array = rest
	var n2: Array = []
	for i in range(1, rest.size()):
		if PREPS.has(rest[i]):
			n1 = rest.slice(0, i)
			n2 = rest.slice(i + 1)
			while not n2.is_empty() and PREPS.has(n2[0]):
				n2 = n2.slice(1)
			break
	var cands := _candidates(core)
	if n1.is_empty():
		if verb["id"] == "look":
			return _ok("look", "room:" + core.s["room"], "")
		return _fail("builtin.parse.what", {"verb": vword})
	var r1 := _resolve(cands, n1)
	if r1["status"] != "ok":
		return _noun_fail(r1, n1)
	var t1: String = r1["target"]
	if n2.is_empty():
		if verb.get("needsSecond", false) and t1.begins_with("item:"):
			return _fail("builtin.parse.second", {"verb": vword, "noun": " ".join(n1)})
		return _ok(verb["id"], t1, "")
	if not verb.get("needsSecond", false):
		return _fail("builtin.parse.cant", {})
	var r2 := _resolve(cands, n2)
	if r2["status"] != "ok":
		return _noun_fail(r2, n2)
	var t2: String = r2["target"]
	if t1.begins_with("item:"):
		return _ok(verb["id"], t2, t1)         # item first: "use key on door", "give note to cook"
	if t2.begins_with("item:"):
		return _ok(verb["id"], t1, t2)         # item second: "use door with key"
	return _fail("builtin.parse.cant", {})

static func message(core: RefCounted, res: Dictionary) -> String:
	if res["key"] == "":
		return ""
	var Txt := preload("qq_text.gd")
	return Txt.interpolate(core.prj.text_of(core.lang, res["key"]), res["args"])

static func _ok(verb: String, target: String, with: String) -> Dictionary:
	return {"ok": true, "event": {"kind": "interact", "verb": verb, "target": target, "with": with}}

static func _fail(key: String, args: Dictionary) -> Dictionary:
	return {"ok": false, "key": key, "args": args}

static func _noun_fail(r: Dictionary, noun: Array) -> Dictionary:
	if r["status"] == "ambiguous":
		return _fail("builtin.parse.which", {"options": " or ".join(r["names"])})
	return _fail("builtin.parse.none", {"noun": " ".join(noun)})

static func _verb_phrases(core: RefCounted, v: Dictionary) -> Array:
	var out: Array = [tokenize(v["id"])]
	for w in v.get("synonyms", []):
		out.append(tokenize(w))
	var nm: String = core.prj.text_of(core.lang, v.get("name", ""))
	if nm != "":
		out.append(tokenize(nm))
	return out

## Everything the player could name right now: {target, names: [String], phrases: [[tokens]]}
static func _candidates(core: RefCounted) -> Array:
	var prj: RefCounted = core.prj
	var room: String = core.s["room"]
	var out: Array = []
	for it in core.s["inventory"]:
		out.append(_cand("item:" + it, prj.items[it], core))
	for h in prj.rooms[room].get("hotspots", []):
		var t := "hotspot:%s/%s" % [room, h["id"]]
		if core._target_present(t):
			out.append(_cand(t, h, core))
	for e in prj.rooms[room].get("exits", []):
		var t2 := "exit:%s/%s" % [room, e["id"]]
		if core._target_present(t2):
			out.append(_cand(t2, e, core))
	for cid in prj.chars:
		if cid != core.s["player"] and core._target_present("char:" + cid):
			out.append(_cand("char:" + cid, prj.chars[cid], core))
	var rp: Array = []
	for w in ROOM_WORDS:
		rp.append([w])
	out.append({"target": "room:" + room, "names": ["the room"], "phrases": rp})
	return out

static func _cand(target: String, d: Dictionary, core: RefCounted) -> Dictionary:
	var name: String = core.prj.text_of(core.lang, d.get("name", ""))
	var phrases: Array = [tokenize(name)]
	for a in d.get("aliases", []):
		phrases.append(tokenize(a))
	return {"target": target, "names": [name], "phrases": phrases}

## exact phrase = 3; every typed word appears in the phrase = 2; otherwise no match.
static func _resolve(cands: Array, noun: Array) -> Dictionary:
	var best := 0
	var hits: Array = []
	for c in cands:
		var sc := 0
		for ph in c["phrases"]:
			if ph.is_empty():
				continue
			if ph == noun:
				sc = maxi(sc, 3)
			else:
				var all := true
				for w in noun:
					if not ph.has(w):
						all = false
				if all:
					sc = maxi(sc, 2)
		if sc == 0:
			continue
		if sc > best:
			best = sc
			hits = [c]
		elif sc == best:
			hits.append(c)
	if hits.is_empty():
		return {"status": "none"}
	if hits.size() > 1:
		var names: Array = []
		for h in hits:
			names.append(h["names"][0])
		return {"status": "ambiguous", "names": names}
	return {"status": "ok", "target": hits[0]["target"]}
