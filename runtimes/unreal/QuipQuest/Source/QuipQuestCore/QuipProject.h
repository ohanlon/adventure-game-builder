// QuipQuest core (C++17): loads a game project (runtime spec section 3) and checks references.
// Files come from a map of relative path -> text, so the same loader serves disk, packaged files and tests.
#pragma once
#include <map>
#include <string>
#include <vector>

#include "QuipValue.h"

namespace QuipQuest {

class Project {
public:
    Value game = Value::Object();
    Value varsDecl = Value::Object();
    std::vector<std::string> varOrder;
    Value awards = Value::Object();
    int64_t scoreMax = 0;
    Value endings = Value::Object();
    Value assets = Value::Object();
    std::map<std::string, Value> strings;   // language -> {key -> text}
    Value items = Value::Object();
    Value chars = Value::Object();
    Value rooms = Value::Object();
    Value dialogues = Value::Object();
    std::vector<Value> globalRules;          // in file order
    Value verbs = Value::Array();
    std::string contentHash;
    std::vector<std::string> errors;
    std::vector<std::string> warnings;

    // relative path ("rooms/hall.room.json") -> file text
    bool Load(const std::map<std::string, std::string>& files);
    std::string TextOf(const std::string& lang, const std::string& key) const;

private:
    const std::map<std::string, std::string>* files_ = nullptr;
    std::string hashText_;
    bool usesCustom_ = false;

    bool ReadJson(const std::string& rel, Value& out);
    std::vector<std::string> List(const std::string& dir, const std::string& suffix) const;
    void Err(const std::string& m) { errors.push_back("E_REF: " + m); }
    void Validate();
    bool HasMarker(const std::string& room, const std::string& marker) const;
    void CheckRule(const Value& rule, const std::string& where);
    void CheckCond(const Value& c, const std::string& w);
    void CheckCustom(const std::string& name, const std::string& kind, const std::string& w);
    void CheckActions(const Value& actions, const std::string& w);
};

}  // namespace QuipQuest
