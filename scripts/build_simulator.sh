#!/usr/bin/env bash
# Builds EXTERNAL IOS for the iOS Simulator (no device signing / entitlements).
#
# Uso (macOS + Xcode; no GitHub Actions o workflow smoke-external-ios.yml roda):
#   bash scripts/build_simulator.sh
#   EXTERNAL_SIM_ARCH=arm64 bash scripts/build_simulator.sh
#   EXTERNAL_SIM_OUT="$PWD/build/simulator" bash scripts/build_simulator.sh
#
# Saída: build/simulator/ExternalIOS.app (executável ExternalIOS, Info.plist
# com CFBundleSupportedPlatforms=iPhoneSimulator, recursos/lproj/ícones).
#
# Diferenças deliberadas em relação ao build.sh de device (para diagnóstico
# rápido no simulador):
#   - -sdk iphonesimulator, target <arch>-apple-ios15.0-simulator, sem
#     entitlements de device/App Group e sem exigir perfil de assinatura;
#   - compila EXCrypto.swift (módulo Swift separado, CryptoKit) -> EXCrypto.o,
#     exatamente como o build.sh de device (interface ObjC = EXCrypto.h
#     escrito à mão; NÃO há WQFiles-Swift.h / header gerado);
#   - NÃO compila WQShortcuts.swift nem gera Metadata.appintents (App Intents
#     são metadata Swift; WQShortcuts.m é Objective-C puro e continua no link);
#   - -Werror fica de fora (o device build já valida com -Werror); o log mostra
#     os warnings;
#   - actool é best-effort (Assets.car/launch); se falhar, o app ainda instala;
#   - assinatura ad-hoc de simulador (sem entitlements) quando codesign existir.
# O código compilado é o mesmo working tree: WQ*.m + EX*.m + main.m +
# EXCrypto.swift (Swift/CryptoKit).
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
APP_NAME="ExternalIOS"
MINIMUM_IOS_VERSION="${EXTERNAL_SIM_MIN_IOS:-15.0}"
OUT_DIR="${EXTERNAL_SIM_OUT:-$ROOT/build/simulator}"
APP="$OUT_DIR/$APP_NAME.app"
BUILD_DIR="$OUT_DIR/.sim-build"
PLISTBUDDY="${EXTERNAL_PLISTBUDDY:-/usr/libexec/PlistBuddy}"

fail() {
    echo "SIMULATOR build failed: $*" >&2
    exit 1
}

[[ -f "$ROOT/Info.plist" ]] || fail "Info.plist not found in $ROOT"
[[ -f "$ROOT/main.m" ]] || fail "main.m not found in $ROOT"
[[ -f "$ROOT/WQShortcuts.m" ]] || fail "WQShortcuts.m not found in $ROOT"
[[ -f "$ROOT/EXCrypto.swift" && -f "$ROOT/EXCrypto.h" ]] || fail "EXCrypto.swift/EXCrypto.h missing (security v2)"
[[ -f "$ROOT/EXSecurityGuard.m" ]] || fail "EXSecurityGuard.m missing (security v2)"
[[ -x "$PLISTBUDDY" ]] || fail "PlistBuddy not found at $PLISTBUDDY (use EXTERNAL_PLISTBUDDY=... no dry-run)"
command -v xcrun >/dev/null 2>&1 || fail "xcrun not found: rode num Mac com Xcode (ou no workflow smoke-external-ios.yml)"

# O simulador roda binários da arquitetura do host. Em macos-15 (arm64) o
# padrão é arm64-apple-ios15.0-simulator; em Mac Intel cai para x86_64, senão o
# Simulator não inicia o app. EXTERNAL_SIM_ARCH sobrescreve.
HOST_ARCH=$(uname -m)
case "$HOST_ARCH" in
    arm64) DEFAULT_SIM_ARCH=arm64 ;;
    x86_64) DEFAULT_SIM_ARCH=x86_64 ;;
    *) DEFAULT_SIM_ARCH=arm64 ;;
esac
SIM_ARCH="${EXTERNAL_SIM_ARCH:-$DEFAULT_SIM_ARCH}"
SIM_TARGET="${SIM_ARCH}-apple-ios${MINIMUM_IOS_VERSION}-simulator"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path) || fail "não foi possível obter o SDK iphonesimulator (Xcode/simulator runtime instalado?)"
[[ -d "$SDK" ]] || fail "SDK iphonesimulator inválido: $SDK"
SDK_VERSION=$(xcrun --sdk iphonesimulator --show-sdk-version 2>/dev/null || true)
[[ -f "$ROOT/WQShortcuts.swift" ]] || echo "warning: WQShortcuts.swift ausente; o smoke não gera AppIntents (UI não depende disso)" >&2

EX_COUNT=$(compgen -G "$ROOT/EX*.m" | wc -l | tr -d ' ')
WQ_COUNT=$(compgen -G "$ROOT/WQ*.m" | wc -l | tr -d ' ')
[[ "$EX_COUNT" -gt 0 ]] || fail "nenhum EX*.m encontrado em $ROOT"
[[ "$WQ_COUNT" -gt 0 ]] || fail "nenhum WQ*.m encontrado em $ROOT"

