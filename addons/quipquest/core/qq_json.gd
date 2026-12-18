extends RefCounted
## Canonical JSON helpers. Godot's JSON parser yields floats for every number, so we convert
## integral floats back to ints. All game data is integer-only (spec section 2).

static func parse(text: String) -> Variant:
	var v = JSON.parse_string(text)
	return intify(v)

static func intify(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			if v == floor(v):
				return int(v)
			push_error("non-integer number in game data: %s" % str(v))
			return int(v)
		TYPE_ARRAY:
			var a: Array = []
			for e in v:
				a.append(intify(e))
			return a
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[k] = intify(v[k])
			return d
	return v

## Canonical text: keys sorted by code point, no whitespace, integers only.
static func canon(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT:
			return str(v)
		TYPE_STRING, TYPE_STRING_NAME:
			return _esc(String(v))
		TYPE_ARRAY:
			var parts: PackedStringArray = []
			for e in v:
				parts.append(canon(e))
			return "[" + ",".join(parts) + "]"
		TYPE_DICTIONARY:
			var keys: Array = v.keys()
			keys.sort()
			var parts2: PackedStringArray = []
			for k in keys:
				parts2.append(_esc(String(k)) + ":" + canon(v[k]))
			return "{" + ",".join(parts2) + "}"
	push_error("canon: unsupported type %d" % typeof(v))
	return "null"

static func _esc(s: String) -> String:
	var out := "\""
	for i in s.length():
		var c := s.unicode_at(i)
		match c:
			34: out += "\\\""
			92: out += "\\\\"
			10: out += "\\n"
			13: out += "\\r"
			9: out += "\\t"
			_:
				if c < 32:
					out += "\\u%04x" % c
				else:
					out += String.chr(c)
	return out + "\""

static func sha256_hex(s: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(s.to_utf8_buffer())
	return ctx.finish().hex_encode()
