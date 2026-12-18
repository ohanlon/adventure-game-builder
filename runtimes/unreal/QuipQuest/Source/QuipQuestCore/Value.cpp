#include "QuipValue.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace QuipQuest {

static const Value kNull;
static const Value kEmptyArr = Value::Array();
static const Value kEmptyObj = Value::Object();

const Value* Value::find(const std::string& k) const {
    if (t != T::Obj) return nullptr;
    for (auto& kv : o) if (kv.first == k) return &kv.second;
    return nullptr;
}
Value* Value::find(const std::string& k) {
    if (t != T::Obj) return nullptr;
    for (auto& kv : o) if (kv.first == k) return &kv.second;
    return nullptr;
}
const Value& Value::operator[](const std::string& k) const {
    const Value* p = find(k);
    return p ? *p : kNull;
}
Value& Value::operator[](const std::string& k) {
    if (t == T::Null) t = T::Obj;
    if (Value* p = find(k)) return *p;
    o.emplace_back(k, Value());
    return o.back().second;
}
bool Value::erase(const std::string& k) {
    if (t != T::Obj) return false;
    for (size_t n = 0; n < o.size(); n++)
        if (o[n].first == k) { o.erase(o.begin() + n); return true; }
    return false;
}
std::string Value::str(const std::string& k, const std::string& def) const {
    const Value* p = find(k);
    return (p && p->t == T::Str) ? p->s : def;
}
int64_t Value::num(const std::string& k, int64_t def) const {
    const Value* p = find(k);
    return (p && p->t == T::Int) ? p->i : def;
}
bool Value::flag(const std::string& k, bool def) const {
    const Value* p = find(k);
    return (p && p->t == T::Bool) ? p->b : def;
}
const Value& Value::arr(const std::string& k) const {
    const Value* p = find(k);
    return (p && p->t == T::Arr) ? *p : kEmptyArr;
}
const Value& Value::obj(const std::string& k) const {
    const Value* p = find(k);
    return (p && p->t == T::Obj) ? *p : kEmptyObj;
}
bool Value::contains(const Value& v) const {
    for (auto& e : a) if (e == v) return true;
    return false;
}
bool Value::operator==(const Value& r) const {
    if (t != r.t) return false;
    switch (t) {
        case T::Null: return true;
        case T::Bool: return b == r.b;
        case T::Int: return i == r.i;
        case T::Str: return s == r.s;
        case T::Arr: return a == r.a;
        case T::Obj: return o == r.o;
    }
    return false;
}

namespace Json {

namespace {
struct Reader {
    const std::string& t;
    size_t pos = 0;
    std::string err;
    explicit Reader(const std::string& text) : t(text) {}

