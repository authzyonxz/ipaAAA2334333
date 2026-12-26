#!/usr/bin/env bash
# Smoke do EXTERNAL IOS no iOS Simulator: boot, install, launch, espera,
# screenshots em vArios instantes, logs da app/console e crash logs.
#
# Uso (macOS + Xcode; o workflow smoke-external-ios.yml roda isto no runner):
#   bash scripts/build_simulator.sh
#   bash scripts/simulator_smoke.sh
#
# Passadas (cada uma com screenshots/ e logs/ prA3prios):
#   1) login        a SEM env de debug: app sem credenciais -> Login real.
#   2) mock-login   a EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=login (+bg estAtico)
#   3) mock-home    a EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=home  (+bg estAtico)
#   4) mock-account a EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=account (+bg estAtico)
# As passadas mock sA3 tAam efeito quando ios-core/ios-ui tiverem o modo debug
# (EXSession/EXRootController); sem ele, o app simplesmente mostra o Login.
# Nenhuma key/token real A usada.
#
# SaAda default: build/simulator-smoke/ (artifact do workflow):
#   environment.txt, build.txt, device.txt, summary.txt,
#   screenshots/{login,mock-login,mock-home,mock-account}/screenshot-*.png,
#   logs/<pass>/{launch.txt,app-log-show.txt,log-stream.txt,process-state.txt,
#                launchctl-end.txt,ps-end.txt,install.txt},
#   crash/*
#
# Env:
#   EXTERNAL_SIM_APP=...         caminho do ExternalIOS.app (default build/simulator)
#   EXTERNAL_SIM_SMOKE_OUT=...   diretA3rio de saAda (default build/simulator-smoke)
#   EXTERNAL_SIM_WAIT=30         segundos da passada login (default 30)
#   EXTERNAL_SIM_MOCK=1          0 desliga as passadas mock
#   EXTERNAL_SIM_MOCK_WAIT=12    segundos de cada passada mock (default 12)
#   EXTERNAL_SIM_DEVICE=...      UDID ou nome do iPhone simulator (default: auto)
#   EXTERNAL_SIM_ERASE=1         apaga o dispositivo antes do boot (default 0;
#                                num runner limpo nAo A necessArio e evita hangs)
#   EXTERNAL_SIM_LAUNCH_TIMEOUT=120  timeout de cada tentativa de simctl launch
#   EXTERNAL_SIM_LAUNCH_RETRIES=1    tentativas extras se o launch falhar/timeout
#   EXTERNAL_SIM_BUNDLE_ID=...   default = CFBundleIdentifier do Info.plist do app
#                                (ex.: bundle MHA; nao hardcoda o bundle antigo)
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
APP="${EXTERNAL_SIM_APP:-$ROOT/build/simulator/ExternalIOS.app}"
OUT="${EXTERNAL_SIM_SMOKE_OUT:-$ROOT/build/simulator-smoke}"
BUNDLE_ID="${EXTERNAL_SIM_BUNDLE_ID:-}"
WAIT_SECONDS="${EXTERNAL_SIM_WAIT:-30}"
MOCK_ENABLED="${EXTERNAL_SIM_MOCK:-1}"
MOCK_WAIT="${EXTERNAL_SIM_MOCK_WAIT:-12}"
DEVICE_REQ="${EXTERNAL_SIM_DEVICE:-}"
ERASE="${EXTERNAL_SIM_ERASE:-0}"
# O primeiro simctl launch depois do boot pode ficar preso no cold start do
# SpringBoard (visto no run 50417963502: rc=124 com 30s; os mocks logo depois
# lancaram em <1s). 120s + retry + espera do SpringBoard evitam falso negativo.
LAUNCH_TIMEOUT="${EXTERNAL_SIM_LAUNCH_TIMEOUT:-120}"
LAUNCH_RETRIES="${EXTERNAL_SIM_LAUNCH_RETRIES:-1}"
# 1 = inclui as passadas de estados visuais NeedsCarrier/NeedsKernel
# (EX_DEBUG_ACCESS, so' no mock de simulador); 0 desliga.
STATE_PASSES="${EXTERNAL_SIM_STATE_PASSES:-1}"
# 1 = inclui Home rolada (home-bottom) e modais mock (EX_DEBUG_MODAL=injected|restored);
# 0 desliga (deixa so' as 5 passadas base + as de estado, se ligadas).
VISUAL_PASSES="${EXTERNAL_SIM_VISUAL_PASSES:-1}"

