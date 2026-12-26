/*
 * EXKernelPolicyTests.c
 * EXTERNAL IOS — pure C policy harness for the kernel and bad_query routes.
 *
 * Compile/run (no Foundation/UIKit needed):
 *   clang -std=c11 -Wall -Wextra -Werror -I kexploit -I exploit \
 *       tests/EXKernelPolicyTests.c -o /tmp/ex_kernel_policy_tests && \
 *       /tmp/ex_kernel_policy_tests
 *
 * Matrices follow 3106 3.2.8 ExploitSupportPolicy (kernel) and 3105 /
 * 3105-recente SandboxAccess (bad_query).
 */

#include <stdio.h>
#include <stdbool.h>

#include "EXKernelPolicy.h"
#include "EXBadQueryPolicy.h"

static int g_failures;
static int g_checks;

static void check(bool condition, const char *what)
{
    g_checks++;
    if (!condition) {
        g_failures++;
        fprintf(stderr, "FAIL: %s\n", what);
    }
}

static void expect_kernel(int major, int minor, int patch, bool isA10, bool expected, const char *label)
{
    bool got = ex_kernel_policy_supported(major, minor, patch, isA10);
    if (got != expected) {
        fprintf(stderr, "FAIL: kernel %s (%d.%d.%d A10=%d) got=%d expected=%d\n",
                label, major, minor, patch, isA10 ? 1 : 0, got ? 1 : 0, expected ? 1 : 0);
    }
    g_checks++;
    if (got != expected) g_failures++;
}

static void expect_bad_query(int major, int minor, int patch, bool expected, const char *label)
{
    bool got = ex_bad_query_policy_supported(major, minor, patch);
    if (got != expected) {
        fprintf(stderr, "FAIL: bad_query %s (%d.%d.%d) got=%d expected=%d\n",
                label, major, minor, patch, got ? 1 : 0, expected ? 1 : 0);
    }
    g_checks++;
    if (got != expected) g_failures++;
}

