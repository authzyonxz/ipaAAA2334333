#!/usr/bin/env bash
# Builds EXTERNAL IOS (fork of WQ Files 0.9.75).
#
# Outputs (in $FINAL_DIR, default: this folder):
#   EXTERNAL-IOS.ipa             Payload/ExternalIOS.app, ad-hoc signed with
#                                entitlements.plist (App Group; re-sign with
#                                your sideloading tool keeping the App Group).
#   EXTERNAL-IOS-trollstore.tipa Same app ad-hoc signed with
#                                entitlements-trollstore.plist (TrollStore);
#                                EXTERNAL_TROLLSTORE=0 disables it.
#
# Environment (see EXTERNAL-README.md / BUILD-EXTERNAL.md):
#   EXTERNAL_FINAL_IPA=...       override the main IPA path (WQFILES_FINAL_IPA
#                                is accepted as a legacy alias).
#   EXTERNAL_TROLLSTORE=0|1      build the TrollStore .tipa (default 1).
#   WQ_ENTITLEMENTS=...          entitlements for the main IPA; default
#                                entitlements.plist. Passing
#                                entitlements-trollstore.plist makes the main IPA
#                                the TrollStore build (.tipa becomes a copy).
#   WQ_SKIP_PREFLIGHT=1          legacy no-op: the old WQ test runner is not
#                                the gate of the fork (see below).
#   EXTERNAL_PREFLIGHT_RUNNER=…  optional path to a fork-specific pre-build
#                                runner (not required).
#   WQ_EXTRA_CFLAGS=…            extra clang flags.
#
# The old WQ Files preflight (tests/run_all_tests.sh) checks the upstream
# WQFiles.app / cz.kolbi.wqfiles / old App Group and cannot pass after the
# EXTERNAL IOS rename, so it is NOT run by default. Run
# scripts/verify_external_ios.py (Python, no Xcode) for the static contract
# check, and optionally hook your own runner with EXTERNAL_PREFLIGHT_RUNNER.
#
# The app policy is iOS 15.0 or later; the SDK version is intentionally not the
# deployment target. The Swift module name stays WQFiles for the Shortcuts
# (App Intents) metadata. Security v2 adds EXCrypto.swift (CryptoKit: ECDH
# P-256, HKDF-SHA256, AES-256-GCM, HMAC) to the same Swift invocation; its
# Objective-C interface is the hand-written EXCrypto.h (no generated header).
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
APP_NAME="ExternalIOS"
MINIMUM_IOS_VERSION=15.0
# iOS 27 goes by the SDK the binary names (PR #111 in WQ Files). A real Xcode
# 27.1 or later needs no stamp; older Xcode is stamped after linking and iOS 15
# to 18 don't read the stamp. Kept from the WQ Files engine.
MINIMUM_SDK_STAMP=27.1
EXPECTED_BUNDLE_ID_FIXED="com.apple.mobile.MobileHouseArrest"
EXPECTED_DISPLAY_NAME_FIXED="EXTERNAL IOS"
EXPECTED_APP_GROUP_FIXED="group.com.proxyremote.externalios"
EXPECTED_TROLLSTORE_APP_ID="EXTERNAL000.com.apple.mobile.MobileHouseArrest"

FINAL_IPA=${EXTERNAL_FINAL_IPA:-EXTERNAL-IOS.ipa}
if [[ -n "${WQFILES_FINAL_IPA:-}" && -z "${EXTERNAL_FINAL_IPA:-}" ]]; then
    FINAL_IPA="$WQFILES_FINAL_IPA"   # legacy WQ override name
fi
EXTERNAL_TROLLSTORE=${EXTERNAL_TROLLSTORE:-1}

fail() {
    echo "build validation failed: $*" >&2
    exit 1
}

# The legacy WQ preflight is intentionally not the gate of this fork; accept
# WQ_SKIP_PREFLIGHT as a no-op for old scripts/CI. An explicit fork runner can
# still be plugged in through EXTERNAL_PREFLIGHT_RUNNER.
LEGACY_WQ_SKIP_PREFLIGHT=${WQ_SKIP_PREFLIGHT:-1}
: "$LEGACY_WQ_SKIP_PREFLIGHT"
if [[ -n "${EXTERNAL_PREFLIGHT_RUNNER:-}" ]]; then
    [[ -f "$EXTERNAL_PREFLIGHT_RUNNER" ]] || fail "EXTERNAL_PREFLIGHT_RUNNER not found: $EXTERNAL_PREFLIGHT_RUNNER"
    bash "$EXTERNAL_PREFLIGHT_RUNNER" || fail "EXTERNAL_PREFLIGHT_RUNNER failed: $EXTERNAL_PREFLIGHT_RUNNER"
    echo "EXTERNAL IOS build: EXTERNAL_PREFLIGHT_RUNNER passed"
else
    echo "EXTERNAL IOS build: legacy WQ preflight skipped (WQ_SKIP_PREFLIGHT is a no-op here; static check: scripts/verify_external_ios.py)"
