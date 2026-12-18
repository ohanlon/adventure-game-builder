// QuipQuest Unity adapter: draws what the core says and feeds it raw input (runtime spec section 1).
// It decides nothing about game logic. Drawing uses IMGUI so the component works in any Unity project
// with no scene setup and with either input backend: add it to an empty GameObject and press Play.
//
// Keys: Enter type a command (games with ui.parser) | Space skip text | R retry | F5 save | F9 load | F1 debug
using System;
using System.Collections.Generic;
using System.IO;
using UnityEngine;

namespace QuipQuest.Unity
{
    using Dict = Dictionary<string, object>;

    [AddComponentMenu("QuipQuest/Player")]
    public sealed class QuipQuestPlayer : MonoBehaviour
    {
        [Tooltip("Folder of the game project. Relative paths are looked up under StreamingAssets.")]
        public string gameFolder = "thistlewick";
        [Tooltip("Optional scenario file (relative to the game folder) to start from instead of the beginning.")]
        public string scenarioFile = "";
        [Tooltip("Testing aid: save a screenshot to this path after screenshotFrame frames, then quit.")]
        public string screenshotPath = "";
        public int screenshotFrame = 150;

        const float TickSeconds = 1f / 30f;
        const int ScreenW = 320, ScreenH = 200;

        Project prj;
        Core core;
        float acc;
        string root;
        readonly Dictionary<string, Texture2D> textures = new Dictionary<string, Texture2D>();
        Dict textBox;                      // {lines, rect, who, until}
        List<object> options = new List<object>();
        string message = "";
        bool typing;
        string typed = "";
        bool debug;
        GUIStyle style;

        public Core Core { get { return core; } }

        void Start()
        {
            root = Path.IsPathRooted(gameFolder) ? gameFolder : Path.Combine(Application.streamingAssetsPath, gameFolder);
            prj = Project.LoadFolder(root);
            if (prj.Errors.Count > 0)
            {
                Debug.LogError("QuipQuest: cannot load game: " + string.Join("; ", prj.Errors));
                enabled = false;
                return;
            }
            foreach (var w in prj.Warnings) Debug.LogWarning(w);
            Dict scenario = null;
            if (scenarioFile != "") scenario = J.D(J.Parse(File.ReadAllText(Path.Combine(root, scenarioFile))));
            core = new Core();
            core.Start(prj, scenario);
            LoadTextures();
            Application.targetFrameRate = 60;
        }

        void LoadTextures()
        {
            foreach (var kv in prj.Assets)
            {
                var a = J.D(kv.Value);
                string kind = J.Str(a, "kind");
                if (!a.ContainsKey("file") || (kind != "image" && kind != "spritesheet")) continue;
                string p = Path.Combine(root, "assets", J.Str(a, "file"));
                if (!File.Exists(p)) continue;
                var tex = new Texture2D(2, 2, TextureFormat.RGBA32, false) { filterMode = FilterMode.Point };
                if (tex.LoadImage(File.ReadAllBytes(p))) textures[kv.Key] = tex;
            }
        }

        int frames;

        void Update()
        {
            if (core == null) return;
            if (screenshotPath != "")
            {
                frames++;
                if (frames == screenshotFrame) ScreenCapture.CaptureScreenshot(screenshotPath);
                if (frames == screenshotFrame + 10)
                {
#if UNITY_EDITOR
                    UnityEditor.EditorApplication.Exit(0);
#else
                    Application.Quit();
#endif
                }
            }
            acc += Time.unscaledDeltaTime;
            int guard = 0;
            while (acc >= TickSeconds && guard < 10)
            {
                acc -= TickSeconds;
                guard++;
                core.Advance(1);
                ConsumeOutputs();
            }
        }

        void ConsumeOutputs()
        {
            foreach (var o in core.TakeOutputs())
            {
                switch ((string)o["ev"])
                {
                    case "say":
                    case "narrate":
                        textBox = new Dict { { "lines", o["lines"] }, { "rect", o["rect"] }, { "who", o["who"] }, { "until", J.I(o["tick"]) + J.I(o["ticks"]) } };
                        break;
                    case "dialogue.options": options = J.L(o["options"]); break;
                    case "dialogue.chosen": case "dialogue.end": case "restore": options = new List<object>(); textBox = null; break;
                    case "input": if (J.Str(o, "kind") == "skip") textBox = null; break;
                    case "ending": textBox = null; options = new List<object>(); break;
                    case "error": message = "ERROR " + o["code"]; break;
                }
            }
            if (textBox != null && core.Tick >= (long)textBox["until"]) textBox = null;
        }

