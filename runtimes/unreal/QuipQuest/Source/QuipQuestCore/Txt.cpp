#include "QuipTxt.h"

#include <algorithm>

namespace QuipQuest {
namespace Txt {

std::string Interpolate(const std::string& s, const Value& vars) {
    std::string o;
    size_t i = 0, n = s.size();
    while (i < n) {
        char c = s[i];
        if (c == '{') {
            if (i + 1 < n && s[i + 1] == '{') { o += '{'; i += 2; continue; }
            size_t j = s.find('}', i);
            if (j != std::string::npos) {
                std::string name = s.substr(i + 1, j - i - 1);
                if (const Value* v = vars.find(name)) {
                    if (v->isBool()) o += v->b ? "true" : "false";
                    else if (v->isInt()) o += std::to_string(v->i);
                    else o += v->s;
                    i = j + 1;
                    continue;
                }
            }
        } else if (c == '}' && i + 1 < n && s[i + 1] == '}') {
            o += '}';
            i += 2;
            continue;
        }
        o += c;
        i++;
    }
    return o;
}

std::vector<std::string> Wrap(const std::string& text, int64_t maxWidth) {
    size_t maxChars = (size_t)std::max<int64_t>(1, maxWidth / kAdvance);
    std::vector<std::string> lines;
    size_t p = 0;
    while (true) {
        size_t e = text.find('\n', p);
        std::string para = text.substr(p, e == std::string::npos ? std::string::npos : e - p);
        std::string cur;
        size_t q = 0;
        while (q <= para.size()) {
            size_t sp = para.find(' ', q);
            std::string word = para.substr(q, sp == std::string::npos ? std::string::npos : sp - q);
            q = sp == std::string::npos ? para.size() + 1 : sp + 1;
            if (word.empty()) continue;
            std::string w = word;
            while (Json::CodePoints(w) > maxChars) {
                if (!cur.empty()) { lines.push_back(cur); cur.clear(); }
                lines.push_back(Json::SubCp(w, 0, maxChars));
                w = Json::SubCp(w, maxChars);
            }
            if (cur.empty()) cur = w;
            else if (Json::CodePoints(cur) + 1 + Json::CodePoints(w) <= maxChars) cur += " " + w;
            else { lines.push_back(cur); cur = w; }
        }
        lines.push_back(cur);
        if (e == std::string::npos) break;
        p = e + 1;
    }
    return lines;
}

std::pair<int64_t, int64_t> BoxSize(const std::vector<std::string>& lines) {
    int64_t w = 0;
    for (auto& l : lines) w = std::max<int64_t>(w, (int64_t)Json::CodePoints(l) * kAdvance);
    return {w, (int64_t)lines.size() * kLineH};
}

}  // namespace Txt
}  // namespace QuipQuest
