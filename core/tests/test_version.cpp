#include <string>

#include "check.h"
#include "rubik/rubik.h"

TEST_CASE("api version number matches the header constants") {
    CHECK_EQ(rubik_api_version(),
             RUBIK_API_VERSION_MAJOR * 10000u + RUBIK_API_VERSION_MINOR * 100u + RUBIK_API_VERSION_PATCH);
}

TEST_CASE("api version string matches the number") {
    const std::string expected = std::to_string(RUBIK_API_VERSION_MAJOR) + "." +
                                 std::to_string(RUBIK_API_VERSION_MINOR) + "." +
                                 std::to_string(RUBIK_API_VERSION_PATCH);
    CHECK_EQ(std::string(rubik_api_version_string()), expected);
}