        // ------------------------------------------------------------------ layout helpers

        int Scale() { return Mathf.Max(1, Mathf.Min(Screen.width / ScreenW, Screen.height / ScreenH)); }
        Vector2 Origin(int s) { return new Vector2((Screen.width - ScreenW * s) / 2, (Screen.height - ScreenH * s) / 2); }

        Vector2Int ToVirtual(Vector2 mouse)
        {
            int s = Scale();
            var o = Origin(s);
            return new Vector2Int(Mathf.FloorToInt((mouse.x - o.x) / s), Mathf.FloorToInt((mouse.y - o.y) / s));
        }

        // ------------------------------------------------------------------ input (IMGUI events)

        void HandleEvent(Event e)
        {
            if (e.type == EventType.MouseDown)
            {
                var p = ToVirtual(e.mousePosition);
                if (p.x < 0 || p.y < 0 || p.x >= ScreenW || p.y >= ScreenH) return;
                if (options.Count > 0 && e.button == 0)
                {
                    int idx = (p.y - (ScreenH - options.Count * 10 - 2)) / 10;
                    if (idx >= 0 && idx < options.Count) core.Input(J.Map("kind", "chooseOption", "index", (long)idx));
                    return;
                }
                if (textBox != null && e.button == 0) { core.Input(J.Map("kind", "skip")); return; }
                if ((string)core.S["ending"] != "") return;
                core.Input(J.Map("kind", "pointer", "x", (long)p.x, "y", (long)p.y, "button", e.button == 0 ? "left" : "right"));
            }
            else if (e.type == EventType.KeyDown)
            {
                if (typing)
                {
                    if (e.keyCode == KeyCode.Return || e.keyCode == KeyCode.KeypadEnter)
                    {
                        if (typed.Trim() != "") core.Input(J.Map("kind", "type", "text", typed));
                        typing = false; typed = "";
                    }
                    else if (e.keyCode == KeyCode.Escape) { typing = false; typed = ""; }
                    else if (e.keyCode == KeyCode.Backspace) { if (typed.Length > 0) typed = typed.Substring(0, typed.Length - 1); }
                    else if (e.character >= 32 && typed.Length < 40) typed += e.character;
                    e.Use();
                    return;
                }
                switch (e.keyCode)
                {
                    case KeyCode.Return:
                    case KeyCode.KeypadEnter:
                        if (J.Bool(J.Obj(prj.Game, "ui"), "parser") && options.Count == 0 && (string)core.S["ending"] == "") typing = true;
                        break;
                    case KeyCode.F1: debug = !debug; break;
                    case KeyCode.Space: core.Input(J.Map("kind", "skip")); break;
                    case KeyCode.R: core.Input(J.Map("kind", "retry")); break;
                    case KeyCode.F5:
                        core.Input(J.Map("kind", "save", "slot", 1L));
                        core.Advance(1);
                        ConsumeOutputs();
                        File.WriteAllText(SavePath(), J.Canon(core.ToSave("quicksave")));
                        message = "Saved";
                        break;
                    case KeyCode.F9:
                        if (File.Exists(SavePath()))
                        {
                            core.LoadSave(J.D(J.Parse(File.ReadAllText(SavePath()))));
                            textBox = null; options = new List<object>(); message = "Restored";
                        }
                        break;
                    case KeyCode.Escape:
#if UNITY_EDITOR
                        UnityEditor.EditorApplication.isPlaying = false;
#else
                        Application.Quit();
#endif
                        break;
                }
            }
        }

        string SavePath() { return Path.Combine(Application.persistentDataPath, "quipquest_save1.json"); }

        // ------------------------------------------------------------------ drawing

