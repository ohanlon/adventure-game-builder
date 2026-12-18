// QuipQuest core (C#): loads a game project (runtime spec section 3) and checks references.
// Files come from a map of relative path -> text, so the same loader serves disk, Unity assets and tests.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public sealed class Project
    {
        public static readonly Dictionary<string, string> BuiltinStrings = new Dictionary<string, string>
        {
            { "builtin.nothing_happens", "Nothing happens." },
            { "builtin.cant_go", "You can't go that way." },
            { "builtin.parse.unknown_verb", "I don't know how to \"{word}\"." },
            { "builtin.parse.what", "{verb} what?" },
            { "builtin.parse.none", "You don't see any \"{noun}\" here." },
            { "builtin.parse.which", "Which do you mean: {options}?" },
            { "builtin.parse.second", "{verb} the {noun} on what?" },
            { "builtin.parse.cant", "That doesn't make sense." },
        };

        public Dict Game = new Dict();
        public Dict VarsDecl = new Dict();
        public List<string> VarOrder = new List<string>();
        public Dict Awards = new Dict();
        public long ScoreMax;
        public Dict Endings = new Dict();
        public Dict Assets = new Dict();
        public Dictionary<string, Dict> Strings = new Dictionary<string, Dict>();
        public Dict Items = new Dict();
        public Dict Chars = new Dict();
        public Dict Rooms = new Dict();
        public Dict Dialogues = new Dict();
        public List<Dict> GlobalRules = new List<Dict>();
        public List<object> Verbs = new List<object>();
        public string ContentHash = "";
        public List<string> Errors = new List<string>();
        public List<string> Warnings = new List<string>();

        Dictionary<string, string> files;
        StringBuilder hashText = new StringBuilder();
        bool usesCustom;

        // ---------------------------------------------------------------- loading

        /// <summary>Reads every project file under a folder into a relpath -> text map.</summary>
        public static Dictionary<string, string> ReadFolder(string root)
        {
            var map = new Dictionary<string, string>();
            if (!Directory.Exists(root)) return map;
            foreach (var path in Directory.GetFiles(root, "*.json", SearchOption.AllDirectories))
            {
                string rel = path.Substring(root.TrimEnd('/', '\\').Length + 1).Replace('\\', '/');
                map[rel] = File.ReadAllText(path, new UTF8Encoding(false));
            }
            return map;
        }

        public static Project LoadFolder(string root)
        {
            var p = new Project();
            p.Load(ReadFolder(root));
            return p;
        }

        public bool Load(Dictionary<string, string> projectFiles)
        {
            files = projectFiles;
            var g = ReadJson("game.json");
            if (g == null) { Errors.Add("E_LOAD: cannot read game.json"); return false; }
            Game = J.D(g);
            string fv = J.Str(Game, "formatVersion");
            if (!fv.StartsWith("1.", StringComparison.Ordinal)) { Errors.Add("E_VERSION: unsupported formatVersion '" + fv + "'"); return false; }
            Verbs = J.Arr(Game, "verbs");
            var v = ReadJson("variables.json");
            if (v != null)
                foreach (var d in J.Arr(J.D(v), "variables"))
                {
                    string id = J.Str(J.D(d), "id");
                    VarsDecl[id] = d;
                    VarOrder.Add(id);
                }
            var sc = ReadJson("score.json");
            if (sc != null)
            {
                ScoreMax = J.Int(J.D(sc), "max");
                foreach (var a in J.Arr(J.D(sc), "awards")) Awards[J.Str(J.D(a), "id")] = a;
            }
            var en = ReadJson("endings.json");
            if (en != null) foreach (var e in J.Arr(J.D(en), "endings")) Endings[J.Str(J.D(e), "id")] = e;
            var asx = ReadJson("assets.json");
            if (asx != null) foreach (var a in J.Arr(J.D(asx), "assets")) Assets[J.Str(J.D(a), "id")] = a;
            foreach (var f in List("text", ".json"))
            {
                var t = ReadJson("text/" + f);
                if (t != null) Strings[J.Str(J.D(t), "language")] = J.Obj(J.D(t), "strings");
            }
            foreach (var f in List("items", ".item.json")) { var d = J.D(ReadJson("items/" + f)); Items[J.Str(d, "id")] = d; }
            foreach (var f in List("characters", ".character.json")) { var d = J.D(ReadJson("characters/" + f)); Chars[J.Str(d, "id")] = d; }
            foreach (var f in List("rooms", ".room.json")) { var d = J.D(ReadJson("rooms/" + f)); Rooms[J.Str(d, "id")] = d; }
            foreach (var f in List("dialogues", ".dialogue.json")) { var d = J.D(ReadJson("dialogues/" + f)); Dialogues[J.Str(d, "id")] = d; }
            long order = 0;
            foreach (var f in List("rules", ".rules.json"))
            {
                var d = J.D(ReadJson("rules/" + f));
                foreach (var ro in J.Arr(d, "rules"))
                {
                    var r = J.D(ro);
                    r["_ord"] = order++;
                    GlobalRules.Add(r);
                }
            }
            order = 0;
            foreach (var rid in Rooms.Keys)
                foreach (var ro in J.Arr(J.D(Rooms[rid]), "rules"))
                {
                    var r = J.D(ro);
                    r["_ord"] = order++;
                    r["_room"] = rid;
                }
            ContentHash = J.Sha256Hex(hashText.ToString());
            Validate();
            return Errors.Count == 0;
        }

        object ReadJson(string rel)
        {
            if (!files.TryGetValue(rel, out var txt)) return null;
            hashText.Append(rel).Append('\n').Append(txt).Append('\n');
            try { return J.Parse(txt); }
            catch (Exception e) { Errors.Add("E_PARSE: " + rel + " is not valid JSON (" + e.Message + ")"); return null; }
        }

        List<string> List(string dir, string suffix)
        {
            var o = new List<string>();
            foreach (var k in files.Keys)
            {
                if (k.StartsWith(dir + "/", StringComparison.Ordinal) && k.EndsWith(suffix, StringComparison.Ordinal)
                    && k.IndexOf('/', dir.Length + 1) < 0)
                    o.Add(k.Substring(dir.Length + 1));
            }
            o.Sort(string.CompareOrdinal);
            return o;
        }

        public string TextOf(string lang, string key)
        {
            if (Strings.TryGetValue(lang, out var t) && t.TryGetValue(key, out var s)) return (string)s;
            string dl = J.Str(Game, "defaultLanguage", "en");
            if (Strings.TryGetValue(dl, out var t2) && t2.TryGetValue(key, out var s2)) return (string)s2;
            if (BuiltinStrings.TryGetValue(key, out var b)) return b;
            return key;
        }

        // ---------------------------------------------------------------- reference validation

        void Err(string msg) { Errors.Add("E_REF: " + msg); }

        void Validate()
        {
            if (!Rooms.ContainsKey(J.Str(Game, "startRoom"))) Err("startRoom '" + J.Str(Game, "startRoom") + "' does not exist");
            if (!Chars.ContainsKey(J.Str(Game, "player"))) Err("player '" + J.Str(Game, "player") + "' does not exist");
            long total = 0;
            foreach (var a in Awards.Values) total += J.Int(J.D(a), "points");
            if (total != ScoreMax) Warnings.Add("W_SCORE: awards sum to " + total + " but score.max is " + ScoreMax);
            foreach (var rid in Rooms.Keys)
            {
                var r = J.D(Rooms[rid]);
                var seen = new HashSet<string>();
                foreach (var kind in new[] { "walkable", "hotspots", "exits", "props", "regions", "markers", "walkbehinds" })
                    foreach (var o in J.Arr(r, kind))
                    {
                        string key = kind + ":" + J.Str(J.D(o), "id");
                        if (!seen.Add(key)) Err("room " + rid + ": duplicate " + key);
                    }
                foreach (var a in J.Arr(r, "walkable"))
                    foreach (var p in J.L(J.D(a)["polygon"]))
                        if (J.X(p) < 0 || J.X(p) > Geo.CoordLimit || J.Y(p) < 0 || J.Y(p) > Geo.CoordLimit)
                            Err("room " + rid + ": walkable coordinate outside 0.." + Geo.CoordLimit);
                foreach (var eo in J.Arr(r, "exits"))
                {
                    var e = J.D(eo);
                    string to = J.Str(e, "toRoom");
                    if (!Rooms.ContainsKey(to)) Err("room " + rid + " exit " + J.Str(e, "id") + ": unknown room " + to);
                    else if (e.ContainsKey("toMarker") && !HasMarker(to, J.Str(e, "toMarker")))
                        Err("room " + rid + " exit " + J.Str(e, "id") + ": unknown marker " + J.Str(e, "toMarker"));
                }
                foreach (var co in J.Arr(r, "characters"))
                    if (!Chars.ContainsKey(J.Str(J.D(co), "char"))) Err("room " + rid + ": unknown character " + J.Str(J.D(co), "char"));
                foreach (var ro in J.Arr(r, "rules")) CheckRule(J.D(ro), "room " + rid);
            }
            foreach (var r in GlobalRules) CheckRule(r, "global");
            foreach (var did in Dialogues.Keys)
            {
                var d = J.D(Dialogues[did]);
                var nodeIds = new HashSet<string>();
                foreach (var n in J.Arr(d, "nodes")) nodeIds.Add(J.Str(J.D(n), "id"));
                if (!nodeIds.Contains(J.Str(d, "start"))) Err("dialogue " + did + ": unknown start node");
                foreach (var no in J.Arr(d, "nodes"))
                {
                    var n = J.D(no);
                    CheckActions(J.Arr(n, "do"), "dialogue " + did);
                    foreach (var oo in J.Arr(n, "options"))
                    {
                        var o = J.D(oo);
                        CheckActions(J.Arr(o, "do"), "dialogue " + did);
                        if (o.ContainsKey("when")) CheckCond(J.D(o["when"]), "dialogue " + did);
                        string gt = J.Str(o, "goto");
                        if (gt != "" && gt != "$end" && gt != "$return" && !nodeIds.Contains(gt))
                            Err("dialogue " + did + ": option " + J.Str(o, "id") + " goes to unknown node " + gt);
                    }
                }
            }
            Game["requiresEngineWork"] = usesCustom;
        }

        bool HasMarker(string room, string marker)
        {
            foreach (var m in J.Arr(J.D(Rooms[room]), "markers")) if (J.Str(J.D(m), "id") == marker) return true;
            return false;
        }

        void CheckRule(Dict rule, string where)
        {
            string w = where + " rule " + J.Str(rule, "id");
            if (rule.ContainsKey("when")) CheckCond(J.D(rule["when"]), w);
            CheckActions(J.Arr(rule, "do"), w);
        }

        void CheckCond(Dict c, string w)
        {
            foreach (var kv in c)
            {
                switch (kv.Key)
                {
                    case "all": case "any": foreach (var x in J.L(kv.Value)) CheckCond(J.D(x), w); break;
                    case "not": CheckCond(J.D(kv.Value), w); break;
                    case "var": if (!VarsDecl.ContainsKey((string)kv.Value)) Err(w + ": unknown variable " + kv.Value); break;
                    case "has": if (!Items.ContainsKey((string)kv.Value)) Err(w + ": unknown item " + kv.Value); break;
                    case "inRoom": case "visited": if (!Rooms.ContainsKey((string)kv.Value)) Err(w + ": unknown room " + kv.Value); break;
                    case "awarded": if (!Awards.ContainsKey((string)kv.Value)) Err(w + ": unknown award " + kv.Value); break;
                    case "custom": usesCustom = true; CheckCustom(J.Str(J.D(kv.Value), "name"), "condition", w); break;
                }
            }
        }

        void CheckCustom(string name, string kind, string w)
        {
            foreach (var d in J.Arr(Game, "customActions"))
                if (J.Str(J.D(d), "name") == name && J.Str(J.D(d), "kind") == kind) return;
            Err(w + ": custom " + kind + " '" + name + "' is not declared in game.json");
        }

        void CheckActions(List<object> actions, string w)
        {
            foreach (var ao in actions)
            {
                var a = J.D(ao);
                string kind = J.Str(a, "do");
                switch (kind)
                {
                    case "if":
                        CheckCond(J.D(a["when"]), w);
                        CheckActions(J.Arr(a, "then"), w);
                        CheckActions(J.Arr(a, "else"), w);
                        break;
                    case "set": case "add": case "random":
                        if (!VarsDecl.ContainsKey(J.Str(a, "var"))) Err(w + ": unknown variable " + J.Str(a, "var"));
                        break;
                    case "giveItem": case "removeItem":
                        if (!Items.ContainsKey(J.Str(a, "item"))) Err(w + ": unknown item " + J.Str(a, "item"));
                        break;
                    case "award":
                        if (!Awards.ContainsKey(J.Str(a, "award"))) Err(w + ": unknown award " + J.Str(a, "award"));
                        break;
                    case "gotoRoom":
                        if (!Rooms.ContainsKey(J.Str(a, "room"))) Err(w + ": unknown room " + J.Str(a, "room"));
                        break;
                    case "startDialogue":
                        if (!Dialogues.ContainsKey(J.Str(a, "dialogue"))) Err(w + ": unknown dialogue " + J.Str(a, "dialogue"));
                        break;
                    case "die": case "endGame":
                        if (!Endings.ContainsKey(J.Str(a, "ending"))) Err(w + ": unknown ending " + J.Str(a, "ending"));
                        break;
                    case "say":
                        if (J.Str(a, "who") != "narrator" && !Chars.ContainsKey(J.Str(a, "who"))) Err(w + ": unknown speaker " + J.Str(a, "who"));
                        break;
                    case "walk": case "face": case "place": case "animate":
                        if (!Chars.ContainsKey(J.Str(a, "who"))) Err(w + ": unknown character " + J.Str(a, "who"));
                        break;
                    case "custom":
                        usesCustom = true;
                        CheckCustom(J.Str(a, "name"), "action", w);
                        break;
                }
            }
        }
    }
}
