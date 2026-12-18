// The conformance suite runner for the C++ core: same contract as tests/run_conformance.gd, tests/run_parser.gd and
// the C# ConformanceSuite. Uses std::filesystem, so it is built by the stand-alone runner and NOT by the Unreal module.
#pragma once
#include <functional>
#include <string>

namespace QuipQuest {
// Returns the number of failures.
int RunConformance(const std::string& repoRoot, const std::string& only, bool update, const std::function<void(const std::string&)>& log);
}  // namespace QuipQuest
