// QuipQuest core (C++17): integer-only walk geometry (runtime spec section 11 and appendix A4).
#pragma once
#include <array>
#include <cstdint>
#include <string>
#include <vector>

#include "QuipValue.h"

namespace QuipQuest {

using Pt = std::array<int64_t, 2>;
using Ring = std::vector<Pt>;

struct Area {
    Ring poly;
    std::vector<Ring> holes;
};

// A room's walk mesh: areas plus their edges, converted once from JSON.
struct Mesh {
    std::vector<Area> areas;
    std::vector<std::array<int64_t, 4>> edges;   // ax, ay, bx, by
    static Mesh From(const Value& walkable);
};

namespace Geo {

constexpr int64_t kCoordLimit = 720;

Ring ToRing(const Value& jsonPoly);
int64_t ISqrt(int64_t n);
int64_t FloorDiv(int64_t a, int64_t b);
int64_t RoundDiv(int64_t a, int64_t b);
int64_t Clamp(int64_t v, int64_t lo, int64_t hi);
int Classify(int64_t px, int64_t py, int64_t m, const Ring& poly);   // 0 outside, 1 boundary, 2 inside
bool InPolygon(int64_t x, int64_t y, const Value& jsonPoly);
bool WalkableAt(int64_t px, int64_t py, int64_t m, const Mesh& mesh);
bool SegmentValid(const Pt& p, const Pt& q, const Mesh& mesh);

struct PathResult {
    std::vector<Pt> path;
    bool blocked = false;
};
PathResult FindPath(const Mesh& mesh, const Pt& from, const Pt& to);
Pt Snap(const Mesh& mesh, const Pt& p);
int64_t ScalePct(const Value& bands, int64_t y);
int64_t Scaled(int64_t n, int64_t pct);
std::string DirOf(int64_t dx, int64_t dy, const std::string& old);

struct WalkStep {
    int64_t fx, fy;
    std::string dir;
};
std::vector<WalkStep> SimulateWalk(const std::vector<Pt>& path, int64_t speed, const Value& bands, const std::string& dir0);

}  // namespace Geo
}  // namespace QuipQuest
