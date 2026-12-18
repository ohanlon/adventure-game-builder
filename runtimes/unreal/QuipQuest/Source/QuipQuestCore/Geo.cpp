#include "QuipGeo.h"

#include <algorithm>
#include <cmath>

namespace QuipQuest {

static void addEdges(std::vector<std::array<int64_t, 4>>& edges, const Ring& ring) {
    size_t n = ring.size();
    for (size_t i = 0; i < n; i++) {
        const Pt& a = ring[i];
        const Pt& b = ring[(i + 1) % n];
        edges.push_back({a[0], a[1], b[0], b[1]});
    }
}

Mesh Mesh::From(const Value& walkable) {
    Mesh m;
    for (auto& a : walkable.a) {
        Area area;
        area.poly = Geo::ToRing(a["polygon"]);
        for (auto& h : a.arr("holes").a) area.holes.push_back(Geo::ToRing(h));
        addEdges(m.edges, area.poly);
        for (auto& h : area.holes) addEdges(m.edges, h);
        m.areas.push_back(std::move(area));
    }
    return m;
}

namespace Geo {

static const int64_t kInf = (int64_t)1 << 60;

Ring ToRing(const Value& poly) {
    Ring r;
    for (auto& p : poly.a) r.push_back({p.X(), p.Y()});
    return r;
}

int64_t ISqrt(int64_t n) {
    if (n <= 0) return 0;
    int64_t x = (int64_t)std::sqrt((double)n);   // float is only a seed; the loops make the result exact
    while (x * x > n) x--;
    while ((x + 1) * (x + 1) <= n) x++;
    return x;
}

int64_t FloorDiv(int64_t a, int64_t b) {
    int64_t q = a / b;
    if (a % b != 0 && ((a < 0) != (b < 0))) q--;
    return q;
}
int64_t RoundDiv(int64_t a, int64_t b) { return FloorDiv(2 * a + b, 2 * b); }
int64_t Clamp(int64_t v, int64_t lo, int64_t hi) { return v < lo ? lo : (v > hi ? hi : v); }

int Classify(int64_t px, int64_t py, int64_t m, const Ring& poly) {
    size_t n = poly.size();
    bool inside = false;
    for (size_t i = 0; i < n; i++) {
        const Pt& a = poly[i];
        const Pt& b = poly[(i + 1) % n];
        int64_t ax = a[0], ay = a[1], bx = b[0], by = b[1];
        int64_t ex = bx - ax, ey = by - ay;
        int64_t cr = ex * (py - ay * m) - ey * (px - ax * m);
        if (cr == 0) {
            if (px >= std::min(ax, bx) * m && px <= std::max(ax, bx) * m && py >= std::min(ay, by) * m && py <= std::max(ay, by) * m) return 1;
        }
        if ((ay * m > py) != (by * m > py)) {
            int64_t lhs = (px - ax * m) * ey;
            int64_t rhs = ex * (py - ay * m);
            if ((ey > 0 && lhs < rhs) || (ey < 0 && lhs > rhs)) inside = !inside;
        }
    }
    return inside ? 2 : 0;
}

bool InPolygon(int64_t x, int64_t y, const Value& jsonPoly) { return Classify(x, y, 1, ToRing(jsonPoly)) != 0; }

bool WalkableAt(int64_t px, int64_t py, int64_t m, const Mesh& mesh) {
    for (auto& a : mesh.areas) {
        if (Classify(px, py, m, a.poly) == 0) continue;
        bool blocked = false;
        for (auto& h : a.holes)
            if (Classify(px, py, m, h) == 2) { blocked = true; break; }
        if (!blocked) return true;
    }
    return false;
}

static int64_t gcd(int64_t a, int64_t b) {
    a = a < 0 ? -a : a;
    b = b < 0 ? -b : b;
    while (b != 0) { int64_t t = a % b; a = b; b = t; }
    return a;
}

static void addT(std::vector<std::array<int64_t, 2>>& ts, int64_t n, int64_t d) {
    if (d < 0) { n = -n; d = -d; }
    if (n < 0 || n > d) return;
    int64_t g = gcd(n, d);
    if (g > 1) { n /= g; d /= g; }
    else if (n == 0) d = 1;
    ts.push_back({n, d});
}

bool SegmentValid(const Pt& p, const Pt& q, const Mesh& mesh) {
    int64_t px = p[0], py = p[1];
    int64_t dx = q[0] - px, dy = q[1] - py;
    if (!WalkableAt(px, py, 1, mesh) || !WalkableAt(q[0], q[1], 1, mesh)) return false;
    if (dx == 0 && dy == 0) return true;
    std::vector<std::array<int64_t, 2>> ts = {{0, 1}, {1, 1}};
    for (auto& e : mesh.edges) {
        int64_t ax = e[0], ay = e[1];
        int64_t ex = e[2] - ax, ey = e[3] - ay;
        int64_t den = dx * ey - dy * ex;
        int64_t apx = ax - px, apy = ay - py;
        if (den != 0) {
            int64_t tn = apx * ey - apy * ex;
            int64_t un = apx * dy - apy * dx;
            int64_t dd = den, tnn = tn, unn = un;
            if (dd < 0) { dd = -dd; tnn = -tnn; unn = -unn; }
            if (tnn >= 0 && tnn <= dd && unn >= 0 && unn <= dd) addT(ts, tnn, dd);
        } else if (apx * dy - apy * dx == 0) {
            int64_t dd2 = dx * dx + dy * dy;
            addT(ts, apx * dx + apy * dy, dd2);
            addT(ts, (apx + ex) * dx + (apy + ey) * dy, dd2);
        }
    }
    std::sort(ts.begin(), ts.end(), [](const auto& a, const auto& b) { return a[0] * b[1] < b[0] * a[1]; });
    for (size_t i = 0; i + 1 < ts.size(); i++) {
        auto& t1 = ts[i];
        auto& t2 = ts[i + 1];
        if (t1[0] * t2[1] == t2[0] * t1[1]) continue;
        int64_t nn = t1[0] * t2[1] + t2[0] * t1[1];
        int64_t mm = 2 * t1[1] * t2[1];
        if (!WalkableAt(px * mm + dx * nn, py * mm + dy * nn, mm, mesh)) return false;
    }
    return true;
}

static int64_t cost(const Pt& a, const Pt& b) {
    int64_t dx = b[0] - a[0], dy = b[1] - a[1];
    return ISqrt((dx * dx + dy * dy) * 65536);
}

PathResult FindPath(const Mesh& mesh, const Pt& from, const Pt& to) {
    PathResult res;
    if (from == to) { res.path = {from}; return res; }
    if (SegmentValid(from, to, mesh)) { res.path = {from, to}; return res; }
    std::vector<Pt> nodes = {from, to};
    for (auto& a : mesh.areas) {
        std::vector<const Ring*> rings = {&a.poly};
        for (auto& h : a.holes) rings.push_back(&h);
        for (auto* ring : rings)
            for (auto& v : *ring) {
                if (std::find(nodes.begin(), nodes.end(), v) != nodes.end()) continue;
                if (WalkableAt(v[0], v[1], 1, mesh)) nodes.push_back(v);
            }
    }
    size_t n = nodes.size();
    std::vector<int64_t> g(n, kInf), f(n, kInf);
    std::vector<int> parent(n, -1);
    std::vector<bool> closed(n, false);
    g[0] = 0;
    f[0] = cost(nodes[0], nodes[1]);
    while (true) {
        int cur = -1;
        for (size_t i = 0; i < n; i++)   // ascending node number; strict '<' keeps the lowest number on ties
            if (!closed[i] && f[i] < kInf && (cur == -1 || f[i] < f[cur])) cur = (int)i;
        if (cur == -1) { res.path = {from}; res.blocked = true; return res; }
        if (cur == 1) break;
        closed[cur] = true;
        for (size_t j = 0; j < n; j++) {
            if (closed[j] || (int)j == cur) continue;
            if (!SegmentValid(nodes[cur], nodes[j], mesh)) continue;
            int64_t ng = g[cur] + cost(nodes[cur], nodes[j]);
            if (ng < g[j]) {
                g[j] = ng;
                f[j] = ng + cost(nodes[j], nodes[1]);
                parent[j] = cur;
            }
        }
    }
    int c = 1;
    while (c != -1) { res.path.insert(res.path.begin(), nodes[c]); c = parent[c]; }
    return res;
}

Pt Snap(const Mesh& mesh, const Pt& p) {
    if (WalkableAt(p[0], p[1], 1, mesh)) return p;
    bool have = false;
    Pt best{0, 0};
    int64_t bestD = kInf;
    for (auto& e : mesh.edges) {
        int64_t ax = e[0], ay = e[1];
        int64_t ex = e[2] - ax, ey = e[3] - ay;
        int64_t den = ex * ex + ey * ey;
        Pt cand;
        if (den == 0) cand = {ax, ay};
        else {
            int64_t num = Clamp((p[0] - ax) * ex + (p[1] - ay) * ey, 0, den);
            cand = {ax + RoundDiv(ex * num, den), ay + RoundDiv(ey * num, den)};
        }
        if (!WalkableAt(cand[0], cand[1], 1, mesh)) {
            // rounding left the boundary: fall back to the nearer edge endpoint (always on boundary)
            int64_t da = (p[0] - ax) * (p[0] - ax) + (p[1] - ay) * (p[1] - ay);
            int64_t bx = e[2], by = e[3];
            int64_t db = (p[0] - bx) * (p[0] - bx) + (p[1] - by) * (p[1] - by);
            cand = da <= db ? Pt{ax, ay} : Pt{bx, by};
            if (!WalkableAt(cand[0], cand[1], 1, mesh)) continue;
        }
        int64_t d = (p[0] - cand[0]) * (p[0] - cand[0]) + (p[1] - cand[1]) * (p[1] - cand[1]);
        if (!have || d < bestD || (d == bestD && (cand[0] < best[0] || (cand[0] == best[0] && cand[1] < best[1])))) {
            bestD = d;
            best = cand;
            have = true;
        }
    }
    return have ? best : p;
}

int64_t ScalePct(const Value& bands, int64_t y) {
    size_t n = bands.size();
    if (n == 0) return 100;
    if (y <= bands[(size_t)0].X()) return bands[(size_t)0].Y();
    for (size_t i = 1; i < n; i++) {
        if (y <= bands[i].X()) {
            int64_t y0 = bands[i - 1].X(), p0 = bands[i - 1].Y();
            int64_t y1 = bands[i].X(), p1 = bands[i].Y();
            if (y1 == y0) return p1;
            return p0 + (p1 - p0) * (y - y0) / (y1 - y0);
        }
    }
    return bands[n - 1].Y();
}

int64_t Scaled(int64_t n, int64_t pct) { return (n * pct + 50) / 100; }

std::string DirOf(int64_t dx, int64_t dy, const std::string& old) {
    if (dx == 0 && dy == 0) return old;
    int64_t ax = dx < 0 ? -dx : dx, ay = dy < 0 ? -dy : dy;
    if (2 * ay < ax) return dx > 0 ? "e" : "w";
    if (2 * ax < ay) return dy > 0 ? "s" : "n";
    if (dx > 0) return dy > 0 ? "se" : "ne";
    return dy > 0 ? "sw" : "nw";
}

std::vector<WalkStep> SimulateWalk(const std::vector<Pt>& path, int64_t speed, const Value& bands, const std::string& dir0) {
    std::vector<WalkStep> out;
    int64_t fx = path[0][0] * 256;   // x << 8 without shifting a possibly negative value
    int64_t fy = path[0][1] * 256;
    std::string dir = dir0;
    int64_t v = speed * 256 / 30;
    size_t wi = 1;
    int guard = 0;
    while (wi < path.size() && guard < 200000) {
        guard++;
        int64_t tx = path[wi][0] * 256, ty = path[wi][1] * 256;
        int64_t dx = tx - fx, dy = ty - fy;
        int64_t pct = ScalePct(bands, fy >> 8);
        int64_t step = std::max<int64_t>(1, v * pct / 100);
        int64_t ln = ISqrt(dx * dx + dy * dy);
        if (ln <= step) { fx = tx; fy = ty; wi++; }
        else { fx += dx * step / ln; fy += dy * step / ln; }
        dir = DirOf(dx, dy, dir);
        out.push_back({fx, fy, dir});
    }
    return out;
}

}  // namespace Geo
}  // namespace QuipQuest
