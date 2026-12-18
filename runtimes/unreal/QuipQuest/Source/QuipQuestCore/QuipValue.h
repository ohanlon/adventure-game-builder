// QuipQuest core (C++17): JSON values, parsing and canonical text (runtime spec sections 2 and 4).
// No Unreal types, no exceptions, no floats. Plain standard C++ so the same files build as an Unreal module
// and as a stand-alone program (the conformance runner).
#pragma once
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace QuipQuest {

class Value {
public:
    enum class T : uint8_t { Null, Bool, Int, Str, Arr, Obj };

    T t = T::Null;
    bool b = false;
    int64_t i = 0;
    std::string s;
    std::vector<Value> a;
    std::vector<std::pair<std::string, Value>> o;   // insertion ordered

    Value() {}
    Value(bool v) : t(T::Bool), b(v) {}
    Value(int v) : t(T::Int), i(v) {}
    Value(int64_t v) : t(T::Int), i(v) {}
    Value(const char* v) : t(T::Str), s(v) {}
    Value(const std::string& v) : t(T::Str), s(v) {}
    static Value Array() { Value v; v.t = T::Arr; return v; }
    static Value Object() { Value v; v.t = T::Obj; return v; }
    static Value Pt(int64_t x, int64_t y) { Value v = Array(); v.a.emplace_back(x); v.a.emplace_back(y); return v; }

    bool isNull() const { return t == T::Null; }
    bool isObj() const { return t == T::Obj; }
    bool isArr() const { return t == T::Arr; }
    bool isStr() const { return t == T::Str; }
    bool isInt() const { return t == T::Int; }
    bool isBool() const { return t == T::Bool; }

    // objects
    const Value* find(const std::string& k) const;
    Value* find(const std::string& k);
    bool has(const std::string& k) const { return find(k) != nullptr; }
    const Value& operator[](const std::string& k) const;   // missing key -> shared null value
    Value& operator[](const std::string& k);                // inserts when missing
    bool erase(const std::string& k);
    std::string str(const std::string& k, const std::string& def = "") const;
    int64_t num(const std::string& k, int64_t def = 0) const;
    bool flag(const std::string& k, bool def = false) const;
    const Value& arr(const std::string& k) const;           // missing -> empty array
    const Value& obj(const std::string& k) const;           // missing -> empty object

    // arrays
    size_t size() const { return t == T::Arr ? a.size() : (t == T::Obj ? o.size() : 0); }
    const Value& operator[](size_t n) const { return a[n]; }
    Value& operator[](size_t n) { return a[n]; }
    void push(Value v) { a.push_back(std::move(v)); }
    bool contains(const Value& v) const;                    // array membership by equality

    // points: [x, y]
    int64_t X() const { return a[0].i; }
    int64_t Y() const { return a[1].i; }

    bool operator==(const Value& r) const;
    bool operator!=(const Value& r) const { return !(*this == r); }
};

namespace Json {
// Parses JSON text. Integral numbers become Int; a non-integral number is an error. Returns false on failure.
bool Parse(const std::string& text, Value& out, std::string& err);
// Canonical text: keys sorted by code point, no whitespace, integers only.
std::string Canon(const Value& v);
std::string Sha256Hex(const std::string& s);
size_t CodePoints(const std::string& utf8);
std::string SubCp(const std::string& utf8, size_t start, size_t count = std::string::npos);
std::string Slice(const std::string& s, char sep, int n);   // GDScript get_slice
}  // namespace Json

}  // namespace QuipQuest