fail() {
    echo "SIMULATOR smoke failed: $*" >&2
    exit 1
}

say() {
    echo "[$(date -u '+%H:%M:%S')] $*"
}

# timeout portAtil (macOS nAo traz GNU timeout). Roda "$@" em background e
# mata apA3s N segundos; devolve 124 no timeout. Evita bootstatus/screenshot/
# launch pendurados por tempo indefinido no runner.
run_timeout() {
    local secs="$1"
    shift
    "$@" &
    local pid=$!
    local waited=0
    while kill -0 "$pid" 2>/dev/null; do
        if [[ "$waited" -ge "$secs" ]]; then
            echo "timeout ${secs}s: $*" >&2
            kill -TERM "$pid" 2>/dev/null || true
            sleep 1
            kill -KILL "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            return 124
        fi
        sleep 1
        waited=$((waited + 1))
    done
    local rc=0
    wait "$pid" || rc=$?
    return "$rc"
}

command -v xcrun >/dev/null 2>&1 || fail "xcrun nAo encontrado (rode num Mac com Xcode/GitHub Actions)"
[[ -d "$APP" ]] || fail "app nAo encontrado: $APP (rode scripts/build_simulator.sh antes)"
[[ -x "$APP/ExternalIOS" ]] || fail "executAvel ausente em $APP/ExternalIOS"
command -v python3 >/dev/null 2>&1 || fail "python3 nAo encontrado (necessArio para escolher o simulador)"
if [[ -z "$BUNDLE_ID" ]]; then
    BUNDLE_ID=$(python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1], "rb")).get("CFBundleIdentifier", ""))' "$APP/Info.plist" 2>/dev/null || true)
fi
[[ -n "$BUNDLE_ID" ]] || fail "CFBundleIdentifier ausente em $APP/Info.plist (ou defina EXTERNAL_SIM_BUNDLE_ID)"
case "$WAIT_SECONDS" in ''|*[!0-9]*) fail "EXTERNAL_SIM_WAIT invAlido: $WAIT_SECONDS" ;; esac
case "$MOCK_WAIT" in ''|*[!0-9]*) fail "EXTERNAL_SIM_MOCK_WAIT invAlido: $MOCK_WAIT" ;; esac
[[ "$WAIT_SECONDS" -ge 2 ]] || fail "EXTERNAL_SIM_WAIT deve ser >= 2"
[[ "$MOCK_WAIT" -ge 2 ]] || fail "EXTERNAL_SIM_MOCK_WAIT deve ser >= 2"
case "$LAUNCH_TIMEOUT" in ''|*[!0-9]*) fail "EXTERNAL_SIM_LAUNCH_TIMEOUT invalido: $LAUNCH_TIMEOUT" ;; esac
case "$LAUNCH_RETRIES" in ''|*[!0-9]*) fail "EXTERNAL_SIM_LAUNCH_RETRIES invalido: $LAUNCH_RETRIES" ;; esac
case "$STATE_PASSES" in 0|1) ;; *) fail "EXTERNAL_SIM_STATE_PASSES deve ser 0 ou 1: $STATE_PASSES" ;; esac
case "$VISUAL_PASSES" in 0|1) ;; *) fail "EXTERNAL_SIM_VISUAL_PASSES deve ser 0 ou 1: $VISUAL_PASSES" ;; esac
[[ "$LAUNCH_TIMEOUT" -ge 10 ]] || fail "EXTERNAL_SIM_LAUNCH_TIMEOUT deve ser >= 10"
[[ "$LAUNCH_RETRIES" -le 3 ]] || fail "EXTERNAL_SIM_LAUNCH_RETRIES deve ser <= 3"
if [[ "$MOCK_WAIT" -gt "$WAIT_SECONDS" ]]; then
    MOCK_WAIT="$WAIT_SECONDS"
