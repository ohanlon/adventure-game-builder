// QuipQuest core (C#): the typed-command parser (spec/parser-spec.md). Pure string logic over the core's state.
using System;
using System.Collections.Generic;
using System.Linq;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public sealed class ParseResult
    {
        public bool Ok;
        public Dict Event;      // kind, verb, target, with  |  kind=selectVerb, verb
        public string Key = "";
        public Dict Args = new Dict();
    }

    public static class TextParser
    {
        static readonly string[] Stop = { "the", "a", "an", "my", "some", "please" };
        static readonly string[] Preps = { "with", "on", "onto", "to", "at", "in", "into", "from", "using", "against", "under", "up", "off", "about" };
        static readonly string[] RoomWords = { "room", "here", "around", "surroundings" };

        sealed class Cand
        {
            public string Target;
            public string Name;
            public List<List<string>> Phrases = new List<List<string>>();
        }

        /// <summary>Lowercase, letters and digits only (apostrophes vanish), split on anything else, stop words dropped.</summary>
        public static List<string> Tokenize(string s)
        {
            var o = new List<string>();
            var cur = new System.Text.StringBuilder();
            foreach (char ch in s.ToLowerInvariant().Replace("'", "").Replace("\u2019", ""))
            {
                if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) cur.Append(ch);
                else
                {
                    if (cur.Length > 0) o.Add(cur.ToString());
                    cur.Clear();
                }
            }
            if (cur.Length > 0) o.Add(cur.ToString());
            return o.Where(t => !Stop.Contains(t)).ToList();
        }

        public static ParseResult Parse(Core core, string line)
        {
            var toks = Tokenize(line);
            if (toks.Count == 0) return Fail("", new Dict());
            var prj = core.Prj;
            int best = -1, bestLen = 0, vi = 0;
            foreach (var vo in prj.Verbs)
            {
                foreach (var ph in VerbPhrases(core, J.D(vo)))
                {
                    if (ph.Count > bestLen && ph.Count <= toks.Count && toks.Take(ph.Count).SequenceEqual(ph))
                    {
                        best = vi;
                        bestLen = ph.Count;
                    }
                }
                vi++;
            }
            if (best < 0)
            {
                if (toks.Count == 1 && (toks[0] == "i" || toks[0] == "inv" || toks[0] == "inventory") && core.VerbDef("inventory").Count > 0)
                    return new ParseResult { Ok = true, Event = J.Map("kind", "selectVerb", "verb", "inventory") };
                return Fail("builtin.parse.unknown_verb", J.Map("word", toks[0]));
            }
            var verb = J.D(prj.Verbs[best]);
            string vword = string.Join(" ", toks.Take(bestLen));
            vword = vword.Substring(0, 1).ToUpperInvariant() + vword.Substring(1);
            string vid = J.Str(verb, "id");
            if (vid == "inventory") return new ParseResult { Ok = true, Event = J.Map("kind", "selectVerb", "verb", "inventory") };
            var rest = toks.Skip(bestLen).ToList();
            while (rest.Count > 0 && Preps.Contains(rest[0])) rest.RemoveAt(0);
            var n1 = rest;
            var n2 = new List<string>();
            for (int i = 1; i < rest.Count; i++)
            {
                if (Preps.Contains(rest[i]))
                {
                    n1 = rest.Take(i).ToList();
                    n2 = rest.Skip(i + 1).ToList();
                    while (n2.Count > 0 && Preps.Contains(n2[0])) n2.RemoveAt(0);
                    break;
                }
            }
            var cands = Candidates(core);
            if (n1.Count == 0)
            {
                if (vid == "look") return Ok("look", "room:" + J.Str(core.S, "room"), "");
                return Fail("builtin.parse.what", J.Map("verb", vword));
            }
            var r1 = Resolve(cands, n1);
            if (r1.Status != "ok") return NounFail(r1, n1);
            string t1 = r1.Target;
            bool needsSecond = J.Bool(verb, "needsSecond");
            if (n2.Count == 0)
            {
                if (needsSecond && t1.StartsWith("item:", StringComparison.Ordinal))
                    return Fail("builtin.parse.second", J.Map("verb", vword, "noun", string.Join(" ", n1)));
                return Ok(vid, t1, "");
            }
            if (!needsSecond) return Fail("builtin.parse.cant", new Dict());
            var r2 = Resolve(cands, n2);
            if (r2.Status != "ok") return NounFail(r2, n2);
            string t2 = r2.Target;
            if (t1.StartsWith("item:", StringComparison.Ordinal)) return Ok(vid, t2, t1);
            if (t2.StartsWith("item:", StringComparison.Ordinal)) return Ok(vid, t1, t2);
            return Fail("builtin.parse.cant", new Dict());
        }

        public static string Message(Core core, ParseResult res)
        {
            if (res.Key == "") return "";
            return Txt.Interpolate(core.Prj.TextOf(core.Lang, res.Key), res.Args);
        }

        static ParseResult Ok(string verb, string target, string with)
        {
            return new ParseResult { Ok = true, Event = J.Map("kind", "interact", "verb", verb, "target", target, "with", with) };
        }

        static ParseResult Fail(string key, Dict args) { return new ParseResult { Ok = false, Key = key, Args = args }; }

        sealed class Res
        {
            public string Status;
            public string Target;
            public List<string> Names;
        }

        static ParseResult NounFail(Res r, List<string> noun)
        {
            if (r.Status == "ambiguous") return Fail("builtin.parse.which", J.Map("options", string.Join(" or ", r.Names)));
            return Fail("builtin.parse.none", J.Map("noun", string.Join(" ", noun)));
        }

        static List<List<string>> VerbPhrases(Core core, Dict v)
        {
            var o = new List<List<string>> { Tokenize(J.Str(v, "id")) };
            foreach (var w in J.Arr(v, "synonyms")) o.Add(Tokenize((string)w));
            string nm = core.Prj.TextOf(core.Lang, J.Str(v, "name"));
            if (nm != "") o.Add(Tokenize(nm));
            return o;
        }

        static List<Cand> Candidates(Core core)
        {
            var prj = core.Prj;
            string room = J.Str(core.S, "room");
            var o = new List<Cand>();
            foreach (var it in J.L(core.S["inventory"])) o.Add(MakeCand("item:" + it, J.D(prj.Items[(string)it]), core));
            foreach (var ho in J.Arr(J.D(prj.Rooms[room]), "hotspots"))
            {
                var h = J.D(ho);
                string t = "hotspot:" + room + "/" + J.Str(h, "id");
                if (core.TargetPresent(t)) o.Add(MakeCand(t, h, core));
            }
            foreach (var eo in J.Arr(J.D(prj.Rooms[room]), "exits"))
            {
                var e = J.D(eo);
                string t = "exit:" + room + "/" + J.Str(e, "id");
                if (core.TargetPresent(t)) o.Add(MakeCand(t, e, core));
            }
            foreach (var cid in prj.Chars.Keys)
                if (cid != J.Str(core.S, "player") && core.TargetPresent("char:" + cid)) o.Add(MakeCand("char:" + cid, J.D(prj.Chars[cid]), core));
            var rc = new Cand { Target = "room:" + room, Name = "the room" };
            foreach (var w in RoomWords) rc.Phrases.Add(new List<string> { w });
            o.Add(rc);
            return o;
        }

        static Cand MakeCand(string target, Dict d, Core core)
        {
            string name = core.Prj.TextOf(core.Lang, J.Str(d, "name"));
            var c = new Cand { Target = target, Name = name };
            c.Phrases.Add(Tokenize(name));
            foreach (var a in J.Arr(d, "aliases")) c.Phrases.Add(Tokenize((string)a));
            return c;
        }

        /// <summary>exact phrase = 3; every typed word appears in the phrase = 2; otherwise no match.</summary>
        static Res Resolve(List<Cand> cands, List<string> noun)
        {
            int best = 0;
            var hits = new List<Cand>();
            foreach (var c in cands)
            {
                int sc = 0;
                foreach (var ph in c.Phrases)
                {
                    if (ph.Count == 0) continue;
                    if (ph.SequenceEqual(noun)) sc = Math.Max(sc, 3);
                    else
                    {
                        bool all = true;
                        foreach (var w in noun) if (!ph.Contains(w)) all = false;
                        if (all) sc = Math.Max(sc, 2);
                    }
                }
                if (sc == 0) continue;
                if (sc > best) { best = sc; hits = new List<Cand> { c }; }
                else if (sc == best) hits.Add(c);
            }
            if (hits.Count == 0) return new Res { Status = "none" };
            if (hits.Count > 1) return new Res { Status = "ambiguous", Names = hits.Select(h => h.Name).ToList() };
            return new Res { Status = "ok", Target = hits[0].Target };
        }
    }
}
