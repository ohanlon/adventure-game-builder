// QuipQuest core (C++17): conditions and rule/interaction resolution (spec sections 7 and 9, appendix A2/A10).
#include <algorithm>

#include "QuipCore.h"

namespace QuipQuest {

static bool startsWith(const std::string& s, const char* p) { return s.compare(0, std::char_traits<char>::length(p), p) == 0; }

static bool isRoomKind(const std::string& k) { return k == "hotspot" || k == "prop" || k == "exit" || k == "region" || k == "marker"; }

Value Core::Val(const Value& v) {
    if (v.isObj()) return Vars()[v["var"].s];
    return v;
}

bool Core::Cond(const Value& c) {
    if (c.has("all")) {
        for (auto& x : c["all"].a) if (!Cond(x)) return false;
        return true;
    }
    if (c.has("any")) {
        for (auto& x : c["any"].a) if (Cond(x)) return true;
        return false;
    }
    if (c.has("not")) return !Cond(c["not"]);
    if (c.has("var")) {
        Value a = Vars()[c["var"].s];
        Value b = Val(c["value"]);
        const std::string& op = c["op"].s;
        if (op == "==") return a == b;
        if (op == "!=") return a != b;
        if (op == "<") return a.i < b.i;
        if (op == "<=") return a.i <= b.i;
        if (op == ">") return a.i > b.i;
        if (op == ">=") return a.i >= b.i;
        return false;
    }
    if (c.has("has")) return InInventory(c["has"].s);
    if (c.has("inRoom")) return Room() == c["inRoom"].s;
    if (c.has("visited")) return S["visited"].has(c["visited"].s);
    if (c.has("awarded")) return S["awarded"].has(c["awarded"].s);
    if (c.has("fired")) return S["fired"].num(c["fired"].s, 0) > 0;
    if (c.has("chosen")) {
        const Value& x = c["chosen"];
        return S["chosen"].has(x.str("dialogue") + "/" + x.str("node") + "/" + x.str("option"));
    }
    if (c.has("charIn")) {
        const Value& x = c["charIn"];
        return S["chars"][x.str("char")]["room"].s == x.str("room");
    }
    if (c.has("custom")) {
        const Value& cc = c["custom"];
        for (auto& d : prj->game.arr("customActions").a)
            if (d.str("name") == cc.str("name")) {
                Emit("custom", {{"name", d["name"]}, {"args", cc.has("args") ? cc["args"] : Value::Object()}, {"kind", "condition"}});
                return d.flag("stubResult", false);
            }
        return false;
    }
    return true;
}

// ------------------------------------------------------------------ rule resolution (spec 9)

std::string Core::NormTarget(const std::string& t, const std::string& room) const {
    if (t == "*" || t.find(':') == std::string::npos) return t;
    std::string kind = Json::Slice(t, ':', 0), id = Json::Slice(t, ':', 1);
    if (isRoomKind(kind) && id.find('/') == std::string::npos && !room.empty()) return kind + ":" + room + "/" + id;
    return t;
}

// -1 for no match, else the specificity (interact only).
int Core::OnMatches(const Value& on, const Value& ev, const std::string& ruleRoom) const {
    const std::string& type = on["type"].s;
    if (type != ev["type"].s) return -1;
    if (type == "interact") {
        int spec = 0;
        if (on["verb"].s != "*") {
            if (on["verb"].s != ev["verb"].s) return -1;
            spec++;
        }
        std::string t = NormTarget(on["target"].s, ruleRoom);
        if (t != "*") {
            if (t != ev["target"].s) return -1;
            spec++;
        }
        std::string w = on.str("with"), ew = ev.str("with");
        if (w.empty()) { if (!ew.empty()) return -1; }
        else if (w == "*") { if (ew.empty()) return -1; }
        else {
            if (w != ew) return -1;
            spec++;
        }
        return spec;
    }
    if (type == "region.enter" || type == "region.leave") {
        if (on["region"].s != ev["region"].s) return -1;
        if (on.has("who") && on["who"].s != ev["who"].s) return -1;
    } else if (type == "timer") {
        if (on["timer"].s != ev["timer"].s) return -1;
    } else if (type == "dialogue.end") {
        if (on["dialogue"].s != ev["dialogue"].s) return -1;
    }
    return 0;
}

std::vector<Core::Found> Core::Collect(const Value& ev, const std::string& room) {
    std::vector<Found> found;
    auto scan = [&](int scope, const Value* rules, const std::vector<Value>* ruleVec, const std::string& ruleRoom) {
        size_t n = rules ? rules->a.size() : ruleVec->size();
        for (size_t k = 0; k < n; k++) {
            const Value& r = rules ? rules->a[k] : (*ruleVec)[k];
            int spec = OnMatches(r["on"], ev, ruleRoom);
            if (spec < 0) continue;
            if (r.flag("once") && S["fired"].num(r.str("id"), 0) > 0) continue;
            if (r.has("when") && !Cond(r["when"])) continue;
            found.push_back({scope, -spec, r["_ord"].i, &r});
        }
    };
    if (!room.empty() && prj->rooms.has(room)) {
        const Value* rules = prj->rooms[room].find("rules");
        if (rules) scan(0, rules, nullptr, room);
    }
    scan(1, nullptr, &prj->globalRules, "");
    std::sort(found.begin(), found.end(), [](const Found& a, const Found& b) {
        if (a.scope != b.scope) return a.scope < b.scope;
        if (a.negSpec != b.negSpec) return a.negSpec < b.negSpec;
        return a.ord < b.ord;
    });
    return found;
}

Value Core::RunRules(const std::vector<Found>& found, bool firstOnly) {
    Value actions = Value::Array();
    for (auto& f : found) {
        const Value& r = *f.rule;
        std::string id = r.str("id");
        Value& fired = S["fired"];
        fired[id] = Value(fired.num(id, 0) + 1);
        Emit("rule.fired", {{"rule", id}, {"scope", f.scope == 0 ? "room" : "global"}});
        for (auto& a : r.arr("do").a) actions.push(a);
        if (firstOnly && !r.flag("fallthrough")) break;
    }
    return actions;
}

static Value act(const std::string& kind) {
    Value v = Value::Object();
    v["do"] = Value(kind);
    return v;
}

Value Core::Dispatch(const Value& ev) {
    const std::string& t = ev["type"].s;
    if (t == "interact") return DispatchInteract(ev);
    if (t == "_move") {
        int64_t n = ev.str("transition", "cut") == "cut" ? 0 : 15;
        Value w1 = act("_wait"); w1["n"] = Value(n);
        Value mv = act("_domove"); mv["room"] = ev["room"]; mv["marker"] = Value(ev.str("marker")); mv["noexit"] = Value(ev.flag("noexit"));
        Value w2 = act("_wait"); w2["n"] = Value(n);
        Value l = Value::Array();
        l.push(w1); l.push(mv); l.push(w2);
        return l;
    }
    if (t == "_autosave") { Value l = Value::Array(); l.push(act("_autosave")); return l; }
    if (t == "_say_error") {
        Value n = act("narrate");
        n["text"] = ev["key"];
        n["args"] = ev["args"];
        Value l = Value::Array();
        l.push(n);
        return l;
    }
    if (t == "room.exit") {
        Emit("room.exit", {{"room", Room()}});
        return RunRules(Collect(ev, Room()), false);
    }
    return RunRules(Collect(ev, Room()), false);
}

static Value narrateList(const std::string& key) {
    Value n = act("narrate");
    n["text"] = Value(key);
    Value l = Value::Array();
    l.push(n);
    return l;
}

Value Core::DispatchInteract(const Value& ev) {
    const std::string verb = ev["verb"].s, target = ev["target"].s, with = ev.str("with");
    std::vector<Found> found = Collect(ev, Room());
    Value e = ev;
    if (found.empty() && !with.empty() && startsWith(target, "item:") && startsWith(with, "item:")) {
        e = Ev("interact", {{"verb", verb}, {"target", with}, {"with", target}});
        found = Collect(e, Room());
    }
    Value base = Value::Object();
    base["verb"] = e["verb"];
    base["target"] = e["target"];
    if (!e.str("with").empty()) base["with"] = e["with"];
    auto interaction = [&](const std::string& via) {
        Value r = Value::Object();
        r["tick"] = Value(tick);
        r["ev"] = Value("interaction");
        for (auto& kv : base.o) r[kv.first] = kv.second;
        r["via"] = Value(via);
        EmitRaw(std::move(r));
    };
    if (!found.empty()) {
        interaction("rule:" + found[0].rule->str("id"));
        return RunRules(found, true);
    }
    std::string kind = Json::Slice(target, ':', 0), id = Json::Slice(target, ':', 1);
    // implicit exit
    if (kind == "exit" && verb == "walk" && with.empty()) {
        Value ex = FindObj("exits", id);
        interaction("implicit_exit");
        if (ex.has("when") && !Cond(ex["when"])) return narrateList(ex.str("lockedText", "builtin.cant_go"));
        Value g = act("gotoRoom");
        g["room"] = ex["toRoom"];
        g["marker"] = Value(ex.str("toMarker"));
        g["transition"] = Value(ex.str("transition", "cut"));
        Value l = Value::Array();
        l.push(g);
        return l;
    }
    // per-target response
    if (with.empty()) {
        std::string resp;
        if (kind == "hotspot") resp = FindObj("hotspots", id).obj("responses").str(verb);
        else if (kind == "item") { if (prj->items.has(id)) resp = prj->items[id].obj("responses").str(verb); }
        else if (kind == "char") { if (prj->chars.has(id)) resp = prj->chars[id].obj("responses").str(verb); }
        if (!resp.empty()) {
            interaction("response");
            return narrateList(resp);
        }
    }
    // fallbacks
    std::string fkey = !with.empty() ? "use_with" : verb;
    std::vector<std::pair<std::string, Value>> chain;
    if (kind == "hotspot") {
        Value h = FindObj("hotspots", id);
        chain.emplace_back("hotspot:" + h.str("_room") + "/" + id, h.obj("fallbacks"));
    }
    chain.emplace_back("room:" + Room(), prj->rooms[Room()].obj("fallbacks"));
    chain.emplace_back("game", prj->game.obj("fallbacks"));
    for (auto& c : chain) {
        const Value* lst = c.second.find(fkey);
        if (lst && lst->size() > 0) {
            std::string ck = c.first + "|" + fkey;
            Value& fbc = S["fbc"];
            int64_t n = fbc.num(ck, 0);
            fbc[ck] = Value(n + 1);
            interaction("fallback:" + ck);
            return narrateList((*lst)[(size_t)(n % (int64_t)lst->size())].s);
        }
    }
    interaction("builtin");
    return narrateList("builtin.nothing_happens");
}

}  // namespace QuipQuest