fi

say "smoke start (app=$APP; out=$OUT; wait=${WAIT_SECONDS}s mock=${MOCK_ENABLED} mock_wait=${MOCK_WAIT}s erase=$ERASE launch_timeout=${LAUNCH_TIMEOUT}s retries=$LAUNCH_RETRIES)"
rm -rf -- "$OUT"
mkdir -p "$OUT/screenshots" "$OUT/logs" "$OUT/crash"

{
    echo "date_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "root=$ROOT"
    echo "app=$APP"
    echo "bundle_id=$BUNDLE_ID"
    echo "host=$(uname -a)"
    echo "host_arch=$(uname -m)"
    echo "xcode=$(xcodebuild -version 2>&1 | tr '\n' ' ')"
    echo "sdk=$(xcrun --sdk iphonesimulator --show-sdk-path 2>&1)"
    echo "sdk_version=$(xcrun --sdk iphonesimulator --show-sdk-version 2>&1 || true)"
    echo "commit=$(git -C "$ROOT" rev-parse --short=7 HEAD 2>/dev/null || echo unknown)"
    echo "git_status_short=$(git -C "$ROOT" status --short 2>/dev/null | head -n 20 | tr '\n' ';' || true)"
    echo "wait_seconds=$WAIT_SECONDS"
    echo "mock_enabled=$MOCK_ENABLED"
    echo "mock_wait=$MOCK_WAIT"
} > "$OUT/environment.txt" 2>&1
printf '%s\n' "$(sw_vers 2>&1 || true)" >> "$OUT/environment.txt"
say "coletando environment/simctl (timeouts de 30s)"
printf '%s\n' "--- simctl runtimes ---" >> "$OUT/environment.txt"
run_timeout 30 xcrun simctl list runtimes >> "$OUT/environment.txt" 2>&1 || true
printf '%s\n' "--- simctl devices (available) ---" >> "$OUT/environment.txt"
run_timeout 30 xcrun simctl list devices available >> "$OUT/environment.txt" 2>&1 || true
if [[ -f "$ROOT/build/simulator-build.log" ]]; then
    cp "$ROOT/build/simulator-build.log" "$OUT/build.txt"
fi

# Escolhe um iPhone simulator disponAvel (ou o nome/UDID pedido).
# O JSON A lido do xcrun via stdin (sem subprocess no Python: funciona tambAm
# em dry-runs com shims e nAo depende de PATH do Python).
DEVICES_JSON=$(run_timeout 45 xcrun simctl list -j devices available 2>>"$OUT/environment.txt") || \
    fail "xcrun simctl list (devices) falhou/timeout (veja environment.txt)"