int main(void)
{
    /* --- Kernel: iOS 17.0–17.7.x, non-A10 ------------------------------- */
    expect_kernel(17, 0, 0, false, true, "17.0");
    expect_kernel(17, 1, 0, false, true, "17.1");
    expect_kernel(17, 2, 1, false, true, "17.2.1");
    expect_kernel(17, 5, 1, false, true, "17.5.1");
    expect_kernel(17, 7, 0, false, true, "17.7");
    expect_kernel(17, 7, 9, false, true, "17.7.x (any patch)");
    expect_kernel(17, 8, 0, false, false, "17.8 outside");

    /* A10 Fusion + iOS 17 is refused (hangs the chain and reboots the phone). */
    expect_kernel(17, 0, 0, true, false, "A10 + 17.0 refused");
    expect_kernel(17, 5, 1, true, false, "A10 + 17.5.1 refused");
    expect_kernel(17, 7, 9, true, false, "A10 + 17.7.x refused");

    /* --- Kernel: iOS 18.0–18.7.1 --------------------------------------- */
    expect_kernel(18, 0, 0, false, true, "18.0");
    expect_kernel(18, 0, 0, true, true, "18.0 A10 allowed by the 3106 matrix");
    expect_kernel(18, 1, 0, false, true, "18.1");
    expect_kernel(18, 2, 0, false, true, "18.2");
    expect_kernel(18, 2, 1, false, true, "18.2.1 (the user's iPhone)");
    expect_kernel(18, 3, 0, false, true, "18.3");
    expect_kernel(18, 4, 0, false, true, "18.4");
    expect_kernel(18, 5, 0, false, true, "18.5");
    expect_kernel(18, 6, 0, false, true, "18.6");
    expect_kernel(18, 6, 2, false, true, "18.6.2");
    expect_kernel(18, 7, 0, false, true, "18.7");
    expect_kernel(18, 7, 1, false, true, "18.7.1");

    /* Apple closed the window in 18.7.2 (CVE-2025-43510 / CVE-2025-43520). */
    expect_kernel(18, 7, 2, false, false, "18.7.2 refused");
    expect_kernel(18, 7, 5, false, false, "18.7.5 refused");
    expect_kernel(18, 7, 12, false, false, "18.7.12 refused");
    expect_kernel(18, 8, 0, false, false, "18.8 refused");

    /* --- Kernel: everything else stays on the old routes ---------------- */
    expect_kernel(15, 8, 0, false, false, "15.8 hotd0g");
    expect_kernel(16, 7, 0, false, false, "16.7 hotd0g");
    expect_kernel(19, 0, 0, false, false, "19.0 unsupported");
    expect_kernel(26, 0, 0, false, false, "26.0 bad_query (not kernel)");
    expect_kernel(26, 6, 1, false, false, "26.6.1 bad_query (not kernel)");
    expect_kernel(26, 7, 0, false, false, "26.7 worse_query (not kernel)");
    expect_kernel(27, 0, 0, false, false, "27.0 worse_query (not kernel)");
    expect_kernel(27, 3, 0, false, false, "27.3 beta1 worse_query (not kernel)");
    expect_kernel(-1, 0, 0, false, false, "negative major");
    expect_kernel(18, -1, 0, false, false, "negative minor");
    expect_kernel(18, 0, -1, false, false, "negative patch");

    /* --- Reason codes (specific, so the UI can explain the refusal) ----- */
    check(ex_kernel_policy_reason(18, 2, 1, false, false) == EXKernelPolicyReasonNone, "18.2.1 -> None");
    check(ex_kernel_policy_reason(18, 7, 1, false, false) == EXKernelPolicyReasonNone, "18.7.1 -> None");
    check(ex_kernel_policy_reason(17, 5, 1, true, false) == EXKernelPolicyReasonA10iOS17, "A10+17 -> A10iOS17");
    check(ex_kernel_policy_reason(18, 7, 2, false, false) == EXKernelPolicyReasonIOS18Patched, "18.7.2 -> IOS18Patched");
    check(ex_kernel_policy_reason(26, 0, 0, false, false) == EXKernelPolicyReasonOutsideRange, "26.0 -> OutsideRange");
    check(ex_kernel_policy_reason(15, 8, 0, false, false) == EXKernelPolicyReasonOutsideRange, "15.8 -> OutsideRange");
    check(ex_kernel_policy_reason(18, 2, 1, false, true) == EXKernelPolicyReasonSimulator, "simulator -> Simulator");
    check(ex_kernel_policy_reason(-2, 0, 0, false, false) == EXKernelPolicyReasonInvalidVersion, "invalid -> InvalidVersion");
    check(ex_kernel_policy_is_ios18_patched(18, 7, 2) == true, "patched 18.7.2");
    check(ex_kernel_policy_is_ios18_patched(18, 8, 0) == true, "patched 18.8");
    check(ex_kernel_policy_is_ios18_patched(18, 7, 1) == false, "18.7.1 not patched");
    check(ex_kernel_policy_is_ios18_patched(26, 0, 0) == false, "26.0 not the 18 patch predicate");

    /* --- bad_query: iOS 26.0–26.6.1 (3105), 26.6.2+/26.7+ stay worse_query - */
    expect_bad_query(26, 0, 0, true, "26.0");
    expect_bad_query(26, 0, 1, true, "26.0.1");
    expect_bad_query(26, 1, 0, true, "26.1");
    expect_bad_query(26, 2, 0, true, "26.2");
    expect_bad_query(26, 3, 0, true, "26.3");
    expect_bad_query(26, 5, 0, true, "26.5");
    expect_bad_query(26, 6, 0, true, "26.6");
    expect_bad_query(26, 6, 1, true, "26.6.1");
    expect_bad_query(26, 6, 2, false, "26.6.2 outside");
    expect_bad_query(26, 7, 0, false, "26.7 worse_query");
    expect_bad_query(26, 7, 2, false, "26.7.2 worse_query");
    expect_bad_query(27, 0, 0, false, "27.0 worse_query");
    expect_bad_query(27, 3, 0, false, "27.3 beta1 worse_query");
    expect_bad_query(18, 2, 1, false, "18.2.1 kernel not bad_query");
    expect_bad_query(17, 0, 0, false, "17.0 kernel not bad_query");
    expect_bad_query(25, 9, 0, false, "25.9 unsupported");
    expect_bad_query(26, -1, 0, false, "negative minor");
    expect_bad_query(26, 0, -1, false, "negative patch");

    if (g_failures == 0) {
        printf("EXKernelPolicyTests: OK (%d checks)\n", g_checks);
        return 0;
    }
    fprintf(stderr, "EXKernelPolicyTests: %d failure(s) of %d checks\n", g_failures, g_checks);
    return 1;
}
