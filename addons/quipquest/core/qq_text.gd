extends RefCounted
## Text interpolation and layout (spec section 10). Uses the built-in metric font:
## every glyph advances 6 px, line height 9 px.

const ADVANCE := 6
const LINE_H := 9

## {var} interpolation; {{ and }} are literal braces. Unknown names stay literal.
static func interpolate(s: String, vars: Dictionary) -> String:
	var out := ""
	var i := 0
	var n := s.length()
	while i < n:
		var c := s[i]
		if c == "{":
			if i + 1 < n and s[i + 1] == "{":
				out += "{"
				i += 2
				continue
			var j := s.find("}", i)
			if j != -1:
				var name := s.substr(i + 1, j - i - 1)
				if vars.has(name):
					var v = vars[name]
					out += ("true" if v else "false") if typeof(v) == TYPE_BOOL else str(v)
					i = j + 1
					continue
		elif c == "}" and i + 1 < n and s[i + 1] == "}":
			out += "}"
			i += 2
			continue
		out += c
		i += 1
	return out

## Greedy wrap (spec 10.2). Returns Array[String].
static func wrap(text: String, max_width: int) -> Array:
	var max_chars := maxi(1, max_width / ADVANCE)
	var lines: Array = []
	for para in text.split("\n", true):
		var cur := ""
		for word in para.split(" ", false):
			var w: String = word
			while w.length() > max_chars:
				if cur != "":
					lines.append(cur)
					cur = ""
				lines.append(w.substr(0, max_chars))
				w = w.substr(max_chars)
			if cur == "":
				cur = w
			elif cur.length() + 1 + w.length() <= max_chars:
				cur += " " + w
			else:
				lines.append(cur)
				cur = w
		lines.append(cur)
	return lines

static func box_size(lines: Array) -> Array:
	var w := 0
	for l in lines:
		w = maxi(w, (l as String).length() * ADVANCE)
	return [w, lines.size() * LINE_H]
