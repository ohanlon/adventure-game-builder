extends RefCounted
## Integer-only walk geometry (spec section 11). Coordinates of walk geometry must be within
## [0, 720] so that exact rational tests stay inside 64-bit integers (spec 11.3 limit).

const COORD_LIMIT := 720

static func isqrt(n: int) -> int:
	if n <= 0:
		return 0
	var x := int(sqrt(float(n)))  # float is only a seed; the loops make the result exact
	while x * x > n:
		x -= 1
	while (x + 1) * (x + 1) <= n:
		x += 1
	return x

static func floor_div(a: int, b: int) -> int:
	var q := a / b
	if a % b != 0 and ((a < 0) != (b < 0)):
		q -= 1
	return q

## Rounded (half up) a/b for b > 0.
static func round_div(a: int, b: int) -> int:
	return floor_div(2 * a + b, 2 * b)

## 0 outside, 1 on boundary, 2 strictly inside. Point is (px,py)/m; polygon is unscaled.
static func classify(px: int, py: int, m: int, poly: Array) -> int:
	var n := poly.size()
	var inside := false
	for i in n:
		var a: Array = poly[i]
		var b: Array = poly[(i + 1) % n]
		var ax: int = a[0]
		var ay: int = a[1]
		var bx: int = b[0]
		var by: int = b[1]
		var ex := bx - ax
		var ey := by - ay
		var cr := ex * (py - ay * m) - ey * (px - ax * m)
		if cr == 0:
			if px >= mini(ax, bx) * m and px <= maxi(ax, bx) * m and py >= mini(ay, by) * m and py <= maxi(ay, by) * m:
				return 1
		if (ay * m > py) != (by * m > py):
			var lhs := (px - ax * m) * ey
			var rhs := ex * (py - ay * m)
			if (ey > 0 and lhs < rhs) or (ey < 0 and lhs > rhs):
				inside = not inside
	return 2 if inside else 0

static func in_polygon(x: int, y: int, poly: Array) -> bool:
	return classify(x, y, 1, poly) != 0

## areas: Array of {polygon, holes?}. A point is walkable iff it is inside some polygon
## (boundary included) and not strictly inside any of that polygon's holes.
static func walkable_at(px: int, py: int, m: int, areas: Array) -> bool:
	for a in areas:
		if classify(px, py, m, a["polygon"]) == 0:
			continue
		var blocked := false
		for h in a.get("holes", []):
			if classify(px, py, m, h) == 2:
				blocked = true
				break
		if not blocked:
			return true
	return false

static func _edges(areas: Array) -> Array:
	var out: Array = []
	for a in areas:
		var rings: Array = [a["polygon"]]
		rings.append_array(a.get("holes", []))
		for ring in rings:
			var n: int = ring.size()
			for i in n:
				out.append([ring[i], ring[(i + 1) % n]])
	return out

static func _gcd(a: int, b: int) -> int:
	a = absi(a)
	b = absi(b)
	while b != 0:
		var t := a % b
		a = b
		b = t
	return a

static func _add_t(ts: Array, n: int, d: int) -> void:
	if d < 0:
		n = -n
		d = -d
	if n < 0 or n > d:
		return
	var g := _gcd(n, d)
	if g > 1:
		n /= g
		d /= g
	elif n == 0:
		d = 1
	ts.append([n, d])

## Exact segment test (spec 11.3).
static func segment_valid(p: Array, q: Array, areas: Array) -> bool:
	var px: int = p[0]
	var py: int = p[1]
	var dx: int = q[0] - px
	var dy: int = q[1] - py
	if not walkable_at(px, py, 1, areas) or not walkable_at(q[0], q[1], 1, areas):
		return false
	if dx == 0 and dy == 0:
		return true
	var ts: Array = [[0, 1], [1, 1]]
	for e in _edges(areas):
		var ax: int = e[0][0]
		var ay: int = e[0][1]
		var ex: int = e[1][0] - ax
		var ey: int = e[1][1] - ay
		var den := dx * ey - dy * ex
		var apx := ax - px
		var apy := ay - py
		if den != 0:
			var tn := apx * ey - apy * ex
			var un := apx * dy - apy * dx
			# t = tn/den, u = un/den; need both in [0,1]
			var dd := den
			var tnn := tn
			var unn := un
			if dd < 0:
				dd = -dd
				tnn = -tnn
				unn = -unn
			if tnn >= 0 and tnn <= dd and unn >= 0 and unn <= dd:
				_add_t(ts, tnn, dd)
		elif apx * dy - apy * dx == 0:
			var dd2 := dx * dx + dy * dy
			_add_t(ts, apx * dx + apy * dy, dd2)
			_add_t(ts, (apx + ex) * dx + (apy + ey) * dy, dd2)
	ts.sort_custom(func(a, b): return a[0] * b[1] < b[0] * a[1])
	for i in range(ts.size() - 1):
		var t1: Array = ts[i]
		var t2: Array = ts[i + 1]
		if t1[0] * t2[1] == t2[0] * t1[1]:
			continue
		var nn: int = t1[0] * t2[1] + t2[0] * t1[1]
		var mm: int = 2 * t1[1] * t2[1]
		if not walkable_at(px * mm + dx * nn, py * mm + dy * nn, mm, areas):
			return false
	return true

static func _cost(a: Array, b: Array) -> int:
	var dx: int = b[0] - a[0]
	var dy: int = b[1] - a[1]
	return isqrt((dx * dx + dy * dy) * 65536)