    bool fail(const char* m) {
        if (err.empty()) err = std::string(m) + " at " + std::to_string(pos);
        return false;
    }
    void ws() {
        while (pos < t.size() && (t[pos] == ' ' || t[pos] == '\n' || t[pos] == '\r' || t[pos] == '\t')) pos++;
    }
    bool lit(const char* w, size_t n) {
        if (t.compare(pos, n, w) != 0) return fail("bad literal");
        pos += n;
        return true;
    }
    static void utf8(std::string& out, uint32_t c) {
        if (c < 0x80) out += (char)c;
        else if (c < 0x800) { out += (char)(0xC0 | (c >> 6)); out += (char)(0x80 | (c & 0x3F)); }
        else if (c < 0x10000) { out += (char)(0xE0 | (c >> 12)); out += (char)(0x80 | ((c >> 6) & 0x3F)); out += (char)(0x80 | (c & 0x3F)); }
        else { out += (char)(0xF0 | (c >> 18)); out += (char)(0x80 | ((c >> 12) & 0x3F)); out += (char)(0x80 | ((c >> 6) & 0x3F)); out += (char)(0x80 | (c & 0x3F)); }
    }
    bool hex4(uint32_t& v) {
        if (pos + 4 > t.size()) return fail("bad \\u escape");
        v = (uint32_t)std::strtoul(t.substr(pos, 4).c_str(), nullptr, 16);
        pos += 4;
        return true;
    }
    bool string(std::string& out) {
        pos++;
        while (true) {
            if (pos >= t.size()) return fail("unterminated string");
            char c = t[pos++];
            if (c == '"') return true;
            if (c != '\\') { out += c; continue; }
            if (pos >= t.size()) return fail("bad escape");
            char e = t[pos++];
            switch (e) {
                case '"': out += '"'; break;
                case '\\': out += '\\'; break;
                case '/': out += '/'; break;
                case 'b': out += '\b'; break;
                case 'f': out += '\f'; break;
                case 'n': out += '\n'; break;
                case 'r': out += '\r'; break;
                case 't': out += '\t'; break;
                case 'u': {
                    uint32_t v;
                    if (!hex4(v)) return false;
                    if (v >= 0xD800 && v < 0xDC00 && pos + 1 < t.size() && t[pos] == '\\' && t[pos + 1] == 'u') {
                        pos += 2;
                        uint32_t lo;
                        if (!hex4(lo)) return false;
                        v = 0x10000 + ((v - 0xD800) << 10) + (lo - 0xDC00);
                    }
                    utf8(out, v);
                    break;
                }
                default: return fail("bad escape");
            }
        }
    }
    bool number(Value& out) {
        size_t s = pos;
        while (pos < t.size() && std::string("+-0123456789.eE").find(t[pos]) != std::string::npos) pos++;
        std::string n = t.substr(s, pos - s);
        if (n.empty()) return fail("unexpected character");
        if (n.find_first_of(".eE") == std::string::npos) {
            out = Value((int64_t)std::strtoll(n.c_str(), nullptr, 10));
            return true;
        }
        double d = std::strtod(n.c_str(), nullptr);
        if (d == std::floor(d) && std::fabs(d) < 9e15) { out = Value((int64_t)d); return true; }
        return fail("non-integer number in game data");
    }
    bool value(Value& out) {
        if (pos >= t.size()) return fail("unexpected end");
        char c = t[pos];
        if (c == '{') {
            out = Value::Object();
            pos++; ws();
            if (pos < t.size() && t[pos] == '}') { pos++; return true; }
            while (true) {
                ws();
                if (pos >= t.size() || t[pos] != '"') return fail("expected key");
                std::string k;
                if (!string(k)) return false;
                ws();
                if (pos >= t.size() || t[pos] != ':') return fail("expected ':'");
                pos++; ws();
                Value v;
                if (!value(v)) return false;
                // later duplicate keys replace earlier ones, as in other JSON readers
                out[k] = std::move(v);
                ws();
                if (pos < t.size() && t[pos] == ',') { pos++; continue; }
                if (pos < t.size() && t[pos] == '}') { pos++; return true; }
                return fail("expected ',' or '}'");
            }
        }
        if (c == '[') {
            out = Value::Array();
            pos++; ws();
            if (pos < t.size() && t[pos] == ']') { pos++; return true; }
            while (true) {
                ws();
                Value v;
                if (!value(v)) return false;
                out.a.push_back(std::move(v));
                ws();
                if (pos < t.size() && t[pos] == ',') { pos++; continue; }
                if (pos < t.size() && t[pos] == ']') { pos++; return true; }
                return fail("expected ',' or ']'");
            }
        }
        if (c == '"') { std::string s; if (!string(s)) return false; out = Value(s); return true; }
        if (c == 't') { if (!lit("true", 4)) return false; out = Value(true); return true; }
        if (c == 'f') { if (!lit("false", 5)) return false; out = Value(false); return true; }
        if (c == 'n') { if (!lit("null", 4)) return false; out = Value(); return true; }
        return number(out);
    }
};
}  // namespace

bool Parse(const std::string& text, Value& out, std::string& err) {
    Reader r(text);
    if (text.size() >= 3 && (unsigned char)text[0] == 0xEF && (unsigned char)text[1] == 0xBB && (unsigned char)text[2] == 0xBF) r.pos = 3;
    r.ws();
    if (!r.value(out)) { err = r.err; return false; }
    r.ws();
    if (r.pos != text.size()) { err = "trailing characters at " + std::to_string(r.pos); return false; }
    return true;
}

static void esc(std::string& out, const std::string& s) {
    out += '"';
    for (unsigned char c : s) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 32) { char buf[8]; std::snprintf(buf, sizeof buf, "\\u%04x", c); out += buf; }
                else out += (char)c;
        }
    }
    out += '"';
}

