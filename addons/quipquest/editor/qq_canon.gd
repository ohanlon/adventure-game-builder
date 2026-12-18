extends RefCounted
## Canonical project-file formatting: 2-space indent, LF, trailing newline, keys in stored order,
## arrays that hold no objects stay on one line when they fit in 110 columns (so polygons and
## points diff well in version control). Unchanged content serialises to identical bytes.

static func format(v: Variant) -> String:
	return _fmt(v, 0) + "\n"

static func _inline(v: Variant) -> String:
	match typeof(v):
		TYPE_ARRAY:
			var parts: PackedStringArray = []
			for e in v:
				parts.append(_inline(e))
			return "[" + ", ".join(parts) + "]"
		TYPE_DICTIONARY:
			var parts2: PackedStringArray = []
			for k in v:
				parts2.append(_q(String(k)) + ": " + _inline(v[k]))
			return "{" + ", ".join(parts2) + "}"
	return _scalar(v)

static func _scalar(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			return str(int(v)) if v == floor(v) else str(v)
		TYPE_STRING, TYPE_STRING_NAME:
			return _q(String(v))
	return "null"

static func _fmt(v: Variant, ind: int) -> String:
	var pad := "  ".repeat(ind)
	if typeof(v) == TYPE_DICTIONARY:
		if v.is_empty():
			return "{}"
		var parts: PackedStringArray = []
		for k in v:
			parts.append(pad + "  " + _q(String(k)) + ": " + _fmt(v[k], ind + 1))
		return "{\n" + ",\n".join(parts) + "\n" + pad + "}"
	if typeof(v) == TYPE_ARRAY:
		if v.is_empty():
			return "[]"
		var has_dict := false
		for e in v:
			if typeof(e) == TYPE_DICTIONARY:
				has_dict = true
		if not has_dict:
			var s := _inline(v)
			if s.length() + pad.length() < 110:
				return s
		var parts2: PackedStringArray = []
		for e in v:
			parts2.append(pad + "  " + _fmt(e, ind + 1))
		return "[\n" + ",\n".join(parts2) + "\n" + pad + "]"
	return _scalar(v)

static func _q(s: String) -> String:
	var out := "\""
	for i in s.length():
		var c := s.unicode_at(i)
		match c:
			34: out += "\\\""
			92: out += "\\\\"
			10: out += "\\n"
			13: out += "\\r"
			9: out += "\\t"
			8: out += "\\b"
			12: out += "\\f"
			_:
				if c < 32:
					out += "\\u%04x" % c
				else:
					out += String.chr(c)
	return out + "\""