fi

if [[ "$FINAL_IPA" != /* ]]; then
    FINAL_IPA="$ROOT/$FINAL_IPA"
fi
FINAL_DIR=$(dirname -- "$FINAL_IPA")
if [[ ! -d "$FINAL_DIR" ]]; then
    echo "final IPA directory does not exist: $FINAL_DIR" >&2
    exit 1
fi
TROLLSTORE_TIPA="$FINAL_DIR/EXTERNAL-IOS-trollstore.tipa"

plist_value() {
    plutil -extract "$1" raw -o - "$2"
}

entitlement_value() {
    /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true
}

# "sdk" or "minos" from the binary's LC_BUILD_VERSION.
build_version_field() {
    xcrun vtool -show-build "$2" 2>/dev/null | awk -v field="$1" '$1 == field { print $2; exit }'
}

# An SDK version as one number to compare, major and minor: 27.1 -> 2701,
# 27 -> 2700, 27.1.2 -> 2701. Fails for anything else.
sdk_number() {
    [[ "$1" =~ ^([0-9]+)(\.([0-9]+))?(\.[0-9]+)?$ ]] || return 1
    printf '%d\n' $(( 10#${BASH_REMATCH[1]} * 100 + 10#${BASH_REMATCH[3]:-0} ))
}

# Every action WQShortcuts.swift declares has to be in the metadata: a file
# that is there but lists nothing gives an app without actions.
check_shortcut_actions() {
    local metadata="$1/Metadata.appintents/extract.actionsdata" intent count=0
    for intent in $(sed -n 's/^struct \([A-Za-z0-9_]*\): AppIntent.*/\1/p' "$ROOT/WQShortcuts.swift"); do
        grep -q "\"$intent\"" "$metadata" || fail "the Shortcuts metadata does not list $intent"
        count=$((count + 1))
    done
    [[ "$count" -gt 0 ]] || fail "WQShortcuts.swift declares no Shortcuts actions"
}

# ---- Info.plist / entitlements contract -----------------------------------
EXPECTED_BUNDLE_ID=$(plist_value CFBundleIdentifier Info.plist)
EXPECTED_VERSION=$(plist_value CFBundleShortVersionString Info.plist)
EXPECTED_BUILD=$(plist_value CFBundleVersion Info.plist)
EXPECTED_MINIMUM_OS=$(plist_value MinimumOSVersion Info.plist)
EXPECTED_EXECUTABLE=$(plist_value CFBundleExecutable Info.plist)
[[ "$EXPECTED_BUNDLE_ID" == "$EXPECTED_BUNDLE_ID_FIXED" ]] || \
    fail "Info.plist CFBundleIdentifier is '$EXPECTED_BUNDLE_ID', expected $EXPECTED_BUNDLE_ID_FIXED"
[[ "$(plist_value CFBundleDisplayName Info.plist)" == "$EXPECTED_DISPLAY_NAME_FIXED" ]] || \
    fail "Info.plist CFBundleDisplayName must be $EXPECTED_DISPLAY_NAME_FIXED"
[[ "$EXPECTED_EXECUTABLE" == "$APP_NAME" ]] || \
    fail "Info.plist CFBundleExecutable is '$EXPECTED_EXECUTABLE', expected $APP_NAME"
[[ "$(plist_value CFBundleName Info.plist)" == "$EXPECTED_DISPLAY_NAME_FIXED" || "$(plist_value CFBundleName Info.plist)" == "$APP_NAME" ]] || \
    fail "Info.plist CFBundleName is not EXTERNAL IOS/$APP_NAME"
[[ "$EXPECTED_VERSION" == "1.2.6" ]] || fail "Info.plist CFBundleShortVersionString must be 1.2.6 (got $EXPECTED_VERSION)"
[[ "$EXPECTED_BUILD" == "21" ]] || fail "Info.plist CFBundleVersion must be 21 (got $EXPECTED_BUILD)"
[[ "$EXPECTED_MINIMUM_OS" == "$MINIMUM_IOS_VERSION" ]] || \
    fail "Info.plist minimum OS $EXPECTED_MINIMUM_OS does not match build policy $MINIMUM_IOS_VERSION"

# The default signature keeps the App Group needed by worse_query. For hotd0g
# the app also needs com.apple.developer.siri: sign with a Siri-enabled
# profile and WQ_ENTITLEMENTS=entitlements-hotd0g.plist (or add the same key in
# the sideloading tool's Custom Entitlements).
ENTITLEMENTS=${WQ_ENTITLEMENTS:-$ROOT/entitlements.plist}
[[ -f "$ENTITLEMENTS" ]] || fail "entitlements file not found: $ENTITLEMENTS"
TROLLSTORE_ENTITLEMENTS="$ROOT/entitlements-trollstore.plist"
APP_GROUP=$(entitlement_value "$ENTITLEMENTS" 'com.apple.security.application-groups:0')
[[ "$APP_GROUP" == "$EXPECTED_APP_GROUP_FIXED" ]] || \
    fail "$(basename "$ENTITLEMENTS") must carry App Group $EXPECTED_APP_GROUP_FIXED (got '$APP_GROUP')"
MAIN_APP_ID=$(entitlement_value "$ENTITLEMENTS" 'application-identifier')
MAIN_IS_TROLLSTORE=0
if [[ "$(basename "$ENTITLEMENTS")" == "entitlements-trollstore.plist" ]]; then
    MAIN_IS_TROLLSTORE=1
    [[ "$MAIN_APP_ID" == "$EXPECTED_TROLLSTORE_APP_ID" ]] || \
        fail "entitlements-trollstore.plist application-identifier must be $EXPECTED_TROLLSTORE_APP_ID"
fi
if [[ "$EXTERNAL_TROLLSTORE" == 1 ]]; then
    [[ -f "$TROLLSTORE_ENTITLEMENTS" ]] || fail "missing $TROLLSTORE_ENTITLEMENTS (TrollStore build)"
    [[ "$(entitlement_value "$TROLLSTORE_ENTITLEMENTS" 'com.apple.security.application-groups:0')" == "$EXPECTED_APP_GROUP_FIXED" ]] || \
        fail "entitlements-trollstore.plist must carry App Group $EXPECTED_APP_GROUP_FIXED"
    [[ "$(entitlement_value "$TROLLSTORE_ENTITLEMENTS" 'application-identifier')" == "$EXPECTED_TROLLSTORE_APP_ID" ]] || \
        fail "entitlements-trollstore.plist application-identifier must be $EXPECTED_TROLLSTORE_APP_ID"
fi

# WQ Files' folder (Documents/EXTERNALIOS backups, Files app) shows in the
# Files app only with both keys on. The UI/backup contract depends on them.
for key in UIFileSharingEnabled LSSupportsOpeningDocumentsInPlace; do
    [[ "$(plist_value "$key" Info.plist)" == "true" ]] || \
        fail "Info.plist $key must be true (Files app access to Documents/EXTERNALIOS)"
done

# ---- Sources ---------------------------------------------------------------
# Every EX*.m at the fork root is compiled: the EX* service layer (ios-core)
# and the EX* UI files (ios-ui). New EX*.m files are picked up automatically.
# (A newline-separated string instead of a bash array: macOS still ships bash
# 3.2, where empty arrays trip `set -u`.)
EX_SOURCES=$(compgen -G "$ROOT/EX*.m" | sort || true)
[[ -n "$EX_SOURCES" ]] || fail "no EX*.m sources found in $ROOT"
for required in EXModels.m EXKeychain.m EXDeviceInfo.m EXAPIClient.m EXInjector.m EXSession.m EXSecurityGuard.m EXRootController.m; do
    [[ -f "$ROOT/$required" ]] || fail "required EXTERNAL IOS source missing: $required"
done
[[ -f "$ROOT/EXCrypto.h" && -f "$ROOT/EXCrypto.swift" ]] || fail "EXCrypto.h/EXCrypto.swift missing (security v2)"
[[ -f "$ROOT/EXRootController.h" ]] || fail "EXRootController.h missing (required by main.m)"
[[ -f "$ROOT/main.m" ]] || fail "main.m missing"

# Kernel route and bad_query route: BOTH are 3105 / 3105-recente (GPL-3.0).
# The kernel sources are `ThreeOneOSFive/kexploit` (no extra files; no
# files from other lines; kexploit_opa334.{h,m} carry the task-36 guard patch).
# Both routes are device-only: the simulator build compiles only the
# EXKernelExploit.m / EXBadQuery.m stubs (TARGET_OS_SIMULATOR guard), so the
# kexploit sources and exploit/bad_query.c are NOT compiled there.
KEXPLOIT_SOURCES=$(compgen -G "$ROOT/kexploit/*.m" | sort || true)
[[ -n "$KEXPLOIT_SOURCES" ]] || fail "no kexploit/*.m sources found (kernel route)"
for required in kexploit_opa334.m krw.m kutils.m offsets.m sandbox_escape.m vnode.m; do
    [[ -f "$ROOT/kexploit/$required" ]] || fail "required 3105 kexploit source missing: kexploit/$required"
done
for required in kexploit_opa334.h krw.h kutils.h offsets.h sandbox_escape.h vnode.h xpaci.h machine_info.h EXKernelPolicy.h; do
    [[ -f "$ROOT/kexploit/$required" ]] || fail "required kexploit header missing: kexploit/$required"
done
[[ -f "$ROOT/exploit/bad_query.c" && -f "$ROOT/exploit/bad_query.h" ]] || \
    fail "exploit/bad_query.c/.h missing (bad_query route, 3105/3105-recente)"
[[ -f "$ROOT/exploit/mcm_bridge.m" ]] || \
    fail "exploit/mcm_bridge.m missing (MHA-C2, bad_query route, 3105/3105-recente)"
[[ -f "$ROOT/exploit/mcm_bridge.h" && -f "$ROOT/EXMHA.m" && -f "$ROOT/EXMHA.h" ]] || \
    fail "exploit/mcm_bridge.h + EXMHA.{h,m} missing (MHA-C2, bad_query route)"
[[ -f "$ROOT/exploit/EXBadQueryPolicy.h" ]] || fail "exploit/EXBadQueryPolicy.h missing"
[[ -f "$ROOT/exploit/PROVENANCE.md" ]] || fail "exploit/PROVENANCE.md missing (bad_query attribution)"
[[ -f "$ROOT/EXKernelExploit.m" && -f "$ROOT/EXBadQuery.m" ]] || \
    fail "EXKernelExploit.m/EXBadQuery.m missing (kernel/bad_query bridge)"

OUT=$(mktemp -d "$FINAL_DIR/.ExternalIOS-build.XXXXXX")
IPA_TMP=$(mktemp "$FINAL_DIR/.EXTERNAL-IOS.ipa.XXXXXX")
rm -f -- "$IPA_TMP"
TIPA_TMP=""
CHECK_DIR=""
TROLL_CHECK_DIR=""
cleanup() {
    if [[ -n "${OUT:-}" && -d "$OUT" ]]; then rm -rf -- "$OUT"; fi
    if [[ -n "${IPA_TMP:-}" && -e "$IPA_TMP" ]]; then rm -f -- "$IPA_TMP"; fi
    if [[ -n "${TIPA_TMP:-}" && -e "$TIPA_TMP" ]]; then rm -f -- "$TIPA_TMP"; fi
    if [[ -n "${CHECK_DIR:-}" && -d "$CHECK_DIR" ]]; then rm -rf -- "$CHECK_DIR"; fi
    if [[ -n "${TROLL_CHECK_DIR:-}" && -d "$TROLL_CHECK_DIR" ]]; then rm -rf -- "$TROLL_CHECK_DIR"; fi
}
trap cleanup EXIT

mkdir -p "$OUT/Payload"
APP="$OUT/Payload/$APP_NAME.app"
mkdir -p "$APP"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
# Shortcuts actions: App Intents exist in Swift only (and only from iOS 16: on
# iOS 15 the framework is missing, so it is weak-linked below), so the one Swift file is
# compiled here and linked with the Objective-C sources. The compiler also
# writes what the actions declare (titles, parameters) for the metadata step
# further down. The Swift module keeps the upstream name WQFiles.
SWIFT_TARGET="arm64-apple-ios$MINIMUM_IOS_VERSION"
SWIFT_OBJECT="$OUT/WQShortcutsIntents.o"
# Below iOS 15.4 the Swift object asks for the toolchain's static
# compatibility libraries (swiftCompatibility56, ...), which aren't in the SDK.
SWIFT_COMPAT_LIBS="$(dirname "$(dirname "$(xcrun --sdk iphoneos --find swiftc)")")/lib/swift/iphoneos"
cat > "$OUT/appintents-protocols.json" <<'JSON'
["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","_AssistantIntentsProvider","_GenerativeFunctionExtractable","IntentValueQuery","Resolver"]
JSON
xcrun --sdk iphoneos swiftc -target "$SWIFT_TARGET" -sdk "$SDK" -module-name WQFiles -parse-as-library -O \
    -swift-version 5 -warnings-as-errors -module-cache-path "$OUT/ModuleCache" -import-objc-header WQShortcuts.h \
    -emit-const-values-path "$OUT/WQShortcutsIntents.swiftconstvalues" \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$OUT/appintents-protocols.json" \
    -c WQShortcuts.swift -o "$SWIFT_OBJECT"
[[ -f "$SWIFT_OBJECT" && -f "$OUT/WQShortcutsIntents.swiftconstvalues" ]] || fail "swiftc wrote no Shortcuts object or constant values"
# Security v2 crypto bridge: a separate Swift module/object (CryptoKit). Its
# Objective-C face is the hand-written EXCrypto.h; the @objc class names are
# EXCrypto / EXCryptoEphemeralKey. Compiled separately so the Shortcuts
# constant-values/metadata step above stays untouched and single-input -c -o
# remains valid.
EXCRYPTO_OBJECT="$OUT/EXCrypto.o"
xcrun --sdk iphoneos swiftc -target "$SWIFT_TARGET" -sdk "$SDK" -module-name EXCrypto -parse-as-library -O \
    -swift-version 5 -warnings-as-errors -module-cache-path "$OUT/ModuleCache" \
    -c EXCrypto.swift -o "$EXCRYPTO_OBJECT"
[[ -f "$EXCRYPTO_OBJECT" ]] || fail "swiftc wrote no EXCrypto object (CryptoKit)"
# ---- Kernel route objects (3105 / 3105-recente; GPL-3.0) -------------------
# The ported kexploit sources are compiled separately from the app's own
# -Werror build: their warnings (unused-parameter/variable, sign-compare, the
# deprecated syscall) are known and do not affect the app contract. The
# objects are linked into the same binary (one process, one sandbox escape).
mkdir -p "$OUT/kexploit"
KEXPLOIT_OBJECTS=""
for ksrc in $KEXPLOIT_SOURCES; do
    kobj="$OUT/kexploit/$(basename "${ksrc%.m}").o"
    xcrun --sdk iphoneos clang -fobjc-arc -fmodules -fmodules-cache-path="$OUT/ModuleCache" \
        -arch arm64 -miphoneos-version-min="$MINIMUM_IOS_VERSION" -isysroot "$SDK" -O2 \
        -I"$ROOT/kexploit" -I"$ROOT/exploit" \
        -Wno-error -Wno-deprecated-declarations -Wno-unused-parameter -Wno-unused-variable \
        -Wno-sign-compare -Wno-incompatible-pointer-types-discards-qualifiers \
        -c "$ksrc" -o "$kobj"
    [[ -f "$kobj" ]] || fail "clang wrote no object for kexploit/$(basename "$ksrc")"
    KEXPLOIT_OBJECTS="$KEXPLOIT_OBJECTS $kobj"
done
# bad_query (3105/3105-recente; GPL-3.0) is plain C: one known sign-compare
# warning in the unmodified upstream file; the rest stays -Werror.
BAD_QUERY_OBJECT="$OUT/bad_query.o"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min="$MINIMUM_IOS_VERSION" \
    -isysroot "$SDK" -O2 -fmodules -fmodules-cache-path="$OUT/ModuleCache" \
    -I"$ROOT/exploit" -Wno-error=sign-compare -Wno-deprecated-declarations \
    -c "$ROOT/exploit/bad_query.c" -o "$BAD_QUERY_OBJECT"
[[ -f "$BAD_QUERY_OBJECT" ]] || fail "clang wrote no object for exploit/bad_query.c"
# ---- MHA-C2 bridge (3105 / 3105-recente; GPL-3.0) ----------------------------
# mcm_bridge.m is the 3105 MobileHouseArrest-PoC bridge used by the bad_query
# route to discover/activate the Free Fire container through MCM. It requires
# CFBundleIdentifier = com.apple.mobile.MobileHouseArrest (checked at runtime in
# MCMActivateContainerPath). EXMHA.m (EX*.m glob) wraps it for EXInjector.
MHA_BRIDGE_OBJECT="$OUT/mcm_bridge.o"
xcrun --sdk iphoneos clang -fobjc-arc -fmodules -fmodules-cache-path="$OUT/ModuleCache" \
    -arch arm64 -miphoneos-version-min="$MINIMUM_IOS_VERSION" -isysroot "$SDK" -O2 \
    -I"$ROOT/exploit" -Wno-error -Wno-deprecated-declarations \
    -c "$ROOT/exploit/mcm_bridge.m" -o "$MHA_BRIDGE_OBJECT"
[[ -f "$MHA_BRIDGE_OBJECT" ]] || fail "clang wrote no object for exploit/mcm_bridge.m"
# EX* service + UI sources are compiled from the EX*.m glob above; the WQ
# Files engine files stay as in the upstream build. -I "$ROOT/Design" exposes
# optional EXDesignTokens.h; it is harmless when Design/ is absent.
xcrun --sdk iphoneos clang -fobjc-arc -fmodules -fmodules-cache-path="$OUT/ModuleCache" -arch arm64 \
    -miphoneos-version-min="$MINIMUM_IOS_VERSION" \
    -isysroot "$SDK" -Wall -Wextra -Werror -Wno-error=deprecated-declarations -O2 \
    -I"$ROOT/Design" -I"$ROOT/kexploit" -I"$ROOT/exploit" ${WQ_EXTRA_CFLAGS:-} \
    -framework UIKit -framework Foundation -framework Security -framework UniformTypeIdentifiers -framework JavaScriptCore \
    -weak_framework AppIntents -framework CryptoKit -framework IOKit -framework IOSurface \
    -framework NetworkExtension \
    WQCore.m WQAccess.m WQScanTask.m WQLocalization.m WQLaunchServices.m WQUI.m WQSharing.m WQApps.m WQCache.m WQPlistEditor.m WQHexViewer.m WQSQLiteViewer.m WQSQLiteSave.m WQHealth.m WQTrash.m WQArchive.m WQSyntax.m WQMediaStream.m WQWebServer.m WQTheme.m WQInspector.m WQShortcuts.m WQCrash.m WQHotdog.m main.m $EX_SOURCES "$SWIFT_OBJECT" "$EXCRYPTO_OBJECT" $KEXPLOIT_OBJECTS "$BAD_QUERY_OBJECT" "$MHA_BRIDGE_OBJECT" \
    -L "$SDK/usr/lib/swift" -L "$SWIFT_COMPAT_LIBS" -Xlinker -rpath -Xlinker /usr/lib/swift -lsqlite3 -lz -o "$APP/$APP_NAME"
LINKED_SDK=$(build_version_field sdk "$APP/$APP_NAME")
LINKED_SDK_NUMBER=$(sdk_number "$LINKED_SDK") || fail "can't read the SDK the binary is linked with (vtool reported '$LINKED_SDK')"
if (( LINKED_SDK_NUMBER < $(sdk_number "$MINIMUM_SDK_STAMP") )); then
    xcrun vtool -set-build-version ios "$MINIMUM_IOS_VERSION" "$MINIMUM_SDK_STAMP" -replace \
        -output "$APP/$APP_NAME" "$APP/$APP_NAME" >/dev/null || fail "vtool could not stamp SDK $MINIMUM_SDK_STAMP"
    echo "linked with iOS SDK $LINKED_SDK; stamped SDK $MINIMUM_SDK_STAMP (full screen on the iPhone Duo)"
fi
cp Info.plist "$APP/Info.plist"
# What the Shortcuts app reads to list the actions: without this folder in the
# app, the Swift code is there but no action shows up.
SWIFT_TOOLCHAIN=$(dirname "$(dirname "$(dirname "$(xcrun --sdk iphoneos --find swiftc)")")")
XCODE_BUILD=$(xcodebuild -version 2>/dev/null | awk '/Build version/ { print $3 }') || true
printf '%s\n' "$ROOT/WQShortcuts.swift" > "$OUT/appintents-sources.txt"
printf '%s\n' "$OUT/WQShortcutsIntents.swiftconstvalues" > "$OUT/appintents-constvalues.txt"
xcrun appintentsmetadataprocessor --output "$APP" --toolchain-dir "$SWIFT_TOOLCHAIN" --module-name WQFiles \
    --sdk-root "$SDK" --xcode-version "${XCODE_BUILD:-unknown}" --platform-family iOS \
    --deployment-target "$MINIMUM_IOS_VERSION" --target-triple "$SWIFT_TARGET" \
    --source-file-list "$OUT/appintents-sources.txt" --swift-const-vals-list "$OUT/appintents-constvalues.txt" \
    --force >"$OUT/appintents.log" 2>&1 || { cat "$OUT/appintents.log" >&2; fail "the Shortcuts metadata could not be written"; }
[[ -f "$APP/Metadata.appintents/extract.actionsdata" ]] || fail "the app has no Shortcuts metadata (Metadata.appintents)"
check_shortcut_actions "$APP"

# App icon with the iOS 18+ dark and tinted variants (design agent's icons/):
# a catalog built from icons/ and compiled by actool into Assets.car plus the
# classic PNGs; its CFBundleIcons replace the plain PNG list in Info.plist.
# The optional Design/Launch imageset + colorset are merged into the same
# catalog so UILaunchScreen (UIImageName=EXLaunchLogo, UIColorName=
# EXLaunchBackground) resolves from Assets.car.
ICON_CATALOG="$OUT/Icons.xcassets"
mkdir -p "$ICON_CATALOG/AppIcon.appiconset"
cp icons/AppIcon1024.png icons/AppIcon1024-dark.png icons/AppIcon1024-tinted.png "$ICON_CATALOG/AppIcon.appiconset/"
cat > "$ICON_CATALOG/Contents.json" <<'JSON'
{ "info" : { "author" : "xcode", "version" : 1 } }
JSON
cat > "$ICON_CATALOG/AppIcon.appiconset/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "AppIcon1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "AppIcon1024-dark.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ],
      "filename" : "AppIcon1024-tinted.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
LAUNCH_LOGO="$ROOT/Design/Launch/EXLaunchLogo.imageset"
LAUNCH_BG="$ROOT/Design/Launch/EXLaunchBackground.colorset"
if [[ -d "$LAUNCH_LOGO" ]]; then cp -R "$LAUNCH_LOGO" "$ICON_CATALOG/"; fi
if [[ -d "$LAUNCH_BG" ]]; then cp -R "$LAUNCH_BG" "$ICON_CATALOG/"; fi
if [[ ! -d "$LAUNCH_LOGO" || ! -d "$LAUNCH_BG" ]]; then
    echo "warning: Design/Launch assets missing; UILaunchScreen (EXLaunchLogo/EXLaunchBackground) will not resolve in this build" >&2
fi
xcrun actool "$ICON_CATALOG" --compile "$APP" --platform iphoneos \
    --minimum-deployment-target "$MINIMUM_IOS_VERSION" --target-device iphone --target-device ipad \
    --app-icon AppIcon --output-partial-info-plist "$OUT/icon-info.plist" \
    --errors --warnings --output-format human-readable-text >/dev/null || fail "actool could not compile the app icon"
[[ -f "$APP/Assets.car" ]] || fail "actool wrote no Assets.car"
for key in CFBundleIcons 'CFBundleIcons~ipad'; do
    /usr/libexec/PlistBuddy -c "Delete :$key" "$APP/Info.plist" >/dev/null 2>&1 || true
done
/usr/libexec/PlistBuddy -c "Merge $OUT/icon-info.plist" "$APP/Info.plist" >/dev/null
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName' "$APP/Info.plist")" == AppIcon ]] || \
    fail "Info.plist has no catalog app icon"

# Function artwork (design agent): Design/Icons/ext_*.png with @2x/@3x. Copied
# to Icons/ (documented in BUILD-EXTERNAL.md) AND to the bundle root so
# [UIImage imageNamed:@"ext_hs_alto"] resolves the 1x/2x/3x variants natively.
if compgen -G "$ROOT/Design/Icons/ext_*.png" >/dev/null; then
    mkdir -p "$APP/Icons"
    cp "$ROOT"/Design/Icons/ext_*.png "$APP/Icons/"
    cp "$ROOT"/Design/Icons/ext_*.png "$APP/"
fi

# Fallback icon set (design/task-29): Design/UIIcons/<name>[@2x|@3x].png is
# resolved by EXTheme symbolNamed: -> [UIImage imageNamed:@"UIIcons/<file>"].
# Copy only the PNG glyph files (the preview sheet lives in Design/Mockups).
if [[ -d "$ROOT/Design/UIIcons" ]]; then
    mkdir -p "$APP/UIIcons"
    cp "$ROOT"/Design/UIIcons/*.png "$APP/UIIcons/"
    [[ -f "$APP/UIIcons/refresh.png" ]] || fail "Design/UIIcons/refresh.png missing from the app bundle"
fi

for lproj in "$ROOT"/*.lproj; do
    [[ -d "$lproj" ]] && cp -R "$lproj" "$APP/"
done
# The example themes ship in the app (Settings → Theme shows them built in).
if compgen -G "$ROOT/themes/*.wqtheme" >/dev/null; then
    mkdir -p "$APP/Themes"
    cp "$ROOT"/themes/*.wqtheme "$APP/Themes/"
fi
# Every version's release notes ship in the app (Settings → Release Notes, #75).
if compgen -G "$ROOT/RELEASE_NOTES_*.md" >/dev/null; then
    mkdir -p "$APP/ReleaseNotes"
    cp "$ROOT"/RELEASE_NOTES_*.md "$APP/ReleaseNotes/"
fi
# The commit the build comes from, so a Log names the exact build: every
# preview shares one version and build number. "+" marks local changes.
BUILD_COMMIT=$(git -C "$ROOT" rev-parse --short=7 HEAD 2>/dev/null || true)
if [[ -n "$BUILD_COMMIT" ]]; then
    git -C "$ROOT" diff --quiet HEAD -- 2>/dev/null || BUILD_COMMIT="$BUILD_COMMIT+"
    /usr/libexec/PlistBuddy -c "Add :WQBuildCommit string $BUILD_COMMIT" "$APP/Info.plist" >/dev/null
fi
plutil -convert binary1 "$APP/Info.plist"
codesign -f -s - --entitlements "$ENTITLEMENTS" "$APP"

# Expected signed application-identifier: empty for the default App Group-only
# build (must carry none), EXTERNAL000... for TrollStore.
EXPECTED_SIGNED_APP_ID=""
if [[ "$MAIN_IS_TROLLSTORE" == 1 ]]; then EXPECTED_SIGNED_APP_ID="$EXPECTED_TROLLSTORE_APP_ID"; fi

validate_app() {
    local app_path=$1
    [[ -x "$app_path/$APP_NAME" ]] || fail "missing executable $APP_NAME in $app_path"
    [[ -f "$app_path/Info.plist" ]] || fail "missing Info.plist in $app_path"
    [[ -f "$app_path/Metadata.appintents/extract.actionsdata" ]] || fail "missing Shortcuts metadata in $app_path"
    [[ -f "$app_path/Assets.car" ]] || fail "missing Assets.car in $app_path"
    check_shortcut_actions "$app_path"
    [[ "$(plist_value CFBundleIdentifier "$app_path/Info.plist")" == "$EXPECTED_BUNDLE_ID" ]] || \
        fail "bundle identifier does not match source metadata"
    [[ "$(plist_value CFBundleExecutable "$app_path/Info.plist")" == "$EXPECTED_EXECUTABLE" ]] || \
        fail "bundle executable does not match source metadata"
    [[ "$(plist_value CFBundleShortVersionString "$app_path/Info.plist")" == "$EXPECTED_VERSION" ]] || \
        fail "short version does not match source metadata"
    [[ "$(plist_value CFBundleVersion "$app_path/Info.plist")" == "$EXPECTED_BUILD" ]] || \
        fail "build version does not match source metadata"
    [[ "$(plist_value MinimumOSVersion "$app_path/Info.plist")" == "$EXPECTED_MINIMUM_OS" ]] || \
        fail "minimum OS does not match source metadata"
    # The binary itself: still from iOS 15.0, and named SDK 27.1 or later.
    local binary_sdk binary_minos binary_sdk_number
    binary_sdk=$(build_version_field sdk "$app_path/$APP_NAME")
    binary_minos=$(build_version_field minos "$app_path/$APP_NAME")
    [[ "$binary_minos" == "$MINIMUM_IOS_VERSION" ]] || \
        fail "the binary's minimum OS is '$binary_minos', not $MINIMUM_IOS_VERSION"
    binary_sdk_number=$(sdk_number "$binary_sdk") || fail "can't read the binary's SDK ('$binary_sdk')"
    (( binary_sdk_number >= $(sdk_number "$MINIMUM_SDK_STAMP") )) || \
        fail "the binary names SDK $binary_sdk, older than $MINIMUM_SDK_STAMP: not full screen on the iPhone Duo"
    codesign --verify --deep --strict "$app_path"
    local signed_entitlements
    signed_entitlements=$(codesign -d --entitlements :- "$app_path" 2>&1) || \
        fail "unable to inspect signed entitlements"
    [[ "$signed_entitlements" == *"$APP_GROUP"* ]] || \
        fail "signed app is missing required App Group $APP_GROUP"
    if [[ -n "$EXPECTED_SIGNED_APP_ID" ]]; then
        [[ "$signed_entitlements" == *"$EXPECTED_SIGNED_APP_ID"* ]] || \
            fail "signed app is missing application-identifier $EXPECTED_SIGNED_APP_ID"
    elif [[ "$signed_entitlements" == *"application-identifier"* ]]; then
        fail "default build must not carry application-identifier (use entitlements-trollstore.plist for TrollStore)"
    fi
}

# Package to same-directory temporary siblings, validate the actual ZIP
# contents and signatures for every artifact, and only then publish. If any
# validation fails, neither FINAL_IPA nor TROLLSTORE_TIPA is replaced.
(cd "$OUT" && zip -qry "$IPA_TMP" Payload)
unzip -tqq "$IPA_TMP"
CHECK_DIR=$(mktemp -d "$OUT/ipa-check.XXXXXX")
unzip -q "$IPA_TMP" -d "$CHECK_DIR"
validate_app "$CHECK_DIR/Payload/$APP_NAME.app"

# ---- TrollStore .tipa ------------------------------------------------------
# Same compiled app re-signed with entitlements-trollstore.plist (preserves the
# App Group and adds application-identifier EXTERNAL000.com.proxyremote.externalios).
if [[ "$EXTERNAL_TROLLSTORE" == 1 ]]; then
    if [[ "$MAIN_IS_TROLLSTORE" == 1 ]]; then
        TIPA_TMP=$(mktemp "$FINAL_DIR/.EXTERNAL-IOS-trollstore.tipa.XXXXXX")
        cp "$IPA_TMP" "$TIPA_TMP"
    else
        TROLL_DIR="$OUT/TrollStore"
        mkdir -p "$TROLL_DIR"
        cp -R "$OUT/Payload" "$TROLL_DIR/Payload"
        TROLL_APP="$TROLL_DIR/Payload/$APP_NAME.app"
        codesign -f -s - --entitlements "$TROLLSTORE_ENTITLEMENTS" "$TROLL_APP"
        EXPECTED_SIGNED_APP_ID="$EXPECTED_TROLLSTORE_APP_ID"
        TIPA_TMP=$(mktemp "$FINAL_DIR/.EXTERNAL-IOS-trollstore.tipa.XXXXXX")
        rm -f -- "$TIPA_TMP"
        (cd "$TROLL_DIR" && zip -qry "$TIPA_TMP" Payload)
        unzip -tqq "$TIPA_TMP"
        TROLL_CHECK_DIR=$(mktemp -d "$OUT/tipa-check.XXXXXX")
        unzip -q "$TIPA_TMP" -d "$TROLL_CHECK_DIR"
        validate_app "$TROLL_CHECK_DIR/Payload/$APP_NAME.app"
        EXPECTED_SIGNED_APP_ID=""
    fi
fi

# Publish only after every validation passed.
mv -f -- "$IPA_TMP" "$FINAL_IPA"
IPA_TMP=""
echo "wrote $FINAL_IPA"
if [[ "$EXTERNAL_TROLLSTORE" == 1 ]]; then
    mv -f -- "$TIPA_TMP" "$TROLLSTORE_TIPA"
    TIPA_TMP=""
    if [[ "$MAIN_IS_TROLLSTORE" == 1 ]]; then
        echo "wrote $TROLLSTORE_TIPA (copy of the TrollStore-signed IPA)"
    else
        echo "wrote $TROLLSTORE_TIPA"
    fi
else
    echo "TrollStore .tipa skipped (EXTERNAL_TROLLSTORE=0)"
    # Do not leave a stale .tipa from a previous build next to the new .ipa.
    if [[ -e "$TROLLSTORE_TIPA" ]]; then
        rm -f -- "$TROLLSTORE_TIPA"
        echo "removed stale $TROLLSTORE_TIPA"
    fi
fi