static void canonTo(std::string& out, const Value& v) {
    switch (v.t) {
        case Value::T::Null: out += "null"; return;
        case Value::T::Bool: out += v.b ? "true" : "false"; return;
        case Value::T::Int: out += std::to_string(v.i); return;
        case Value::T::Str: esc(out, v.s); return;
        case Value::T::Arr: {
            out += '[';
            for (size_t n = 0; n < v.a.size(); n++) { if (n) out += ','; canonTo(out, v.a[n]); }
            out += ']';
            return;
        }
        case Value::T::Obj: {
            std::vector<const std::pair<std::string, Value>*> kv;
            for (auto& e : v.o) kv.push_back(&e);
            std::sort(kv.begin(), kv.end(), [](auto* x, auto* y) { return x->first < y->first; });  // byte order == code point order for UTF-8
            out += '{';
            for (size_t n = 0; n < kv.size(); n++) {
                if (n) out += ',';
                esc(out, kv[n]->first);
                out += ':';
                canonTo(out, kv[n]->second);
            }
            out += '}';
            return;
        }
    }
}

std::string Canon(const Value& v) {
    std::string out;
    canonTo(out, v);
    return out;
}

// ------------------------------------------------------------------ SHA-256
namespace {
const uint32_t K[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be,
    0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa,
    0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85,
    0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f,
    0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
inline uint32_t rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }
}  // namespace

std::string Sha256Hex(const std::string& msg) {
    uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    std::string m = msg;
    uint64_t bits = (uint64_t)msg.size() * 8;
    m += '\x80';
    while (m.size() % 64 != 56) m += (char)0;
    for (int n = 7; n >= 0; n--) m += (char)((bits >> (n * 8)) & 0xFF);
    for (size_t off = 0; off < m.size(); off += 64) {
        uint32_t w[64];
        for (int n = 0; n < 16; n++)
            w[n] = ((uint32_t)(unsigned char)m[off + n * 4] << 24) | ((uint32_t)(unsigned char)m[off + n * 4 + 1] << 16) |
                   ((uint32_t)(unsigned char)m[off + n * 4 + 2] << 8) | (uint32_t)(unsigned char)m[off + n * 4 + 3];
        for (int n = 16; n < 64; n++) {
            uint32_t s0 = rotr(w[n - 15], 7) ^ rotr(w[n - 15], 18) ^ (w[n - 15] >> 3);
            uint32_t s1 = rotr(w[n - 2], 17) ^ rotr(w[n - 2], 19) ^ (w[n - 2] >> 10);
            w[n] = w[n - 16] + s0 + w[n - 7] + s1;
        }
        uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
        for (int n = 0; n < 64; n++) {
            uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
            uint32_t ch = (e & f) ^ (~e & g);
            uint32_t t1 = hh + S1 + ch + K[n] + w[n];
            uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
            uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + mj;
            hh = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
        }
        h[0] += a; h[1] += b; h[2] += c; h[3] += d; h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
    }
    char buf[65];
    for (int n = 0; n < 8; n++) std::snprintf(buf + n * 8, 9, "%08x", h[n]);
    return std::string(buf, 64);
}

size_t CodePoints(const std::string& s) {
    size_t n = 0;
    for (unsigned char c : s) if ((c & 0xC0) != 0x80) n++;
    return n;
}

std::string SubCp(const std::string& s, size_t start, size_t count) {
    std::string out;
    size_t idx = 0;
    for (size_t p = 0; p < s.size();) {
        size_t w = 1;
        unsigned char c = (unsigned char)s[p];
        if (c >= 0xF0) w = 4; else if (c >= 0xE0) w = 3; else if (c >= 0xC0) w = 2;
        if (idx >= start && (count == std::string::npos || idx - start < count)) out.append(s, p, w);
        p += w;
        idx++;
    }
    return out;
}

std::string Slice(const std::string& s, char sep, int n) {
    size_t start = 0;
    for (int k = 0; k < n; k++) {
        size_t p = s.find(sep, start);
        if (p == std::string::npos) return "";
        start = p + 1;
    }
    size_t e = s.find(sep, start);
    return s.substr(start, e == std::string::npos ? std::string::npos : e - start);
}

}  // namespace Json
}  // namespace QuipQuest
