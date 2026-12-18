// QuipQuest core (C++17): sequences, actions, dialogue, speech, rooms, movement, timers, rng (spec 5, 7, 8, 10-15).
#include <algorithm>

#include "QuipCore.h"
#include "QuipTxt.h"

namespace QuipQuest {

static bool isRoomKind(const std::string& k) { return k == "hotspot" || k == "prop" || k == "exit" || k == "region" || k == "marker"; }

// ------------------------------------------------------------------ sequences (spec 7, 8)

void Core::StartSeq(const Value& actions) {
    seq_ = NewSeq(actions);
    StepSeq();
}

bool Core::Released(const Block& b) const {
    if (b.kind == "until") return tick >= b.t;
    if (b.kind == "walk") return walks_.find(b.who) == walks_.end();
    if (b.kind == "choice") return false;
    return true;
}

void Core::StepSeq() {
    while (seq_ && failed.empty()) {
        if (seq_->hasBlock) {
            if (Released(seq_->block)) seq_->hasBlock = false;
            else return;
        }
        if (seq_->frames.empty()) { seq_.reset(); return; }
        Frame& f = seq_->frames.back();
        if (f.isDlg) { StepDialogue(f); continue; }
        if (f.pc >= f.a.size()) { seq_->frames.pop_back(); continue; }
        Value a = f.a[f.pc];   // copy: Exec may grow the frame stack
        f.pc++;
        Exec(a);
    }
}

void Core::BlockUntil(int64_t n, bool skip) {
    if (n > 0) {
        seq_->hasBlock = true;
        seq_->block = Block{"until", tick + n, skip, ""};
    }
}

std::string Core::Qual(const std::string& ref) {
    std::string id = Json::Slice(ref, ':', 1), kind = Json::Slice(ref, ':', 0);
    if (isRoomKind(kind) && id.find('/') == std::string::npos) return Room() + "/" + id;
    return id;
}

void Core::Exec(const Value& a) {
    const std::string kind = a["do"].s;
    if (kind == "say") Speak(a["who"].s, a["text"].s, Value::Object());
    else if (kind == "narrate") Speak("narrator", a["text"].s, a.obj("args"));
    else if (kind == "wait") BlockUntil(Ticks(a["ms"].i));
    else if (kind == "_wait") BlockUntil(a["n"].i);
    else if (kind == "if") {
        const Value& branch = Cond(a["when"]) ? a["then"] : a.arr("else");
        if (branch.size() > 0) {
            Frame f;
            f.a = branch;
            seq_->frames.push_back(std::move(f));
        }
    } else if (kind == "set") {
        const std::string& v = a["var"].s;
        Value old = Vars()[v];
        Value nv = Val(a["value"]);
        Vars()[v] = nv;
        Emit("var.set", {{"var", v}, {"old", old}, {"new", nv}});
    } else if (kind == "add") {
        const std::string& v = a["var"].s;
        int64_t old = Vars()[v].i;
        int64_t nv = Geo::Clamp(old + a["amount"].i, -2147483647, 2147483647);
        Vars()[v] = Value(nv);
        Emit("var.set", {{"var", v}, {"old", old}, {"new", nv}});
    } else if (kind == "random") {
        const std::string& v = a["var"].s;
        Value old = Vars()[v];
        int64_t nv = a["min"].i + Rng(a["max"].i - a["min"].i + 1);
        Vars()[v] = Value(nv);
        Emit("var.set", {{"var", v}, {"old", old}, {"new", nv}});
    } else if (kind == "giveItem") {
        if (!InInventory(a["item"].s)) {
            S["inventory"].push(a["item"]);
            Emit("inv.add", {{"item", a["item"]}});
        }
    } else if (kind == "removeItem") {
        if (InInventory(a["item"].s)) {
            auto& inv = S["inventory"].a;
            for (size_t k = 0; k < inv.size(); k++) if (inv[k].s == a["item"].s) { inv.erase(inv.begin() + k); break; }
            Emit("inv.remove", {{"item", a["item"]}});
            if (selItem == a["item"].s) selItem.clear();
        }
    } else if (kind == "award") {
        const std::string& id = a["award"].s;
        if (!S["awarded"].has(id)) {
            S["awarded"][id] = Value(true);
            Emit("score", {{"award", id}, {"points", prj->awards[id].num("points")}, {"total", Score()}});
        }
    } else if (kind == "gotoRoom") {
        seq_->frames.clear();
        Front({Ev("room.exit"), Ev("_move", {{"room", a["room"]}, {"marker", a.str("marker")}, {"transition", a.str("transition", "cut")}})});
    } else if (kind == "_domove") DoMove(a["room"].s, a["marker"].s, a.flag("noexit"));
    else if (kind == "_autosave" || kind == "checkpoint") {
        autosave_ = Snapshot();
        hasAutosave_ = true;
        Emit("checkpoint", {{"slot", 0}, {"hash", StateHash()}});
    } else if (kind == "_enqueue") Front({a["ev"]});
    else if (kind == "walk") Walk(a);
    else if (kind == "face") {
        CharRef(a["who"].s)["dir"] = a["dir"];
        Emit("face", {{"who", a["who"]}, {"dir", a["dir"]}});
    } else if (kind == "place") Place(a);
    else if (kind == "animate") {
        const Value& anim = prj->chars[a["who"].s].obj("animations").obj(a["anim"].s);
        int64_t n = 0;
        if (anim.has("frames") && anim.has("fps")) n = (anim["frames"].i * 30 + anim["fps"].i - 1) / anim["fps"].i;
        Emit("anim", {{"who", a["who"]}, {"anim", a["anim"]}, {"ticks", n}});
        if (a.flag("wait", true)) BlockUntil(n);
    } else if (kind == "setVisible") {
        std::string tk = Json::Slice(a["target"].s, ':', 0);
        std::string tid = Qual(a["target"].s);
        if (tk == "char") CharRef(tid)["visible"] = a["visible"];
        else if (tk == "prop") S["props"][tid]["visible"] = a["visible"];
        Emit("visible", {{"target", a["target"]}, {"value", a["visible"]}});
    } else if (kind == "enableHotspot" || kind == "disableHotspot") {
        std::string key = Qual(a["target"].s);
        bool val = kind == "enableHotspot";
        Value h = FindObj("hotspots", key);
        if (h.flag("enabled", true) == val) S["hs"].erase(key);
        else S["hs"][key] = Value(val);
        Emit("hotspot.enabled", {{"target", "hotspot:" + key}, {"value", val}});
    } else if (kind == "enableExit" || kind == "disableExit") {
        std::string key = Qual(a["target"].s);
        bool val = kind == "enableExit";
        Value e = FindObj("exits", key);
        if (e.flag("enabled", true) == val) S["ex"].erase(key);
        else S["ex"][key] = Value(val);
        Emit("exit.enabled", {{"target", "exit:" + key}, {"value", val}});
    } else if (kind == "setProp") {
        std::string pk = Qual(a["target"].s);
        S["props"][pk]["state"] = a["state"];
        Emit("prop.state", {{"target", "prop:" + pk}, {"state", a["state"]}});
    } else if (kind == "startDialogue") {
        Emit("dialogue.start", {{"dialogue", a["dialogue"]}});
        const Value& d = prj->dialogues[a["dialogue"].s];
        Frame f;
        f.isDlg = true;
        f.dlg = a["dialogue"].s;
        f.node = a.str("node", d.str("start"));
        f.phase = "enter";
        seq_->frames.push_back(std::move(f));
    } else if (kind == "playSound") Emit("sound", {{"asset", a["asset"]}});
    else if (kind == "playMusic") {
        S["music"] = a["asset"];
        Emit("music", {{"asset", a["asset"]}, {"loop", a.flag("loop", true)}});
    } else if (kind == "stopMusic") {
        S["music"] = Value("");
        Emit("music", {{"stop", true}});
    } else if (kind == "startTimer") {
        int64_t tk = Ticks(a["ms"].i);
        S["timers"][a["timer"].s] = Value(tk);
        Emit("timer.start", {{"timer", a["timer"]}, {"ticks", tk}});
    } else if (kind == "cancelTimer") {
        if (S["timers"].erase(a["timer"].s)) Emit("timer.cancel", {{"timer", a["timer"]}});
    } else if (kind == "lockInput") S["locked"] = Value(true);
    else if (kind == "unlockInput") S["locked"] = Value(false);
    else if (kind == "fade") {
        int64_t fn = Ticks(a.num("ms", 0));
        Emit("fade", {{"to", a["to"]}, {"ticks", fn}});
        BlockUntil(fn);
    } else if (kind == "die" || kind == "endGame") {
        S["ending"] = a["ending"];
        S["locked"] = Value(true);
        Emit("ending", {{"ending", a["ending"]}, {"kind", prj->endings[a["ending"].s]["kind"]}});
        queue_.clear();
        walks_.clear();
        seq_.reset();
    } else if (kind == "custom") {
        bool found = false;
        for (auto& d2 : prj->game.arr("customActions").a)
            if (d2.str("name") == a["name"].s && d2.str("kind") == "action") {
                found = true;
                Emit("custom", {{"name", a["name"]}, {"args", a.has("args") ? a["args"] : Value::Object()}, {"kind", "action"}});
                if (d2.flag("blocking")) BlockUntil(1);
            }
        if (!found) Fail("E_CUSTOM", "undeclared custom action " + a["name"].s);
    } else Fail("E_ACTION", "unknown action " + kind);
}

// -- dialogue (spec 15)

void Core::StepDialogue(Frame& f) {
    const Value& d = prj->dialogues[f.dlg];
    const Value* node = nullptr;
    for (auto& n : d.arr("nodes").a) if (n.str("id") == f.node) node = &n;
    static const Value kEmpty = Value::Object();
    if (!node) node = &kEmpty;
    if (f.phase == "enter") {
        Emit("dialogue.node", {{"dialogue", f.dlg}, {"node", f.node}});
        f.phase = "options";
        Frame nf;
        nf.a = node->arr("do");
        seq_->frames.push_back(std::move(nf));   // f is invalid from here on
    } else if (f.phase == "options") {
        std::vector<Value> vis;
        for (auto& o : node->arr("options").a) {
            if (o.flag("once") && S["chosen"].has(f.dlg + "/" + f.node + "/" + o.str("id"))) continue;
            if (o.has("when") && !Cond(o["when"])) continue;
            vis.push_back(o);
        }
        if (vis.empty()) { EndDialogue(f.dlg); return; }
        Value lst = Value::Array();
        for (auto& o : vis) {
            Value e = Value::Object();
            e["id"] = o["id"];
            e["key"] = o["text"];
            lst.push(e);
        }
        f.vis = vis;
        Emit("dialogue.options", {{"dialogue", f.dlg}, {"node", f.node}, {"options", lst}});
        f.phase = "chosen";
        seq_->hasBlock = true;
        seq_->block = Block{"choice", 0, false, ""};
    } else if (f.phase == "chosen") {
        Value o = f.opt;
        S["chosen"][f.dlg + "/" + f.node + "/" + o.str("id")] = Value(true);
        Emit("dialogue.chosen", {{"dialogue", f.dlg}, {"node", f.node}, {"option", o["id"]}, {"index", (int64_t)f.optIdx}});
        f.phase = "after";
        Frame nf;
        nf.a = o.arr("do");
        seq_->frames.push_back(std::move(nf));
    } else if (f.phase == "after") {
        std::string gt = f.opt.str("goto");
        if (gt == "$end" || gt == "$return") EndDialogue(f.dlg);
        else {
            if (!gt.empty()) f.node = gt;
            f.phase = "enter";
        }
    }
}

void Core::EndDialogue(const std::string& dlg) {
    std::string name = dlg;   // the frame holding it is about to be destroyed
    seq_->frames.pop_back();
    Emit("dialogue.end", {{"dialogue", name}});
    Front({Ev("dialogue.end", {{"dialogue", name}})});
}

// -- speech (spec 10, A6)

void Core::Speak(const std::string& who, const std::string& key, const Value& args) {
    const Value& ui = prj->game.obj("ui");
    int64_t maxw = ui.num("textMaxWidth", 200), margin = ui.num("textMargin", 4);
    std::string text = Text(key);
    if (args.size() > 0) {
        Value merged = S["vars"];
        for (auto& kv : args.o) merged[kv.first] = kv.second;
        text = Txt::Interpolate(prj->TextOf(lang, key), merged);
    }
    std::vector<std::string> lines = Txt::Wrap(text, maxw);
    auto bs = Txt::BoxSize(lines);
    int64_t w = bs.first, h = bs.second;
    int64_t sw = prj->game["resolution"]["width"].i;
    int64_t inset = ui.str("iconBar", "top") == "top" ? ui.num("iconBarHeight", 24) : 0;
    int64_t rect[4];
    if (who == "narrator") {
        rect[0] = (sw - w) / 2; rect[1] = inset + margin; rect[2] = w; rect[3] = h;
    } else {
        const Value& cs = S["chars"][who];
        int64_t pct = cs["room"].s == Room() ? PctAt(Room(), cs["at"].Y()) : 100;
        int64_t cx = Geo::Clamp(cs["at"].X() - S["scroll"].i, margin + w / 2, sw - margin - w / 2);
        int64_t bottom = cs["at"].Y() - Geo::Scaled(prj->chars[who].num("height", 32), pct) - 4;
        int64_t top = std::max<int64_t>(inset + margin, bottom - h);
        rect[0] = cx - w / 2; rect[1] = top; rect[2] = w; rect[3] = h;
    }
    int64_t ticks = std::max<int64_t>(ui.num("textMinTicks", 45), (int64_t)Json::CodePoints(text) * ui.num("textTicksPerChar", 2));
    Value ls = Value::Array();
    for (auto& l : lines) ls.push(Value(l));
    Value rc = Value::Array();
    for (int k = 0; k < 4; k++) rc.push(Value(rect[k]));
    Emit(who == "narrator" ? "narrate" : "say", {{"who", who}, {"key", key}, {"lines", ls}, {"rect", rc}, {"ticks", ticks}});
    BlockUntil(ticks, true);
}

// -- rooms (spec 14)

void Core::DoMove(const std::string& room, const std::string& marker, bool) {
    bool first = !S["visited"].has(room);
    S["room"] = Value(room);
    S["visited"][room] = Value(true);
    const Value& r = prj->rooms[room];
    std::string mk = !marker.empty() ? marker : r.str("firstEnterMarker");
    bool havePos = false;
    Pt pos{0, 0};
    std::string dir = "s";
    for (auto& m : r.arr("markers").a)
        if (m.str("id") == mk) {
            pos = {m["at"].X(), m["at"].Y()};
            havePos = true;
            dir = m.str("dir", "s");
        }
    if (!havePos) {
        int64_t bx0 = (int64_t)1 << 30, bx1 = -((int64_t)1 << 30), by0 = (int64_t)1 << 30, by1 = -((int64_t)1 << 30);
        for (auto& p : r["walkable"][(size_t)0]["polygon"].a) {
            bx0 = std::min(bx0, p.X()); bx1 = std::max(bx1, p.X());
            by0 = std::min(by0, p.Y()); by1 = std::max(by1, p.Y());
        }
        pos = Geo::Snap(MeshOf(room), {(bx0 + bx1) / 2, (by0 + by1) / 2});
    }
    Value& pc = S["chars"][Player()];
    pc["room"] = Value(room);
    pc["at"] = Value::Pt(pos[0], pos[1]);
    pc["dir"] = Value(dir);
    pc["visible"] = Value(true);
    int64_t sw = prj->game["resolution"]["width"].i;
    int64_t width = r.num("width", sw);
    S["scroll"] = Value(Geo::Clamp(pos[0] - sw / 2, 0, std::max<int64_t>(0, width - sw)));
    Emit("room.enter", {{"room", room}, {"marker", mk}, {"firstEnter", first}});
    std::string mus = r.str("music");
    if (!mus.empty() && mus != S["music"].s) {
        S["music"] = Value(mus);
        Emit("music", {{"asset", mus}, {"loop", true}});
    }
    RecomputeRegions();
    std::vector<Value> evs;
    if (first) evs.push_back(Ev("room.firstEnter"));
    evs.push_back(Ev("room.enter"));
    evs.push_back(Ev("_autosave"));
    Front(evs);
}

void Core::RecomputeRegions() {
    regionMem_.clear();
    if (Room().empty()) return;
    for (auto& kv : prj->chars.o) regionMem_[kv.first] = RegionsAt(kv.first);
}

std::vector<std::string> Core::RegionsAt(const std::string& cid) {
    std::vector<std::string> o;
    const Value& cs = S["chars"][cid];
    if (cs["room"].s != Room()) return o;
    for (auto& rg : prj->rooms[Room()].arr("regions").a)
        if (Geo::InPolygon(cs["at"].X(), cs["at"].Y(), rg["polygon"])) o.push_back(rg.str("id"));
    return o;
}

// -- movement (spec 11)

void Core::Place(const Value& a) {
    std::string who = a["who"].s, room = a["room"].s;
    bool have = false;
    Pt pos{0, 0};
    if (a.has("at")) { pos = {a["at"].X(), a["at"].Y()}; have = true; }
    if (!have)
        for (auto& m : prj->rooms[room].arr("markers").a)
            if (m.str("id") == a.str("marker")) { pos = {m["at"].X(), m["at"].Y()}; have = true; }
    if (!have) { Fail("E_PLACE", "place needs at or a valid marker"); return; }
    Value& cs = CharRef(who);
    cs["room"] = Value(room);
    cs["at"] = Value::Pt(pos[0], pos[1]);
    walks_.erase(who);
    Emit("place", {{"who", who}, {"room", room}, {"at", cs["at"]}});
    regionMem_[who] = RegionsAt(who);
}

void Core::Walk(const Value& a) {
    std::string who = a["who"].s;
    Value& cs = CharRef(who);
    std::string room = cs["room"].s;
    if (room != Room()) return;
    const Mesh& mesh = MeshOf(room);
    const Value& to = a["to"];
    bool have = false;
    Pt pt{0, 0};
    if (to.has("at")) { pt = {to["at"].X(), to["at"].Y()}; have = true; }
    else if (to.has("marker")) {
        for (auto& m : prj->rooms[room].arr("markers").a)
            if (m.str("id") == to["marker"].s) { pt = {m["at"].X(), m["at"].Y()}; have = true; }
    } else {
        Value h = FindObj("hotspots", to["hotspot"].s);
        have = ApproachPoint("hotspot:" + to["hotspot"].s, pt);
        if (!have) { pt = {h["polygon"][(size_t)0].X(), h["polygon"][(size_t)0].Y()}; have = true; }
    }
    if (!have) { Fail("E_WALK", "walk target not found"); return; }
    pt = Geo::Snap(mesh, pt);
    Pt from = Geo::Snap(mesh, {cs["at"].X(), cs["at"].Y()});
    Geo::PathResult res = Geo::FindPath(mesh, from, pt);
    std::vector<Geo::WalkStep> steps = Geo::SimulateWalk(res.path, prj->chars[who].num("walkSpeed", 64), RoomBands(room), cs["dir"].s);
    bool wait = a.flag("wait", true);
    Value pathv = Value::Array();
    for (auto& p : res.path) pathv.push(Value::Pt(p[0], p[1]));
    if (steps.empty()) {
        Emit("walk", {{"who", who}, {"path", pathv}, {"arriveTick", tick}, {"blocked", res.blocked}});
        return;
    }
    WalkState ws;
    ws.steps = steps;
    walks_[who] = std::move(ws);
    Emit("walk", {{"who", who}, {"path", pathv}, {"arriveTick", tick + (int64_t)steps.size() - 1}, {"blocked", res.blocked}});
    if (wait) {
        seq_->hasBlock = true;
        seq_->block = Block{"walk", 0, false, who};
    }
}

void Core::PhaseActors() {
    std::vector<std::string> moved;
    std::vector<std::string> done;
    for (auto& kv : walks_) {   // std::map iterates in ascending id order
        WalkState& w = kv.second;
        const Geo::WalkStep& st = w.steps[w.i];
        Value& cs = CharRef(kv.first);
        cs["at"] = Value::Pt(st.fx >> 8, st.fy >> 8);
        cs["dir"] = Value(st.dir);
        w.i++;
        moved.push_back(kv.first);
        if (w.i >= w.steps.size()) done.push_back(kv.first);
    }
    for (auto& id : done) walks_.erase(id);
    // region phase
    for (auto& who : moved) {
        std::vector<std::string> now = RegionsAt(who);
        std::vector<std::string> before = regionMem_.count(who) ? regionMem_[who] : std::vector<std::string>();
        std::vector<Value> evs;
        for (auto& rid : before)
            if (std::find(now.begin(), now.end(), rid) == now.end()) evs.push_back(Ev("region.leave", {{"region", rid}, {"who", who}}));
        for (auto& rid : now)
            if (std::find(before.begin(), before.end(), rid) == before.end()) evs.push_back(Ev("region.enter", {{"region", rid}, {"who", who}}));
        regionMem_[who] = now;
        for (auto& e : evs) queue_.push_back(e);
    }
    // scroll
    const std::string room = Room();
    if (!room.empty()) {
        int64_t sw = prj->game["resolution"]["width"].i;
        int64_t width = prj->rooms[room].num("width", sw);
        int64_t px = S["chars"][Player()]["at"].X();
        int64_t target = Geo::Clamp(px - sw / 2, 0, std::max<int64_t>(0, width - sw));
        int64_t delta = target - S["scroll"].i;
        if (delta != 0) {
            int64_t ad = delta < 0 ? -delta : delta;
            int64_t stepn = std::min<int64_t>(ad, std::max<int64_t>(1, ad / 8));
            S["scroll"] = Value(S["scroll"].i + (delta > 0 ? stepn : -stepn));
        }
    }
}

void Core::PhaseTimers() {
    std::vector<std::string> ids;
    for (auto& kv : S["timers"].o) ids.push_back(kv.first);
    std::sort(ids.begin(), ids.end());
    for (auto& id : ids) {
        int64_t left = S["timers"][id].i - 1;
        S["timers"][id] = Value(left);
        if (left <= 0) {
            S["timers"].erase(id);
            Emit("timer.fire", {{"timer", id}});
            queue_.push_back(Ev("timer", {{"timer", id}}));
        }
    }
}

// -- rng (spec 12)

int64_t Core::Rng(int64_t n) {
    int64_t x = S["rng"].i;
    x = (x ^ (x << 13)) & 0xFFFFFFFFLL;
    x = (x ^ (x >> 17)) & 0xFFFFFFFFLL;
    x = (x ^ (x << 5)) & 0xFFFFFFFFLL;
    S["rng"] = Value(x);
    return x % n;
}

}  // namespace QuipQuest
