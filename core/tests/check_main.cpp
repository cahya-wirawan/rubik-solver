#include "check.h"

#include <cstring>

// Usage: <test-binary> [substring]   runs cases whose name contains the substring.
int main(int argc, char **argv) {
    const char *filter = argc > 1 ? argv[1] : nullptr;
    int ran = 0;
    for (const auto &c : check::registry()) {
        if (filter && !std::strstr(c.name, filter)) continue;
        const int before = check::failures();
        c.fn();
        ++ran;
        std::cout << (check::failures() == before ? "  ok    " : "  FAIL  ") << c.name << "\n";
    }
    std::cout << ran << " cases, " << check::failures() << " failed checks\n";
    return check::failures() == 0 && ran > 0 ? 0 : 1;
}