rm -rf -- "$OUT_DIR"
mkdir -p "$APP" "$BUILD_DIR"
echo "EXTERNAL IOS simulator build: arch=$SIM_ARCH target=$SIM_TARGET"
echo "  SDK: $SDK"
echo "  sources: $WQ_COUNT WQ*.m + $EX_COUNT EX*.m + main.m + EXCrypto.swift (CryptoKit); sem WQShortcuts/AppIntents metadata"
echo "  output: $APP"

# Security v2: EXCrypto.swift é um módulo Swift separado (CryptoKit), como no
# build.sh de device; a interface Objective-C é o EXCrypto.h escrito à mão.
# NÃO geramos WQFiles-Swift.h (não existe header gerado neste desenho).
SWIFT_COMPAT_LIBS="$(dirname "$(dirname "$(xcrun --sdk iphonesimulator --find swiftc)")")/lib/swift/iphonesimulator"
EXCRYPTO_OBJECT="$BUILD_DIR/EXCrypto.o"
echo "  swift: EXCrypto.swift -> $EXCRYPTO_OBJECT (module EXCrypto, CryptoKit)"
xcrun --sdk iphonesimulator swiftc -target "$SIM_TARGET" -sdk "$SDK" \
    -module-name EXCrypto -parse-as-library -O -swift-version 5 \
    -module-cache-path "$BUILD_DIR/ModuleCache" \
    -c EXCrypto.swift -o "$EXCRYPTO_OBJECT"
[[ -f "$EXCRYPTO_OBJECT" ]] || fail "swiftc não gerou $EXCRYPTO_OBJECT (EXCrypto/CryptoKit)"
SWIFT_LINK_ARGS=(-L "$SDK/usr/lib/swift")
if [[ -d "$SWIFT_COMPAT_LIBS" ]]; then
    SWIFT_LINK_ARGS+=(-L "$SWIFT_COMPAT_LIBS")
fi
SWIFT_LINK_ARGS+=(-Xlinker -rpath -Xlinker /usr/lib/swift)

# Compila todos os WQ*.m (motor WQ), todos os EX*.m (serviços + UI) e main.m,
# e linka o objeto Swift do EXCrypto. O objeto do WQShortcuts.swift não é
# linkado no smoke: AppIntents são metadata opcional de Shortcuts; WQShortcuts.m
# é Objective-C puro e permanece.
# shellcheck disable=SC2086
xcrun --sdk iphonesimulator clang \
    -fobjc-arc -fmodules -fmodules-cache-path="$BUILD_DIR/ModuleCache" \
    -target "$SIM_TARGET" -isysroot "$SDK" \
    -Wall -Wextra -Wno-error=deprecated-declarations -O1 \
    -DEXTERNAL_SIMULATOR=1 -I"$ROOT/Design" ${WQ_EXTRA_CFLAGS:-} \
    -framework UIKit -framework Foundation -framework Security \
    -framework UniformTypeIdentifiers -framework JavaScriptCore \
    -weak_framework AppIntents -framework CryptoKit -framework NetworkExtension \
    WQ*.m EX*.m main.m "$EXCRYPTO_OBJECT" \
    "${SWIFT_LINK_ARGS[@]}" -lsqlite3 -lz -o "$APP/$APP_NAME"

[[ -x "$APP/$APP_NAME" ]] || fail "clang não gerou $APP/$APP_NAME"
cp "$ROOT/Info.plist" "$APP/Info.plist"

# Para instalar no Simulator, o Info.plist precisa declarar iPhoneSimulator
# (o build de device declara iPhoneOS). Não copiamos entitlements de device.
"$PLISTBUDDY" -c "Delete :CFBundleSupportedPlatforms" "$APP/Info.plist" >/dev/null 2>&1 || true
"$PLISTBUDDY" -c "Add :CFBundleSupportedPlatforms array" "$APP/Info.plist"
"$PLISTBUDDY" -c "Add :CFBundleSupportedPlatforms:0 string iPhoneSimulator" "$APP/Info.plist"
"$PLISTBUDDY" -c "Delete :DTPlatformName" "$APP/Info.plist" >/dev/null 2>&1 || true
"$PLISTBUDDY" -c "Add :DTPlatformName string iphonesimulator" "$APP/Info.plist"
"$PLISTBUDDY" -c "Delete :DTPlatformVersion" "$APP/Info.plist" >/dev/null 2>&1 || true
if [[ -n "$SDK_VERSION" ]]; then
    "$PLISTBUDDY" -c "Add :DTPlatformVersion string $SDK_VERSION" "$APP/Info.plist" >/dev/null 2>&1 || true
fi

