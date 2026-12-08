// Command-line front end to the core library. Each core operation gets a subcommand
// here before it is wired into the app (Implementation Plan §4.1: core first, on the desktop).
#include <cstdio>
#include <cstring>

#include "rubik/rubik.h"

static int usage() {
    std::fprintf(stderr,
                 "usage: rubik <command>\n"
                 "\n"
                 "commands:\n"
                 "  version    print the core API version\n");
    return 2;
}

int main(int argc, char **argv) {
    if (argc < 2) return usage();
    if (std::strcmp(argv[1], "version") == 0) {
        std::printf("%s\n", rubik_api_version_string());
        return 0;
    }
    return usage();
}
