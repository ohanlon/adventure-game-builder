// Stand-alone host for the C++ core's conformance suite:
//   conformance.exe [--root <repo>] [--case <name>] [--update]
#include <iostream>

#include "Conformance.h"

int main(int argc, char** argv) {
    std::string root = ".", only;
    bool update = false;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--root" && i + 1 < argc) root = argv[++i];
        else if (a == "--case" && i + 1 < argc) only = argv[++i];
        else if (a == "--update") update = true;
    }
    int failed = QuipQuest::RunConformance(root, only, update, [](const std::string& s) { std::cout << s << "\n"; });
    return failed > 0 ? 1 : 0;
}
