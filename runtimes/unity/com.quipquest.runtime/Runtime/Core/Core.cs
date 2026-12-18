// QuipQuest core (C#): the deterministic interpreter (runtime spec 1.0 + appendix A).
// Surface: Start(), Input(), Advance(), TakeOutputs(), StateHash(), Snapshot()/Restore().
// No engine API, clock, or floating point influences state. Port of addons/quipquest/core/qq_core.gd;
// the conformance suite in spec/conformance is the contract between the two.
using System;
using System.Collections.Generic;

namespace QuipQuest
{
    using Dict = Dictionary<string, object>;

    public sealed partial class Core
    {
        const int EventCap = 1000;
        static readonly string[] RoomKinds = { "hotspot", "prop", "exit", "region", "marker" };

        sealed class Block
        {
            public string Kind;      // until | walk | choice
            public long T;
            public bool Skip;
            public string Who;
        }

        sealed class Frame
        {
            public List<object> A;   // actions (non-dialogue frame)
            public int Pc;
            public bool IsDlg;
            public string Dlg, Node, Phase;
            public List<Dict> Vis = new List<Dict>();
            public Dict Opt;
            public int OptIdx;
        }

        sealed class Seq
        {
            public List<Frame> Frames = new List<Frame>();
            public Block Block;
        }

        sealed class WalkState
        {
            public List<Geo.WalkStep> Steps;
            public int I;
        }

        public Project Prj;
        public string Lang = "en";
        public Dict S = new Dict();                       // the game state (spec section 4)
        public long Tick;
        public string Failed = "";                        // non-empty after an unrecoverable runtime error
        public string SelVerb = "walk";
        public string SelItem = "";
        public bool InvOpen;

        List<Dict> outputs = new List<Dict>();
        List<Dict> pending = new List<Dict>();            // raw inputs, handled in the next tick's input phase
        List<Dict> queue = new List<Dict>();              // event queue (FIFO, front insertion allowed)
        Seq seq;
        readonly Dictionary<string, WalkState> walks = new Dictionary<string, WalkState>();
        readonly Dictionary<string, List<string>> regionMem = new Dictionary<string, List<string>>();
        readonly Dictionary<string, Mesh> meshes = new Dictionary<string, Mesh>();
        Dict autosave;
        readonly Dictionary<long, Dict> saves = new Dictionary<long, Dict>();

        // ------------------------------------------------------------------ start

        public void Start(Project project, Dict scenario = null)
        {
            Prj = project;
            Lang = J.Str(Prj.Game, "defaultLanguage", "en");
            S = J.Map(
                "room", "", "player", J.Str(Prj.Game, "player"), "vars", new Dict(), "inventory", new List<object>(),
                "awarded", new Dict(), "visited", new Dict(), "fired", new Dict(), "chosen", new Dict(), "chars", new Dict(),
                "hs", new Dict(), "ex", new Dict(), "props", new Dict(), "timers", new Dict(), "fbc", new Dict(), "music", "",
                "rng", Math.Max(1L, J.Int(Prj.Game, "seed", 1)), "scroll", 0L, "locked", false, "ending", "");
            foreach (var id in Prj.VarOrder) Vars[id] = J.Clone(J.D(Prj.VarsDecl[id])["initial"]);
            foreach (var id in Prj.Chars.Keys)
            {
                var c = J.D(Prj.Chars[id]);
                var at = c.ContainsKey("startAt") ? J.L(c["startAt"]) : J.Pt(0, 0);
                CharsMap[id] = J.Map("room", J.Str(c, "startRoom"), "at", J.Pt(J.X(at), J.Y(at)), "dir", "s", "visible", true);
            }
            foreach (var rid in Prj.Rooms.Keys)
                foreach (var co in J.Arr(J.D(Prj.Rooms[rid]), "characters"))
                {
                    var c = J.D(co);
                    var st = J.D(CharsMap[J.Str(c, "char")]);
                    st["room"] = rid;
                    st["at"] = J.Pt(J.X(c["at"]), J.Y(c["at"]));
                    st["dir"] = J.Str(c, "dir", "s");
                    st["visible"] = J.Bool(c, "visible", true);
                }
            string startRoom = J.Str(Prj.Game, "startRoom");
            string marker = "";
            if (scenario == null || scenario.Count == 0) queue.Add(J.Map("type", "game.start"));
            else
            {
                startRoom = J.Str(scenario, "room");
                marker = J.Str(scenario, "marker");
                S["inventory"] = J.Clone(J.Arr(scenario, "inventory"));
                foreach (var kv in J.Obj(scenario, "vars")) Vars[kv.Key] = kv.Value;
                foreach (var a in J.Arr(scenario, "awarded")) Awarded[(string)a] = true;
                foreach (var r in J.Arr(scenario, "visited")) Visited[(string)r] = true;
            }
            queue.Add(J.Map("type", "_move", "room", startRoom, "marker", marker, "transition", "cut", "noexit", true));
        }

        // ------------------------------------------------------------------ state accessors

