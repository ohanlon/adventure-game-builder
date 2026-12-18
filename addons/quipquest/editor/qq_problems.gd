extends RefCounted
## Structural checks for the editor's Problems panel. Everything here is EXACT (structural), not a
## reachability or winnability analysis: those arrive in phase 4 and are labelled differently.

const Project := preload("res://addons/quipquest/core/qq_project.gd")
const Geo := preload("res://addons/quipquest/core/qq_geo.gd")

static func _p(sev: String, code: String, msg: String, room: String = "", kind: String = "", id: String = "") -> Dictionary:
	return {"sev": sev, "code": code, "msg": msg, "room": room, "kind": kind, "id": id}

static func check(doc: RefCounted) -> Array:
	var out: Array = []
	var prj := Project.new()
	prj.load_files(doc.files.duplicate(true))
	for e in prj.errors:
		out.append(_p("error", (e as String).get_slice(":", 0), (e as String).get_slice(": ", 1)))
	for w in prj.warnings:
		out.append(_p("warning", (w as String).get_slice(":", 0), (w as String).get_slice(": ", 1)))
	if prj.game.is_empty():
		return out
	var inbound := {}
	var given := {}
	var used := {}
	var award_used := {}
	for rid in prj.rooms:
		var r: Dictionary = prj.rooms[rid]
		for e in r.get("exits", []):
			inbound[e["toRoom"]] = true
		var areas: Array = r["walkable"]
		for h in r.get("hotspots", []):
			if h.has("walkTo") and not Geo.walkable_at(h["walkTo"][0], h["walkTo"][1], 1, areas):
				out.append(_p("warning", "W_WALKTO", "Hotspot '%s' in %s: the walk-to point is outside the walkable area (the player will be moved to the nearest edge)." % [doc.text(h["name"]), rid], rid, "hotspot", h["id"]))
		for e in r.get("exits", []):
			if e.has("walkTo") and not Geo.walkable_at(e["walkTo"][0], e["walkTo"][1], 1, areas):
				out.append(_p("warning", "W_WALKTO", "Exit '%s' in %s: the walk-to point is outside the walkable area." % [doc.text(e["name"]), rid], rid, "exit", e["id"]))
		if r.get("markers", []).is_empty():
			out.append(_p("info", "I_NO_MARKER", "Room %s has no markers; the player will arrive at the middle of the floor." % rid, rid))
		for kind in ["hotspots", "exits"]:
			for o in r.get(kind, []):
				if doc.text(o["name"]) == "":
					out.append(_p("warning", "W_TEXT", "A %s in %s has no name text." % [kind.trim_suffix("s"), rid], rid, kind.trim_suffix("s"), o["id"]))
		_scan(r.get("rules", []), given, used, award_used)
	for r in prj.global_rules:
		_scan([r], given, used, award_used)
	for did in prj.dialogues:
		_scan(prj.dialogues[did]["nodes"], given, used, award_used)
	for rid in prj.rooms:
		if rid != prj.game.get("startRoom", "") and not inbound.has(rid):
			out.append(_p("warning", "W_UNREACHABLE", "Room '%s' has no exit leading to it (and is not the start room)." % rid, rid))
	for iid in prj.items:
		if not given.has(iid):
			out.append(_p("warning", "W_ITEM_NEVER_GIVEN", "Item '%s' is never given to the player by any rule." % doc.text(prj.items[iid]["name"])))
		elif not used.has(iid):
			out.append(_p("info", "I_ITEM_UNUSED", "Item '%s' is obtained but never used in any rule or condition." % doc.text(prj.items[iid]["name"])))
	for aid in prj.awards:
		if not award_used.has(aid):
			out.append(_p("warning", "W_AWARD_UNUSED", "Award '%s' is never granted by any action." % aid))
	var missing := 0
	for a in prj.assets.values():
		if not a.has("file"):
			missing += 1
	if missing > 0:
		out.append(_p("info", "I_PLACEHOLDER", "%d asset(s) still use placeholders." % missing))
	return out

static func _scan(v: Variant, given: Dictionary, used: Dictionary, award_used: Dictionary) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		if v.has("do") and typeof(v["do"]) == TYPE_STRING:
			match v["do"]:
				"giveItem":
					given[v["item"]] = true
				"removeItem":
					used[v["item"]] = true
				"award":
					award_used[v["award"]] = true
		if v.has("has"):
			used[v["has"]] = true
		if v.has("with") and typeof(v["with"]) == TYPE_STRING:
			used[(v["with"] as String).trim_prefix("item:")] = true
		if v.has("target") and typeof(v["target"]) == TYPE_STRING and (v["target"] as String).begins_with("item:"):
			used[(v["target"] as String).trim_prefix("item:")] = true
		for k in v:
			_scan(v[k], given, used, award_used)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_scan(e, given, used, award_used)
