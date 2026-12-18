// QuipQuest core (C++17): input handling, selection model and pointer resolution (spec sections 6, 16, A5).
#include <algorithm>

#include "QuipCore.h"

namespace QuipQuest {

static bool startsWith(const std::string& s, const char* p) { return s.compare(0, std::char_traits<char>::length(p), p) == 0; }

bool Core::Accepting() const { return IsIdle() && !S["locked"].b && S["ending"].s.empty(); }

void Core::Ignore(const Value& ev, const std::string& reason) { Emit("input.ignored", {{"kind", ev["kind"]}, {"reason", reason}}); }

void Core::HandleInput(const Value& ev) {
    const std::string kind = ev["kind"].s;
    if (kind == "skip") {
        if (seq_ && seq_->hasBlock && seq_->block.skip) {
            seq_->hasBlock = false;
            Emit("input", {{"kind", "skip"}});
        } else Ignore(ev, "busy");
    } else if (kind == "chooseOption") {
        if (seq_ && seq_->hasBlock && seq_->block.kind == "choice") {
            int64_t idx = ev["index"].i;
            Frame& f = seq_->frames.back();
            if (idx < 0 || idx >= (int64_t)f.vis.size()) { Ignore(ev, "range"); return; }
            f.opt = f.vis[(size_t)idx];
            f.optIdx = (int)idx;
            seq_->hasBlock = false;
            Emit("input", {{"kind", kind}, {"index", idx}});
        } else Ignore(ev, "busy");
    } else if (kind == "save") {
        if (Accepting()) {
            saves_[ev["slot"].i] = Snapshot();
            Emit("save", {{"slot", ev["slot"]}, {"hash", StateHash()}});
        } else Ignore(ev, "busy");
    } else if (kind == "restore") {
        if (saves_.count(ev["slot"].i) && (Accepting() || !S["ending"].s.empty())) {
            Restore(saves_[ev["slot"].i]);
            Emit("restore", {{"slot", ev["slot"]}, {"hash", StateHash()}});
        } else Ignore(ev, "busy");
    } else if (kind == "retry") {
        if (!S["ending"].s.empty() && hasAutosave_ && prj->endings[S["ending"].s].flag("retry", true)) {
            Restore(autosave_);
            Emit("restore", {{"slot", 0}, {"hash", StateHash()}});
        } else Ignore(ev, "ending");
    } else {
        if (!S["ending"].s.empty()) Ignore(ev, "ending");
        else if (S["locked"].b) Ignore(ev, "locked");
        else if (!IsIdle()) Ignore(ev, "busy");
        else HandlePlayerInput(ev);
    }
}

Value Core::VerbDef(const std::string& id) const {
    for (auto& v : prj->verbs.a) if (v.str("id") == id) return v;
    return Value::Object();
}

void Core::HandlePlayerInput(const Value& ev) {
    const std::string kind = ev["kind"].s;
    {   // echo the input as given
        Value r = Value::Object();
        r["tick"] = Value(tick);
        r["ev"] = Value("input");
        for (auto& kv : ev.o) r[kv.first] = kv.second;
        EmitRaw(std::move(r));
    }
    if (kind == "selectVerb") {
        if (VerbDef(ev["verb"].s).size() == 0) return;
        SelectVerb(ev["verb"].s);
    } else if (kind == "selectItem") {
        std::string it = ev.str("item");
        if (!it.empty() && !InInventory(it)) return;
        selItem = it;
        if (!it.empty()) { selVerb = "use"; invOpen = false; }
        EmitUi();
    } else if (kind == "interact") {
        std::string verb = ev["verb"].s, target = ev["target"].s, with = ev.str("with");
        std::string withItem = startsWith(with, "item:") ? with.substr(5) : with;
        if (VerbDef(verb).size() == 0 || !TargetPresent(target) || (!with.empty() && !InInventory(withItem))) {
            Emit("input.ignored", {{"kind", kind}, {"reason", "absent"}});
            return;
        }
        queue_.push_back(Ev("interact", {{"verb", verb}, {"target", target}, {"with", with}}));
    } else if (kind == "pointer") {
        Pointer(ev["x"].i, ev["y"].i, ev.str("button", "left"));
    } else if (kind == "type") {
        ParseResult res = TextParser::Parse(*this, ev["text"].s);
        if (res.ok) {
            const Value& pe = res.event;
            Emit("parse", {{"text", ev["text"]}, {"verb", pe["verb"]}, {"target", pe.str("target")}, {"with", pe.str("with")}});
            if (pe["kind"].s == "selectVerb") SelectVerb(pe["verb"].s);
            else queue_.push_back(Ev("interact", {{"verb", pe["verb"]}, {"target", pe["target"]}, {"with", pe["with"]}}));
        } else {
            Emit("parse.error", {{"text", ev["text"]}, {"key", res.key}});
            if (!res.key.empty()) queue_.push_back(Ev("_say_error", {{"key", res.key}, {"args", res.args}}));
        }
    }
}

void Core::SelectVerb(const std::string& v) {
    if (v == "inventory") { invOpen = !invOpen; selItem.clear(); }
    else {
        if (v == "walk") invOpen = false;
        selItem.clear();
    }
    selVerb = v;
    EmitUi();
}

void Core::EmitUi() { Emit("ui", {{"verb", selVerb}, {"item", selItem}, {"inventory", invOpen}}); }

bool Core::TargetPresent(const std::string& t) {
    std::string kind = Json::Slice(t, ':', 0), id = Json::Slice(t, ':', 1);
    if (kind == "item") return InInventory(id);
    if (kind == "char") return prj->chars.has(id) && S["chars"][id]["room"].s == Room() && S["chars"][id]["visible"].b;
    if (kind == "hotspot") { Value h = FindObj("hotspots", id); return h.size() > 0 && HsEnabled(h["_room"].s, h); }
    if (kind == "exit") { Value e = FindObj("exits", id); return e.size() > 0 && ExEnabled(e["_room"].s, e); }
    if (kind == "prop") return FindObj("props", id).size() > 0;
    if (kind == "room") return id == Room();
    return false;
}

Value Core::FindObj(const std::string& arrName, const std::string& refId) {
    std::string room = Room(), id = refId;
    if (refId.find('/') != std::string::npos) { room = Json::Slice(refId, '/', 0); id = Json::Slice(refId, '/', 1); }
    if (!prj->rooms.has(room)) return Value::Object();
    for (auto& o : prj->rooms[room].arr(arrName).a)
        if (o.str("id") == id) {
            Value c = o;
            c["_room"] = Value(room);
            return c;
        }
    return Value::Object();
}

bool Core::HsEnabled(const std::string& room, const Value& h) {
    const Value* v = S["hs"].find(room + "/" + h.str("id"));
    return v ? v->b : h.flag("enabled", true);
}

bool Core::ExEnabled(const std::string& room, const Value& e) {
    const Value* v = S["ex"].find(room + "/" + e.str("id"));
    return v ? v->b : e.flag("enabled", true);
}

const Value& Core::RoomBands(const std::string& room) { return prj->rooms[room].arr("scaling"); }
int64_t Core::PctAt(const std::string& room, int64_t y) { return Geo::ScalePct(RoomBands(room), y); }

void Core::Pointer(int64_t x, int64_t y, const std::string& button) {
    const Value& ui = prj->game.obj("ui");
    if (button == "right") {
        std::vector<std::string> ids;
        for (auto& v : prj->verbs.a) if (v.str("id") != "inventory") ids.push_back(v.str("id"));
        auto it = std::find(ids.begin(), ids.end(), selVerb);
        int64_t i = it == ids.end() ? -1 : (int64_t)(it - ids.begin());
        selVerb = ids[(size_t)((i + 1) % (int64_t)ids.size())];
        selItem.clear();
        invOpen = false;
        EmitUi();
        return;
    }
    int64_t barH = ui.num("iconBarHeight", 24);
    std::string bar = ui.str("iconBar", "top");
    int64_t cellW = ui.num("iconCellWidth", 32);
    if (bar == "top" && y < barH) {
        int64_t idx = x / cellW;
        if (idx < (int64_t)prj->verbs.size()) SelectVerb(prj->verbs[(size_t)idx].str("id"));
        return;
    }
    if (invOpen) {
        int64_t cols = ui.num("inventoryColumns", 4), cell = ui.num("inventoryCell", 32);
        int64_t col = x / cell, row = (y - barH) / cell;
        if (y >= barH && col < cols) {
            int64_t n = row * cols + col;
            if (n < (int64_t)S["inventory"].size()) InventoryClick(S["inventory"][(size_t)n].s);
            return;
        }
    }
    const std::string room = Room();
    int64_t rx = x + S["scroll"].i;
    std::string target;
    std::vector<std::string> cids;
    for (auto& kv : prj->chars.o) cids.push_back(kv.first);
    std::sort(cids.begin(), cids.end());
    for (auto& cid : cids) {
        const Value& cs = S["chars"][cid];
        if (cid == Player() || cs["room"].s != room || !cs["visible"].b) continue;
        const Value& cd = prj->chars[cid];
        int64_t pct = PctAt(room, cs["at"].Y());
        int64_t hw = Geo::Scaled(cd.num("polygonHalfWidth", 8), pct);
        int64_t hh = Geo::Scaled(cd.num("height", 32), pct);
        if (rx >= cs["at"].X() - hw && rx <= cs["at"].X() + hw && y >= cs["at"].Y() - hh && y <= cs["at"].Y()) target = "char:" + cid;
    }
    if (target.empty())
        for (auto& h : prj->rooms[room].arr("hotspots").a)
            if (HsEnabled(room, h) && Geo::InPolygon(rx, y, h["polygon"])) target = "hotspot:" + room + "/" + h.str("id");
    if (target.empty())
        for (auto& e : prj->rooms[room].arr("exits").a)
            if (ExEnabled(room, e) && Geo::InPolygon(rx, y, e["polygon"])) target = "exit:" + room + "/" + e.str("id");
    std::string verb = selVerb, with;
    if (!selItem.empty()) { verb = "use"; with = "item:" + selItem; }
    if (verb == "walk" && selItem.empty() && !startsWith(target.c_str(), "exit:")) target.clear();
    if (target.empty()) {
        if (verb == "walk" && selItem.empty()) {
            Pt pt = Geo::Snap(MeshOf(room), {rx, y});
            Value act = Value::Object();
            act["do"] = Value("walk");
            act["who"] = Value(Player());
            act["to"] = Value::Object();
            act["to"]["at"] = Value::Pt(pt[0], pt[1]);
            Value list = Value::Array();
            list.push(act);
            StartSeq(list);
        } else {
            queue_.push_back(Ev("interact", {{"verb", verb}, {"target", "room:" + room}, {"with", with}}));
            selItem.clear();
            EmitUi();
        }
        return;
    }
    Value vd = VerbDef(verb);
    bool doWalk = vd.flag("walkFirst", true) || startsWith(target.c_str(), "exit:");
    Value actions = Value::Array();
    if (doWalk && !startsWith(target.c_str(), "item:")) {
        Pt wt;
        if (ApproachPoint(target, wt)) {
            Value w = Value::Object();
            w["do"] = Value("walk");
            w["who"] = Value(Player());
            w["to"] = Value::Object();
            w["to"]["at"] = Value::Pt(wt[0], wt[1]);
            actions.push(w);
            std::string fd = ApproachDir(target);
            if (!fd.empty()) {
                Value f = Value::Object();
                f["do"] = Value("face");
                f["who"] = Value(Player());
                f["dir"] = Value(fd);
                actions.push(f);
            }
        }
    }
    Value enq = Value::Object();
    enq["do"] = Value("_enqueue");
    enq["ev"] = Ev("interact", {{"verb", verb}, {"target", target}, {"with", with}});
    actions.push(enq);
    if (!selItem.empty()) { selItem.clear(); EmitUi(); }
    StartSeq(actions);
}

void Core::InventoryClick(const std::string& item) {
    if (!selItem.empty()) {
        std::string w = selItem;
        selItem.clear();
        invOpen = false;
        EmitUi();
        queue_.push_back(Ev("interact", {{"verb", "use"}, {"target", "item:" + item}, {"with", "item:" + w}}));
    } else if (selVerb == "look") {
        queue_.push_back(Ev("interact", {{"verb", "look"}, {"target", "item:" + item}, {"with", ""}}));
    } else {
        selItem = item;
        selVerb = "use";
        invOpen = false;
        EmitUi();
    }
}

bool Core::ApproachPoint(const std::string& target, Pt& out) {
    const std::string room = Room();
    const Mesh& mesh = MeshOf(room);
    std::string kind = Json::Slice(target, ':', 0), id = Json::Slice(target, ':', 1);
    Value o;
    if (kind == "hotspot") {
        o = FindObj("hotspots", id);
        if (o.str("reach", "walk") == "none") return false;
    } else if (kind == "exit") {
        o = FindObj("exits", id);
    } else if (kind == "char") {
        const Value& at = S["chars"][id]["at"];
        out = Geo::Snap(mesh, {at.X() - 20, at.Y()});
        return true;
    } else return false;
    if (o.has("walkTo")) { out = Geo::Snap(mesh, {o["walkTo"].X(), o["walkTo"].Y()}); return true; }
    int64_t cx = 0, cy = 0;
    const Value& poly = o["polygon"];
    for (auto& p : poly.a) { cx += p.X(); cy += p.Y(); }
    int64_t count = (int64_t)poly.size();
    if (count == 0) return false;
    out = Geo::Snap(mesh, {cx / count, cy / count});
    return true;
}

std::string Core::ApproachDir(const std::string& target) {
    if (startsWith(target.c_str(), "hotspot:")) return FindObj("hotspots", Json::Slice(target, ':', 1)).str("faceDir");
    return "";
}

}  // namespace QuipQuest
