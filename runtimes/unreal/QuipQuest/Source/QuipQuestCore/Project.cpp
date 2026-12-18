#include "QuipProject.h"

#include <algorithm>
#include <set>

#include "QuipGeo.h"

namespace QuipQuest {

static const std::map<std::string, std::string>& builtinStrings() {
    static const std::map<std::string, std::string> m = {
        {"builtin.nothing_happens", "Nothing happens."},
        {"builtin.cant_go", "You can't go that way."},
        {"builtin.parse.unknown_verb", "I don't know how to \"{word}\"."},
        {"builtin.parse.what", "{verb} what?"},
        {"builtin.parse.none", "You don't see any \"{noun}\" here."},
        {"builtin.parse.which", "Which do you mean: {options}?"},
        {"builtin.parse.second", "{verb} the {noun} on what?"},
        {"builtin.parse.cant", "That doesn't make sense."},
    };
    return m;
}

static bool startsWith(const std::string& s, const std::string& p) { return s.compare(0, p.size(), p) == 0; }
static bool endsWith(const std::string& s, const std::string& x) { return s.size() >= x.size() && s.compare(s.size() - x.size(), x.size(), x) == 0; }

bool Project::ReadJson(const std::string& rel, Value& out) {
    auto it = files_->find(rel);
    if (it == files_->end()) return false;
    hashText_ += rel + "\n" + it->second + "\n";
    std::string err;
    if (!Json::Parse(it->second, out, err)) { errors.push_back("E_PARSE: " + rel + " is not valid JSON (" + err + ")"); return false; }
    return true;
}

std::vector<std::string> Project::List(const std::string& dir, const std::string& suffix) const {
    std::vector<std::string> o;
    for (auto& kv : *files_) {
        const std::string& k = kv.first;
        if (startsWith(k, dir + "/") && endsWith(k, suffix) && k.find('/', dir.size() + 1) == std::string::npos) o.push_back(k.substr(dir.size() + 1));
    }
    std::sort(o.begin(), o.end());   // std::map is already ordered; byte order == code point order
    return o;
}

bool Project::Load(const std::map<std::string, std::string>& files) {
    files_ = &files;
    Value g;
    if (!ReadJson("game.json", g)) { errors.push_back("E_LOAD: cannot read game.json"); return false; }
    game = g;
    std::string fv = game.str("formatVersion");
    if (!startsWith(fv, "1.")) { errors.push_back("E_VERSION: unsupported formatVersion '" + fv + "'"); return false; }
    verbs = game.arr("verbs");
    Value v;
    if (ReadJson("variables.json", v))
        for (auto& d : v.arr("variables").a) { varsDecl[d.str("id")] = d; varOrder.push_back(d.str("id")); }
    Value sc;
    if (ReadJson("score.json", sc)) {
        scoreMax = sc.num("max");
        for (auto& a : sc.arr("awards").a) awards[a.str("id")] = a;
    }
    Value en;
    if (ReadJson("endings.json", en)) for (auto& e : en.arr("endings").a) endings[e.str("id")] = e;
    Value asx;
    if (ReadJson("assets.json", asx)) for (auto& a : asx.arr("assets").a) assets[a.str("id")] = a;
    for (auto& f : List("text", ".json")) {
        Value t;
        if (ReadJson("text/" + f, t)) {
            Value table = Value::Object();
            for (auto& kv : t.obj("strings").o) table[kv.first] = kv.second;
            strings[t.str("language")] = table;
        }
    }
    auto loadAll = [&](const char* dir, const char* suffix, Value& dest) {
        for (auto& f : List(dir, suffix)) {
            Value d;
            ReadJson(std::string(dir) + "/" + f, d);
            dest[d.str("id")] = d;
        }
    };
    loadAll("items", ".item.json", items);
    loadAll("characters", ".character.json", chars);
    loadAll("rooms", ".room.json", rooms);
    loadAll("dialogues", ".dialogue.json", dialogues);
    int64_t order = 0;
    for (auto& f : List("rules", ".rules.json")) {
        Value d;
        ReadJson("rules/" + f, d);
        for (auto& r : d.arr("rules").a) {
            Value rule = r;
            rule["_ord"] = Value(order++);
            globalRules.push_back(rule);
        }
    }
    order = 0;
    for (auto& kv : rooms.o) {
        Value* rules = kv.second.find("rules");
        if (!rules) continue;
        for (auto& r : rules->a) {
            r["_ord"] = Value(order++);
            r["_room"] = Value(kv.first);
        }
    }
    contentHash = Json::Sha256Hex(hashText_);
    Validate();
    files_ = nullptr;
    return errors.empty();
}

std::string Project::TextOf(const std::string& lang, const std::string& key) const {
    auto it = strings.find(lang);
    if (it != strings.end()) if (const Value* s = it->second.find(key)) return s->s;
    std::string dl = game.str("defaultLanguage", "en");
    auto it2 = strings.find(dl);
    if (it2 != strings.end()) if (const Value* s = it2->second.find(key)) return s->s;
    auto b = builtinStrings().find(key);
    if (b != builtinStrings().end()) return b->second;
    return key;
}

// ---------------------------------------------------------------- reference validation

void Project::Validate() {
    if (!rooms.has(game.str("startRoom"))) Err("startRoom '" + game.str("startRoom") + "' does not exist");
    if (!chars.has(game.str("player"))) Err("player '" + game.str("player") + "' does not exist");
    int64_t total = 0;
    for (auto& kv : awards.o) total += kv.second.num("points");
    if (total != scoreMax) warnings.push_back("W_SCORE: awards sum to " + std::to_string(total) + " but score.max is " + std::to_string(scoreMax));
    for (auto& rk : rooms.o) {
        const std::string& rid = rk.first;
        const Value& r = rk.second;
        std::set<std::string> seen;
        for (const char* kind : {"walkable", "hotspots", "exits", "props", "regions", "markers", "walkbehinds"})
            for (auto& o : r.arr(kind).a) {
                std::string key = std::string(kind) + ":" + o.str("id");
                if (!seen.insert(key).second) Err("room " + rid + ": duplicate " + key);
            }
        for (auto& a : r.arr("walkable").a)
            for (auto& p : a["polygon"].a)
                if (p.X() < 0 || p.X() > Geo::kCoordLimit || p.Y() < 0 || p.Y() > Geo::kCoordLimit) Err("room " + rid + ": walkable coordinate outside 0.." + std::to_string(Geo::kCoordLimit));
        for (auto& e : r.arr("exits").a) {
            std::string to = e.str("toRoom");
            if (!rooms.has(to)) Err("room " + rid + " exit " + e.str("id") + ": unknown room " + to);
            else if (e.has("toMarker") && !HasMarker(to, e.str("toMarker"))) Err("room " + rid + " exit " + e.str("id") + ": unknown marker " + e.str("toMarker"));
        }
        for (auto& c : r.arr("characters").a)
            if (!chars.has(c.str("char"))) Err("room " + rid + ": unknown character " + c.str("char"));
        for (auto& rule : r.arr("rules").a) CheckRule(rule, "room " + rid);
    }
    for (auto& r : globalRules) CheckRule(r, "global");
    for (auto& dk : dialogues.o) {
        const std::string& did = dk.first;
        const Value& d = dk.second;
        std::set<std::string> nodeIds;
        for (auto& n : d.arr("nodes").a) nodeIds.insert(n.str("id"));
        if (!nodeIds.count(d.str("start"))) Err("dialogue " + did + ": unknown start node");
        for (auto& n : d.arr("nodes").a) {
            CheckActions(n.arr("do"), "dialogue " + did);
            for (auto& o : n.arr("options").a) {
                CheckActions(o.arr("do"), "dialogue " + did);
                if (o.has("when")) CheckCond(o["when"], "dialogue " + did);
                std::string gt = o.str("goto");
                if (gt != "" && gt != "$end" && gt != "$return" && !nodeIds.count(gt)) Err("dialogue " + did + ": option " + o.str("id") + " goes to unknown node " + gt);
            }
        }
    }
    game["requiresEngineWork"] = Value(usesCustom_);
}

bool Project::HasMarker(const std::string& room, const std::string& marker) const {
    for (auto& m : rooms[room].arr("markers").a) if (m.str("id") == marker) return true;
    return false;
}

void Project::CheckRule(const Value& rule, const std::string& where) {
    std::string w = where + " rule " + rule.str("id");
    if (rule.has("when")) CheckCond(rule["when"], w);
    CheckActions(rule.arr("do"), w);
}

void Project::CheckCond(const Value& c, const std::string& w) {
    for (auto& kv : c.o) {
        const std::string& k = kv.first;
        const Value& v = kv.second;
        if (k == "all" || k == "any") { for (auto& x : v.a) CheckCond(x, w); }
        else if (k == "not") CheckCond(v, w);
        else if (k == "var") { if (!varsDecl.has(v.s)) Err(w + ": unknown variable " + v.s); }
        else if (k == "has") { if (!items.has(v.s)) Err(w + ": unknown item " + v.s); }
        else if (k == "inRoom" || k == "visited") { if (!rooms.has(v.s)) Err(w + ": unknown room " + v.s); }
        else if (k == "awarded") { if (!awards.has(v.s)) Err(w + ": unknown award " + v.s); }
        else if (k == "custom") { usesCustom_ = true; CheckCustom(v.str("name"), "condition", w); }
    }
}

void Project::CheckCustom(const std::string& name, const std::string& kind, const std::string& w) {
    for (auto& d : game.arr("customActions").a)
        if (d.str("name") == name && d.str("kind") == kind) return;
    Err(w + ": custom " + kind + " '" + name + "' is not declared in game.json");
}

void Project::CheckActions(const Value& actions, const std::string& w) {
    for (auto& a : actions.a) {
        std::string kind = a.str("do");
        if (kind == "if") { CheckCond(a["when"], w); CheckActions(a.arr("then"), w); CheckActions(a.arr("else"), w); }
        else if (kind == "set" || kind == "add" || kind == "random") { if (!varsDecl.has(a.str("var"))) Err(w + ": unknown variable " + a.str("var")); }
        else if (kind == "giveItem" || kind == "removeItem") { if (!items.has(a.str("item"))) Err(w + ": unknown item " + a.str("item")); }
        else if (kind == "award") { if (!awards.has(a.str("award"))) Err(w + ": unknown award " + a.str("award")); }
        else if (kind == "gotoRoom") { if (!rooms.has(a.str("room"))) Err(w + ": unknown room " + a.str("room")); }
        else if (kind == "startDialogue") { if (!dialogues.has(a.str("dialogue"))) Err(w + ": unknown dialogue " + a.str("dialogue")); }
        else if (kind == "die" || kind == "endGame") { if (!endings.has(a.str("ending"))) Err(w + ": unknown ending " + a.str("ending")); }
        else if (kind == "say") { if (a.str("who") != "narrator" && !chars.has(a.str("who"))) Err(w + ": unknown speaker " + a.str("who")); }
        else if (kind == "walk" || kind == "face" || kind == "place" || kind == "animate") { if (!chars.has(a.str("who"))) Err(w + ": unknown character " + a.str("who")); }
        else if (kind == "custom") { usesCustom_ = true; CheckCustom(a.str("name"), "action", w); }
    }
}

}  // namespace QuipQuest