        void OnGUI()
        {
            if (core == null) return;
            HandleEvent(Event.current);
            if (Event.current.type != EventType.Repaint) return;
            if (style == null)
            {
                style = new GUIStyle(GUI.skin.label) { fontSize = 8, alignment = TextAnchor.UpperLeft, wordWrap = false, clipping = TextClipping.Overflow };
                style.padding = new RectOffset(0, 0, 0, 0);
            }
            int s = Scale();
            var o = Origin(s);
            var saved = GUI.matrix;
            GUI.matrix = Matrix4x4.TRS(new Vector3(o.x, o.y, 0), Quaternion.identity, new Vector3(s, s, 1));
            GUI.BeginClip(new Rect(0, 0, ScreenW, ScreenH));
            Draw();
            GUI.EndClip();
            GUI.matrix = saved;
        }

        Color AssetColor(string id, Color fallback)
        {
            if (prj.Assets.TryGetValue(id, out var a) && J.Obj(J.D(a), "placeholder").TryGetValue("color", out var c)
                && ColorUtility.TryParseHtmlString((string)c, out var col)) return col;
            return fallback;
        }

        string AssetLabel(string id)
        {
            return prj.Assets.TryGetValue(id, out var a) ? J.Str(J.Obj(J.D(a), "placeholder"), "label", id) : id;
        }

        static void Fill(Rect r, Color c)
        {
            var old = GUI.color;
            GUI.color = c;
            GUI.DrawTexture(r, Texture2D.whiteTexture);
            GUI.color = old;
        }

        void Label(float x, float baselineY, string text, Color col, int size = 8)
        {
            style.fontSize = size;
            var r = new Rect(x, baselineY - size, 400, size + 4);
            style.normal.textColor = Color.black;
            foreach (var d in new[] { new Vector2(-1, 0), new Vector2(1, 0), new Vector2(0, -1), new Vector2(0, 1) })
                GUI.Label(new Rect(r.x + d.x, r.y + d.y, r.width, r.height), text, style);
            style.normal.textColor = col;
            GUI.Label(r, text, style);
        }

        void Draw()
        {
            var S = core.S;
            if ((string)S["ending"] != "") { DrawEnding(J.D(prj.Endings[(string)S["ending"]])); return; }
            string room = (string)S["room"];
            if (room == "") return;
            var r = J.D(prj.Rooms[room]);
            long scroll = J.I(S["scroll"]);
            string bg = J.Str(r, "background");
            float sx = -scroll;
            long bgw = prj.Assets.ContainsKey(bg) ? J.Int(J.D(prj.Assets[bg]), "width", 320) : 320;
            if (textures.TryGetValue(bg, out var bgTex)) GUI.DrawTexture(new Rect(sx, 0, bgTex.width, bgTex.height), bgTex);
            else
            {
                Fill(new Rect(sx, 0, Math.Max(bgw, J.Int(r, "width", 320)), ScreenH), AssetColor(bg, new Color(.3f, .3f, .3f)));
                Label(sx + 8, 50, AssetLabel(bg) + "  (placeholder)", new Color(1, 1, 1, .6f));
            }
            // drawables sorted by baseline (spec 11.6): characters, then props, then walk-behinds on ties
            var items = new List<KeyValuePair<long[], object>>();
            foreach (var po in J.Arr(r, "props"))
            {
                var p = J.D(po);
                var ov = J.D(S["props"]).TryGetValue(room + "/" + J.Str(p, "id"), out var ovo) ? J.D(ovo) : new Dict();
                if (J.Bool(ov, "visible", J.Bool(p, "visible", true))) items.Add(new KeyValuePair<long[], object>(new[] { J.Int(p, "baseline", J.Y(p["at"])), 1 }, p));
            }
            foreach (var wo in J.Arr(r, "walkbehinds")) items.Add(new KeyValuePair<long[], object>(new[] { J.Int(J.D(wo), "baseline"), 2 }, wo));
            foreach (var cid in prj.Chars.Keys)
            {
                var cs = core.CharState(cid);
                if ((string)cs["room"] == room && (bool)cs["visible"]) items.Add(new KeyValuePair<long[], object>(new[] { J.Y(cs["at"]), 0 }, cid));
            }
            items.Sort((a, b) => a.Key[0] != b.Key[0] ? a.Key[0].CompareTo(b.Key[0]) : a.Key[1].CompareTo(b.Key[1]));
            foreach (var it in items)
            {
                if (it.Value is string cid)
                {
                    var cs = core.CharState(cid);
                    var cd = J.D(prj.Chars[cid]);
                    long pct = Geo.ScalePct(J.Arr(r, "scaling"), J.Y(cs["at"]));
                    long h = Geo.Scaled(J.Int(cd, "height", 32), pct);
                    long w = Geo.Scaled(J.Int(cd, "polygonHalfWidth", 8) * 2, pct);
                    var rc = new Rect(sx + J.X(cs["at"]) - w / 2, J.Y(cs["at"]) - h, w, h);
                    Fill(rc, AssetColor(cid + "_sprite", Color.white));
                    Label(rc.x, rc.y - 2 + 6, prj.TextOf("en", J.Str(cd, "name")).Split(' ')[0], new Color(1, 1, 1, .9f), 6);
                }
                else
                {
                    var d = (Dict)it.Value;
                    if (d.ContainsKey("states"))
                    {
                        var ovo2 = J.D(S["props"]).TryGetValue(room + "/" + J.Str(d, "id"), out var po2) ? J.D(po2) : new Dict();
                        string st = J.Str(ovo2, "state", J.Str(d, "state"));
                        string asset = J.Str(J.D(J.D(d["states"])[st]), "asset");
                        var a = prj.Assets.TryGetValue(asset, out var ao) ? J.D(ao) : new Dict();
                        long w = J.Int(a, "width", 16), h = J.Int(a, "height", 16);
                        var rc = new Rect(sx + J.X(d["at"]) - w / 2, J.Y(d["at"]) - h, w, h);
                        if (textures.TryGetValue(asset, out var tex)) GUI.DrawTexture(rc, tex);
                        else { Fill(rc, AssetColor(asset, Color.gray)); Label(rc.x + 1, rc.y + 8, AssetLabel(asset), Color.white, 6); }
                    }
                    // walk-behind overlays need real art; the placeholder background has nothing to repaint
                }
            }
            if (debug) DrawDebug(r, sx);
            DrawUi();
        }

