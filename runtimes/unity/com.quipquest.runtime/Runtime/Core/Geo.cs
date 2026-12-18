// QuipQuest core (C#): integer-only walk geometry (runtime spec section 11 and appendix A4).
using System;
using System.Collections.Generic;

namespace QuipQuest
{
    /// <summary>One walkable polygon with its holes, as integer rings.</summary>
    public sealed class Area
    {
        public List<long[]> Poly = new List<long[]>();
        public List<List<long[]>> Holes = new List<List<long[]>>();
    }

    /// <summary>A room's walk mesh: areas plus their edges, converted once from JSON.</summary>
    public sealed class Mesh
    {
        public List<Area> Areas = new List<Area>();
        public List<long[]> Edges = new List<long[]>();   // ax, ay, bx, by

        public static List<long[]> Ring(object o)
        {
            var r = new List<long[]>();
            foreach (var p in J.L(o)) r.Add(new[] { J.X(p), J.Y(p) });
            return r;
        }

        public static Mesh From(List<object> walkable)
        {
            var m = new Mesh();
            foreach (var ao in walkable)
            {
                var a = J.D(ao);
                var area = new Area { Poly = Ring(a["polygon"]) };
                foreach (var h in J.Arr(a, "holes")) area.Holes.Add(Ring(h));
                m.Areas.Add(area);
                AddEdges(m.Edges, area.Poly);
                foreach (var h in area.Holes) AddEdges(m.Edges, h);
            }
            return m;
        }

        static void AddEdges(List<long[]> edges, List<long[]> ring)
        {
            int n = ring.Count;
            for (int i = 0; i < n; i++)
            {
                var a = ring[i];
                var b = ring[(i + 1) % n];
                edges.Add(new[] { a[0], a[1], b[0], b[1] });
            }
        }
    }

    public static class Geo
    {
        public const long CoordLimit = 720;
        const long Inf = 1L << 60;

        public static long ISqrt(long n)
        {
            if (n <= 0) return 0;
            long x = (long)Math.Sqrt((double)n);   // float is only a seed; the loops make the result exact
            while (x * x > n) x--;
            while ((x + 1) * (x + 1) <= n) x++;
            return x;
        }

        public static long FloorDiv(long a, long b)
        {
            long q = a / b;
            if (a % b != 0 && ((a < 0) != (b < 0))) q--;
            return q;
        }

        public static long RoundDiv(long a, long b) { return FloorDiv(2 * a + b, 2 * b); }
        public static long Clamp(long v, long lo, long hi) { return v < lo ? lo : (v > hi ? hi : v); }

        /// <summary>0 outside, 1 on boundary, 2 strictly inside. The point is (px,py)/m.</summary>
        public static int Classify(long px, long py, long m, List<long[]> poly)
        {
            int n = poly.Count;
            bool inside = false;
            for (int i = 0; i < n; i++)
            {
                var a = poly[i];
                var b = poly[(i + 1) % n];
                long ax = a[0], ay = a[1], bx = b[0], by = b[1];
                long ex = bx - ax, ey = by - ay;
                long cr = ex * (py - ay * m) - ey * (px - ax * m);
                if (cr == 0)
                {
                    if (px >= Math.Min(ax, bx) * m && px <= Math.Max(ax, bx) * m && py >= Math.Min(ay, by) * m && py <= Math.Max(ay, by) * m)
                        return 1;
                }
                if ((ay * m > py) != (by * m > py))
                {
                    long lhs = (px - ax * m) * ey;
                    long rhs = ex * (py - ay * m);
                    if ((ey > 0 && lhs < rhs) || (ey < 0 && lhs > rhs)) inside = !inside;
                }
            }
            return inside ? 2 : 0;
        }

        /// <summary>Hotspot/exit/region polygons come straight from JSON.</summary>
        public static bool InPolygon(long x, long y, object polyJson)
        {
            return Classify(x, y, 1, Mesh.Ring(polyJson)) != 0;
        }

        public static bool WalkableAt(long px, long py, long m, Mesh mesh)
        {
            foreach (var a in mesh.Areas)
            {
                if (Classify(px, py, m, a.Poly) == 0) continue;
                bool blocked = false;
                foreach (var h in a.Holes)
                {
                    if (Classify(px, py, m, h) == 2) { blocked = true; break; }
                }
                if (!blocked) return true;
            }
            return false;
        }

        static long Gcd(long a, long b)
        {
            a = Math.Abs(a); b = Math.Abs(b);
            while (b != 0) { long t = a % b; a = b; b = t; }
            return a;
        }

