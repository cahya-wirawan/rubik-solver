/* Compiles the public header as strict C11, so it stays usable from C and from a JNI layer.
 * Built by CMake with -std=c11 -Wpedantic -Werror; never run. */
#include "rubik/rubik.h"

int rubik_c_header_check(void) {
    rubik_validation v;
    rubik_solve_request request = {0};
    rubik_solve_result result;
    rubik_cancel_token *token = rubik_cancel_token_create();
    char facelets[RUBIK_FACELET_COUNT];
    int32_t ready = 0;
    request.cancel = token;
    rubik_cancel_token_cancel(token);
    rubik_cancel_token_destroy(token);
    return (int)rubik_validate("", 0, &v) + (int)rubik_api_version() + (int)rubik_solve(&request, &result) +
           (int)rubik_apply_moves("", 0, NULL, 0, facelets) + (int)rubik_prepare_solver(0, &ready);
}
