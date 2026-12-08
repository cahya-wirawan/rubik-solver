// Temporary: proves a failing test blocks the merge (S0-02). Removed before merging.
#include "check.h"

TEST_CASE("deliberately failing canary") { CHECK_EQ(1 + 1, 3); }
