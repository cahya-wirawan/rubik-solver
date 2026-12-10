// Integrity of the solver tables (TDD §7.3 "Tables", S1-06, D-011). Project code.
//
// The tables are generated in memory on first use (about 20 ms on an A16), so there is no
// table asset to ship, download, or memory-map. Every build is still verified before use:
// the table format version and generator identifier say what the build should produce, the
// bounds check the coordinate ranges, and the checksum pins every value. A build that fails
// verification is discarded and reported as tables_unavailable; the repair path is to build
// again (TDD §7.3: on-device regeneration).
#pragma once

#include <cstdint>

#include "solver_min2phase.h"

namespace rubik::min2phase {

// Bump the format version whenever the table layout or contents change, together with the
// generator identifier and the expected checksum.
constexpr int kTableFormatVersion = 1;
constexpr const char *kTableGenerator = "min2phase_rust@56ce7d4f/cpp-port-1";
extern const uint64_t kExpectedTableChecksum;

// FNV-1a 64 over every table value in declaration order, element by element in
// little-endian byte order, so it is independent of padding, endianness, and compiler.
uint64_t table_checksum(const Tables &tables);

// Coordinate bounds that must hold for any correct build.
bool table_bounds_ok(const Tables &tables);

// Bounds and checksum.
bool verify_tables(const Tables &tables);

}  // namespace rubik::min2phase
