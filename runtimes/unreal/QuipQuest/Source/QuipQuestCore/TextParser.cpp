// QuipQuest core (C++17): the typed-command parser (spec/parser-spec.md). Pure string logic over the core's state.
#include <algorithm>

#include "QuipCore.h"
#include "QuipTxt.h"

namespace QuipQuest {
namespace TextParser {

namespace {

using Tokens = std::vector<std::string>;

bool in(const std::vector<std::string>& list, const std::string& w) { return std::find(list.begin(), list.end(), w) != list.end(); }

const std::vector<std::string> kStop = {"the", "a", "an", "my", "some", "please"};
const std::vector<std::string> kPreps = {"with", "on", "onto", "to", "at", "in", "into", "from", "using", "against", "under", "up", "off", "about"};
const std::vector<std::string> kRoomWords = {"room", "here", "around", "surroundings"};

// Lowercase, letters and digits only (apostrophes vanish), split on anything else, stop words dropped.
Tokens tokenize(const std::string& s) {
    Tokens out;
    std::string cur;
    for (size_t i = 0; i < s.size(); i++) {
        unsigned char ch = (unsigned char)s[i];
        if (ch == '\'') continue;
        if (ch == 0xE2 && i + 2 < s.size() && (unsigned char)s[i + 1] == 0x80 && (unsigned char)s[i + 2] == 0x99) { i += 2; continue; }   // U+2019
        if (ch >= 'A' && ch <= 'Z') ch = (unsigned char)(ch - 'A' + 'a');
        if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) cur += (char)ch;
        else {
            if (!cur.empty()) out.push_back(cur);
            cur.clear();
        }
    }
    if (!cur.empty()) out.push_back(cur);
    Tokens filtered;
    for (auto& t : out) if (!in(kStop, t)) filtered.push_back(t);
    return filtered;
}

std::string join(const Tokens& t, const char* sep) {
    std::string o;
    for (size_t i = 0; i < t.size(); i++) { if (i) o += sep; o += t[i]; }
    return o;
}

ParseResult fail(const std::string& key, Value args = Value::Object()) {
    ParseResult r;
    r.ok = false;
    r.key = key;
    r.args = std::move(args);
    return r;
}

ParseResult ok(const std::string& verb, const std::string& target, const std::string& with) {
    ParseResult r;
    r.ok = true;
    r.event = Value::Object();
    r.event["kind"] = Value("interact");
    r.event["verb"] = Value(verb);
    r.event["target"] = Value(target);
    r.event["with"] = Value(with);
    return r;
}

ParseResult selectInventory() {
    ParseResult r;
    r.ok = true;
    r.event = Value::Object();
    r.event["kind"] = Value("selectVerb");
    r.event["verb"] = Value("inventory");
    return r;
}

struct Cand {
    std::string target, name;
    std::vector<Tokens> phrases;
};

struct Res {
    std::string status, target;
    std::vector<std::string> names;
};

Cand makeCand(const std::string& target, const Value& d, const Core& core) {
    Cand c;
    c.target = target;
    c.name = core.prj->TextOf(core.lang, d.str("name"));
    c.phrases.push_back(tokenize(c.name));
    for (auto& a : d.arr("aliases").a) c.phrases.push_back(tokenize(a.s));
    return c;
}

std::vector<Cand> candidates(Core& core) {
    const Project& prj = *core.prj;
    std::string room = core.S["room"].s;
    std::vector<Cand> out;
    for (auto& it : core.S["inventory"].a) out.push_back(makeCand("item:" + it.s, prj.items[it.s], core));
    for (auto& h : prj.rooms[room].arr("hotspots").a) {
        std::string t = "hotspot:" + room + "/" + h.str("id");
        if (core.TargetPresent(t)) out.push_back(makeCand(t, h, core));
    }
    for (auto& e : prj.rooms[room].arr("exits").a) {
        std::string t = "exit:" + room + "/" + e.str("id");
        if (core.TargetPresent(t)) out.push_back(makeCand(t, e, core));
    }
    for (auto& kv : prj.chars.o)
        if (kv.first != core.S["player"].s && core.TargetPresent("char:" + kv.first)) out.push_back(makeCand("char:" + kv.first, kv.second, core));
    Cand rc;
    rc.target = "room:" + room;
    rc.name = "the room";
    for (auto& w : kRoomWords) rc.phrases.push_back(Tokens{w});
    out.push_back(rc);
    return out;
}

// exact phrase = 3; every typed word appears in the phrase = 2; otherwise no match.
Res resolve(const std::vector<Cand>& cands, const Tokens& noun) {
    int best = 0;
    std::vector<const Cand*> hits;
    for (auto& c : cands) {
        int sc = 0;
        for (auto& ph : c.phrases) {
            if (ph.empty()) continue;
            if (ph == noun) sc = std::max(sc, 3);
            else {
                bool all = true;
                for (auto& w : noun) if (!in(ph, w)) all = false;
                if (all) sc = std::max(sc, 2);
            }
        }
        if (sc == 0) continue;
        if (sc > best) { best = sc; hits.clear(); hits.push_back(&c); }
        else if (sc == best) hits.push_back(&c);
    }
    Res r;
    if (hits.empty()) { r.status = "none"; return r; }
    if (hits.size() > 1) {
        r.status = "ambiguous";
        for (auto* h : hits) r.names.push_back(h->name);
        return r;
    }
    r.status = "ok";
    r.target = hits[0]->target;
    return r;
}

ParseResult nounFail(const Res& r, const Tokens& noun) {
    if (r.status == "ambiguous") {
        std::string o;
        for (size_t i = 0; i < r.names.size(); i++) { if (i) o += " or "; o += r.names[i]; }
        Value a = Value::Object();
        a["options"] = Value(o);
        return fail("builtin.parse.which", a);
    }
    Value a = Value::Object();
    a["noun"] = Value(join(noun, " "));
    return fail("builtin.parse.none", a);
}

std::vector<Tokens> verbPhrases(const Core& core, const Value& v) {
    std::vector<Tokens> out;
    out.push_back(tokenize(v.str("id")));
    for (auto& w : v.arr("synonyms").a) out.push_back(tokenize(w.s));
    std::string nm = core.prj->TextOf(core.lang, v.str("name"));
    if (!nm.empty()) out.push_back(tokenize(nm));
    return out;
}

bool startsWith(const std::string& s, const char* p) { return s.compare(0, std::char_traits<char>::length(p), p) == 0; }

}  // namespace

ParseResult Parse(Core& core, const std::string& line) {
    Tokens toks = tokenize(line);
    if (toks.empty()) return fail("");
    const Project& prj = *core.prj;
    int best = -1;
    size_t bestLen = 0;
    int vi = 0;
    for (auto& v : prj.verbs.a) {
        for (auto& ph : verbPhrases(core, v))
            if (ph.size() > bestLen && ph.size() <= toks.size() && std::equal(ph.begin(), ph.end(), toks.begin())) { best = vi; bestLen = ph.size(); }
        vi++;
    }
    if (best < 0) {
        if (toks.size() == 1 && (toks[0] == "i" || toks[0] == "inv" || toks[0] == "inventory") && core.VerbDef("inventory").size() > 0) return selectInventory();
        Value a = Value::Object();
        a["word"] = Value(toks[0]);
        return fail("builtin.parse.unknown_verb", a);
    }
    const Value& verb = prj.verbs[(size_t)best];
    Tokens vtoks(toks.begin(), toks.begin() + (long)bestLen);
    std::string vword = join(vtoks, " ");   // capitalised for the start of a sentence (tokens are ASCII [a-z0-9])
    vword[0] = (char)((vword[0] >= 'a' && vword[0] <= 'z') ? vword[0] - 'a' + 'A' : vword[0]);
    std::string vid = verb.str("id");
    if (vid == "inventory") return selectInventory();
    Tokens rest(toks.begin() + (long)bestLen, toks.end());
    while (!rest.empty() && in(kPreps, rest[0])) rest.erase(rest.begin());
    Tokens n1 = rest, n2;
    for (size_t i = 1; i < rest.size(); i++) {
        if (in(kPreps, rest[i])) {
            n1 = Tokens(rest.begin(), rest.begin() + (long)i);
            n2 = Tokens(rest.begin() + (long)i + 1, rest.end());
            while (!n2.empty() && in(kPreps, n2[0])) n2.erase(n2.begin());
            break;
        }
    }
    std::vector<Cand> cands = candidates(core);
    if (n1.empty()) {
        if (vid == "look") return ok("look", "room:" + core.S["room"].s, "");
        Value a = Value::Object();
        a["verb"] = Value(vword);
        return fail("builtin.parse.what", a);
    }
    Res r1 = resolve(cands, n1);
    if (r1.status != "ok") return nounFail(r1, n1);
    std::string t1 = r1.target;
    bool needsSecond = verb.flag("needsSecond");
    if (n2.empty()) {
        if (needsSecond && startsWith(t1, "item:")) {
            Value a = Value::Object();
            a["verb"] = Value(vword);
            a["noun"] = Value(join(n1, " "));
            return fail("builtin.parse.second", a);
        }
        return ok(vid, t1, "");
    }
    if (!needsSecond) return fail("builtin.parse.cant");
    Res r2 = resolve(cands, n2);
    if (r2.status != "ok") return nounFail(r2, n2);
    std::string t2 = r2.target;
    if (startsWith(t1, "item:")) return ok(vid, t2, t1);
    if (startsWith(t2, "item:")) return ok(vid, t1, t2);
    return fail("builtin.parse.cant");
}

std::string Message(const Core& core, const ParseResult& res) {
    if (res.key.empty()) return "";
    return Txt::Interpolate(core.prj->TextOf(core.lang, res.key), res.args);
}

}  // namespace TextParser
}  // namespace QuipQuest
