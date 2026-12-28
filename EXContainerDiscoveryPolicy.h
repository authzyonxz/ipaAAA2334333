//
//  EXContainerDiscoveryPolicy.h
//  EXTERNAL IOS
//
//  Pure C helpers for the task-43 (iOS 26.7–27.2 / 27.3 beta 1 worse_query)
//  container discovery. Kept free of Foundation so the matrix is executed by
//  tests/test_external_ios_worse_query_27.py with clang-repl.
//
//  Why this exists: on iOS 27 the app declines the full inode scan
//  (wq_set_full_scan_ui(EXWQFullScanDecline)), so the LaunchServices store is
//  never discovered, the LS API refuses (-54) and a grant on the app-data
//  parent is refused on some builds. The ContainerManager index maps the
//  bundle id to its container path directly (3106
//  worse_query_identifier_paths → ContainerStore.resolveAppContainerPath);
//  its values are only trusted for app-data container paths.
//
//  GPL-3.0-or-later.
//

#ifndef EX_CONTAINER_DISCOVERY_POLICY_H
#define EX_CONTAINER_DISCOVERY_POLICY_H

#include <stddef.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

// YES only for /private/var/mobile/Containers/Data/Application/<UUID> (the
// canonical /var/... form is accepted too). A value from the container-manager
// identifier map is only used when it has exactly this shape — never a bundle,
// app-group, daemon or nested path.
static inline int ex_is_application_container_path(const char *path)
{
    if (!path || !path[0]) return 0;
    static const char kPrivatePrefix[] = "/private/var/mobile/Containers/Data/Application/";
    const char *tail = NULL;
    if (strncmp(path, kPrivatePrefix, sizeof(kPrivatePrefix) - 1) == 0) {
        tail = path + sizeof(kPrivatePrefix) - 1;
    } else if (strncmp(path, kPrivatePrefix + 8, sizeof(kPrivatePrefix) - 1 - 8) == 0) {
        // "/private" is 8 bytes; the /var/... form of the same path.
        tail = path + sizeof(kPrivatePrefix) - 1 - 8;
    } else {
        return 0;
    }
    size_t length = strlen(tail);
    if (length < 8 || length > 128) return 0;   // a UUID is 36; "." / ".." are rejected
    if (strchr(tail, '/') != NULL) return 0;    // no nested paths, no trailing slash
    if (strcmp(tail, ".") == 0 || strcmp(tail, "..") == 0) return 0;
    return 1;
}

// Source order proven by the iOS 27 failure: the ContainerManager index comes
// first; LaunchServices and a listing of the app-data parent are fallbacks
// (and on iOS 27 both are empty/unavailable in this app).
typedef enum {
    EXDiscoverySourceNone = 0,
    EXDiscoverySourceIndex = 1,
    EXDiscoverySourceLaunchServices = 2,
    EXDiscoverySourceAppDataList = 3,
} EXDiscoverySource;

static inline EXDiscoverySource ex_discovery_source_order(int index_valid_candidates,
                                                          int ls_container_count,
                                                          int list_names_count)
{
    if (index_valid_candidates > 0) return EXDiscoverySourceIndex;
    if (ls_container_count > 0) return EXDiscoverySourceLaunchServices;
    if (list_names_count > 0) return EXDiscoverySourceAppDataList;
    return EXDiscoverySourceNone;
}

#ifdef __cplusplus
}
#endif

#endif /* EX_CONTAINER_DISCOVERY_POLICY_H */