        void DrawDebug(Dict r, float sx)
        {
            foreach (var ao in J.Arr(r, "walkable")) Outline(J.D(ao)["polygon"], sx, new Color(.3f, .6f, 1));
            foreach (var ho in J.Arr(r, "hotspots")) Outline(J.D(ho)["polygon"], sx, Color.yellow);
            foreach (var eo in J.Arr(r, "exits")) Outline(J.D(eo)["polygon"], sx, Color.green);
        }

        void Outline(object poly, float sx, Color c)
        {
            var pts = J.L(poly);
            for (int i = 0; i < pts.Count; i++)
            {
                var a = pts[i];
                var b = pts[(i + 1) % pts.Count];
                float x0 = sx + J.X(a), y0 = J.Y(a), x1 = sx + J.X(b), y1 = J.Y(b);
                Fill(new Rect(Mathf.Min(x0, x1), Mathf.Min(y0, y1), Mathf.Max(1, Mathf.Abs(x1 - x0)), Mathf.Max(1, Mathf.Abs(y1 - y0))), new Color(c.r, c.g, c.b, .25f));
            }
        }

        void DrawUi()
        {
            var ui = J.Obj(prj.Game, "ui");
            long barH = J.Int(ui, "iconBarHeight", 24), cellW = J.Int(ui, "iconCellWidth", 32);
            Fill(new Rect(0, 0, ScreenW, barH), new Color(.08f, .08f, .15f, .92f));
            int i = 0;
            foreach (var vo in prj.Verbs)
            {
                var v = J.D(vo);
                bool sel = J.Str(v, "id") == core.SelVerb;
                Fill(new Rect(i * cellW + 1, 2, cellW - 2, barH - 4), sel ? new Color(.9f, .7f, .2f) : new Color(.25f, .25f, .4f));
                Label(i * cellW + 3, 15, prj.TextOf("en", J.Str(v, "name")), sel ? Color.black : Color.white);
                i++;
            }
            Label(prj.Verbs.Count * cellW + 6, 15, "Score: " + core.Score() + " of " + prj.ScoreMax, new Color(1, .9f, .4f));
            if (core.InvOpen)
            {
                long cols = J.Int(ui, "inventoryColumns", 4), cell = J.Int(ui, "inventoryCell", 32);
                int n = J.L(core.S["inventory"]).Count;
                Fill(new Rect(0, barH, cols * cell, Math.Max(1, (n + cols - 1) / cols) * cell), new Color(.1f, .1f, .2f, .92f));
                for (int k = 0; k < n; k++)
                {
                    string item = (string)J.L(core.S["inventory"])[k];
                    var rc = new Rect((k % cols) * cell + 4, barH + (k / cols) * cell + 4, cell - 8, cell - 8);
                    Fill(rc, AssetColor(J.Str(J.D(prj.Items[item]), "icon"), Color.gray));
                    Label(rc.x, rc.y + 8, item.Substring(0, Math.Min(5, item.Length)), Color.black, 6);
                }
            }
            string status = prj.TextOf("en", J.Str(core.VerbDef(core.SelVerb), "name"));
            if (core.SelItem != "") status += " " + prj.TextOf("en", J.Str(J.D(prj.Items[core.SelItem]), "name")) + " on";
            var m = ToVirtual(Event.current.mousePosition);
            string hov = HoverName(m.x, m.y);
            if (hov != "") status += " " + hov;
            Label(4, 197, status, Color.white);
            if (typing) Label(4, 197, "> " + typed + ((int)(Time.unscaledTime * 2) % 2 == 0 ? "_" : " "), new Color(1, 1, .6f));
            if (textBox != null)
            {
                var rl = J.L(textBox["rect"]);
                long[] rc = { J.I(rl[0]), J.I(rl[1]), J.I(rl[2]), J.I(rl[3]) };
                string who = (string)textBox["who"];
                Color col = new Color(1, 1, .6f);
                if (who != "narrator")
                {
                    if (!ColorUtility.TryParseHtmlString(J.Str(J.D(prj.Chars[who]), "speechColor", "#ffffff"), out col)) col = Color.white;
                }
                else Fill(new Rect(rc[0] - 3, rc[1] - 2, rc[2] + 6, rc[3] + 4), new Color(0, 0, 0, .75f));
                int ly = 0;
                foreach (var line in J.L(textBox["lines"])) { Label(rc[0], rc[1] + 7 + ly * 9, (string)line, col); ly++; }
            }
            if (options.Count > 0)
            {
                int top = ScreenH - options.Count * 10 - 2;
                Fill(new Rect(0, top - 1, ScreenW, options.Count * 10 + 3), new Color(0, 0, 0, .8f));
                for (int k = 0; k < options.Count; k++)
                    Label(4, top + 8 + k * 10, (k + 1) + ". " + core.Text(J.Str(J.D(options[k]), "key")), new Color(.7f, .9f, 1));
            }
            if (message != "") Label(200, 197, message, new Color(.6f, 1, .6f));
        }

