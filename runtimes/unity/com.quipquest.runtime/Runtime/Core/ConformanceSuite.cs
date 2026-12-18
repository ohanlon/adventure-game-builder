// The conformance suite runner, shared by every host of the C# core (plain .NET console, Unity editor command).
// Same contract as tests/run_conformance.gd and tests/run_parser.gd: every case in spec/conformance/cases must match its
// expected trace byte for byte, and every parser case must match.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public static class ConformanceSuite
    {
        static string root = ".";

        /// <summary>Runs every case (and the parser suites when no single case is named). Returns the number of failures.</summary>
        public static int Run(string repoRoot, string only, bool update, Action<string> log)
        {
            root = Path.GetFullPath(repoRoot);
            Log = log;
            int failed = 0, total = 0;
            var casesDir = Path.Combine(root, "spec", "conformance", "cases");
            var names = new List<string>();
            foreach (var d in Directory.GetDirectories(casesDir)) names.Add(Path.GetFileName(d));
            names.Sort(string.CompareOrdinal);
            foreach (var n in names)
            {
                if (only != "" && n != only) continue;
                total++;
                string r = RunCase(Path.Combine(casesDir, n), update);
                log((r == "" ? "PASS " : "FAIL ") + n + (r == "" ? "" : "  -> " + r));
                if (r != "") failed++;
            }
            log(total + " case(s), " + failed + " failed");
            if (only == "")
            {
                int pf = RunParserSuites(out int pt);
                log(pt + " parser case(s), " + pf + " failed");
                failed += pf;
            }
            return failed;
        }

        static Action<string> Log;

        static string Read(string path) { return File.ReadAllText(path, new UTF8Encoding(false)); }

        static string RunCase(string dir, bool update)
        {
            var meta = J.D(J.Parse(Read(Path.Combine(dir, "case.json"))));
            var inputs = J.D(J.Parse(Read(Path.Combine(dir, "inputs.json"))));
            var prj = Project.LoadFolder(Path.Combine(root, J.Str(meta, "project")));
            if (prj.Errors.Count > 0) return "project load errors: " + string.Join("; ", prj.Errors);
            var core = new Core();
            Dict scenario = null;
            if (meta.ContainsKey("scenario")) scenario = J.D(J.Parse(Read(Path.Combine(root, J.Str(meta, "scenario")))));
            core.Start(prj, scenario);
            var lines = new List<string>();
            int n = 0;
            foreach (var so in J.Arr(inputs, "steps"))
            {
                var step = J.D(so);
                lines.Add(J.Canon(J.Map("tick", core.Tick, "ev", "step", "n", (long)n)));
                n++;
                string err = Apply(core, step);
                if (err != "")
                {
                    lines.Add(J.Canon(J.Map("tick", core.Tick, "ev", "error", "code", "E_RUNNER", "message", err)));
                    foreach (var o in core.TakeOutputs()) lines.Add(J.Canon(o));
                    break;
                }
                foreach (var o in core.TakeOutputs()) lines.Add(J.Canon(o));
                lines.Add(J.Canon(J.Map("tick", core.Tick, "ev", "state.hash", "hash", core.StateHash())));
                if (core.Failed != "") break;
            }
            string text = string.Join("\n", lines) + "\n";
            string path = Path.Combine(dir, "expected.trace.jsonl");
            if (update) { File.WriteAllText(path, text, new UTF8Encoding(false)); return ""; }
            if (!File.Exists(path)) return "no expected.trace.jsonl";
            var exp = Read(path).Replace("\r\n", "\n").Split('\n');
            var got = text.Split('\n');
            for (int k = 0; k < Math.Max(exp.Length, got.Length); k++)
            {
                string e = k < exp.Length ? exp[k] : "<end>";
                string g = k < got.Length ? got[k] : "<end>";
                if (e != g) return "line " + (k + 1) + " differs\n    expected: " + e + "\n    actual:   " + g;
            }
            return "";
        }

        static string Apply(Core core, Dict step)
        {
            if (step.ContainsKey("advance")) { core.Advance((int)J.I(step["advance"])); return ""; }
            if (step.ContainsKey("untilIdle"))
            {
                long max = J.I(step["untilIdle"]);
                for (long i = 0; i < max; i++)
                {
                    if (core.IsWaiting()) return "";
                    core.Advance(1);
                }
                return core.IsWaiting() ? "" : "untilIdle: not idle after " + max + " ticks";
            }
            Dict ev;
            if (step.ContainsKey("pointer"))
            {
                var p = J.D(step["pointer"]);
                ev = J.Map("kind", "pointer", "x", p["x"], "y", p["y"], "button", J.Str(p, "button", "left"));
            }
            else if (step.ContainsKey("selectVerb")) ev = J.Map("kind", "selectVerb", "verb", step["selectVerb"]);
            else if (step.ContainsKey("selectItem")) ev = J.Map("kind", "selectItem", "item", step["selectItem"] ?? "");
            else if (step.ContainsKey("interact"))
            {
                var i = J.D(step["interact"]);
                ev = J.Map("kind", "interact", "verb", i["verb"], "target", i["target"], "with", J.Str(i, "with"));
            }
            else if (step.ContainsKey("type")) ev = J.Map("kind", "type", "text", step["type"]);
            else if (step.ContainsKey("chooseOption")) ev = J.Map("kind", "chooseOption", "index", step["chooseOption"]);
            else if (step.ContainsKey("skip")) ev = J.Map("kind", "skip");
            else if (step.ContainsKey("save")) ev = J.Map("kind", "save", "slot", step["save"]);
            else if (step.ContainsKey("restore")) ev = J.Map("kind", "restore", "slot", step["restore"]);
            else if (step.ContainsKey("retry")) ev = J.Map("kind", "retry");
            else return "unknown step " + J.Canon(step);
            core.Input(ev);
            core.Advance(1);
            return "";
        }

        static int RunParserSuites(out int total)
        {
            total = 0;
            int failed = 0;
            var dir = Path.Combine(root, "spec", "conformance", "parser");
            var files = new List<string>(Directory.GetFiles(dir, "*.parser.json"));
            files.Sort(string.CompareOrdinal);
            foreach (var f in files)
            {
                var suite = J.D(J.Parse(Read(f)));
                var prj = Project.LoadFolder(Path.Combine(root, J.Str(suite, "project")));
                foreach (var co in J.Arr(suite, "cases"))
                {
                    var c = J.D(co);
                    total++;
                    var core = new Core();
                    var sc = J.Map("room", c["room"], "inventory", c.ContainsKey("inventory") ? c["inventory"] : new List<object>(),
                        "vars", c.ContainsKey("vars") ? c["vars"] : new Dict());
                    core.Start(prj, sc);
                    for (int i = 0; i < 200; i++)
                    {
                        core.Advance(1);
                        core.TakeOutputs();
                        if (core.IsWaiting()) break;
                    }
                    foreach (var h in J.Arr(c, "disable")) J.D(core.S["hs"])[(string)h] = false;
                    foreach (var h in J.Arr(c, "enable")) J.D(core.S["hs"])[(string)h] = true;
                    var res = TextParser.Parse(core, (string)c["line"]);
                    string err = "";
                    if (c.ContainsKey("expect"))
                    {
                        var want = J.D(c["expect"]);
                        if (!res.Ok) err = "failed: " + res.Key;
                        else if (want.ContainsKey("selectVerb"))
                        {
                            if ((string)res.Event["kind"] != "selectVerb" || (string)res.Event["verb"] != (string)want["selectVerb"]) err = "got " + J.Canon(res.Event);
                        }
                        else if ((string)res.Event["kind"] != "interact" || (string)res.Event["verb"] != (string)want["verb"]
                                 || (string)res.Event["target"] != (string)want["target"] || (string)res.Event["with"] != (string)want["with"])
                            err = "got " + J.Canon(res.Event);
                    }
                    else
                    {
                        var want = J.D(c["error"]);
                        if (res.Ok) err = "should have failed, got " + J.Canon(res.Event);
                        else if (res.Key != (string)want["key"] || J.Canon(res.Args) != J.Canon(want["args"])) err = "got " + res.Key + " " + J.Canon(res.Args);
                    }
                    if (err != "")
                    {
                        failed++;
                        Log("FAIL " + c["name"] + " (" + c["line"] + "): " + err);
                    }
                }
            }
            return failed;
        }
    }
}
