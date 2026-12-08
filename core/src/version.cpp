#include "rubik/rubik.h"

#define RUBIK_STR_(x) #x
#define RUBIK_STR(x) RUBIK_STR_(x)

extern "C" uint32_t rubik_api_version(void) {
    return RUBIK_API_VERSION_MAJOR * 10000u + RUBIK_API_VERSION_MINOR * 100u + RUBIK_API_VERSION_PATCH;
}

extern "C" const char *rubik_api_version_string(void) {
    return RUBIK_STR(RUBIK_API_VERSION_MAJOR) "." RUBIK_STR(RUBIK_API_VERSION_MINOR) "." RUBIK_STR(
        RUBIK_API_VERSION_PATCH);
}
