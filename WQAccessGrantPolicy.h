//
//  WQAccessGrantPolicy.h
//  EXTERNAL IOS
//
//  Pure C decision table for the worse_query grant (task-43, iOS 26.7–27.2 /
//  27.3 beta 1). No Foundation / Objective-C headers: the exact matrix is
//  compiled and executed by tests/test_external_ios_worse_query_27.py with
//  clang-repl, so it can be checked without a device.
//
//  Ported from 3106 3.2.6/3.2.8:
//    * lstat is NOT a hard gate before a worse_query query. Tightened iOS 27
//      builds refuse stat() on a path that has no token yet; the old early
//      return meant the query never ran and every grant failed. 3106 logs the
//      lstat failure and continues to the swap+query; the token's own open
//      verification rejects a target that truly isn't there (-8).
//    * the query flags are walked through six candidates: the two values
//      used since iOS 26 first, then the same-family bit flips and 0, and
//      last 0x8100000000 (0x8000000000 | 0x100000000 "include path" +
//      extension type 3) — the class-7 + part 3 + empty partDomain flag set
//      documented for iOS 27.2 by Gester (sasobhabha/Gester, MIT,
//      docs/EXPLOIT.md §1; task-45). The first candidate that yields a token
//      which opens the target wins and is learned for the OS build. 27+
//      defaults to the standard flags (index 0); 26.x defaults to the
//      alternative flags (index 1), as before.
//    * hotd0g stays the fallback it was: only for a path whose stat was
//      refused (EPERM/EACCES), or when worse_query is unavailable.
//
//  GPL-3.0-or-later.
//

#ifndef WQ_ACCESS_GRANT_POLICY_H
#define WQ_ACCESS_GRANT_POLICY_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define WQ_GRANT_FLAG_CANDIDATE_COUNT 6

// Order matters: index 0 is the standard flag (default on iOS 27+) and index 1
// the alternative flag (default on iOS 26), matching 3106
// kWQFlagCandidates. The remaining candidates are the same-family bit flips
// and a 0 fallback for a build whose flag semantics changed; the last is the
// Gester iOS 27.2 class-7 flag set (include path + extension type 3).
static const uint64_t WQGrantFlagCandidates[WQ_GRANT_FLAG_CANDIDATE_COUNT] = {
    0x0000008000000000ULL,
    0x0000000800000000ULL,
    0x0000004000000000ULL,
    0x0000001000000000ULL,
    0x0000000000000000ULL,
    0x0000008100000000ULL,
};

// WQAccessRoute values (WQAccess.h); duplicated as plain ints so this header
// stays free of Objective-C.
enum {
    WQGrantRouteAuto = 0,
    WQGrantRoutePreferHotdog = 1,
    WQGrantRouteWorseQueryOnly = 2,
};

// The flag a build starts from when nothing was learned yet: 27+ standard (0),
// 26.x alternative (1) — exactly the old altFirst default.
static inline int wq_grant_default_flag_index(int os_major)
{
    return os_major < 27 ? 1 : 0;
}

// Start index: a learned index wins when valid; otherwise the version default.
static inline int wq_grant_start_flag_index(int learned, int os_major)
{
    if (learned >= 0 && learned < WQ_GRANT_FLAG_CANDIDATE_COUNT) return learned;
    return wq_grant_default_flag_index(os_major);
}

// Candidate walked at `offset` (0..count-1) from `start`.
static inline int wq_grant_flag_index_at(int start, int offset)
{
    int n = WQ_GRANT_FLAG_CANDIDATE_COUNT;
    int idx = (start + offset) % n;
    return idx < 0 ? idx + n : idx;
}

// Whether a failed lstat should still attempt a worse_query token. 3106 3.2.6:
// stat() can be refused on a not-yet-granted path on tightened iOS 27 builds,
// so any lstat failure must not stop the query. A missing target is caught by
// the post-token (lstat + open) verification in WQAccess.m instead.
static inline int wq_grant_should_try_worse_query(int worse_available)
{
    return worse_available ? 1 : 0;
}

// Whether the token's success must be proven by a fresh lstat after the query:
// when the path couldn't be stat'ed beforehand, open() alone would treat
// ENOENT (a missing target) as "not a sandbox denial". Requiring lstat makes a
// non-existent target fail the grant (-8), as 3106's WQTokenSatisfies does.
static inline int wq_grant_token_needs_stat_after_query(int have_stat)
{
    return have_stat ? 0 : 1;
}

typedef struct {
    int worse_available;   // wq_worse_query_available()
    int hotdog_supported;  // wq_hotdog_supports(path)
    int route;             // WQGrantRouteAuto / PreferHotdog / WorseQueryOnly
    int have_stat;         // lstat(path) succeeded
    int stat_refused;      // lstat failed with EPERM/EACCES (a sandbox refusal)
} WQGrantContext;

typedef struct {
    int try_hotdog_first;  // Prefer hotd0g (or only route): ask hotd0g before worse_query
    int try_worse_query;   // run the worse_query flag walk
    int try_hotdog_after;  // hotd0g as fallback after worse_query (or on hotd0g-only route)
} WQGrantPlan;

// The whole pre-query decision in one place (task-43). Matrix:
//   have_stat=1, worse avail, auto        -> query, hotd0g after
//   have_stat=1, worse avail, prefer hot  -> hotd0g first, query after
//   have_stat=1, worse avail, only        -> query only
//   have_stat=0 + stat_refused=1, worse avail:
//       auto/only                         -> query (lstat nonfatal!), hotd0g after only if hotd0g supported and not only-route
//       prefer hot + hotd0g supported     -> hotd0g first, query after
//   have_stat=0 + stat_refused=0 (missing), worse avail -> query (token verification rejects it)
//   have_stat=0, worse unavailable        -> hotd0g only for EPERM/EACCES; otherwise nothing
static inline WQGrantPlan wq_grant_plan(WQGrantContext ctx)
{
    WQGrantPlan plan = {0, 0, 0};
    int hotdog = ctx.hotdog_supported &&
                 (!ctx.worse_available || ctx.route != WQGrantRouteWorseQueryOnly);
    int refused = !ctx.have_stat && ctx.stat_refused;

    if (ctx.have_stat) {
        plan.try_hotdog_first = hotdog &&
            (ctx.route == WQGrantRoutePreferHotdog || !ctx.worse_available);
        plan.try_worse_query = wq_grant_should_try_worse_query(ctx.worse_available);
        plan.try_hotdog_after = hotdog && !plan.try_hotdog_first;
        return plan;
    }

    if (ctx.worse_available) {
        // 3106 3.2.6: lstat nonfatal for worse_query.
        plan.try_worse_query = 1;
        if (hotdog && refused && ctx.route == WQGrantRoutePreferHotdog) {
            plan.try_hotdog_first = 1;
        } else {
            // hotd0g is only tried for a denied path, never for a missing one.
            plan.try_hotdog_after = hotdog && refused;
        }
        return plan;
    }

    // worse_query unavailable: hotd0g is the only route and its old behavior
    // is unchanged — a refused path goes to hotd0g, a missing one does not.
    plan.try_hotdog_after = hotdog && refused;
    return plan;
}

#ifdef __cplusplus
}
#endif

#endif /* WQ_ACCESS_GRANT_POLICY_H */
