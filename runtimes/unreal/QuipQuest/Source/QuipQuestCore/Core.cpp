#include "QuipCore.h"

#include <algorithm>

#include "QuipTxt.h"

namespace QuipQuest {

static const int kEventCap = 1000;

// ------------------------------------------------------------------ start

void Core::Start(const Project& project, const Value& scenario) {
    prj = &project;
    lang = prj->game.str("defaultLanguage", "en");
    S = Value::Object();
    S["room"] = Value("");
    S["player"] = Value(prj->game.str("player"));
    S["vars"] = Value::Object();
    S["inventory"] = Value::Array();
    S["awarded"] = Value::Object();
    S["visited"] = Value::Object();
    S["fired"] = Value::Object();
    S["chosen"] = Value::Object();
    S["chars"] = Value::Object();
    S["hs"] = Value::Object();
    S["ex"] = Value::Object();
    S["props"] = Value::Object();
    S["timers"] = Value::Object();
    S["fbc"] = Value::Object();
    S["music"] = Value("");
    S["rng"] = Value(std::max<int64_t>(1, prj->game.num("seed", 1)));
    S["scroll"] = Value(0);
    S["locked"] = Value(false);
    S["ending"] = Value("");
    for (auto& id : prj->varOrder) Vars()[id] = prj->varsDecl[id]["initial"];
    for (auto& kv : prj->chars.o) {
        const Value& c = kv.second;
        Value st = Value::Object();
        st["room"] = Value(c.str("startRoom"));
        st["at"] = c.has("startAt") ? Value::Pt(c["startAt"].X(), c["startAt"].Y()) : Value::Pt(0, 0);
        st["dir"] = Value("s");
        st["visible"] = Value(true);
        S["chars"][kv.first] = st;
    }
    for (auto& rk : prj->rooms.o)
        for (auto& c : rk.second.arr("characters").a) {
            Value& st = S["chars"][c.str("char")];
            st["room"] = Value(rk.first);
            st["at"] = Value::Pt(c["at"].X(), c["at"].Y());
            st["dir"] = Value(c.str("dir", "s"));
            st["visible"] = Value(c.flag("visible", true));
        }
    std::string startRoom = prj->game.str("startRoom");
    std::string marker;
    if (scenario.isNull() || scenario.size() == 0) queue_.push_back(Ev("game.start"));
    else {
        startRoom = scenario.str("room");
        marker = scenario.str("marker");
        S["inventory"] = scenario.arr("inventory");
        for (auto& kv : scenario.obj("vars").o) Vars()[kv.first] = kv.second;
        for (auto& a : scenario.arr("awarded").a) S["awarded"][a.s] = Value(true);
        for (auto& r : scenario.arr("visited").a) S["visited"][r.s] = Value(true);
    }
    queue_.push_back(Ev("_move", {{"room", startRoom}, {"marker", marker}, {"transition", "cut"}, {"noexit", true}}));
}

// ------------------------------------------------------------------ public surface

void Core::Advance(int n) {
    for (int i = 0; i < n; i++) {
        if (!failed.empty()) return;
        DoTick();
    }
}

std::vector<Value> Core::TakeOutputs() {
    std::vector<Value> o;
    o.swap(outputs_);
    return o;
}

bool Core::IsIdle() const { return !seq_ && queue_.empty() && pending_.empty() && walks_.empty(); }

bool Core::IsWaiting() const {
    if (!failed.empty()) return true;
    if (!S["ending"].s.empty()) return true;
    if (IsIdle()) return true;
    return seq_ && seq_->hasBlock && seq_->block.kind == "choice" && queue_.empty() && pending_.empty();
}

int64_t Core::Score() const {
    int64_t t = 0;
    for (auto& kv : S["awarded"].o) t += prj->awards[kv.first].num("points");
    return t;
}

std::string Core::Text(const std::string& key) const { return Txt::Interpolate(prj->TextOf(lang, key), S["vars"]); }

std::string Core::StateHash() const { return Json::Sha256Hex(Json::Canon(Canonical())); }

bool Core::InInventory(const std::string& item) const {
    for (auto& e : S["inventory"].a) if (e.s == item) return true;
    return false;
}

const Mesh& Core::MeshOf(const std::string& room) {
    auto it = meshes_.find(room);
    if (it == meshes_.end()) it = meshes_.emplace(room, Mesh::From(prj->rooms[room].arr("walkable"))).first;
    return it->second;
}

// ------------------------------------------------------------------ state snapshots

Value Core::Canonical() const {
    Value c = S;
    for (const char* k : {"awarded", "visited", "chosen"}) {
        std::vector<std::string> keys;
        for (auto& kv : c[k].o) keys.push_back(kv.first);
        std::sort(keys.begin(), keys.end());
        Value l = Value::Array();
        for (auto& key : keys) l.push(Value(key));
        c[k] = l;
    }
    return c;
}

void Core::Restore(const Value& snap) {
    S = snap;
    seq_.reset();
    queue_.clear();
    pending_.clear();
    walks_.clear();
    selVerb = "walk";
    selItem.clear();
    invOpen = false;
    RecomputeRegions();
}

Value Core::ToSave(const std::string& label) const {
    Value v = Value::Object();
    v["formatVersion"] = Value("1.0.0");
    v["gameId"] = Value(prj->game.str("id"));
    v["gameVersion"] = Value(prj->game.str("gameVersion"));
    v["contentHash"] = Value(prj->contentHash);
    v["tick"] = Value(tick);
    v["label"] = Value(label);
    v["state"] = Canonical();
    return v;
}

bool Core::LoadSave(const Value& save) {
    Value st = save["state"];
    for (const char* k : {"awarded", "visited", "chosen"}) {
        Value m = Value::Object();
        for (auto& e : st[k].a) m[e.s] = Value(true);
        st[k] = m;
    }
    Restore(st);
    return true;
}

// ------------------------------------------------------------------ output helpers

Value Core::Ev(const std::string& type, Fields f) {
    Value v = Value::Object();
    v["type"] = Value(type);
    for (auto& kv : f) v[kv.first] = kv.second;
    return v;
}

void Core::Emit(const std::string& ev, Fields fields) {
    Value r = Value::Object();
    r["tick"] = Value(tick);
    r["ev"] = Value(ev);
    for (auto& kv : fields) r[kv.first] = kv.second;
    outputs_.push_back(std::move(r));
}

void Core::EmitRaw(Value rec) { outputs_.push_back(std::move(rec)); }

void Core::Fail(const std::string& code, const std::string& msg) {
    failed = code;
    Emit("error", {{"code", code}, {"message", msg}});
    seq_.reset();
}

// ------------------------------------------------------------------ the tick

void Core::DoTick() {
    PhaseInput();
    PhaseSequence();
    PhaseActors();
    PhaseTimers();
    tick++;
}

void Core::PhaseInput() {
    std::vector<Value> batch;
    batch.swap(pending_);
    for (auto& ev : batch) HandleInput(ev);
}

std::unique_ptr<Core::Seq> Core::NewSeq(const Value& actions) {
    auto s = std::make_unique<Seq>();
    Frame f;
    f.a = actions;
    s->frames.push_back(std::move(f));
    return s;
}

void Core::PhaseSequence() {
    int guard = 0;
    while (failed.empty()) {
        if (!seq_) {
            if (queue_.empty()) return;
            guard++;
            if (guard > kEventCap) { Fail("E_EVENT_STORM", "more than " + std::to_string(kEventCap) + " events in one tick"); return; }
            Value ev = queue_.front();
            queue_.erase(queue_.begin());
            Value actions = Dispatch(ev);
            if (actions.size() == 0) continue;
            seq_ = NewSeq(actions);
        }
        StepSeq();
        if (seq_) return;
    }
}

void Core::Front(std::vector<Value> events) {
    queue_.insert(queue_.begin(), events.begin(), events.end());
}

}  // namespace QuipQuest
