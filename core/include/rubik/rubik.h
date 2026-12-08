/*
 * Public C interface of the Rubik's cube core library.
 *
 * This header is the only surface shared with the platform apps: the Swift
 * package imports it on iOS, and a JNI layer would wrap the same declarations
 * on Android (TDD §5). Keep it plain C: fixed-width types, explicit lengths,
 * no C++ types, and no exceptions crossing the boundary.
 *
 * The API is versioned with Semantic Versioning, independently of the app
 * (docs/VERSIONING.md). Bump the constants below in the change that alters
 * the interface.
 */
#ifndef RUBIK_RUBIK_H
#define RUBIK_RUBIK_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define RUBIK_API_VERSION_MAJOR 0
#define RUBIK_API_VERSION_MINOR 1
#define RUBIK_API_VERSION_PATCH 0

/* API version of the linked library as MAJOR * 10000 + MINOR * 100 + PATCH. */
uint32_t rubik_api_version(void);

/* API version of the linked library as "MAJOR.MINOR.PATCH". Static storage; do not free. */
const char *rubik_api_version_string(void);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* RUBIK_RUBIK_H */