        static void AddT(List<long[]> ts, long n, long d)
        {
            if (d < 0) { n = -n; d = -d; }
            if (n < 0 || n > d) return;
            long g = Gcd(n, d);
            if (g > 1) { n /= g; d /= g; }
            else if (n == 0) d = 1;
            ts.Add(new[] { n, d });
        }

        /// <summary>Exact segment test (spec 11.3).</summary>
        public static bool SegmentValid(long[] p, long[] q, Mesh mesh)
        {
            long px = p[0], py = p[1];
            long dx = q[0] - px, dy = q[1] - py;
            if (!WalkableAt(px, py, 1, mesh) || !WalkableAt(q[0], q[1], 1, mesh)) return false;
            if (dx == 0 && dy == 0) return true;
            var ts = new List<long[]> { new long[] { 0, 1 }, new long[] { 1, 1 } };
            foreach (var e in mesh.Edges)
            {
                long ax = e[0], ay = e[1];
                long ex = e[2] - ax, ey = e[3] - ay;
                long den = dx * ey - dy * ex;
                long apx = ax - px, apy = ay - py;
                if (den != 0)
                {
                    long tn = apx * ey - apy * ex;
                    long un = apx * dy - apy * dx;
                    long dd = den, tnn = tn, unn = un;
                    if (dd < 0) { dd = -dd; tnn = -tnn; unn = -unn; }
                    if (tnn >= 0 && tnn <= dd && unn >= 0 && unn <= dd) AddT(ts, tnn, dd);
                }
                else if (apx * dy - apy * dx == 0)
                {
                    long dd2 = dx * dx + dy * dy;
                    AddT(ts, apx * dx + apy * dy, dd2);
                    AddT(ts, (apx + ex) * dx + (apy + ey) * dy, dd2);
                }
            }
            ts.Sort((a, b) => (a[0] * b[1]).CompareTo(b[0] * a[1]));
            for (int i = 0; i < ts.Count - 1; i++)
            {
                var t1 = ts[i];
                var t2 = ts[i + 1];
                if (t1[0] * t2[1] == t2[0] * t1[1]) continue;
                long nn = t1[0] * t2[1] + t2[0] * t1[1];
                long mm = 2 * t1[1] * t2[1];
                if (!WalkableAt(px * mm + dx * nn, py * mm + dy * nn, mm, mesh)) return false;
            }
            return true;
        }

        static long Cost(long[] a, long[] b)
        {
            long dx = b[0] - a[0], dy = b[1] - a[1];
            return ISqrt((dx * dx + dy * dy) * 65536);
        }

        static bool Same(long[] a, long[] b) { return a[0] == b[0] && a[1] == b[1]; }

        public sealed class PathResult
        {
            public List<long[]> Path;
            public bool Blocked;
        }

        /// <summary>Spec 11.2 and A4. from/to are already snapped.</summary>
        public static PathResult FindPath(Mesh mesh, long[] from, long[] to)
        {
            if (Same(from, to)) return new PathResult { Path = new List<long[]> { from }, Blocked = false };
            if (SegmentValid(from, to, mesh)) return new PathResult { Path = new List<long[]> { from, to }, Blocked = false };
            var nodes = new List<long[]> { from, to };
            foreach (var a in mesh.Areas)
            {
                var rings = new List<List<long[]>> { a.Poly };
                rings.AddRange(a.Holes);
                foreach (var ring in rings)
                {
                    foreach (var v in ring)
                    {
                        bool dup = false;
                        foreach (var nd in nodes) if (Same(nd, v)) { dup = true; break; }
                        if (dup) continue;
                        if (WalkableAt(v[0], v[1], 1, mesh)) nodes.Add(v);
                    }
                }
            }
            int n = nodes.Count;
            var g = new long[n];
            var f = new long[n];
            var parent = new int[n];
            var closed = new bool[n];
            for (int i = 0; i < n; i++) { g[i] = Inf; f[i] = Inf; parent[i] = -1; }
            g[0] = 0;
            f[0] = Cost(nodes[0], nodes[1]);
            while (true)
            {
                int cur = -1;
                for (int i = 0; i < n; i++)   // ascending node number; strict '<' keeps the lowest number on ties
                {
                    if (!closed[i] && f[i] < Inf && (cur == -1 || f[i] < f[cur])) cur = i;
                }
                if (cur == -1) return new PathResult { Path = new List<long[]> { from }, Blocked = true };
                if (cur == 1) break;
                closed[cur] = true;
                for (int j = 0; j < n; j++)
                {
                    if (closed[j] || j == cur) continue;
                    if (!SegmentValid(nodes[cur], nodes[j], mesh)) continue;
                    long ng = g[cur] + Cost(nodes[cur], nodes[j]);
                    if (ng < g[j])
                    {
                        g[j] = ng;
                        f[j] = ng + Cost(nodes[j], nodes[1]);
                        parent[j] = cur;
                    }
                }
            }
            var path = new List<long[]>();
            int c = 1;
            while (c != -1) { path.Insert(0, nodes[c]); c = parent[c]; }
            return new PathResult { Path = path, Blocked = false };
        }