        string HoverName(long x, long y)
        {
            string room = (string)core.S["room"];
            if (y < 24 || room == "") return "";
            long rx = x + J.I(core.S["scroll"]);
            var r = J.D(prj.Rooms[room]);
            foreach (var ho in J.Arr(r, "hotspots"))
                if (core.TargetPresent("hotspot:" + room + "/" + J.Str(J.D(ho), "id")) && Geo.InPolygon(rx, y, J.D(ho)["polygon"])) return prj.TextOf("en", J.Str(J.D(ho), "name"));
            foreach (var eo in J.Arr(r, "exits"))
                if (core.TargetPresent("exit:" + room + "/" + J.Str(J.D(eo), "id")) && Geo.InPolygon(rx, y, J.D(eo)["polygon"])) return prj.TextOf("en", J.Str(J.D(eo), "name"));
            return "";
        }

        void DrawEnding(Dict e)
        {
            Fill(new Rect(0, 0, ScreenW, ScreenH), AssetColor(J.Str(e, "image"), new Color(.1f, .1f, .1f)));
            Label(100, 40, core.Text(J.Str(e, "title")), new Color(1, 1, .5f), 12);
            int ly = 0;
            foreach (var line in Txt.Wrap(core.Text(J.Str(e, "text")), 240)) { Label(40, 70 + ly * 10, line, Color.white); ly++; }
            Label(100, 170, (J.Bool(e, "retry", true) ? "Press R to try again" : "Thanks for playing") + "   (Esc quits)", new Color(.8f, .8f, .8f));
            if (J.Str(e, "kind") == "win") Label(100, 150, "Final score: " + core.Score() + " of " + prj.ScoreMax, new Color(1, .9f, .4f));
        }
    }
}
