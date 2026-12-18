// QuipQuest core (C#): conditions and rule/interaction resolution (spec sections 7 and 9, appendix A2/A10).
using System;
using System.Collections.Generic;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public sealed partial class Core
    {
        object Val(object v)
        {
            if (v is Dict d) return Vars[(string)d["var"]];
            return v;
        }

        public bool Cond(Dict c)
        {
            if (c.ContainsKey("all"))
            {
                foreach (var x in J.L(c["all"])) if (!Cond(J.D(x))) return false;
                return true;
            }
            if (c.ContainsKey("any"))
            {
                foreach (var x in J.L(c["any"])) if (Cond(J.D(x))) return true;
                return false;
            }
            if (c.ContainsKey("not")) return !Cond(J.D(c["not"]));
            if (c.ContainsKey("var"))
            {
                object a = Vars[(string)c["var"]];
                object b = Val(c["value"]);
                switch ((string)c["op"])
                {
                    case "==": return J.Eq(a, b);
                    case "!=": return !J.Eq(a, b);
                    case "<": return J.I(a) < J.I(b);
                    case "<=": return J.I(a) <= J.I(b);
                    case ">": return J.I(a) > J.I(b);
                    case ">=": return J.I(a) >= J.I(b);
                }
                return false;
            }
            if (c.ContainsKey("has")) return InInventory((string)c["has"]);
            if (c.ContainsKey("inRoom")) return Room == (string)c["inRoom"];
            if (c.ContainsKey("visited")) return Visited.ContainsKey((string)c["visited"]);
            if (c.ContainsKey("awarded")) return Awarded.ContainsKey((string)c["awarded"]);
            if (c.ContainsKey("fired")) return J.Int(J.D(S["fired"]), (string)c["fired"], 0) > 0;
            if (c.ContainsKey("chosen"))
            {
                var x = J.D(c["chosen"]);
                return J.D(S["chosen"]).ContainsKey(J.Str(x, "dialogue") + "/" + J.Str(x, "node") + "/" + J.Str(x, "option"));
            }
            if (c.ContainsKey("charIn"))
            {
                var x = J.D(c["charIn"]);
                return (string)CharState(J.Str(x, "char"))["room"] == J.Str(x, "room");
            }
            if (c.ContainsKey("custom"))
            {
                var cc = J.D(c["custom"]);
                foreach (var d in J.Arr(Prj.Game, "customActions"))
                {
                    var dd = J.D(d);
                    if (J.Str(dd, "name") == J.Str(cc, "name"))
                    {
                        Emit("custom", "name", dd["name"], "args", cc.ContainsKey("args") ? cc["args"] : new Dict(), "kind", "condition");
                        return J.Bool(dd, "stubResult", false);
                    }
                }
                return false;
            }
            return true;
        }

        // ------------------------------------------------------------------ rule resolution (spec 9)

        string NormTarget(string t, string room)
        {
            if (t == "*" || t.IndexOf(':') < 0) return t;
            string kind = J.Slice(t, ':', 0);
            string id = J.Slice(t, ':', 1);
            if (Array.IndexOf(RoomKinds, kind) >= 0 && id.IndexOf('/') < 0 && room != "") return kind + ":" + room + "/" + id;
            return t;
        }

        /// <summary>-1 for no match, else the specificity (interact only).</summary>
        int OnMatches(Dict on, Dict ev, string ruleRoom)
        {
            string type = (string)on["type"];
            if (type != (string)ev["type"]) return -1;
            switch (type)
            {
                case "interact":
                {
                    int spec = 0;
                    if ((string)on["verb"] != "*")
                    {
                        if ((string)on["verb"] != (string)ev["verb"]) return -1;
                        spec++;
                    }
                    string t = NormTarget((string)on["target"], ruleRoom);
                    if (t != "*")
                    {
                        if (t != (string)ev["target"]) return -1;
                        spec++;
                    }
                    string w = J.Str(on, "with");
                    string ew = J.Str(ev, "with");
                    if (w == "") { if (ew != "") return -1; }
                    else if (w == "*") { if (ew == "") return -1; }
                    else
                    {
                        if (w != ew) return -1;
                        spec++;
                    }
                    return spec;
                }
                case "region.enter":
                case "region.leave":
                    if ((string)on["region"] != (string)ev["region"]) return -1;
                    if (on.ContainsKey("who") && (string)on["who"] != (string)ev["who"]) return -1;
                    break;
                case "timer":
                    if ((string)on["timer"] != (string)ev["timer"]) return -1;
                    break;
                case "dialogue.end":
                    if ((string)on["dialogue"] != (string)ev["dialogue"]) return -1;
                    break;
            }
            return 0;
        }

        sealed class Found
        {
            public int Scope;       // 0 = room, 1 = global
            public int NegSpec;
            public long Ord;
            public Dict Rule;
        }

        List<Found> Collect(Dict ev, string room)
        {
            var found = new List<Found>();
            var scopes = new List<KeyValuePair<int, KeyValuePair<List<Dict>, string>>>();
            if (room != "" && Prj.Rooms.ContainsKey(room))
            {
                var rl = new List<Dict>();
                foreach (var r in J.Arr(J.D(Prj.Rooms[room]), "rules")) rl.Add(J.D(r));
                scopes.Add(new KeyValuePair<int, KeyValuePair<List<Dict>, string>>(0, new KeyValuePair<List<Dict>, string>(rl, room)));
            }
            scopes.Add(new KeyValuePair<int, KeyValuePair<List<Dict>, string>>(1, new KeyValuePair<List<Dict>, string>(Prj.GlobalRules, "")));
            foreach (var sc in scopes)
            {
                foreach (var r in sc.Value.Key)
                {
                    int spec = OnMatches(J.D(r["on"]), ev, sc.Value.Value);
                    if (spec < 0) continue;
                    if (J.Bool(r, "once") && J.Int(J.D(S["fired"]), J.Str(r, "id"), 0) > 0) continue;
                    if (r.ContainsKey("when") && !Cond(J.D(r["when"]))) continue;
                    found.Add(new Found { Scope = sc.Key, NegSpec = -spec, Ord = J.I(r["_ord"]), Rule = r });
                }
            }
            found.Sort((a, b) =>
            {
                if (a.Scope != b.Scope) return a.Scope.CompareTo(b.Scope);
                if (a.NegSpec != b.NegSpec) return a.NegSpec.CompareTo(b.NegSpec);
                return a.Ord.CompareTo(b.Ord);
            });
            return found;
        }

        List<object> RunRules(List<Found> found, bool firstOnly)
        {
            var actions = new List<object>();
            foreach (var f in found)
            {
                var r = f.Rule;
                string id = J.Str(r, "id");
                var fired = J.D(S["fired"]);
                fired[id] = J.Int(fired, id, 0) + 1;
                Emit("rule.fired", "rule", id, "scope", f.Scope == 0 ? "room" : "global");
                actions.AddRange(J.Arr(r, "do"));
                if (firstOnly && !J.Bool(r, "fallthrough")) break;
            }
            return actions;
        }

        List<object> Dispatch(Dict ev)
        {
            string t = (string)ev["type"];
            switch (t)
            {
                case "interact": return DispatchInteract(ev);
                case "_move":
                {
                    long n = J.Str(ev, "transition", "cut") == "cut" ? 0 : 15;
                    return new List<object>
                    {
                        J.Map("do", "_wait", "n", n),
                        J.Map("do", "_domove", "room", ev["room"], "marker", J.Str(ev, "marker"), "noexit", J.Bool(ev, "noexit")),
                        J.Map("do", "_wait", "n", n),
                    };
                }
                case "_autosave": return new List<object> { J.Map("do", "_autosave") };
                case "_say_error": return new List<object> { J.Map("do", "narrate", "text", ev["key"], "args", ev["args"]) };
                case "room.exit":
                    Emit("room.exit", "room", Room);
                    return RunRules(Collect(ev, Room), false);
            }
            return RunRules(Collect(ev, Room), false);
        }

        Dict Rec(Dict b, string via)
        {
            var r = new Dict(b);
            r["via"] = via;
            return r;
        }

        void EmitInteraction(Dict rec)
        {
            var r = new Dict { { "tick", Tick }, { "ev", "interaction" } };
            foreach (var kv in rec) r[kv.Key] = kv.Value;
            outputs.Add(r);
        }

        List<object> DispatchInteract(Dict ev)
        {
            string verb = (string)ev["verb"];
            string target = (string)ev["target"];
            string with = J.Str(ev, "with");
            var found = Collect(ev, Room);
            var e = ev;
            if (found.Count == 0 && with != "" && target.StartsWith("item:", StringComparison.Ordinal) && with.StartsWith("item:", StringComparison.Ordinal))
            {
                e = J.Map("type", "interact", "verb", verb, "target", with, "with", target);
                found = Collect(e, Room);
            }
            var b = new Dict { { "verb", e["verb"] }, { "target", e["target"] } };
            if (J.Str(e, "with") != "") b["with"] = e["with"];
            if (found.Count > 0)
            {
                EmitInteraction(Rec(b, "rule:" + J.Str(found[0].Rule, "id")));
                return RunRules(found, true);
            }
            string kind = J.Slice(target, ':', 0);
            string id = J.Slice(target, ':', 1);
            // implicit exit
            if (kind == "exit" && verb == "walk" && with == "")
            {
                var ex = FindObj("exits", id);
                EmitInteraction(Rec(b, "implicit_exit"));
                if (ex.ContainsKey("when") && !Cond(J.D(ex["when"])))
                    return new List<object> { J.Map("do", "narrate", "text", J.Str(ex, "lockedText", "builtin.cant_go")) };
                return new List<object> { J.Map("do", "gotoRoom", "room", ex["toRoom"], "marker", J.Str(ex, "toMarker"), "transition", J.Str(ex, "transition", "cut")) };
            }
            // per-target response
            if (with == "")
            {
                string resp = "";
                switch (kind)
                {
                    case "hotspot": resp = J.Str(J.Obj(FindObj("hotspots", id), "responses"), verb); break;
                    case "item": if (Prj.Items.ContainsKey(id)) resp = J.Str(J.Obj(J.D(Prj.Items[id]), "responses"), verb); break;
                    case "char": if (Prj.Chars.ContainsKey(id)) resp = J.Str(J.Obj(J.D(Prj.Chars[id]), "responses"), verb); break;
                }
                if (resp != "")
                {
                    EmitInteraction(Rec(b, "response"));
                    return new List<object> { J.Map("do", "narrate", "text", resp) };
                }
            }
            // fallbacks
            string fkey = with != "" ? "use_with" : verb;
            var chain = new List<KeyValuePair<string, Dict>>();
            if (kind == "hotspot")
            {
                var h = FindObj("hotspots", id);
                chain.Add(new KeyValuePair<string, Dict>("hotspot:" + J.Str(h, "_room") + "/" + id, J.Obj(h, "fallbacks")));
            }
            chain.Add(new KeyValuePair<string, Dict>("room:" + Room, J.Obj(J.D(Prj.Rooms[Room]), "fallbacks")));
            chain.Add(new KeyValuePair<string, Dict>("game", J.Obj(Prj.Game, "fallbacks")));
            foreach (var c in chain)
            {
                if (c.Value.ContainsKey(fkey) && J.L(c.Value[fkey]).Count > 0)
                {
                    var lst = J.L(c.Value[fkey]);
                    string ck = c.Key + "|" + fkey;
                    var fbc = J.D(S["fbc"]);
                    long n = J.Int(fbc, ck, 0);
                    fbc[ck] = n + 1;
                    EmitInteraction(Rec(b, "fallback:" + ck));
                    return new List<object> { J.Map("do", "narrate", "text", lst[(int)(n % lst.Count)]) };
                }
            }
            EmitInteraction(Rec(b, "builtin"));
            return new List<object> { J.Map("do", "narrate", "text", "builtin.nothing_happens") };
        }
    }
}
