// Minimal test harness: no third-party dependency, works offline and under sanitizers.
//
//   TEST_CASE(name) { CHECK(expr); CHECK_EQ(actual, expected); }
//
// Each test executable links check_main.cpp, which runs every registered case and
// returns non-zero if any check failed. CTest runs the executables.
#pragma once

#include <functional>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

namespace check {

struct Case {
    const char *name;
    std::function<void()> fn;
};

inline std::vector<Case> &registry() {
    static std::vector<Case> cases;
    return cases;
}

inline int &failures() {
    static int count = 0;
    return count;
}

struct Registrar {
    Registrar(const char *name, std::function<void()> fn) { registry().push_back({name, std::move(fn)}); }
};

inline void fail(const char *file, int line, const std::string &message) {
    ++failures();
    std::cerr << file << ":" << line << ": FAILED: " << message << "\n";
}

}  // namespace check

#define CHECK_CONCAT_(a, b) a##b
#define CHECK_CONCAT(a, b) CHECK_CONCAT_(a, b)

#define TEST_CASE(name)                                                                       \
    static void CHECK_CONCAT(check_case_, __LINE__)();                                        \
    static const check::Registrar CHECK_CONCAT(check_reg_, __LINE__)(name,                    \
                                                                     CHECK_CONCAT(check_case_, __LINE__)); \
    static void CHECK_CONCAT(check_case_, __LINE__)()

#define CHECK(expr)                                         \
    do {                                                    \
        if (!(expr)) check::fail(__FILE__, __LINE__, #expr); \
    } while (0)

#define CHECK_EQ(actual, expected)                                                               \
    do {                                                                                         \
        const auto &check_a_ = (actual);                                                         \
        const auto &check_e_ = (expected);                                                       \
        if (!(check_a_ == check_e_)) {                                                           \
            std::ostringstream check_os_;                                                        \
            check_os_ << #actual << " == " << #expected << "\n    actual:   " << check_a_        \
                      << "\n    expected: " << check_e_;                                         \
            check::fail(__FILE__, __LINE__, check_os_.str());                                    \
        }                                                                                        \
    } while (0)