## Spec 11.2. Returns {path: Array of [x,y], blocked: bool}. from/to are already snapped.
static func find_path(areas: Array, from: Array, to: Array) -> Dictionary:
	if from == to:
		return {"path": [from], "blocked": false}
	if segment_valid(from, to, areas):
		return {"path": [from, to], "blocked": false}
	var nodes: Array = [from, to]
	for a in areas:
		var rings: Array = [a["polygon"]]
		rings.append_array(a.get("holes", []))
		for ring in rings:
			for v in ring:
				if nodes.has(v):
					continue
				if walkable_at(v[0], v[1], 1, areas):
					nodes.append(v)
	var n := nodes.size()
	var INF := 1 << 60
	var g: Array = []
	var f: Array = []
	var parent: Array = []
	var closed: Array = []
	for i in n:
		g.append(INF)
		f.append(INF)
		parent.append(-1)
		closed.append(false)
	g[0] = 0
	f[0] = _cost(nodes[0], nodes[1])
	while true:
		var cur := -1
		for i in n:  # ascending node number, strict '<' keeps the lowest number on ties
			if not closed[i] and f[i] < INF and (cur == -1 or f[i] < f[cur]):
				cur = i
		if cur == -1:
			return {"path": [from], "blocked": true}
		if cur == 1:
			break
		closed[cur] = true
		for j in n:
			if closed[j] or j == cur:
				continue
			if not segment_valid(nodes[cur], nodes[j], areas):
				continue
			var ng: int = g[cur] + _cost(nodes[cur], nodes[j])
			if ng < g[j]:
				g[j] = ng
				f[j] = ng + _cost(nodes[j], nodes[1])
				parent[j] = cur
	var path: Array = []
	var c := 1
	while c != -1:
		path.push_front(nodes[c])
		c = parent[c]
	return {"path": path, "blocked": false}

## Spec 11.4.
static func snap(areas: Array, p: Array) -> Array:
	if walkable_at(p[0], p[1], 1, areas):
		return p
	var best: Array = []
	var best_d := 1 << 60
	for e in _edges(areas):
		var ax: int = e[0][0]
		var ay: int = e[0][1]
		var ex: int = e[1][0] - ax
		var ey: int = e[1][1] - ay
		var den := ex * ex + ey * ey
		var cand: Array
		if den == 0:
			cand = [ax, ay]
		else:
			var num := clampi((p[0] - ax) * ex + (p[1] - ay) * ey, 0, den)
			cand = [ax + round_div(ex * num, den), ay + round_div(ey * num, den)]
		if not walkable_at(cand[0], cand[1], 1, areas):
			# rounding left the boundary: fall back to the nearer edge endpoint (always on boundary)
			var da: int = (p[0] - ax) * (p[0] - ax) + (p[1] - ay) * (p[1] - ay)
			var bx: int = e[1][0]
			var by: int = e[1][1]
			var db: int = (p[0] - bx) * (p[0] - bx) + (p[1] - by) * (p[1] - by)
			cand = [ax, ay] if da <= db else [bx, by]
			if not walkable_at(cand[0], cand[1], 1, areas):
				continue
		var d: int = (p[0] - cand[0]) * (p[0] - cand[0]) + (p[1] - cand[1]) * (p[1] - cand[1])
		if d < best_d or (d == best_d and (cand[0] < best[0] or (cand[0] == best[0] and cand[1] < best[1]))):
			best_d = d
			best = cand
	if best.is_empty():
		return p
	return best

## Spec 11.6. bands: [[y,pct],...] sorted by y.
static func scale_pct(bands: Array, y: int) -> int:
	if bands.is_empty():
		return 100
	if y <= bands[0][0]:
		return bands[0][1]
	for i in range(1, bands.size()):
		if y <= bands[i][0]:
			var y0: int = bands[i - 1][0]
			var p0: int = bands[i - 1][1]
			var y1: int = bands[i][0]
			var p1: int = bands[i][1]
			if y1 == y0:
				return p1
			return p0 + (p1 - p0) * (y - y0) / (y1 - y0)
	return bands[bands.size() - 1][1]

static func scaled(n: int, pct: int) -> int:
	return (n * pct + 50) / 100

## 8-way facing for a movement vector (spec 11.5).
static func dir_of(dx: int, dy: int, old: String) -> String:
	if dx == 0 and dy == 0:
		return old
	var ax := absi(dx)
	var ay := absi(dy)
	if 2 * ay < ax:
		return "e" if dx > 0 else "w"
	if 2 * ax < ay:
		return "s" if dy > 0 else "n"
	if dx > 0:
		return "se" if dy > 0 else "ne"
	return "sw" if dy > 0 else "nw"

## Per-tick simulation of a walk (spec 11.5). Returns Array of [fx, fy, dir] per tick.
static func simulate_walk(path: Array, speed: int, bands: Array, dir0: String) -> Array:
	var out: Array = []
	var fx: int = path[0][0] << 8
	var fy: int = path[0][1] << 8
	var dir := dir0
	var v := speed * 256 / 30
	var wi := 1
	var guard := 0
	while wi < path.size() and guard < 200000:
		guard += 1
		var tx: int = path[wi][0] << 8
		var ty: int = path[wi][1] << 8
		var dx := tx - fx
		var dy := ty - fy
		var pct := scale_pct(bands, fy >> 8)
		var step := maxi(1, v * pct / 100)
		var ln := isqrt(dx * dx + dy * dy)
		if ln <= step:
			fx = tx
			fy = ty
			wi += 1
		else:
			fx += dx * step / ln
			fy += dy * step / ln
		dir = dir_of(dx, dy, dir)
		out.append([fx, fy, dir])
	return out
