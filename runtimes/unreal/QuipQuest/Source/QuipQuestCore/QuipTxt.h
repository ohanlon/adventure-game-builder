// QuipQuest core (C++17): text interpolation and layout (runtime spec section 10) with the built-in metric font.
#pragma once
#include <string>
#include <vector>

#include "QuipValue.h"

namespace QuipQuest {
namespace Txt {

constexpr int64_t kAdvance = 6;
constexpr int64_t kLineH = 9;

// {var} interpolation; {{ and }} are literal braces; unknown names stay literal.
std::string Interpolate(const std::string& s, const Value& vars);
// Greedy wrap (spec 10.2); lengths are in code points.
std::vector<std::string> Wrap(const std::string& text, int64_t maxWidth);
std::pair<int64_t, int64_t> BoxSize(const std::vector<std::string>& lines);

}  // namespace Txt
}  // namespace QuipQuest
