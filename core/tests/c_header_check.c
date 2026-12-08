/* Compiles the public header as strict C11, so it stays usable from C and from a JNI layer.
 * Built by CMake with -std=c11 -Wpedantic -Werror; never run. */
#include "rubik/rubik.h"

int rubik_c_header_check(void) {
    rubik_validation v;
    return (int)rubik_validate("", 0, &v) + (int)rubik_api_version();
}