# Ícones/Launch (Assets.car + CFBundleIcons) são opcionais no smoke. Tentamos
# compilar com actool para o simulador; se falhar, seguimos com o Info.plist
# original (sem Assets.car) e registramos o warning — o objetivo é a UI.
ACTOOL_STATUS="not-run"
ICON_CATALOG="$BUILD_DIR/Icons.xcassets"
mkdir -p "$ICON_CATALOG/AppIcon.appiconset"
if [[ -f "$ROOT/icons/AppIcon1024.png" && -f "$ROOT/icons/AppIcon1024-dark.png" && -f "$ROOT/icons/AppIcon1024-tinted.png" ]]; then
    cp "$ROOT/icons/AppIcon1024.png" "$ROOT/icons/AppIcon1024-dark.png" "$ROOT/icons/AppIcon1024-tinted.png" "$ICON_CATALOG/AppIcon.appiconset/"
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
    [[ -d "$ROOT/Design/Launch/EXLaunchLogo.imageset" ]] && cp -R "$ROOT/Design/Launch/EXLaunchLogo.imageset" "$ICON_CATALOG/"
    [[ -d "$ROOT/Design/Launch/EXLaunchBackground.colorset" ]] && cp -R "$ROOT/Design/Launch/EXLaunchBackground.colorset" "$ICON_CATALOG/"
    if xcrun --sdk iphonesimulator actool "$ICON_CATALOG" --compile "$APP" --platform iphonesimulator \
        --minimum-deployment-target "$MINIMUM_IOS_VERSION" --target-device iphone --target-device ipad \
        --app-icon AppIcon --output-partial-info-plist "$BUILD_DIR/icon-info.plist" \
        --errors --warnings --output-format human-readable-text > "$BUILD_DIR/actool.log" 2>&1; then
        for key in CFBundleIcons 'CFBundleIcons~ipad'; do
            "$PLISTBUDDY" -c "Delete :$key" "$APP/Info.plist" >/dev/null 2>&1 || true
        done
        if "$PLISTBUDDY" -c "Merge $BUILD_DIR/icon-info.plist" "$APP/Info.plist" >/dev/null 2>&1 && [[ -f "$APP/Assets.car" ]]; then
            ACTOOL_STATUS="ok"
        else
            ACTOOL_STATUS="merge-failed"
            echo "warning: actool gerou saída mas o merge de CFBundleIcons falhou; seguindo sem Assets.car" >&2
        fi
    else
        ACTOOL_STATUS="failed"
        echo "warning: actool (simulador) falhou; seguindo sem Assets.car/launch assets:" >&2
        tail -n 20 "$BUILD_DIR/actool.log" >&2 || true
    fi
else
    ACTOOL_STATUS="icons-missing"
    echo "warning: icons/AppIcon1024*.png ausentes; seguindo sem Assets.car" >&2
fi

# Artes das funções (o app procura no bundle por nome ext_*.png e em Icons/).
if compgen -G "$ROOT/Design/Icons/*.png" >/dev/null; then
    mkdir -p "$APP/Icons"
    cp "$ROOT"/Design/Icons/*.png "$APP/Icons/"
    cp "$ROOT"/Design/Icons/*.png "$APP/"
fi
# Fallback dos ícones da UI (design/task-29): [UIImage imageNamed:@"UIIcons/<file>"]
# — obrigatório também no build.sh de device (refresh.png é validado lá).
if [[ -d "$ROOT/Design/UIIcons" ]] && compgen -G "$ROOT/Design/UIIcons/*.png" >/dev/null; then
    mkdir -p "$APP/UIIcons"
    cp "$ROOT"/Design/UIIcons/*.png "$APP/UIIcons/"
    [[ -f "$APP/UIIcons/refresh.png" ]] || fail "Design/UIIcons/refresh.png missing from the app bundle"
else
    fail "Design/UIIcons/*.png missing (fallback icons da UI; rode scripts/build_simulator.sh no fork completo)"
fi
for lproj in "$ROOT"/*.lproj; do
    [[ -d "$lproj" ]] && cp -R "$lproj" "$APP/"
done
if compgen -G "$ROOT/themes/*.wqtheme" >/dev/null; then
    mkdir -p "$APP/Themes"
    cp "$ROOT"/themes/*.wqtheme "$APP/Themes/"
fi
if compgen -G "$ROOT/RELEASE_NOTES_*.md" >/dev/null; then
    mkdir -p "$APP/ReleaseNotes"
    cp "$ROOT"/RELEASE_NOTES_*.md "$APP/ReleaseNotes/"
fi

# Assinatura ad-hoc de SIMULADOR, sem entitlements (App Group não é necessário
# para a UI; a rota de acesso pode ficar indisponível, como esperado no smoke).
CODESIGN_STATUS="skipped"
if command -v codesign >/dev/null 2>&1; then
    if codesign --force --sign - "$APP" >/dev/null 2>&1; then
        CODESIGN_STATUS="ad-hoc-no-entitlements"
    else
        CODESIGN_STATUS="failed-continuing"
        echo "warning: codesign ad-hoc falhou; tentando instalar sem assinatura" >&2
    fi
fi

echo "== EXTERNAL IOS simulator build OK =="
echo "app=$APP"
echo "target=$SIM_TARGET"
echo "sdk=$SDK"
echo "sdk_version=$SDK_VERSION"
echo "host_arch=$HOST_ARCH"
echo "sources=$WQ_COUNT WQ*.m + $EX_COUNT EX*.m + main.m"
echo "actool=$ACTOOL_STATUS"
echo "codesign=$CODESIGN_STATUS"
