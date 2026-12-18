// QuipQuest core (C#): input handling, selection model and pointer resolution (spec sections 6, 16, A5).
using System;
using System.Collections.Generic;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public sealed partial class Core
    {
        bool Accepting() { return IsIdle() && !J.Bool(S, "locked") && (string)S["ending"] == ""; }

        void Ignore(Dict ev, string reason) { Emit("input.ignored", "kind", ev["kind"], "reason", reason); }

        void HandleInput(Dict ev)
        {
            string kind = (string)ev["kind"];
            switch (kind)
            {
                case "skip":
                    if (seq != null && seq.Block != null && seq.Block.Skip)
                    {
                        seq.Block = null;
                        Emit("input", "kind", "skip");
                    }
                    else Ignore(ev, "busy");
                    break;
                case "chooseOption":
                    if (seq != null && seq.Block != null && seq.Block.Kind == "choice")
                    {
                        long idx = J.I(ev["index"]);
                        var f = seq.Frames[seq.Frames.Count - 1];
                        if (idx < 0 || idx >= f.Vis.Count) { Ignore(ev, "range"); return; }
                        f.Opt = f.Vis[(int)idx];
                        f.OptIdx = (int)idx;
                        seq.Block = null;
                        Emit("input", "kind", kind, "index", idx);
                    }
                    else Ignore(ev, "busy");
                    break;
                case "save":
                    if (Accepting())
                    {
                        saves[J.I(ev["slot"])] = Snapshot();
                        Emit("save", "slot", ev["slot"], "hash", StateHash());
                    }
                    else Ignore(ev, "busy");
                    break;
                case "restore":
                    if (saves.ContainsKey(J.I(ev["slot"])) && (Accepting() || (string)S["ending"] != ""))
                    {
                        Restore(saves[J.I(ev["slot"])]);
                        Emit("restore", "slot", ev["slot"], "hash", StateHash());
                    }
                    else Ignore(ev, "busy");
                    break;
                case "retry":
                    if ((string)S["ending"] != "" && autosave != null && J.Bool(J.D(Prj.Endings[(string)S["ending"]]), "retry", true))
                    {
                        Restore(autosave);
                        Emit("restore", "slot", 0L, "hash", StateHash());
                    }
                    else Ignore(ev, "ending");
                    break;
                default:
                    if ((string)S["ending"] != "") Ignore(ev, "ending");
                    else if (J.Bool(S, "locked")) Ignore(ev, "locked");
                    else if (!IsIdle()) Ignore(ev, "busy");
                    else HandlePlayerInput(ev);
                    break;
            }
        }

        public Dict VerbDef(string id)
        {
            foreach (var vo in Prj.Verbs) if (J.Str(J.D(vo), "id") == id) return J.D(vo);
            return new Dict();
        }

        void HandlePlayerInput(Dict ev)
        {
            string kind = (string)ev["kind"];
            Outputs_Add("input", new Dict(ev));
            switch (kind)
            {
                case "selectVerb":
                    if (VerbDef((string)ev["verb"]).Count == 0) return;
                    SelectVerb((string)ev["verb"]);
                    break;
                case "selectItem":
                {
                    string it = J.Str(ev, "item");
                    if (it != "" && !InInventory(it)) return;
                    SelItem = it;
                    if (it != "") { SelVerb = "use"; InvOpen = false; }
                    EmitUi();
                    break;
                }
                case "interact":
                {
                    string verb = (string)ev["verb"];
                    string target = (string)ev["target"];
                    string with = J.Str(ev, "with");
                    string withItem = with.StartsWith("item:", StringComparison.Ordinal) ? with.Substring(5) : with;
                    if (VerbDef(verb).Count == 0 || !TargetPresent(target) || (with != "" && !InInventory(withItem)))
                    {
                        Emit("input.ignored", "kind", kind, "reason", "absent");
                        return;
                    }
                    queue.Add(J.Map("type", "interact", "verb", verb, "target", target, "with", with));
                    break;
                }
                case "pointer":
                    Pointer(J.I(ev["x"]), J.I(ev["y"]), J.Str(ev, "button", "left"));
                    break;
                case "type":
                {
                    var res = TextParser.Parse(this, (string)ev["text"]);
                    if (res.Ok)
                    {
                        var pe = res.Event;
                        Emit("parse", "text", ev["text"], "verb", pe["verb"], "target", J.Str(pe, "target"), "with", J.Str(pe, "with"));
                        if ((string)pe["kind"] == "selectVerb") SelectVerb((string)pe["verb"]);
                        else queue.Add(J.Map("type", "interact", "verb", pe["verb"], "target", pe["target"], "with", pe["with"]));
                    }
                    else
                    {
                        Emit("parse.error", "text", ev["text"], "key", res.Key);
                        if (res.Key != "") queue.Add(J.Map("type", "_say_error", "key", res.Key, "args", res.Args));
                    }
                    break;
                }
            }
        }

        void Outputs_Add(string ev, Dict fields)
        {
            var r = new Dict { { "tick", Tick }, { "ev", ev } };
            foreach (var kv in fields) r[kv.Key] = kv.Value;
            outputs.Add(r);
        }

        void SelectVerb(string v)
        {
            if (v == "inventory") { InvOpen = !InvOpen; SelItem = ""; }
            else
            {
                if (v == "walk") InvOpen = false;
                SelItem = "";
            }
            SelVerb = v;
            EmitUi();
        }

        void EmitUi() { Emit("ui", "verb", SelVerb, "item", SelItem, "inventory", InvOpen); }

        public bool TargetPresent(string t)
        {
            string kind = J.Slice(t, ':', 0);
            string id = J.Slice(t, ':', 1);
            switch (kind)
            {
                case "item": return InInventory(id);
                case "char":
                    return Prj.Chars.ContainsKey(id) && (string)CharState(id)["room"] == Room && (bool)CharState(id)["visible"];
                case "hotspot":
                {
                    var h = FindObj("hotspots", id);
                    return h.Count > 0 && HsEnabled((string)h["_room"], h);
                }
                case "exit":
                {
                    var e = FindObj("exits", id);
                    return e.Count > 0 && ExEnabled((string)e["_room"], e);
                }
                case "prop": return FindObj("props", id).Count > 0;
                case "room": return id == Room;
            }
            return false;
        }

        /// <summary>Resolve 'room/id' or 'id' (current room) in a room's array; returns a copy tagged with _room, or an empty map.</summary>
        Dict FindObj(string arrName, string refId)
        {
            string room = Room;
            string id = refId;
            if (refId.IndexOf('/') >= 0)
            {
                room = J.Slice(refId, '/', 0);
                id = J.Slice(refId, '/', 1);
            }
            if (!Prj.Rooms.ContainsKey(room)) return new Dict();
            foreach (var oo in J.Arr(J.D(Prj.Rooms[room]), arrName))
            {
                var o = J.D(oo);
                if (J.Str(o, "id") == id)
                {
                    var c = new Dict(o);
                    c["_room"] = room;
                    return c;
                }
            }
            return new Dict();
        }

        bool HsEnabled(string room, Dict h)
        {
            string k = room + "/" + J.Str(h, "id");
            var hs = J.D(S["hs"]);
            return hs.TryGetValue(k, out var v) ? (bool)v : J.Bool(h, "enabled", true);
        }

        bool ExEnabled(string room, Dict e)
        {
            string k = room + "/" + J.Str(e, "id");
            var ex = J.D(S["ex"]);
            return ex.TryGetValue(k, out var v) ? (bool)v : J.Bool(e, "enabled", true);
        }

        List<object> RoomBands(string room) { return J.Arr(J.D(Prj.Rooms[room]), "scaling"); }
        long PctAt(string room, long y) { return Geo.ScalePct(RoomBands(room), y); }

        // -- pointer resolution (spec 6, A5)

        void Pointer(long x, long y, string button)
        {
            var ui = J.Obj(Prj.Game, "ui");
            if (button == "right")
            {
                var ids = new List<string>();
                foreach (var vo in Prj.Verbs) if (J.Str(J.D(vo), "id") != "inventory") ids.Add(J.Str(J.D(vo), "id"));
                int i = ids.IndexOf(SelVerb);
                SelVerb = ids[(i + 1) % ids.Count];
                SelItem = "";
                InvOpen = false;
                EmitUi();
                return;
            }
            long barH = J.Int(ui, "iconBarHeight", 24);
            string bar = J.Str(ui, "iconBar", "top");
            long cellW = J.Int(ui, "iconCellWidth", 32);
            if (bar == "top" && y < barH)
            {
                long idx = x / cellW;
                if (idx < Prj.Verbs.Count) SelectVerb(J.Str(J.D(Prj.Verbs[(int)idx]), "id"));
                return;
            }
            if (InvOpen)
            {
                long cols = J.Int(ui, "inventoryColumns", 4);
                long cell = J.Int(ui, "inventoryCell", 32);
                long col = x / cell;
                long row = (y - barH) / cell;
                if (y >= barH && col < cols)
                {
                    long n = row * cols + col;
                    if (n < Inventory.Count) InventoryClick((string)Inventory[(int)n]);
                    return;
                }
            }
            string room = Room;
            long rx = x + J.I(S["scroll"]);
            string target = "";
            var cids = new List<string>(Prj.Chars.Keys);
            cids.Sort(string.CompareOrdinal);
            foreach (var cid in cids)
            {
                var cs = CharState(cid);
                if (cid == Player || (string)cs["room"] != room || !(bool)cs["visible"]) continue;
                var cd = J.D(Prj.Chars[cid]);
                var at = J.L(cs["at"]);
                long pct = PctAt(room, J.Y(at));
                long hw = Geo.Scaled(J.Int(cd, "polygonHalfWidth", 8), pct);
                long hh = Geo.Scaled(J.Int(cd, "height", 32), pct);
                if (rx >= J.X(at) - hw && rx <= J.X(at) + hw && y >= J.Y(at) - hh && y <= J.Y(at)) target = "char:" + cid;
            }
            if (target == "")
                foreach (var ho in J.Arr(J.D(Prj.Rooms[room]), "hotspots"))
                {
                    var h = J.D(ho);
                    if (HsEnabled(room, h) && Geo.InPolygon(rx, y, h["polygon"])) target = "hotspot:" + room + "/" + J.Str(h, "id");
                }
            if (target == "")
                foreach (var eo in J.Arr(J.D(Prj.Rooms[room]), "exits"))
                {
                    var e = J.D(eo);
                    if (ExEnabled(room, e) && Geo.InPolygon(rx, y, e["polygon"])) target = "exit:" + room + "/" + J.Str(e, "id");
                }
            string verb = SelVerb;
            string with = "";
            if (SelItem != "") { verb = "use"; with = "item:" + SelItem; }
            if (verb == "walk" && SelItem == "" && !target.StartsWith("exit:", StringComparison.Ordinal)) target = "";
            if (target == "")
            {
                if (verb == "walk" && SelItem == "")
                {
                    var pt = Geo.Snap(MeshOf(room), new[] { rx, y });
                    StartSeq(new List<object> { J.Map("do", "walk", "who", Player, "to", J.Map("at", pt)) });
                }
                else
                {
                    queue.Add(J.Map("type", "interact", "verb", verb, "target", "room:" + room, "with", with));
                    SelItem = "";
                    EmitUi();
                }
                return;
            }
            var vd = VerbDef(verb);
            bool doWalk = J.Bool(vd, "walkFirst", true) || target.StartsWith("exit:", StringComparison.Ordinal);
            var actions = new List<object>();
            if (doWalk && !target.StartsWith("item:", StringComparison.Ordinal))
            {
                var wt = ApproachPoint(target);
                if (wt != null)
                {
                    actions.Add(J.Map("do", "walk", "who", Player, "to", J.Map("at", wt)));
                    string fd = ApproachDir(target);
                    if (fd != "") actions.Add(J.Map("do", "face", "who", Player, "dir", fd));
                }
            }
            actions.Add(J.Map("do", "_enqueue", "ev", J.Map("type", "interact", "verb", verb, "target", target, "with", with)));
            if (SelItem != "") { SelItem = ""; EmitUi(); }
            StartSeq(actions);
        }

        void InventoryClick(string item)
        {
            if (SelItem != "")
            {
                string w = SelItem;
                SelItem = "";
                InvOpen = false;
                EmitUi();
                queue.Add(J.Map("type", "interact", "verb", "use", "target", "item:" + item, "with", "item:" + w));
            }
            else if (SelVerb == "look")
                queue.Add(J.Map("type", "interact", "verb", "look", "target", "item:" + item, "with", ""));
            else
            {
                SelItem = item;
                SelVerb = "use";
                InvOpen = false;
                EmitUi();
            }
        }

        long[] ApproachPoint(string target)
        {
            string room = Room;
            var mesh = MeshOf(room);
            string kind = J.Slice(target, ':', 0);
            string id = J.Slice(target, ':', 1);
            Dict o;
            switch (kind)
            {
                case "hotspot":
                    o = FindObj("hotspots", id);
                    if (J.Str(o, "reach", "walk") == "none") return null;
                    break;
                case "exit":
                    o = FindObj("exits", id);
                    break;
                case "char":
                {
                    var at = J.L(CharState(id)["at"]);
                    return Geo.Snap(mesh, new[] { J.X(at) - 20, J.Y(at) });
                }
                default:
                    return null;
            }
            if (o.ContainsKey("walkTo")) return Geo.Snap(mesh, new[] { J.X(o["walkTo"]), J.Y(o["walkTo"]) });
            long cx = 0, cy = 0;
            var poly = J.L(o["polygon"]);
            foreach (var p in poly) { cx += J.X(p); cy += J.Y(p); }
            return Geo.Snap(mesh, new[] { cx / poly.Count, cy / poly.Count });
        }

        string ApproachDir(string target)
        {
            if (target.StartsWith("hotspot:", StringComparison.Ordinal))
                return J.Str(FindObj("hotspots", J.Slice(target, ':', 1)), "faceDir");
            return "";
        }
    }
}
