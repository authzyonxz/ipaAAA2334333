//
//  EXBadQueryProbePolicy.h
//  EXTERNAL IOS
//
//  Pure C decision table for the bad_query probe (task-40, iOS 26.0–26.6.1).
//
//  Background: bad_query(root, create=true) can return -4 ("container query
//  found a result but container_copy_sandbox_token returned NULL") for the
//  parent /var/mobile/Containers/Data/Application root on some iOS 26 builds.
//  3105/3106 do not treat that as fatal: ContainerStore still resolves the
//  game container via MHA-C2 (MCMActivateContainerPath) and/or the
//  bad_query_list (fsgetpath inode walk) fallback. The probe must therefore:
//
//    root grant >= 0                                    -> Active (root)
//    root grant < 0, MHA-C2 resolved the container      -> Active (MHA-C2)
//    root grant < 0, MHA failed, bad_query_list N > 0   -> Active (list)
//    everything failed (list NULL/0, MHA failed)        -> Failed (fallback)
//
//  Kept header-only and pure C (no Objective-C framework headers) so the exact
//  matrix can be compiled and executed by the simulated tests (clang/C)
//  without a device.
//  GPL-3.0-or-later.
//

#ifndef EX_BAD_QUERY_PROBE_POLICY_H
#define EX_BAD_QUERY_PROBE_POLICY_H

#include <stdint.h>

typedef enum {
    /// root grant handle >= 0: the 3105 root grant worked (today's path).
    EXBadQueryProbeOutcomeRootGrant = 0,
    /// root grant failed (e.g. -4) but MHA-C2 (MCMActivateContainerPath) resolved.
    EXBadQueryProbeOutcomeMHA = 1,
    /// root grant failed and MHA-C2 failed, but bad_query_list returned children.
    EXBadQueryProbeOutcomeList = 2,
    /// root grant, MHA-C2 and bad_query_list all failed -> fallback route.
    EXBadQueryProbeOutcomeFailed = 3,
} EXBadQueryProbeOutcome;

/// Decision table for +probe. `mha_available` is non-zero when
/// [EXMHA resolveGameContainerPath] returned a game-container path;
/// `list_entries` is the number of direct children returned by
/// bad_query_list(EXBadQueryAppDataRoot) (negative/NULL treated as 0).
static inline EXBadQueryProbeOutcome ex_bad_query_probe_outcome(int64_t root_handle,
                                                               int mha_available,
                                                               long list_entries)
{
    if (root_handle >= 0) return EXBadQueryProbeOutcomeRootGrant;
    if (mha_available) return EXBadQueryProbeOutcomeMHA;
    if (list_entries > 0) return EXBadQueryProbeOutcomeList;
    return EXBadQueryProbeOutcomeFailed;
}

#endif /* EX_BAD_QUERY_PROBE_POLICY_H */