        /// <summary>Spec 11.4.</summary>
        public static long[] Snap(Mesh mesh, long[] p)
        {
            if (WalkableAt(p[0], p[1], 1, mesh)) return p;
            long[] best = null;
            long bestD = Inf;
            foreach (var e in mesh.Edges)
            {
                long ax = e[0], ay = e[1];
                long ex = e[2] - ax, ey = e[3] - ay;
                long den = ex * ex + ey * ey;
                long[] cand;
                if (den == 0) cand = new[] { ax, ay };
                else
                {
                    long num = Clamp((p[0] - ax) * ex + (p[1] - ay) * ey, 0, den);
                    cand = new[] { ax + RoundDiv(ex * num, den), ay + RoundDiv(ey * num, den) };
                }
                if (!WalkableAt(cand[0], cand[1], 1, mesh))
                {
                    // rounding left the boundary: fall back to the nearer edge endpoint (always on boundary)
                    long da = (p[0] - ax) * (p[0] - ax) + (p[1] - ay) * (p[1] - ay);
                    long bx = e[2], by = e[3];
                    long db = (p[0] - bx) * (p[0] - bx) + (p[1] - by) * (p[1] - by);
                    cand = da <= db ? new[] { ax, ay } : new[] { bx, by };
                    if (!WalkableAt(cand[0], cand[1], 1, mesh)) continue;
                }
                long d = (p[0] - cand[0]) * (p[0] - cand[0]) + (p[1] - cand[1]) * (p[1] - cand[1]);
                if (best == null || d < bestD || (d == bestD && (cand[0] < best[0] || (cand[0] == best[0] && cand[1] < best[1]))))
                {
                    bestD = d;
                    best = cand;
                }
            }
            return best ?? p;
        }

        /// <summary>Spec 11.6. bands: [[y,pct],...] sorted by y.</summary>
        public static long ScalePct(List<object> bands, long y)
        {
            if (bands.Count == 0) return 100;
            if (y <= J.X(bands[0])) return J.Y(bands[0]);
            for (int i = 1; i < bands.Count; i++)
            {
                if (y <= J.X(bands[i]))
                {
                    long y0 = J.X(bands[i - 1]), p0 = J.Y(bands[i - 1]);
                    long y1 = J.X(bands[i]), p1 = J.Y(bands[i]);
                    if (y1 == y0) return p1;
                    return p0 + (p1 - p0) * (y - y0) / (y1 - y0);
                }
            }
            return J.Y(bands[bands.Count - 1]);
        }

        public static long Scaled(long n, long pct) { return (n * pct + 50) / 100; }

        /// <summary>8-way facing for a movement vector (spec 11.5).</summary>
        public static string DirOf(long dx, long dy, string old)
        {
            if (dx == 0 && dy == 0) return old;
            long ax = Math.Abs(dx), ay = Math.Abs(dy);
            if (2 * ay < ax) return dx > 0 ? "e" : "w";
            if (2 * ax < ay) return dy > 0 ? "s" : "n";
            if (dx > 0) return dy > 0 ? "se" : "ne";
            return dy > 0 ? "sw" : "nw";
        }

        public struct WalkStep
        {
            public long Fx, Fy;
            public string Dir;
        }

        /// <summary>Per-tick simulation of a walk (spec 11.5).</summary>
        public static List<WalkStep> SimulateWalk(List<long[]> path, long speed, List<object> bands, string dir0)
        {
            var o = new List<WalkStep>();
            long fx = path[0][0] << 8;
            long fy = path[0][1] << 8;
            string dir = dir0;
            long v = speed * 256 / 30;
            int wi = 1;
            int guard = 0;
            while (wi < path.Count && guard < 200000)
            {
                guard++;
                long tx = path[wi][0] << 8;
                long ty = path[wi][1] << 8;
                long dx = tx - fx, dy = ty - fy;
                long pct = ScalePct(bands, fy >> 8);
                long step = Math.Max(1, v * pct / 100);
                long ln = ISqrt(dx * dx + dy * dy);
                if (ln <= step) { fx = tx; fy = ty; wi++; }
                else { fx += dx * step / ln; fy += dy * step / ln; }
                dir = DirOf(dx, dy, dir);
                o.Add(new WalkStep { Fx = fx, Fy = fy, Dir = dir });
            }
            return o;
        }
    }
}
