// QuipQuest core (C#): sequences, actions, dialogue, speech, rooms, movement, timers, rng (spec 5, 7, 8, 10-15).
using System;
using System.Collections.Generic;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public sealed partial class Core
    {
        // ------------------------------------------------------------------ sequences (spec 7, 8)

        void StartSeq(List<object> actions)
        {
            seq = NewSeq(actions);
            StepSeq();
        }

        bool Released(Block b)
        {
            switch (b.Kind)
            {
                case "until": return Tick >= b.T;
                case "walk": return !walks.ContainsKey(b.Who);
                case "choice": return false;
            }
            return true;
        }

        void StepSeq()
        {
            while (seq != null && Failed == "")
            {
                var b = seq.Block;
                if (b != null)
                {
                    if (Released(b)) seq.Block = null;
                    else return;
                }
                if (seq.Frames.Count == 0) { seq = null; return; }
                var f = seq.Frames[seq.Frames.Count - 1];
                if (f.IsDlg) { StepDialogue(f); continue; }
                if (f.Pc >= f.A.Count) { seq.Frames.RemoveAt(seq.Frames.Count - 1); continue; }
                var a = J.D(f.A[f.Pc]);
                f.Pc++;
                Exec(a);
            }
        }

        void BlockUntil(long n, bool skip = false)
        {
            if (n > 0) seq.Block = new Block { Kind = "until", T = Tick + n, Skip = skip };
        }

        string Qual(string r)
        {
            string id = J.Slice(r, ':', 1);
            string kind = J.Slice(r, ':', 0);
            if (Array.IndexOf(RoomKinds, kind) >= 0 && id.IndexOf('/') < 0) return Room + "/" + id;
            return id;
        }

        void Exec(Dict a)
        {
            string kind = (string)a["do"];
            switch (kind)
            {
                case "say": Speak((string)a["who"], (string)a["text"], new Dict()); break;
                case "narrate": Speak("narrator", (string)a["text"], J.Obj(a, "args")); break;
                case "wait": BlockUntil(Ticks(J.I(a["ms"]))); break;
                case "_wait": BlockUntil(J.I(a["n"])); break;
                case "if":
                {
                    var branch = Cond(J.D(a["when"])) ? J.L(a["then"]) : J.Arr(a, "else");
                    if (branch.Count > 0) seq.Frames.Add(new Frame { A = branch, Pc = 0 });
                    break;
                }
                case "set":
                {
                    string v = (string)a["var"];
                    object old = Vars[v];
                    object nv = Val(a["value"]);
                    Vars[v] = nv;
                    Emit("var.set", "var", v, "old", old, "new", nv);
                    break;
                }
                case "add":
                {
                    string v = (string)a["var"];
                    long old = J.I(Vars[v]);
                    long nv = Geo.Clamp(old + J.I(a["amount"]), -2147483647, 2147483647);
                    Vars[v] = nv;
                    Emit("var.set", "var", v, "old", old, "new", nv);
                    break;
                }
                case "random":
                {
                    string v = (string)a["var"];
                    object old = Vars[v];
                    long nv = J.I(a["min"]) + Rng(J.I(a["max"]) - J.I(a["min"]) + 1);
                    Vars[v] = nv;
                    Emit("var.set", "var", v, "old", old, "new", nv);
                    break;
                }
                case "giveItem":
                    if (!InInventory((string)a["item"]))
                    {
                        Inventory.Add(a["item"]);
                        Emit("inv.add", "item", a["item"]);
                    }
                    break;
                case "removeItem":
                    if (InInventory((string)a["item"]))
                    {
                        Inventory.Remove(a["item"]);
                        Emit("inv.remove", "item", a["item"]);
                        if (SelItem == (string)a["item"]) SelItem = "";
                    }
                    break;
                case "award":
                {
                    string id = (string)a["award"];
                    if (!Awarded.ContainsKey(id))
                    {
                        Awarded[id] = true;
                        Emit("score", "award", id, "points", J.Int(J.D(Prj.Awards[id]), "points"), "total", Score());
                    }
                    break;
                }
                case "gotoRoom":
                    seq.Frames.Clear();
                    Front(
                        J.Map("type", "room.exit"),
                        J.Map("type", "_move", "room", a["room"], "marker", J.Str(a, "marker"), "transition", J.Str(a, "transition", "cut")));
                    break;
                case "_domove": DoMove((string)a["room"], (string)a["marker"], J.Bool(a, "noexit")); break;
                case "_autosave":
                case "checkpoint":
                    autosave = Snapshot();
                    Emit("checkpoint", "slot", 0L, "hash", StateHash());
                    break;
                case "_enqueue": Front(J.D(a["ev"])); break;
                case "walk": Walk(a); break;
                case "face":
                    CharState((string)a["who"])["dir"] = a["dir"];
                    Emit("face", "who", a["who"], "dir", a["dir"]);
                    break;
                case "place": Place(a); break;
                case "animate":
                {
                    var anim = J.Obj(J.Obj(J.D(Prj.Chars[(string)a["who"]]), "animations"), (string)a["anim"]);
                    long n = 0;
                    if (anim.ContainsKey("frames") && anim.ContainsKey("fps")) n = (J.I(anim["frames"]) * 30 + J.I(anim["fps"]) - 1) / J.I(anim["fps"]);
                    Emit("anim", "who", a["who"], "anim", a["anim"], "ticks", n);
                    if (J.Bool(a, "wait", true)) BlockUntil(n);
                    break;
                }
                case "setVisible":
                {
                    string tk = J.Slice((string)a["target"], ':', 0);
                    string tid = Qual((string)a["target"]);
                    if (tk == "char") CharState(tid)["visible"] = a["visible"];
                    else if (tk == "prop")
                    {
                        var props = J.D(S["props"]);
                        var ov = props.TryGetValue(tid, out var po) ? J.D(po) : new Dict();
                        ov["visible"] = a["visible"];
                        props[tid] = ov;
                    }
                    Emit("visible", "target", a["target"], "value", a["visible"]);
                    break;
                }
                case "enableHotspot":
                case "disableHotspot":
                {
                    string key = Qual((string)a["target"]);
                    bool val = kind == "enableHotspot";
                    var h = FindObj("hotspots", key);
                    var hs = J.D(S["hs"]);
                    if (J.Bool(h, "enabled", true) == val) hs.Remove(key);
                    else hs[key] = val;
                    Emit("hotspot.enabled", "target", "hotspot:" + key, "value", val);
                    break;
                }
                case "enableExit":
                case "disableExit":
                {
                    string key = Qual((string)a["target"]);
                    bool val = kind == "enableExit";
                    var e = FindObj("exits", key);
                    var ex = J.D(S["ex"]);
                    if (J.Bool(e, "enabled", true) == val) ex.Remove(key);
                    else ex[key] = val;
                    Emit("exit.enabled", "target", "exit:" + key, "value", val);
                    break;
                }
                case "setProp":
                {
                    string pk = Qual((string)a["target"]);
                    var props = J.D(S["props"]);
                    var ov = props.TryGetValue(pk, out var po) ? J.D(po) : new Dict();
                    ov["state"] = a["state"];
                    props[pk] = ov;
                    Emit("prop.state", "target", "prop:" + pk, "state", a["state"]);
                    break;
                }
                case "startDialogue":
                {
                    Emit("dialogue.start", "dialogue", a["dialogue"]);
                    var d = J.D(Prj.Dialogues[(string)a["dialogue"]]);
                    seq.Frames.Add(new Frame { IsDlg = true, Dlg = (string)a["dialogue"], Node = J.Str(a, "node", J.Str(d, "start")), Phase = "enter" });
                    break;
                }
                case "playSound": Emit("sound", "asset", a["asset"]); break;
                case "playMusic":
                    S["music"] = a["asset"];
                    Emit("music", "asset", a["asset"], "loop", J.Bool(a, "loop", true));
                    break;
                case "stopMusic":
                    S["music"] = "";
                    Emit("music", "stop", true);
                    break;
                case "startTimer":
                {
                    long tk = Ticks(J.I(a["ms"]));
                    J.D(S["timers"])[(string)a["timer"]] = tk;
                    Emit("timer.start", "timer", a["timer"], "ticks", tk);
                    break;
                }
                case "cancelTimer":
                    if (J.D(S["timers"]).Remove((string)a["timer"])) Emit("timer.cancel", "timer", a["timer"]);
                    break;
                case "lockInput": S["locked"] = true; break;
                case "unlockInput": S["locked"] = false; break;
                case "fade":
                {
                    long fn = Ticks(J.Int(a, "ms", 0));
                    Emit("fade", "to", a["to"], "ticks", fn);
                    BlockUntil(fn);
                    break;
                }
                case "die":
                case "endGame":
                    S["ending"] = a["ending"];
                    S["locked"] = true;
                    Emit("ending", "ending", a["ending"], "kind", J.D(Prj.Endings[(string)a["ending"]])["kind"]);
                    queue.Clear();
                    walks.Clear();
                    seq = null;
                    break;
                case "custom":
                {
                    bool found = false;
                    foreach (var d2o in J.Arr(Prj.Game, "customActions"))
                    {
                        var d2 = J.D(d2o);
                        if (J.Str(d2, "name") == (string)a["name"] && J.Str(d2, "kind") == "action")
                        {
                            found = true;
                            Emit("custom", "name", a["name"], "args", a.ContainsKey("args") ? a["args"] : new Dict(), "kind", "action");
                            if (J.Bool(d2, "blocking")) BlockUntil(1);
                        }
                    }
                    if (!found) Fail("E_CUSTOM", "undeclared custom action " + a["name"]);
                    break;
                }
                default:
                    Fail("E_ACTION", "unknown action " + kind);
                    break;
            }
        }

        // -- dialogue (spec 15)

        void StepDialogue(Frame f)
        {
            var d = J.D(Prj.Dialogues[f.Dlg]);
            Dict node = new Dict();
            foreach (var no in J.Arr(d, "nodes")) if (J.Str(J.D(no), "id") == f.Node) node = J.D(no);
            switch (f.Phase)
            {
                case "enter":
                    Emit("dialogue.node", "dialogue", f.Dlg, "node", f.Node);
                    f.Phase = "options";
                    seq.Frames.Add(new Frame { A = J.Arr(node, "do"), Pc = 0 });
                    break;
                case "options":
                {
                    var vis = new List<Dict>();
                    foreach (var oo in J.Arr(node, "options"))
                    {
                        var o = J.D(oo);
                        if (J.Bool(o, "once") && J.D(S["chosen"]).ContainsKey(f.Dlg + "/" + f.Node + "/" + J.Str(o, "id"))) continue;
                        if (o.ContainsKey("when") && !Cond(J.D(o["when"]))) continue;
                        vis.Add(o);
                    }
                    if (vis.Count == 0) { EndDialogue(f); return; }
                    f.Vis = vis;
                    var lst = new List<object>();
                    foreach (var o in vis) lst.Add(J.Map("id", o["id"], "key", o["text"]));
                    Emit("dialogue.options", "dialogue", f.Dlg, "node", f.Node, "options", lst);
                    f.Phase = "chosen";
                    seq.Block = new Block { Kind = "choice" };
                    break;
                }
                case "chosen":
                {
                    var o = f.Opt;
                    J.D(S["chosen"])[f.Dlg + "/" + f.Node + "/" + J.Str(o, "id")] = true;
                    Emit("dialogue.chosen", "dialogue", f.Dlg, "node", f.Node, "option", o["id"], "index", (long)f.OptIdx);
                    f.Phase = "after";
                    seq.Frames.Add(new Frame { A = J.Arr(o, "do"), Pc = 0 });
                    break;
                }
                case "after":
                {
                    string gt = J.Str(f.Opt, "goto");
                    if (gt == "$end" || gt == "$return") EndDialogue(f);
                    else
                    {
                        if (gt != "") f.Node = gt;
                        f.Phase = "enter";
                    }
                    break;
                }
            }
        }

        void EndDialogue(Frame f)
        {
            seq.Frames.RemoveAt(seq.Frames.Count - 1);
            Emit("dialogue.end", "dialogue", f.Dlg);
            Front(J.Map("type", "dialogue.end", "dialogue", f.Dlg));
        }

        // -- speech (spec 10, A6)

        void Speak(string who, string key, Dict args)
        {
            var ui = J.Obj(Prj.Game, "ui");
            long maxw = J.Int(ui, "textMaxWidth", 200);
            long margin = J.Int(ui, "textMargin", 4);
            string text = Text(key);
            if (args.Count > 0)
            {
                var merged = new Dict(Vars);
                foreach (var kv in args) merged[kv.Key] = kv.Value;
                text = Txt.Interpolate(Prj.TextOf(Lang, key), merged);
            }
            var lines = Txt.Wrap(text, maxw);
            var bs = Txt.BoxSize(lines);
            long w = bs[0], h = bs[1];
            long sw = J.I(J.D(Prj.Game["resolution"])["width"]);
            long inset = J.Str(ui, "iconBar", "top") == "top" ? J.Int(ui, "iconBarHeight", 24) : 0;
            long[] rect;
            if (who == "narrator") rect = new[] { (sw - w) / 2, inset + margin, w, h };
            else
            {
                var cs = CharState(who);
                var at = J.L(cs["at"]);
                long pct = (string)cs["room"] == Room ? PctAt(Room, J.Y(at)) : 100;
                long cx = Geo.Clamp(J.X(at) - J.I(S["scroll"]), margin + w / 2, sw - margin - w / 2);
                long bottom = J.Y(at) - Geo.Scaled(J.Int(J.D(Prj.Chars[who]), "height", 32), pct) - 4;
                long top = Math.Max(inset + margin, bottom - h);
                rect = new[] { cx - w / 2, top, w, h };
            }
            long ticks = Math.Max(J.Int(ui, "textMinTicks", 45), J.CodePoints(text) * J.Int(ui, "textTicksPerChar", 2));
            Emit(who == "narrator" ? "narrate" : "say", "who", who, "key", key, "lines", lines, "rect", rect, "ticks", ticks);
            BlockUntil(ticks, true);
        }

        // -- rooms (spec 14)

        void DoMove(string room, string marker, bool noexit)
        {
            bool first = !Visited.ContainsKey(room);
            S["room"] = room;
            Visited[room] = true;
            var r = J.D(Prj.Rooms[room]);
            string mk = marker != "" ? marker : J.Str(r, "firstEnterMarker");
            long[] pos = null;
            string dir = "s";
            foreach (var mo in J.Arr(r, "markers"))
            {
                var m = J.D(mo);
                if (J.Str(m, "id") == mk)
                {
                    pos = new[] { J.X(m["at"]), J.Y(m["at"]) };
                    dir = J.Str(m, "dir", "s");
                }
            }
            if (pos == null)
            {
                long bx0 = 1L << 30, bx1 = -(1L << 30), by0 = 1L << 30, by1 = -(1L << 30);
                foreach (var p in J.L(J.D(J.L(r["walkable"])[0])["polygon"]))
                {
                    bx0 = Math.Min(bx0, J.X(p)); bx1 = Math.Max(bx1, J.X(p));
                    by0 = Math.Min(by0, J.Y(p)); by1 = Math.Max(by1, J.Y(p));
                }
                pos = Geo.Snap(MeshOf(room), new[] { (bx0 + bx1) / 2, (by0 + by1) / 2 });
            }
            var pc = CharState(Player);
            pc["room"] = room;
            pc["at"] = J.Pt(pos[0], pos[1]);
            pc["dir"] = dir;
            pc["visible"] = true;
            long sw = J.I(J.D(Prj.Game["resolution"])["width"]);
            long width = J.Int(r, "width", sw);
            S["scroll"] = Geo.Clamp(pos[0] - sw / 2, 0, Math.Max(0, width - sw));
            Emit("room.enter", "room", room, "marker", mk, "firstEnter", first);
            string mus = J.Str(r, "music");
            if (mus != "" && mus != (string)S["music"])
            {
                S["music"] = mus;
                Emit("music", "asset", mus, "loop", true);
            }
            RecomputeRegions();
            var evs = new List<Dict>();
            if (first) evs.Add(J.Map("type", "room.firstEnter"));
            evs.Add(J.Map("type", "room.enter"));
            evs.Add(J.Map("type", "_autosave"));
            Front(evs.ToArray());
        }

        void RecomputeRegions()
        {
            regionMem.Clear();
            if (Room == "") return;
            foreach (var cid in Prj.Chars.Keys) regionMem[cid] = RegionsAt(cid);
        }

        List<string> RegionsAt(string cid)
        {
            var o = new List<string>();
            var cs = CharState(cid);
            if ((string)cs["room"] != Room) return o;
            var at = J.L(cs["at"]);
            foreach (var rgo in J.Arr(J.D(Prj.Rooms[Room]), "regions"))
            {
                var rg = J.D(rgo);
                if (Geo.InPolygon(J.X(at), J.Y(at), rg["polygon"])) o.Add(J.Str(rg, "id"));
            }
            return o;
        }

        // -- movement (spec 11)

        void Place(Dict a)
        {
            string who = (string)a["who"];
            string room = (string)a["room"];
            long[] pos = null;
            if (a.ContainsKey("at")) pos = new[] { J.X(a["at"]), J.Y(a["at"]) };
            if (pos == null)
                foreach (var mo in J.Arr(J.D(Prj.Rooms[room]), "markers"))
                {
                    var m = J.D(mo);
                    if (J.Str(m, "id") == J.Str(a, "marker")) pos = new[] { J.X(m["at"]), J.Y(m["at"]) };
                }
            if (pos == null) { Fail("E_PLACE", "place needs at or a valid marker"); return; }
            var cs = CharState(who);
            cs["room"] = room;
            cs["at"] = J.Pt(pos[0], pos[1]);
            walks.Remove(who);
            Emit("place", "who", who, "room", room, "at", cs["at"]);
            regionMem[who] = RegionsAt(who);
        }

        void Walk(Dict a)
        {
            string who = (string)a["who"];
            var cs = CharState(who);
            string room = (string)cs["room"];
            if (room != Room) return;
            var mesh = MeshOf(room);
            var to = J.D(a["to"]);
            long[] pt = null;
            if (to.ContainsKey("at")) pt = new[] { J.X(to["at"]), J.Y(to["at"]) };
            else if (to.ContainsKey("marker"))
            {
                foreach (var mo in J.Arr(J.D(Prj.Rooms[room]), "markers"))
                {
                    var m = J.D(mo);
                    if (J.Str(m, "id") == (string)to["marker"]) pt = new[] { J.X(m["at"]), J.Y(m["at"]) };
                }
            }
            else
            {
                var h = FindObj("hotspots", (string)to["hotspot"]);
                pt = ApproachPoint("hotspot:" + (string)to["hotspot"]);
                if (pt == null)
                {
                    var p0 = J.L(J.L(h["polygon"])[0]);
                    pt = new[] { J.X(J.L(h["polygon"])[0]), J.Y(J.L(h["polygon"])[0]) };
                }
            }
            if (pt == null) { Fail("E_WALK", "walk target not found"); return; }
            pt = Geo.Snap(mesh, pt);
            var at = J.L(cs["at"]);
            var from = Geo.Snap(mesh, new[] { J.X(at), J.Y(at) });
            var res = Geo.FindPath(mesh, from, pt);
            var steps = Geo.SimulateWalk(res.Path, J.Int(J.D(Prj.Chars[who]), "walkSpeed", 64), RoomBands(room), (string)cs["dir"]);
            bool wait = J.Bool(a, "wait", true);
            if (steps.Count == 0)
            {
                Emit("walk", "who", who, "path", res.Path, "arriveTick", Tick, "blocked", res.Blocked);
                return;
            }
            walks[who] = new WalkState { Steps = steps, I = 0 };
            Emit("walk", "who", who, "path", res.Path, "arriveTick", Tick + steps.Count - 1, "blocked", res.Blocked);
            if (wait) seq.Block = new Block { Kind = "walk", Who = who };
        }

        void PhaseActors()
        {
            var ids = new List<string>(walks.Keys);
            ids.Sort(string.CompareOrdinal);
            var moved = new List<string>();
            foreach (var who in ids)
            {
                var w = walks[who];
                var st = w.Steps[w.I];
                var cs = CharState(who);
                cs["at"] = J.Pt(st.Fx >> 8, st.Fy >> 8);
                cs["dir"] = st.Dir;
                w.I++;
                moved.Add(who);
                if (w.I >= w.Steps.Count) walks.Remove(who);
            }
            // region phase
            foreach (var who in moved)
            {
                var now = RegionsAt(who);
                var before = regionMem.TryGetValue(who, out var bl) ? bl : new List<string>();
                var evs = new List<Dict>();
                foreach (var rid in before)
                    if (!now.Contains(rid)) evs.Add(J.Map("type", "region.leave", "region", rid, "who", who));
                foreach (var rid in now)
                    if (!before.Contains(rid)) evs.Add(J.Map("type", "region.enter", "region", rid, "who", who));
                regionMem[who] = now;
                queue.AddRange(evs);
            }
            // scroll
            string room = Room;
            if (room != "")
            {
                long sw = J.I(J.D(Prj.Game["resolution"])["width"]);
                long width = J.Int(J.D(Prj.Rooms[room]), "width", sw);
                long px = J.X(CharState(Player)["at"]);
                long target = Geo.Clamp(px - sw / 2, 0, Math.Max(0, width - sw));
                long delta = target - J.I(S["scroll"]);
                if (delta != 0)
                {
                    long stepn = Math.Min(Math.Abs(delta), Math.Max(1, Math.Abs(delta) / 8));
                    S["scroll"] = J.I(S["scroll"]) + (delta > 0 ? stepn : -stepn);
                }
            }
        }

        void PhaseTimers()
        {
            var timers = J.D(S["timers"]);
            var ids = new List<string>(timers.Keys);
            ids.Sort(string.CompareOrdinal);
            foreach (var id in ids)
            {
                long left = J.I(timers[id]) - 1;
                timers[id] = left;
                if (left <= 0)
                {
                    timers.Remove(id);
                    Emit("timer.fire", "timer", id);
                    queue.Add(J.Map("type", "timer", "timer", id));
                }
            }
        }

        // -- rng (spec 12)

        long Rng(long n)
        {
            long x = J.I(S["rng"]);
            x = (x ^ (x << 13)) & 0xFFFFFFFFL;
            x = (x ^ (x >> 17)) & 0xFFFFFFFFL;
            x = (x ^ (x << 5)) & 0xFFFFFFFFL;
            S["rng"] = x;
            return x % n;
        }
    }
}