UDID=$(printf '%s' "$DEVICES_JSON" | python3 -c '
import json
import re
import sys

requested = sys.argv[1] if len(sys.argv) > 1 else ""
data = json.load(sys.stdin)

def runtime_order(runtime):
    m = re.search(r"iOS-(\d+)(?:-(\d+))?", runtime)
    major = int(m.group(1)) if m else 999
    minor = int(m.group(2) or 0) if m else 0
    # Prefer iOS 18.x (Xcode 16.4/macos-15); depois <18; depois >18
    bucket = 0 if major == 18 else (1 if major < 18 else 2)
    return (bucket, major, minor, runtime)

candidates = []
for runtime, devices in (data.get("devices") or {}).items():
    for dev in devices:
        if not dev.get("isAvailable", True):
            continue
        name = dev.get("name", "")
        udid = dev.get("udid", "")
        if not udid:
            continue
        if requested and requested == udid:
            print(udid)
            sys.exit(0)
        candidates.append((runtime_order(runtime), name, udid, runtime))
candidates.sort(key=lambda c: (c[0], c[1], c[2]))
if requested:
    for _, name, udid, _ in candidates:
        if name == requested:
            print(udid)
            sys.exit(0)
    sys.stderr.write("device requested not found/available: " + requested + "\n")
    sys.exit(2)
preferred = [
    "iPhone 16", "iPhone 16 Pro", "iPhone 15", "iPhone 15 Pro",
    "iPhone 14", "iPhone 14 Pro", "iPhone 13", "iPhone 12", "iPhone SE (3rd generation)",
]
for wanted in preferred:
    for _, name, udid, _ in candidates:
        if name == wanted:
            print(udid)
            sys.exit(0)
for _, name, udid, _ in candidates:
    if name.startswith("iPhone"):
        print(udid)
        sys.exit(0)
sys.stderr.write("nenhum iPhone simulator disponivel; rode xcrun simctl list devices available\n")
sys.exit(4)
' "$DEVICE_REQ") || fail "nAo foi possAvel escolher um iPhone simulator (veja environment.txt; instale um runtime iOS no Xcode)"
[[ -n "$UDID" ]] || fail "UDID do simulador vazio"
DEVICE_RUNTIME=$(printf '%s' "$DEVICES_JSON" | python3 -c '
import json, sys
udid = sys.argv[1]
data = json.load(sys.stdin)
for runtime, devices in (data.get("devices") or {}).items():
    for dev in devices:
        if dev.get("udid") == udid:
            print(runtime); sys.exit(0)
' "$UDID" || true)

DEVICE_NAME=$(xcrun simctl list devices available 2>/dev/null | grep -F "$UDID" | head -n 1 | sed 's/^[[:space:]]*//' || true)
{
    echo "udid=$UDID"
    echo "name=$DEVICE_NAME"
    echo "requested=$DEVICE_REQ"
    echo "erase=$ERASE"
    echo "wait_seconds=$WAIT_SECONDS"
    echo "mock_enabled=$MOCK_ENABLED"
    echo "mock_wait=$MOCK_WAIT"
    echo "runtime=$DEVICE_RUNTIME"
} > "$OUT/device.txt"
say "device escolhido: $DEVICE_NAME udid=$UDID runtime=$DEVICE_RUNTIME erase=$ERASE"

# Estado limpo (sem Keychain/UserDefaults de execuAAes anteriores) e boot.
# Todas as chamadas crAticas tAam timeout (run_timeout): nunca ficar pendurado
# 15+ min num bootstatus/erase/screenshot no runner.
run_timeout 30 xcrun simctl shutdown "$UDID" >> "$OUT/simulator.log" 2>&1 || true
if [[ "$ERASE" == 1 ]]; then
    say "erase do simulador (timeout 45s)"
    if ! run_timeout 45 xcrun simctl erase "$UDID" >> "$OUT/simulator.log" 2>&1; then
        say "warning: simctl erase falhou/timeout; seguindo com o dispositivo existente"
        echo "warning: simctl erase falhou/timeout; seguindo com o dispositivo existente" >> "$OUT/simulator.log"
    fi
fi
say "boot do simulador"
run_timeout 30 xcrun simctl boot "$UDID" >> "$OUT/simulator.log" 2>&1 || true
say "aguardando boot (bootstatus, timeout 150s)..."
if run_timeout 150 xcrun simctl bootstatus "$UDID" -b >> "$OUT/simulator.log" 2>&1; then
    say "bootstatus OK"
else
    BOOT_RC=$?
    say "warning: bootstatus rc=$BOOT_RC (timeout/falha); checando estado do device"
    if run_timeout 15 xcrun simctl list devices 2>/dev/null | grep -F "$UDID" | grep -F "(Booted)" >/dev/null 2>&1; then
        say "device estA Booted; seguindo (bootstatus nAo confirmou)"
    else
        fail "o simulator nAo terminou o boot em ~180s (veja environment.txt/simulator.log; tente device=iPhone 16 ou outro runtime)"
    fi
fi
# O bootstatus pode terminar antes de o SpringBoard estar realmente pronto
# para aceitar o primeiro launch (cold start). Espera o SpringBoard aparecer no
# launchctl e da uma folga curta; se nao aparecer, segue mesmo assim.
say "aguardando SpringBoard (ate ~60s)..."
SPRINGBOARD_READY=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if run_timeout 5 xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -F "com.apple.SpringBoard" >/dev/null 2>&1; then
        SPRINGBOARD_READY=1
        break
    fi
    sleep 2
done
say "SpringBoard ready=$SPRINGBOARD_READY"
sleep 3

# Barra de status limpa para os screenshots (best effort).
run_timeout 20 xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 \
    --wifiBars 3 --cellularBars 4 >> "$OUT/simulator.log" 2>&1 || true
run_timeout 20 xcrun simctl uninstall "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true

say "instalando $APP em $UDID"
set +e
run_timeout 120 xcrun simctl install "$UDID" "$APP" > "$OUT/logs/install.txt" 2>&1
INSTALL_RC=$?
set -e
if [[ "$INSTALL_RC" != 0 ]]; then
    cat "$OUT/logs/install.txt" >&2
    say "install falhou/timeout rc=$INSTALL_RC; coletando log"
    run_timeout 40 xcrun simctl spawn "$UDID" log show --last 2m --style compact \
        --predicate "eventMessage CONTAINS[c] \"ExternalIOS\" OR eventMessage CONTAINS[c] \"$BUNDLE_ID\"" \
        > "$OUT/logs/install-app-log.txt" 2>&1 || true
    fail "simctl install falhou/timeout (rc=$INSTALL_RC; veja logs/install.txt e logs/install-app-log.txt)"
fi
cat "$OUT/logs/install.txt"

app_running() {
    run_timeout 12 xcrun simctl spawn "$UDID" launchctl list > "$OUT/launchctl-latest.txt" 2>/dev/null || return 1
    grep -F "$BUNDLE_ID" "$OUT/launchctl-latest.txt" >/dev/null 2>&1
}

PASS_SUMMARY="$OUT/pass-results.txt"
: > "$PASS_SUMMARY"
FAILED_PASSES=""

# run_pass <nome> <segundos> <mock 0|1> <tela> [static_bg 0|1] [access] [suppress_prompt 0|1] [debug_modal]
run_pass() {
    local name="$1" wait="$2" mock="$3" screen="$4" static_bg="${5:-1}"
    local access="${6:-}" suppress="${7:-0}" modal="${8:-}"
    local dir="$OUT/logs/$name" shots="$OUT/screenshots/$name"
    mkdir -p "$dir" "$shots"
    echo ""
    say "== passada: $name (wait=${wait}s mock=$mock screen=${screen:-none} static_bg=$static_bg access=${access:-none} suppress=${suppress}) =="

    run_timeout 20 xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
    sleep 1

    local log_pid launch_out launch_rc app_pid launch_args_display
    xcrun simctl spawn "$UDID" log stream --style compact --level info \
        --predicate 'process == "ExternalIOS"' \
        > "$dir/log-stream.txt" 2>&1 &
    log_pid=$!
    sleep 1

    local launch_env=()
    if [[ "$mock" == 1 ]]; then
        launch_args_display="EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=$screen EX_DEBUG_STATIC_BG=$static_bg"
        launch_env=(env SIMCTL_CHILD_EX_DEBUG_MOCK=1
            SIMCTL_CHILD_EX_DEBUG_SCREEN="$screen"
            SIMCTL_CHILD_EX_DEBUG_STATIC_BG="$static_bg")
        if [[ -n "$access" ]]; then
            launch_env+=(SIMCTL_CHILD_EX_DEBUG_ACCESS="$access")
            launch_args_display="$launch_args_display EX_DEBUG_ACCESS=$access"
        fi
        if [[ "$suppress" == 1 ]]; then
            launch_env+=(SIMCTL_CHILD_EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1)
            launch_args_display="$launch_args_display EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1"
        fi
        if [[ -n "$modal" ]]; then
            launch_env+=(SIMCTL_CHILD_EX_DEBUG_MODAL="$modal")
            launch_args_display="$launch_args_display EX_DEBUG_MODAL=$modal"
        fi
    else
        launch_args_display="(sem env de debug a Login real sem credenciais)"
    fi
    : > "$dir/launch-attempts.txt"
    local attempt=0 max_attempts=$((LAUNCH_RETRIES + 1))
    launch_rc=1
    launch_out=""
    set +e
    while [[ "$attempt" -lt "$max_attempts" ]]; do
        attempt=$((attempt + 1))
        if [[ "$mock" == 1 ]]; then
            launch_out=$(run_timeout "$LAUNCH_TIMEOUT" "${launch_env[@]}" \
                xcrun simctl launch "$UDID" "$BUNDLE_ID" 2>&1)
            launch_rc=$?
        else
            launch_out=$(run_timeout "$LAUNCH_TIMEOUT" xcrun simctl launch "$UDID" "$BUNDLE_ID" 2>&1)
            launch_rc=$?
        fi
        printf 'attempt=%s rc=%s output=%s\n' "$attempt" "$launch_rc" "$launch_out" >> "$dir/launch-attempts.txt"
        say "launch tentativa $attempt/$max_attempts rc=$launch_rc: $launch_out"
        if [[ "$launch_rc" == 0 ]]; then
            break
        fi
        # O simctl launch pode estourar o timeout do cliente mas o app ja estar
        # vivo (cold start do SpringBoard); nesse caso seguimos com a passada.
        if app_running; then
            say "app vivo apesar do timeout do simctl launch; seguindo"
            launch_rc=0
            launch_out="${launch_out} (app vivo; launchctl list ok)"
            break
        fi
        if [[ "$attempt" -lt "$max_attempts" ]]; then
            say "launch tentativa $attempt falhou/timeout; aguardando 5s e tentando de novo"
            sleep 5
            run_timeout 15 xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
        fi
    done
    set -e
    printf '%s\n' "$launch_out" > "$dir/launch.txt"
    printf 'env=%s\nrc=%s\nattempts=%s\nlaunch_timeout=%s\noutput=%s\n' "$launch_args_display" "$launch_rc" "$attempt" "$LAUNCH_TIMEOUT" "$launch_out" > "$dir/launch-info.txt"
    echo "launch rc=$launch_rc (attempts=$attempt/$max_attempts): $launch_out"
    app_pid=$(printf '%s\n' "$launch_out" | sed -n 's/.*: \([0-9][0-9]*\).*/\1/p' | tail -n 1 || true)
    if [[ -z "$app_pid" || "$app_pid" == "$attempt" || "$app_pid" == "$LAUNCH_TIMEOUT" ]]; then
        app_pid=$(grep -F "$BUNDLE_ID" "$OUT/launchctl-latest.txt" 2>/dev/null | awk '{print $1}' | grep -E '^[0-9]+$' | head -n 1 || true)
    fi

    local times="2 5 10 20 30"
    if [[ "$wait" -gt 30 ]]; then times="$times $wait"; fi
    local prev=0 alive_end="unknown" t delay shot bytes
    : > "$dir/process-state.txt"
    for t in $times; do
        if [[ "$t" -gt "$wait" ]]; then break; fi
        delay=$((t - prev))
        if [[ "$delay" -gt 0 ]]; then sleep "$delay"; fi
        prev=$t
        shot="$shots/screenshot-${t}s.png"
        if run_timeout 25 xcrun simctl io "$UDID" screenshot "$shot" >> "$dir/screenshot.log" 2>&1 && [[ -s "$shot" ]]; then
            bytes=$(wc -c < "$shot" | tr -d ' ')
            say "screenshot ${t}s: ${bytes} bytes"
        else
            say "warning: screenshot ${t}s falhou/timeout" >&2
        fi
        if app_running; then
            echo "${t}s alive=yes" >> "$dir/process-state.txt"
            alive_end="yes"
        else
            echo "${t}s alive=no" >> "$dir/process-state.txt"
            alive_end="no"
        fi
    done

    sleep 1
    if app_running; then alive_end="yes"; else alive_end="no"; fi
    echo "end alive=$alive_end (wait=${wait}s)" >> "$dir/process-state.txt"

    kill -TERM "$log_pid" 2>/dev/null || true
    sleep 1
    kill -KILL "$log_pid" 2>/dev/null || true
    wait "$log_pid" 2>/dev/null || true
    say "coletando logs/crash da passada $name (timeout 45s)"
    run_timeout 45 xcrun simctl spawn "$UDID" log show --last 3m --style compact \
        --predicate 'process == "ExternalIOS"' \
        > "$dir/app-log-show.txt" 2>&1 || true
    run_timeout 15 xcrun simctl spawn "$UDID" launchctl list > "$dir/launchctl-end.txt" 2>&1 || true
    run_timeout 10 xcrun simctl spawn "$UDID" ps -A > "$dir/ps-end.txt" 2>&1 || true

    local shot_count
    shot_count=$(find "$shots" -maxdepth 1 -type f -name '*.png' | wc -l | tr -d ' ')
    {
        echo "pass=$name"
        echo "wait_seconds=$wait"
        echo "mock=$mock"
        echo "screen=${screen:-none}"
        echo "static_bg=$static_bg"
        echo "launch_rc=$launch_rc"
        echo "launch_attempts=$attempt"
        echo "launch_timeout_seconds=$LAUNCH_TIMEOUT"
        echo "app_pid=${app_pid:-unknown}"
        echo "alive_at_end=$alive_end"
        echo "screenshots=$shot_count"
        echo "screenshots_dir=$shots"
        echo "logs_dir=$dir"
    } >> "$PASS_SUMMARY"

    if [[ "$launch_rc" != 0 || "$shot_count" -eq 0 ]]; then
        FAILED_PASSES="$FAILED_PASSES $name"
    fi
}

# 1) Login real (sem credenciais, sem env). A a reproduAAo do usuArio.
run_pass "login" "$WAIT_SECONDS" 0 "" 0

# 2-4) Estados mock (se ios-core/ios-ui tiverem implementado EX_DEBUG_*).
if [[ "$MOCK_ENABLED" == 1 ]]; then
    run_pass "mock-login" "$MOCK_WAIT" 1 "login" 1
    run_pass "mock-home" "$MOCK_WAIT" 1 "home" 1
    if [[ "$VISUAL_PASSES" == 1 ]]; then
        # Home rolada ao fim: cards de baixo/toggles (EX_DEBUG_SCREEN=home-bottom).
        run_pass "mock-home-bottom" "$MOCK_WAIT" 1 "home-bottom" 1
    fi
    run_pass "mock-account" "$MOCK_WAIT" 1 "account" 1
    # design/QA: Conta rolada ate o fim (CTA carrier/diagnostico/Produto);
    # EX_DEBUG_SCREEN=account-bottom faz setContentOffset no viewDidAppear.
    run_pass "mock-account-bottom" "$MOCK_WAIT" 1 "account-bottom" 1
    if [[ "$VISUAL_PASSES" == 1 ]]; then
        # task-38: modal real com nome fake; EX_DEBUG_MODAL=injected|restored
        # (sem servico/toggle/backup real no mock).
        run_pass "mock-modal-injected" "$MOCK_WAIT" 1 "home" 1 "" 0 "injected"
        run_pass "mock-modal-restore" "$MOCK_WAIT" 1 "home" 1 "" 0 "restored"
    else
        echo "passadas visuais home-bottom/modal desligadas (EXTERNAL_SIM_VISUAL_PASSES=0)"
    fi
    if [[ "$STATE_PASSES" == 1 ]]; then
        # Estados visuais simulator-only (EX_DEBUG_ACCESS no EXSession mock;
        # nenhum kernel/bad_query roda no simulador). Home NeedsCarrier com e
        # sem o auto-prompt; Home/Conta NeedsKernel (banner + CTA).
        run_pass "mock-needs-carrier" "$MOCK_WAIT" 1 "home" 1 "needsCarrier" 1
        run_pass "mock-needs-carrier-alert" "$MOCK_WAIT" 1 "home" 1 "needsCarrier" 0
        run_pass "mock-needs-kernel" "$MOCK_WAIT" 1 "home" 1 "needsKernel" 1
        run_pass "mock-needs-kernel-account" "$MOCK_WAIT" 1 "account" 1 "needsKernel" 1
        # design: Conta rolada no estado NeedsKernel (badge/CTA power/ROTA/diagnostico)
        run_pass "mock-needs-kernel-account-bottom" "$MOCK_WAIT" 1 "account-bottom" 1 "needsKernel" 1
    else
        echo "passadas de estado (needsCarrier/needsKernel) desligadas (EXTERNAL_SIM_STATE_PASSES=0)"
    fi
else
    echo "passadas mock desligadas (EXTERNAL_SIM_MOCK=0)"
fi

# Crash logs (de todas as passadas) e estado final.
for dir in \
    "$HOME/Library/Logs/DiagnosticReports" \
    "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Logs/CrashReporter" \
    "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Logs/DiagnosticReports" \
    "$HOME/Library/Logs/CoreSimulator/$UDID"; do
    [[ -d "$dir" ]] || continue
    find "$dir" -maxdepth 4 -type f -mmin -30 \( -iname '*ExternalIOS*' -o -iname '*.ips' -o -iname '*.crash' \) \
        -exec cp {} "$OUT/crash/" \; 2>/dev/null || true
done
run_timeout 15 xcrun simctl spawn "$UDID" ps -A > "$OUT/ps-end.txt" 2>&1 || true
run_timeout 15 xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" > "$OUT/app-container.txt" 2>&1 || true

SHOT_COUNT=$(find "$OUT/screenshots" -type f -name '*.png' | wc -l | tr -d ' ')
CRASH_COUNT=$(find "$OUT/crash" -maxdepth 1 -type f | wc -l | tr -d ' ')
{
    echo "date_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "commit=$(sed -n 's/^commit=//p' "$OUT/environment.txt" | head -n 1)"
    echo "app=$APP"
    echo "bundle_id=$BUNDLE_ID"
    echo "device_udid=$UDID"
    echo "device_name=$DEVICE_NAME"
    echo "login_wait_seconds=$WAIT_SECONDS"
    echo "mock_enabled=$MOCK_ENABLED"
    echo "mock_wait_seconds=$MOCK_WAIT"
    echo "total_screenshots=$SHOT_COUNT"
    echo "crash_logs=$CRASH_COUNT"
    echo "failed_passes=${FAILED_PASSES:-none}"
    echo "artifacts_dir=$OUT"
    echo "screenshots_dir=$OUT/screenshots"
    echo ""
    echo "--- passadas ---"
    cat "$PASS_SUMMARY"
    echo ""
    echo "logs: logs/<pass>/{launch.txt,launch-info.txt,app-log-show.txt,log-stream.txt,process-state.txt,launchctl-end.txt,ps-end.txt}"
} > "$OUT/summary.txt"
cat "$OUT/summary.txt"

# Deixa o simulador encerrado (nAo afeta os artefatos).
run_timeout 20 xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
run_timeout 30 xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true

if [[ -n "$FAILED_PASSES" ]]; then
    fail "passada(s) com falha de launch/screenshots:${FAILED_PASSES} (veja summary.txt/logs)"
fi
echo "SIMULATOR smoke OK: $SHOT_COUNT screenshots, $CRASH_COUNT crash log(s), passadas: $(sed -n 's/^pass=//p' "$PASS_SUMMARY" | tr '\n' ' ')"
echo "artefatos: $OUT"
