// QuipQuest core (C++17): the deterministic interpreter (runtime spec 1.0 + appendix A).
// Surface: Start(), Input(), Advance(), TakeOutputs(), StateHash(), Snapshot()/Restore().
// No engine API, clock, or floating point influences state. Port of addons/quipquest/core/qq_core.gd (and of the C# core);
// the conformance suite in spec/conformance is the contract between them.
#pragma once
#include <map>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "QuipGeo.h"
#include "QuipProject.h"
#include "QuipValue.h"

namespace QuipQuest {

struct ParseResult {
    bool ok = false;
    Value event;                 // kind, verb, target, with  |  kind=selectVerb, verb
    std::string key;             // failure text key; "" = say nothing
    Value args = Value::Object();
};

class Core {
public:
    using Fields = std::vector<std::pair<std::string, Value>>;

    const Project* prj = nullptr;
    std::string lang = "en";
    Value S;                                // the game state (spec section 4)
    int64_t tick = 0;
    std::string failed;                     // non-empty after an unrecoverable runtime error
    std::string selVerb = "walk";
    std::string selItem;
    bool invOpen = false;

    void Start(const Project& project, const Value& scenario = Value());
    void Input(const Value& ev) { pending_.push_back(ev); }
    void Advance(int n = 1);
    std::vector<Value> TakeOutputs();
    bool IsIdle() const;
    bool IsWaiting() const;                 // idle, waiting for a dialogue choice, or ended
    int64_t Score() const;
    std::string Text(const std::string& key) const;
    std::string StateHash() const;
    Value Snapshot() const { return S; }
    Value Canonical() const;
    void Restore(const Value& snap);
    Value ToSave(const std::string& label = "") const;
    bool LoadSave(const Value& save);

    bool Cond(const Value& c);
    bool TargetPresent(const std::string& target);
    Value VerbDef(const std::string& id) const;
    const Value& CharState(const std::string& id) const { return S["chars"][id]; }

private:
    struct Block { std::string kind; int64_t t = 0; bool skip = false; std::string who; };
    struct Frame {
        Value a;                            // actions (non-dialogue frame)
        size_t pc = 0;
        bool isDlg = false;
        std::string dlg, node, phase;
        std::vector<Value> vis;
        Value opt;
        int optIdx = 0;
    };
    struct Seq {
        std::vector<Frame> frames;
        bool hasBlock = false;
        Block block;
    };
    struct WalkState { std::vector<Geo::WalkStep> steps; size_t i = 0; };
    struct Found { int scope; int negSpec; int64_t ord; const Value* rule; };

    std::vector<Value> outputs_, pending_, queue_;
    std::unique_ptr<Seq> seq_;
    std::map<std::string, WalkState> walks_;
    std::map<std::string, std::vector<std::string>> regionMem_;
    std::map<std::string, Mesh> meshes_;
    Value autosave_;
    bool hasAutosave_ = false;
    std::map<int64_t, Value> saves_;

    // output / state helpers
    void Emit(const std::string& ev, Fields fields = {});
    void EmitRaw(Value rec);
    void Fail(const std::string& code, const std::string& msg);
    static int64_t Ticks(int64_t ms) { return ms > 0 ? (ms * 30 + 999) / 1000 : 0; }
    Value& Vars() { return S["vars"]; }
    bool InInventory(const std::string& item) const;
    const Mesh& MeshOf(const std::string& room);
    const std::string& Room() const { return S["room"].s; }
    const std::string& Player() const { return S["player"].s; }
    Value& CharRef(const std::string& id) { return S["chars"][id]; }

    // tick
    void DoTick();
    void PhaseInput();
    void PhaseSequence();
    void PhaseActors();
    void PhaseTimers();
    void Front(std::vector<Value> events);
    static Value Ev(const std::string& type, Fields f = {});
    static std::unique_ptr<Seq> NewSeq(const Value& actions);

    // input (CoreInput)
    bool Accepting() const;
    void Ignore(const Value& ev, const std::string& reason);
    void HandleInput(const Value& ev);
    void HandlePlayerInput(const Value& ev);
    void SelectVerb(const std::string& v);
    void EmitUi();
    Value FindObj(const std::string& arrName, const std::string& refId);
    bool HsEnabled(const std::string& room, const Value& h);
    bool ExEnabled(const std::string& room, const Value& e);
    const Value& RoomBands(const std::string& room);
    int64_t PctAt(const std::string& room, int64_t y);
    void Pointer(int64_t x, int64_t y, const std::string& button);
    void InventoryClick(const std::string& item);
    bool ApproachPoint(const std::string& target, Pt& out);
    std::string ApproachDir(const std::string& target);

    // rules (CoreRules)
    Value Val(const Value& v);
    std::string NormTarget(const std::string& t, const std::string& room) const;
    int OnMatches(const Value& on, const Value& ev, const std::string& ruleRoom) const;
    std::vector<Found> Collect(const Value& ev, const std::string& room);
    Value RunRules(const std::vector<Found>& found, bool firstOnly);
    Value Dispatch(const Value& ev);
    Value DispatchInteract(const Value& ev);

    // sequences (CoreExec)
    void StartSeq(const Value& actions);
    bool Released(const Block& b) const;
    void StepSeq();
    void BlockUntil(int64_t n, bool skip = false);
    std::string Qual(const std::string& ref);
    void Exec(const Value& a);
    void StepDialogue(Frame& f);
    void EndDialogue(const std::string& dlg);
    void Speak(const std::string& who, const std::string& key, const Value& args);
    void DoMove(const std::string& room, const std::string& marker, bool noexit);
    void RecomputeRegions();
    std::vector<std::string> RegionsAt(const std::string& cid);
    void Place(const Value& a);
    void Walk(const Value& a);
    int64_t Rng(int64_t n);
};

namespace TextParser {
ParseResult Parse(Core& core, const std::string& line);
std::string Message(const Core& core, const ParseResult& res);
}  // namespace TextParser

}  // namespace QuipQuest
