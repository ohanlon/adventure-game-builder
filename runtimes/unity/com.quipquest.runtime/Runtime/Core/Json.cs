// QuipQuest core (C#): JSON values, parsing and canonical text (runtime spec sections 2 and 4).
// Values are: null, bool, long, string, List<object>, Dictionary<string, object>. No floats, ever.
// This file has no engine dependency; it compiles under Unity (netstandard2.1) and plain .NET.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace QuipQuest
{
    public static class J
    {
        // ---------------------------------------------------------------- typed access
        public static Dictionary<string, object> D(object o) { return (Dictionary<string, object>)o; }
        public static List<object> L(object o) { return (List<object>)o; }
        public static string S(object o) { return (string)o; }
        public static long I(object o) { return o is long l ? l : Convert.ToInt64(o); }
        public static bool B(object o) { return (bool)o; }

        public static bool Has(Dictionary<string, object> d, string k) { return d.ContainsKey(k); }
        public static string Str(Dictionary<string, object> d, string k, string def = "")
        { return d.TryGetValue(k, out var v) && v != null ? (string)v : def; }
        public static long Int(Dictionary<string, object> d, string k, long def = 0)
        { return d.TryGetValue(k, out var v) && v != null ? I(v) : def; }
        public static bool Bool(Dictionary<string, object> d, string k, bool def = false)
        { return d.TryGetValue(k, out var v) && v != null ? (bool)v : def; }
        public static Dictionary<string, object> Obj(Dictionary<string, object> d, string k)
        { return d.TryGetValue(k, out var v) && v != null ? (Dictionary<string, object>)v : new Dictionary<string, object>(); }
        public static List<object> Arr(Dictionary<string, object> d, string k)
        { return d.TryGetValue(k, out var v) && v != null ? (List<object>)v : new List<object>(); }

        public static Dictionary<string, object> Map(params object[] kv)
        {
            var d = new Dictionary<string, object>();
            for (int i = 0; i + 1 < kv.Length; i += 2) d[(string)kv[i]] = Norm(kv[i + 1]);
            return d;
        }

        /// <summary>Make a value JSON-shaped: int -> long, arrays -> List&lt;object&gt;.</summary>
        public static object Norm(object v)
        {
            switch (v)
            {
                case null: return null;
                case int i: return (long)i;
                case long _: case bool _: case string _: return v;
                case long[] a: { var l = new List<object>(); foreach (var x in a) l.Add(x); return l; }
                case Dictionary<string, object> _: return v;
                case List<object> _: return v;
                case IEnumerable e: { var l = new List<object>(); foreach (var x in e) l.Add(Norm(x)); return l; }
            }
            return v;
        }

        public static List<object> Pt(long x, long y) { return new List<object> { x, y }; }
        public static long X(object p) { return (long)((List<object>)p)[0]; }
        public static long Y(object p) { return (long)((List<object>)p)[1]; }

        /// <summary>Deep copy of a JSON value.</summary>
        public static object Clone(object v)
        {
            if (v is Dictionary<string, object> d)
            {
                var c = new Dictionary<string, object>(d.Count);
                foreach (var kv in d) c[kv.Key] = Clone(kv.Value);
                return c;
            }
            if (v is List<object> l)
            {
                var c = new List<object>(l.Count);
                foreach (var e in l) c.Add(Clone(e));
                return c;
            }
            return v;
        }

        public static bool Eq(object a, object b)
        {
            if (a == null || b == null) return a == null && b == null;
            if (a is long x && b is long y) return x == y;
            return a.Equals(b);
        }

        public static int CodePoints(string s)
        {
            int n = 0;
            for (int i = 0; i < s.Length; i++)
            {
                if (char.IsHighSurrogate(s[i]) && i + 1 < s.Length && char.IsLowSurrogate(s[i + 1])) i++;
                n++;
            }
            return n;
        }

        /// <summary>Sub-string by code point index and count (GDScript substr semantics).</summary>
        public static string SubCp(string s, int start, int count = int.MaxValue)
        {
            var sb = new StringBuilder();
            int idx = 0;
            for (int i = 0; i < s.Length; i++)
            {
                int w = (char.IsHighSurrogate(s[i]) && i + 1 < s.Length && char.IsLowSurrogate(s[i + 1])) ? 2 : 1;
                if (idx >= start && idx - start < count) sb.Append(s, i, w);
                if (w == 2) i++;
                idx++;
            }
            return sb.ToString();
        }

        /// <summary>GDScript get_slice(":", n): the n-th part, or "" when there is none.</summary>
        public static string Slice(string s, char sep, int n)
        {
            var parts = s.Split(sep);
            return n < parts.Length ? parts[n] : "";
        }

        // ---------------------------------------------------------------- canonical text
        public static string Canon(object v)
        {
            var sb = new StringBuilder();
            CanonTo(sb, v);
            return sb.ToString();
        }

        static void CanonTo(StringBuilder sb, object v)
        {
            switch (v)
            {
                case null: sb.Append("null"); return;
                case bool b: sb.Append(b ? "true" : "false"); return;
                case long l: sb.Append(l.ToString(CultureInfo.InvariantCulture)); return;
                case int i: sb.Append(i.ToString(CultureInfo.InvariantCulture)); return;
                case string s: Esc(sb, s); return;
                case Dictionary<string, object> d:
                {
                    var keys = new List<string>(d.Keys);
                    keys.Sort(string.CompareOrdinal);
                    sb.Append('{');
                    for (int k = 0; k < keys.Count; k++)
                    {
                        if (k > 0) sb.Append(',');
                        Esc(sb, keys[k]);
                        sb.Append(':');
                        CanonTo(sb, d[keys[k]]);
                    }
                    sb.Append('}');
                    return;
                }
                case IEnumerable e:
                {
                    sb.Append('[');
                    bool first = true;
                    foreach (var x in e)
                    {
                        if (!first) sb.Append(',');
                        first = false;
                        CanonTo(sb, x);
                    }
                    sb.Append(']');
                    return;
                }
            }
            throw new InvalidOperationException("canon: unsupported type " + v.GetType());
        }

        static void Esc(StringBuilder sb, string s)
        {
            sb.Append('"');
            foreach (char c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 32) sb.Append("\\u").Append(((int)c).ToString("x4"));
                        else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
        }

        public static string Sha256Hex(string s)
        {
            using (var sha = SHA256.Create())
            {
                var h = sha.ComputeHash(new UTF8Encoding(false).GetBytes(s));
                var sb = new StringBuilder(h.Length * 2);
                foreach (var b in h) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }

        // ---------------------------------------------------------------- parser
        /// <summary>Parses JSON text. Integral numbers become long; a non-integral number is an error (spec section 2).</summary>
        public static object Parse(string text)
        {
            var p = new Reader(text);
            p.Ws();
            var v = p.Value();
            p.Ws();
            if (p.pos != text.Length) throw new FormatException("trailing characters at " + p.pos);
            return v;
        }

        sealed class Reader
        {
            readonly string t;
            public int pos;
            public Reader(string text) { t = text.Length > 0 && text[0] == '\uFEFF' ? text.Substring(1) : text; }
            public void Ws() { while (pos < t.Length && (t[pos] == ' ' || t[pos] == '\n' || t[pos] == '\r' || t[pos] == '\t')) pos++; }
            Exception Err(string m) { return new FormatException(m + " at " + pos); }

            public object Value()
            {
                if (pos >= t.Length) throw Err("unexpected end");
                char c = t[pos];
                switch (c)
                {
                    case '{': return Object();
                    case '[': return Array();
                    case '"': return String();
                    case 't': Expect("true"); return true;
                    case 'f': Expect("false"); return false;
                    case 'n': Expect("null"); return null;
                }
                return Number();
            }

            void Expect(string w)
            {
                if (string.CompareOrdinal(t, pos, w, 0, w.Length) != 0) throw Err("bad literal");
                pos += w.Length;
            }

            object Object()
            {
                var d = new Dictionary<string, object>();
                pos++; Ws();
                if (t[pos] == '}') { pos++; return d; }
                while (true)
                {
                    Ws();
                    if (t[pos] != '"') throw Err("expected key");
                    string k = String();
                    Ws();
                    if (t[pos] != ':') throw Err("expected ':'");
                    pos++; Ws();
                    d[k] = Value();
                    Ws();
                    if (t[pos] == ',') { pos++; continue; }
                    if (t[pos] == '}') { pos++; return d; }
                    throw Err("expected ',' or '}'");
                }
            }

            object Array()
            {
                var l = new List<object>();
                pos++; Ws();
                if (t[pos] == ']') { pos++; return l; }
                while (true)
                {
                    Ws();
                    l.Add(Value());
                    Ws();
                    if (t[pos] == ',') { pos++; continue; }
                    if (t[pos] == ']') { pos++; return l; }
                    throw Err("expected ',' or ']'");
                }
            }

            string String()
            {
                var sb = new StringBuilder();
                pos++;
                while (true)
                {
                    if (pos >= t.Length) throw Err("unterminated string");
                    char c = t[pos++];
                    if (c == '"') return sb.ToString();
                    if (c != '\\') { sb.Append(c); continue; }
                    char e = t[pos++];
                    switch (e)
                    {
                        case '"': sb.Append('"'); break;
                        case '\\': sb.Append('\\'); break;
                        case '/': sb.Append('/'); break;
                        case 'b': sb.Append('\b'); break;
                        case 'f': sb.Append('\f'); break;
                        case 'n': sb.Append('\n'); break;
                        case 'r': sb.Append('\r'); break;
                        case 't': sb.Append('\t'); break;
                        case 'u':
                            sb.Append((char)Convert.ToInt32(t.Substring(pos, 4), 16));
                            pos += 4;
                            break;
                        default: throw Err("bad escape");
                    }
                }
            }

            object Number()
            {
                int s = pos;
                while (pos < t.Length && "+-0123456789.eE".IndexOf(t[pos]) >= 0) pos++;
                string n = t.Substring(s, pos - s);
                if (n.Length == 0) throw Err("unexpected character '" + t[s] + "'");
                if (long.TryParse(n, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var l)) return l;
                double d = double.Parse(n, CultureInfo.InvariantCulture);
                if (d == Math.Floor(d) && Math.Abs(d) < 9e15) return (long)d;
                throw Err("non-integer number in game data: " + n);
            }
        }
    }
}