        Dict Vars { get { return J.D(S["vars"]); } }
        Dict CharsMap { get { return J.D(S["chars"]); } }
        Dict Awarded { get { return J.D(S["awarded"]); } }
        Dict Visited { get { return J.D(S["visited"]); } }
        List<object> Inventory { get { return J.L(S["inventory"]); } }
        string Room { get { return (string)S["room"]; } }
        string Player { get { return (string)S["player"]; } }
        public Dict CharState(string id) { return J.D(CharsMap[id]); }

        bool InInventory(string item)
        {
            foreach (var o in Inventory) if ((string)o == item) return true;
            return false;
        }

        Mesh MeshOf(string room)
        {
            if (!meshes.TryGetValue(room, out var m))
            {
                m = Mesh.From(J.Arr(J.D(Prj.Rooms[room]), "walkable"));
                meshes[room] = m;
            }
            return m;
        }

        // ------------------------------------------------------------------ public surface

        public void Input(Dict ev) { pending.Add(ev); }

        public void Advance(int n = 1)
        {
            for (int i = 0; i < n; i++)
            {
                if (Failed != "") return;
                DoTick();
            }
        }

        public List<Dict> TakeOutputs()
        {
            var o = outputs;
            outputs = new List<Dict>();
            return o;
        }

        public bool IsIdle() { return seq == null && queue.Count == 0 && pending.Count == 0 && walks.Count == 0; }

        /// <summary>True when the core needs player input (idle, waiting for a dialogue choice, or ended).</summary>
        public bool IsWaiting()
        {
            if (Failed != "") return true;
            if ((string)S["ending"] != "") return true;
            if (IsIdle()) return true;
            return seq != null && seq.Block != null && seq.Block.Kind == "choice" && queue.Count == 0 && pending.Count == 0;
        }

        public long Score()
        {
            long t = 0;
            foreach (var a in Awarded.Keys) t += J.Int(J.D(Prj.Awards[a]), "points");
            return t;
        }

        /// <summary>Resolved, interpolated text for a key (for adapters).</summary>
        public string Text(string key) { return Txt.Interpolate(Prj.TextOf(Lang, key), Vars); }

        public string StateHash() { return J.Sha256Hex(J.Canon(Canonical())); }

        // ------------------------------------------------------------------ state snapshots

        public Dict Snapshot() { return (Dict)J.Clone(S); }

        public Dict Canonical()
        {
            var c = (Dict)J.Clone(S);
            foreach (var k in new[] { "awarded", "visited", "chosen" })
            {
                var keys = new List<string>(J.D(c[k]).Keys);
                keys.Sort(string.CompareOrdinal);
                c[k] = new List<object>(keys);
            }
            return c;
        }

        public void Restore(Dict snap)
        {
            S = (Dict)J.Clone(snap);
            seq = null;
            queue.Clear();
            pending.Clear();
            walks.Clear();
            SelVerb = "walk";
            SelItem = "";
            InvOpen = false;
            RecomputeRegions();
        }

        public Dict ToSave(string label = "")
        {
            return J.Map("formatVersion", "1.0.0", "gameId", J.Str(Prj.Game, "id"), "gameVersion", J.Str(Prj.Game, "gameVersion"),
                "contentHash", Prj.ContentHash, "tick", Tick, "label", label, "state", Canonical());
        }

        public bool LoadSave(Dict d)
        {
            var st = (Dict)J.Clone(d["state"]);
            foreach (var k in new[] { "awarded", "visited", "chosen" })
            {
                var m = new Dict();
                foreach (var e in J.L(st[k])) m[(string)e] = true;
                st[k] = m;
            }
            Restore(st);
            return true;
        }

        // ------------------------------------------------------------------ output helpers

        void Emit(string ev, params object[] kv)
        {
            var r = new Dict { { "tick", Tick }, { "ev", ev } };
            for (int i = 0; i + 1 < kv.Length; i += 2) r[(string)kv[i]] = J.Norm(kv[i + 1]);
            outputs.Add(r);
        }

        void Fail(string code, string msg)
        {
            Failed = code;
            Emit("error", "code", code, "message", msg);
            seq = null;
        }

        static long Ticks(long ms) { return ms > 0 ? (ms * 30 + 999) / 1000 : 0; }

        // ------------------------------------------------------------------ the tick

        void DoTick()
        {
            PhaseInput();
            PhaseSequence();
            PhaseActors();
            PhaseTimers();
            Tick++;
        }

        void PhaseInput()
        {
            var batch = pending;
            pending = new List<Dict>();
            foreach (var ev in batch) HandleInput(ev);
        }

        void PhaseSequence()
        {
            int guard = 0;
            while (Failed == "")
            {
                if (seq == null)
                {
                    if (queue.Count == 0) return;
                    guard++;
                    if (guard > EventCap) { Fail("E_EVENT_STORM", "more than " + EventCap + " events in one tick"); return; }
                    var ev = queue[0];
                    queue.RemoveAt(0);
                    var actions = Dispatch(ev);
                    if (actions.Count == 0) continue;
                    seq = NewSeq(actions);
                }
                StepSeq();
                if (seq != null) return;
            }
        }

        static Seq NewSeq(List<object> actions)
        {
            var s = new Seq();
            s.Frames.Add(new Frame { A = actions, Pc = 0 });
            return s;
        }

        void Front(params Dict[] events)
        {
            for (int i = events.Length - 1; i >= 0; i--) queue.Insert(0, events[i]);
        }
    }
}
