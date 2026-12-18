#include "Conformance.h"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <map>
#include <sstream>

#include "QuipCore.h"
#include "QuipProject.h"
#include "QuipValue.h"

namespace fs = std::filesystem;

namespace QuipQuest {
namespace {

std::string readFile(const fs::path& p) {
    std::ifstream f(p, std::ios::binary);
    std::stringstream ss;
    ss << f.rdbuf();
    return ss.str();
}

Value readJson(const fs::path& p) {
    Value v;
    std::string err;
    if (!Json::Parse(readFile(p), v, err)) { v = Value(); }
    return v;
}

std::map<std::string, std::string> readFolder(const fs::path& root) {
    std::map<std::string, std::string> files;
    if (!fs::exists(root)) return files;
    for (auto& e : fs::recursive_directory_iterator(root)) {
        if (!e.is_regular_file() || e.path().extension() != ".json") continue;
        std::string rel = fs::relative(e.path(), root).generic_string();
        files[rel] = readFile(e.path());
    }
    return files;
}

Value rec(int64_t tick, const char* ev, std::vector<std::pair<std::string, Value>> f) {
    Value v = Value::Object();
    v["tick"] = Value(tick);
    v["ev"] = Value(ev);
    for (auto& kv : f) v[kv.first] = kv.second;
    return v;
}

Value ev(const char* kind, std::vector<std::pair<std::string, Value>> f = {}) {
    Value v = Value::Object();
    v["kind"] = Value(kind);
    for (auto& kv : f) v[kv.first] = kv.second;
    return v;
}

std::string apply(Core& core, const Value& step) {
    if (step.has("advance")) { core.Advance((int)step["advance"].i); return ""; }
    if (step.has("untilIdle")) {
        int64_t max = step["untilIdle"].i;
        for (int64_t i = 0; i < max; i++) {
            if (core.IsWaiting()) return "";
            core.Advance(1);
        }
        return core.IsWaiting() ? "" : "untilIdle: not idle after " + std::to_string(max) + " ticks";
    }
    Value e;
    if (step.has("pointer")) {
        const Value& p = step["pointer"];
        e = ev("pointer", {{"x", p["x"]}, {"y", p["y"]}, {"button", Value(p.str("button", "left"))}});
    } else if (step.has("selectVerb")) e = ev("selectVerb", {{"verb", step["selectVerb"]}});
    else if (step.has("selectItem")) e = ev("selectItem", {{"item", step["selectItem"].isNull() ? Value("") : step["selectItem"]}});
    else if (step.has("interact")) {
        const Value& i = step["interact"];
        e = ev("interact", {{"verb", i["verb"]}, {"target", i["target"]}, {"with", Value(i.str("with"))}});
    } else if (step.has("type")) e = ev("type", {{"text", step["type"]}});
    else if (step.has("chooseOption")) e = ev("chooseOption", {{"index", step["chooseOption"]}});
    else if (step.has("skip")) e = ev("skip");
    else if (step.has("save")) e = ev("save", {{"slot", step["save"]}});
    else if (step.has("restore")) e = ev("restore", {{"slot", step["restore"]}});
    else if (step.has("retry")) e = ev("retry");
    else return "unknown step " + Json::Canon(step);
    core.Input(e);
    core.Advance(1);
    return "";
}

std::vector<std::string> splitLines(const std::string& t) {
    std::vector<std::string> out;
    size_t p = 0;
    while (true) {
        size_t e = t.find('\n', p);
        std::string l = t.substr(p, e == std::string::npos ? std::string::npos : e - p);
        if (!l.empty() && l.back() == '\r') l.pop_back();
        out.push_back(l);
        if (e == std::string::npos) break;
        p = e + 1;
    }
    return out;
}

std::string runCase(const fs::path& dir, const fs::path& root, bool update) {
    Value meta = readJson(dir / "case.json");
    Value inputs = readJson(dir / "inputs.json");
    Project prj;
    if (!prj.Load(readFolder(root / meta.str("project")))) {
        std::string m = "project load errors:";
        for (auto& e : prj.errors) m += " " + e + ";";
        return m;
    }
    Core core;
    Value scenario;
    if (meta.has("scenario")) scenario = readJson(root / meta.str("scenario"));
    core.Start(prj, scenario);
    std::vector<std::string> lines;
    int64_t n = 0;
    for (auto& step : inputs.arr("steps").a) {
        lines.push_back(Json::Canon(rec(core.tick, "step", {{"n", Value(n)}})));
        n++;
        std::string err = apply(core, step);
        if (!err.empty()) {
            lines.push_back(Json::Canon(rec(core.tick, "error", {{"code", Value("E_RUNNER")}, {"message", Value(err)}})));
            for (auto& o : core.TakeOutputs()) lines.push_back(Json::Canon(o));
            break;
        }
        for (auto& o : core.TakeOutputs()) lines.push_back(Json::Canon(o));
        lines.push_back(Json::Canon(rec(core.tick, "state.hash", {{"hash", Value(core.StateHash())}})));
        if (!core.failed.empty()) break;
    }
    std::string text;
    for (auto& l : lines) text += l + "\n";
    fs::path expectedPath = dir / "expected.trace.jsonl";
    if (update) { std::ofstream(expectedPath, std::ios::binary) << text; return ""; }
    if (!fs::exists(expectedPath)) return "no expected.trace.jsonl";
    std::vector<std::string> exp = splitLines(readFile(expectedPath)), got = splitLines(text);
    for (size_t k = 0; k < std::max(exp.size(), got.size()); k++) {
        std::string e = k < exp.size() ? exp[k] : "<end>";
        std::string g = k < got.size() ? got[k] : "<end>";
        if (e != g) return "line " + std::to_string(k + 1) + " differs\n    expected: " + e + "\n    actual:   " + g;
    }
    return "";
}

int runParserSuites(const fs::path& root, int& total, const std::function<void(const std::string&)>& log) {
    total = 0;
    int failed = 0;
    std::vector<fs::path> files;
    for (auto& e : fs::directory_iterator(root / "spec" / "conformance" / "parser"))
        if (e.path().string().size() > 12 && e.path().string().rfind(".parser.json") == e.path().string().size() - 12) files.push_back(e.path());
    std::sort(files.begin(), files.end());
    for (auto& f : files) {
        Value suite = readJson(f);
        Project prj;
        prj.Load(readFolder(root / suite.str("project")));
        for (auto& c : suite.arr("cases").a) {
            total++;
            Core core;
            Value sc = Value::Object();
            sc["room"] = c["room"];
            sc["inventory"] = c.has("inventory") ? c["inventory"] : Value::Array();
            sc["vars"] = c.has("vars") ? c["vars"] : Value::Object();
            core.Start(prj, sc);
            for (int i = 0; i < 200; i++) {
                core.Advance(1);
                core.TakeOutputs();
                if (core.IsWaiting()) break;
            }
            for (auto& h : c.arr("disable").a) core.S["hs"][h.s] = Value(false);
            for (auto& h : c.arr("enable").a) core.S["hs"][h.s] = Value(true);
            ParseResult res = TextParser::Parse(core, c["line"].s);
            std::string err;
            if (c.has("expect")) {
                const Value& want = c["expect"];
                if (!res.ok) err = "failed: " + res.key;
                else if (want.has("selectVerb")) {
                    if (res.event["kind"].s != "selectVerb" || res.event["verb"].s != want["selectVerb"].s) err = "got " + Json::Canon(res.event);
                } else if (res.event["kind"].s != "interact" || res.event["verb"].s != want["verb"].s || res.event["target"].s != want["target"].s ||
                           res.event["with"].s != want["with"].s)
                    err = "got " + Json::Canon(res.event);
            } else {
                const Value& want = c["error"];
                if (res.ok) err = "should have failed, got " + Json::Canon(res.event);
                else if (res.key != want["key"].s || Json::Canon(res.args) != Json::Canon(want["args"])) err = "got " + res.key + " " + Json::Canon(res.args);
            }
            if (!err.empty()) { failed++; log("FAIL " + c["name"].s + " (" + c["line"].s + "): " + err); }
        }
    }
    return failed;
}

}  // namespace

int RunConformance(const std::string& repoRoot, const std::string& only, bool update, const std::function<void(const std::string&)>& log) {
    fs::path root = fs::absolute(repoRoot);
    int failed = 0, total = 0;
    std::vector<std::string> names;
    for (auto& d : fs::directory_iterator(root / "spec" / "conformance" / "cases"))
        if (d.is_directory()) names.push_back(d.path().filename().string());
    std::sort(names.begin(), names.end());
    for (auto& n : names) {
        if (!only.empty() && n != only) continue;
        total++;
        std::string r = runCase(root / "spec" / "conformance" / "cases" / n, root, update);
        log((r.empty() ? "PASS " : "FAIL ") + n + (r.empty() ? "" : "  -> " + r));
        if (!r.empty()) failed++;
    }
    log(std::to_string(total) + " case(s), " + std::to_string(failed) + " failed");
    if (only.empty()) {
        int pt = 0;
        int pf = runParserSuites(root, pt, log);
        log(std::to_string(pt) + " parser case(s), " + std::to_string(pf) + " failed");
        failed += pf;
    }
    return failed;
}

}  // namespace QuipQuest
