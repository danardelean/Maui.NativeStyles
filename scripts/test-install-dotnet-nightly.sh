#!/usr/bin/env bash
# Tests for install-dotnet-nightly.sh that need no Microsoft download: the pure functions, end-to-end runs on fake SDK folders (a fake
# `dotnet` that logs its calls) with the real RC1-band manifests from nuget.org, and the same against a local server that
# stands for the feeds, GitHub and the SDK hosts. Nothing depends on which channels exist or what they publish today.
# Needs curl, unzip, perl, python3 and access to nuget.org and GitHub.
#   scripts/test-install-dotnet-nightly.sh
set -uo pipefail
SCRIPT="${1:-$(dirname "$0")/install-dotnet-nightly.sh}"
SCRIPT="$(cd "$(dirname "$SCRIPT")" && pwd)/$(basename "$SCRIPT")"
pass=0; fail=0
ok()   { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf '  FAIL %s\n       got: %s\n' "$1" "$2"; }
check() { # name expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected: $2)" "$3"; fi
}

echo "== functions"
# shellcheck source=/dev/null
source "$SCRIPT"; set +e   # the script sets -e when sourced
check "band rc.2"        "11.0.100-rc.2"      "$(band_of 11.0.100-rc.2.26504.105)"
check "band rtm"         "11.0.100"           "$(band_of 11.0.100-rtm.26480.113)"
check "band preview"     "11.0.100-preview.7" "$(band_of 11.0.100-preview.7.26380.1)"
check "band alpha 12"    "12.0.100-alpha.1"   "$(band_of 12.0.100-alpha.1.26480.102)"
check "band release"     "11.0.100"           "$(band_of 11.0.100)"
check "band 2xx"         "11.0.200-rc.1"      "$(band_of 11.0.201-rc.1.26500.1)"
check "label rc.2"       "rc.2"               "$(label_of 11.0.100-rc.2)"
check "label none"       ""                   "$(label_of 11.0.100)"
check "major"            "11"                 "$(major_of 11.0.100-rc.2.26504.105)"
check "band 2xx daily: the build number is no lane" "11.0.200" "$(band_of 11.0.200-preview.26610.126)"
check "band servicing"   "11.0.100"           "$(band_of 11.0.102)"
check "bands for rc.2: its own"   "11.0.100-rc.2"     "$(bands_for 11.0.100-rc.2 | tr '\n' ' ' | sed 's/ $//')"
check "bands for 2xx: 1xx after it" "11.0.200 11.0.100" "$(bands_for 11.0.200 | tr '\n' ' ' | sed 's/ $//')"
check "bands for 2xx rc" "11.0.200-rc.1 11.0.100" "$(bands_for 11.0.200-rc.1 | tr '\n' ' ' | sed 's/ $//')"
lanes() { local l="$1" v; shift; for v in "$@"; do echo "$v" | grep -q -E -- "$(lane_pattern "$l")" && printf 'y' || printf 'n'; done; }
check "lane rc.2: rc.2, not p2, rc.20 or a main build" "yynnn" "$(lanes rc.2 37.2.0-rc.2.84 27.0.12212-net11-rc.2 27.0.11720-net11-p2 11.0.0-rc.20.1 37.99.0-preview.1.4)"
check "lane preview.2: preview.2 and -p2, not p20"     "yynn"  "$(lanes preview.2 11.0.100-preview.2.1 27.0.11720-net11-p2 27.0.1-net11-p20 37.2.0-rc.2.84)"
check "release band: no lane" "" "$(lane_pattern "")"
check "url_version: daily"     "12.0.100-alpha.1.5" "$(url_version https://x/Sdk/12.0.100-alpha.1.5/dotnet-sdk-12.0.100-alpha.1.5-linux-x64.tar.gz)"
check "url_version: final number, with its build" "11.0.102 (build 11.0.102-servicing.5)" "$(url_version https://x/Sdk/11.0.102-servicing.5/dotnet-sdk-11.0.102-linux-x64.tar.gz)"
check "flat nuget.org"   "https://api.nuget.org/v3-flatcontainer" "$(flat https://api.nuget.org/v3/index.json)"
check "flat dnceng"      "https://pkgs.dev.azure.com/dnceng/public/_packaging/dotnet11/nuget/v3/flat2" "$(flat https://pkgs.dev.azure.com/dnceng/public/_packaging/dotnet11/nuget/v3/index.json)"
check "pick rc over preview" "11.0.0-rc.2.26504.105	B" "$(printf '11.0.0-preview.7.26471.7\tA\n11.0.0-rc.2.26504.105\tB\n11.0.0-rc.2.26480.1\tC\n' | pick_highest)"
check "pick core"        "27.0.12211-net11-rc.2	B" "$(printf '26.5.12253-net11-rc.2\tA\n27.0.12211-net11-rc.2\tB\n27.0.12195-net11-rc.2\tC\n' | pick_highest)"
check "pick release > rc" "11.0.0	B" "$(printf '11.0.0-rc.2.26504.105\tA\n11.0.0\tB\n' | pick_highest)"
check "pick build number" "11.0.100-rc.2.26502.119	B" "$(printf '11.0.100-rc.2.26425.128\tA\n11.0.100-rc.2.26502.119\tB\n' | pick_highest)"
check "pick empty"       ""                   "$(printf '' | pick_highest)"
t="$(mktemp -d)"; mkdir -p "$t/2026 Projects/sdk/11.0.100-rc.2.1" "$t/2026 Projects/sdk/11.0.100-rc.2.10" "$t/2026 Projects/sdk/11.0.100-rc.2.9"
check "newest_dir: a space in the path"  "11.0.100-rc.2.10"  "$(newest_dir "$t/2026 Projects/sdk")"
rm -rf "${t:?}"
check "newest public .NET 10 runtime (nuget.org)" "10.0." "$(newest_public_runtime 10 | cut -c1-5)"
check "newest public .NET 10 runtime is a release" "" "$(newest_public_runtime 10 | grep -- - || true)"
# a major with no release yet (the previous major of an alpha SDK): empty, and not a pipefail exit
check "no public .NET 99 runtime: empty, no failure" "ok:" "$(r="$(newest_public_runtime 99)" && echo "ok:$r")"

echo "== channels (network: GitHub and aka.ms; only the shape is checked)"
channels="$("$SCRIPT" --list-channels 2>&1)"
echo "$channels" | sed 's/^/     | /'
check "header"            "channel              current daily SDK" "$(echo "$channels" | head -1)"
check "some channel has a daily" "yes" "$(echo "$channels" | tail -n +2 | grep -q -v ' ?$' && echo yes)"
check "channel names look like channels" "" "$(echo "$channels" | tail -n +2 | cut -d' ' -f1 | grep -v -E '^[0-9]+\.[0-9]+\.[0-9]xx(-[a-z0-9]+)?$' || true)"
check "versions are versions or ?, never a web page" "" "$(echo "$channels" | tail -n +2 | awk '{print $2}' | grep -v -E '^(\?|[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?)$' || true)"
check "channel_version: unknown channel gives ?" "?" "$(channel_version no.such.channel)"

echo "== --help"
help="$("$SCRIPT" --help)"
check "every option main takes is described" "" "$(sed -n '/^main() {/,$p' "$SCRIPT" | grep -o -E '^ +(-[a-z]\|)?--[a-z-]+\)' | grep -o -E -- '--[a-z-]+' | while read -r o; do echo "$help" | grep -q -E -- "^ +(-[a-z], )?$o( |\$)" || echo "$o"; done)"

echo "== channel required"
msg="$("$SCRIPT" --no-global-json 2>&1)"; rc=$?
check "no channel: exit 1" "1" "$rc"
check "no channel: points at --list-channels" "1" "$(echo "$msg" | grep -c -- '--channel .*--list-channels')"
check "no dated default anywhere" "" "$(grep -n -E '[0-9]+\.[0-9]+\.[0-9]{3}[-.][a-z0-9.]*[0-9]{5}' "$SCRIPT" || true)"

echo "== compat manifest patch"
t="$(mktemp -d)"
mkdir -p "$t/sdk-manifests/11.0.100-rc.2/microsoft.net.workload.mono.toolchain.net10/11.0.100-rc.2.1"
cat > "$t/sdk-manifests/11.0.100-rc.2/microsoft.net.workload.mono.toolchain.net10/11.0.100-rc.2.1/WorkloadManifest.json" <<'JSON'
{ "version": "10.0.99", "packs": { "Microsoft.NETCore.App.Runtime.Mono.android-x64": { "kind": "framework", "version": "10.0.99" }, "Microsoft.NET.Runtime.MonoAOTCompiler.Task": { "kind": "Sdk", "version": "10.0.99" } } }
JSON
out="$(patch_compat_manifests "$t" 10 10.0.12)"
check "patch logs"       "  compat manifest microsoft.net.workload.mono.toolchain.net10: .NET 10.0.99 -> 10.0.12" "$out"
check "patch applied"    "0" "$(grep -c 10.0.99 "$t/sdk-manifests/11.0.100-rc.2/microsoft.net.workload.mono.toolchain.net10/11.0.100-rc.2.1/WorkloadManifest.json")"
check "patch count"      "3" "$(grep -o 10.0.12 "$t/sdk-manifests/11.0.100-rc.2/microsoft.net.workload.mono.toolchain.net10/11.0.100-rc.2.1/WorkloadManifest.json" | wc -l | tr -d ' ')"
out="$(patch_compat_manifests "$t" 10 10.0.12)"
check "patch idempotent" "" "$out"
out="$(patch_compat_manifests "$t" 10 10.0.13)"
check "public runtime left alone (10.0.12 is older than 10.0.13)" "" "$out"
check "public runtime still referenced" "3" "$(grep -o 10.0.12 "$t/sdk-manifests/11.0.100-rc.2/microsoft.net.workload.mono.toolchain.net10/11.0.100-rc.2.1/WorkloadManifest.json" | wc -l | tr -d ' ')"
out="$(patch_compat_manifests "$t" 10 10.0.13 force)"
check "explicit version always applied" "  compat manifest microsoft.net.workload.mono.toolchain.net10: .NET 10.0.12 -> 10.0.13" "$out"
check "newer_than" "1 0 0" "$( (newer_than 10.0.13 10.0.12 && echo -n 1 || echo -n 0); echo -n ' '; (newer_than 10.0.12 10.0.13 && echo -n 1 || echo -n 0); echo -n ' '; (newer_than 10.0.12 10.0.12 && echo 1 || echo 0) )"
rm -rf "${t:?}"

echo "== end to end on a fake SDK folder (manifests from nuget.org, RC1 band)"
root="$(mktemp -d)"; cd "$root"
SDKV="11.0.100-rc.1.26451.107"
mkdir -p ".dotnet/sdk/$SDKV" .dotnet/sdk/11.0.100-preview.7.26380.1 .dotnet/shared/Microsoft.NETCore.App/11.0.0-rc.1.1 .dotnet/shared/Microsoft.NETCore.App/11.0.0-preview.7.1 .dotnet/host/fxr/11.0.0-rc.1.1
printf 'Microsoft.NET.Sdk.Android\nMicrosoft.NET.Sdk.iOS\nMicrosoft.NET.Sdk.Maui\nMicrosoft.NET.Workload.Mono.ToolChain.Current\nMicrosoft.NET.Workload.Mono.ToolChain.net10\nnot.a.real.manifest\n' > ".dotnet/sdk/$SDKV/KnownWorkloadManifests.txt"
# stale baseline manifest in an older band folder, as a daily SDK ships it
mkdir -p .dotnet/sdk-manifests/11.0.100-preview.6/microsoft.net.sdk.ios/26.5.11720-net11-p6
echo '{ "version": "26.5.11720-net11-p6" }' > .dotnet/sdk-manifests/11.0.100-preview.6/microsoft.net.sdk.ios/26.5.11720-net11-p6/WorkloadManifest.json
# pins left by an earlier install, where the SDK keeps them: metadata/workloads/<ProcessArchitecture>/<band>/InstallState
for a in Arm64 X64; do mkdir -p ".dotnet/metadata/workloads/$a/11.0.100-rc.1/InstallState" && echo '{}' > ".dotnet/metadata/workloads/$a/11.0.100-rc.1/InstallState/default.json"; done
# an older version of a manifest in the band folder, as a previous run leaves it: the update must replace it
mkdir -p .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.ios/26.5.12000-net11-rc.1
echo '{ "version": "26.5.12000-net11-rc.1" }' > .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.ios/26.5.12000-net11-rc.1/WorkloadManifest.json
# fake dotnet: logs every call, answers `workload list`
cat > .dotnet/dotnet <<'SH'
#!/usr/bin/env bash
echo "$PWD :: $*" >> "$FAKE_LOG"
case "$1 $2" in "workload list") echo "Installed Workload Id    Manifest Version"; echo "maui-android             fake" ;; esac
SH
chmod +x .dotnet/dotnet
export FAKE_LOG="$root/dotnet-calls.log"; : > "$FAKE_LOG"
# an old global.json pinning another version, which must not disturb the run
echo '{ "sdk": { "version": "11.0.100-preview.7.26380.1", "paths": [ ".dotnet", "$host$" ] } }' > global.json

run1="$("$SCRIPT" --skip-sdk --no-default-feeds --maui-branch none --feeds https://api.nuget.org/v3/index.json --workloads android,maui-android 2>&1)"; rc=$?
echo "$run1" | sed 's/^/     | /'
check "exit code"            "0" "$rc"
check "SDK picked (newest in folder, not the pinned one)" "SDK $SDKV (band 11.0.100-rc.1) in $root/.dotnet" "$(echo "$run1" | grep '^SDK ')"
check "ios manifest placed"  "26.5.12194-net11-rc.1" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.ios)"
check "older ios manifest version replaced (update)" "1" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.ios | wc -l | tr -d ' ')"
check "ios manifest files"   "WorkloadManifest.json WorkloadManifest.targets" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.ios/*/ | grep -v Dependencies | tr '\n' ' ' | sed 's/ $//')"
check "android manifest placed" "37.0.0-rc.1.2257" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.android)"
check "maui manifest placed" "11.0.0-rc.1.26451.6" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.sdk.maui)"
check "toolchain manifest placed" "11.0.100-rc.1.26425.128" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.workload.mono.toolchain.current)"
check "unknown manifest reported" "1" "$(echo "$run1" | grep -c 'not.a.real.manifest: no not.a.real.manifest.manifest-11.0.100-rc.1 on any feed')"
check "stale baseline untouched" "26.5.11720-net11-p6" "$(ls .dotnet/sdk-manifests/11.0.100-preview.6/microsoft.net.sdk.ios)"
check "install state pins removed (every architecture folder)" "0" "$(find .dotnet/metadata/workloads -name default.json | wc -l | tr -d ' ')"
check "net10 compat manifest is public already (no patch line)" "0" "$(echo "$run1" | grep -c 'compat manifest')"
check "net10 compat packs left at the manifest's own public runtime" "10.0.12" "$(python3 -I -c 'import json,sys; print(" ".join(sorted({p["version"] for p in json.load(open(sys.argv[1]))["packs"].values()})))' .dotnet/sdk-manifests/11.0.100-rc.1/microsoft.net.workload.mono.toolchain.net10/*/WorkloadManifest.json)"
check "workload install call" "workload install android maui-android --skip-manifest-update --skip-sign-check --source https://api.nuget.org/v3/index.json" "$(grep -o 'workload install.*' "$FAKE_LOG")"
check "dotnet ran outside the repo dir" "0" "$(grep -c "^$root ::" "$FAKE_LOG")"
check "workload clean + list called" "2" "$(grep -c 'workload clean\|workload list' "$FAKE_LOG")"
check "build servers shut down after a refresh" "1" "$(grep -c 'build-server shutdown' "$FAKE_LOG")"
check "global.json re-pinned" "$SDKV" "$(grep -o '11\.0\.100[^"]*' global.json | head -1)"
check "global.json relative path" '"paths": [ ".dotnet", "$host$" ],' "$(grep paths global.json | sed 's/^ *//')"
check "old SDK not pruned without --prune" "2" "$(ls .dotnet/sdk | wc -l | tr -d ' ')"
check "workload command hint" "1" "$(echo "$run1" | grep -c "use $root/.dotnet/dotnet workload list")"

echo "== second run: idempotent, --manifests-only, --no-global-json, --prune"
rm -f global.json; : > "$FAKE_LOG"
run2="$("$SCRIPT" --skip-sdk --no-default-feeds --maui-branch none --feeds https://api.nuget.org/v3/index.json --manifests-only --no-global-json --prune 2>&1)"; rc=$?
check "exit code"            "0" "$rc"
check "manifests present, not re-downloaded" "5" "$(echo "$run2" | grep -c '(present)')"
check "no dotnet call"       "0" "$(wc -l < "$FAKE_LOG" | tr -d ' ')"
run2b="$("$SCRIPT" --skip-sdk --no-default-feeds --maui-branch none --feeds https://api.nuget.org/v3/index.json --no-global-json 2>&1)"
check "no workloads: hint instead of install" "1" "$(echo "$run2b" | grep -c 'No workloads requested (-w). Later: .*/.dotnet/dotnet workload install <id> --skip-manifest-update --skip-sign-check --source https://api.nuget.org/v3/index.json')"
check "no workloads: still no dotnet call" "0" "$(wc -l < "$FAKE_LOG" | tr -d ' ')"
check "no global.json"       "" "$(ls global.json 2>/dev/null)"
check "pruned old sdk"       "$SDKV" "$(ls .dotnet/sdk)"
check "pruned old runtime"   "11.0.0-rc.1.1" "$(ls .dotnet/shared/Microsoft.NETCore.App)"
check "prune logged"         "2" "$(echo "$run2" | grep -c pruning)"

echo "== update: a newer SDK appears in the folder"
NEWV="11.0.100-rc.1.26470.101"
mkdir -p ".dotnet/sdk/$NEWV" && cp ".dotnet/sdk/$SDKV/KnownWorkloadManifests.txt" ".dotnet/sdk/$NEWV/"
run2c="$("$SCRIPT" --skip-sdk --no-default-feeds --maui-branch none --feeds https://api.nuget.org/v3/index.json --manifests-only --prune 2>&1)"; rc=$?
check "exit code"            "0" "$rc"
check "newer SDK picked"     "SDK $NEWV (band 11.0.100-rc.1) in $root/.dotnet" "$(echo "$run2c" | grep '^SDK ')"
check "same band: manifests kept" "5" "$(echo "$run2c" | grep -c '(present)')"
check "older SDK pruned"     "$NEWV" "$(ls .dotnet/sdk)"
check "global.json re-pinned to the newer SDK" "$NEWV" "$(grep -o '11\.0\.100[^"]*' global.json | head -1)"
SDKV="$NEWV"

echo "== --dir outside cwd, --compat-runtime override"
other="$(mktemp -d)"; mkdir -p "$other/sdk/$SDKV" && cp .dotnet/dotnet "$other/dotnet" && printf 'Microsoft.NET.Workload.Mono.ToolChain.net10\n' > "$other/sdk/$SDKV/KnownWorkloadManifests.txt"
run3="$("$SCRIPT" --skip-sdk --dir "$other" --no-default-feeds --maui-branch none --feeds https://api.nuget.org/v3/index.json --manifests-only --compat-runtime 10.0.5 2>&1)"; rc=$?
check "exit code"            "0" "$rc"
check "compat override applied" "1" "$(echo "$run3" | grep -c -- '-> 10.0.5')"
check "global.json absolute path" "\"paths\": [ \"$other\", \"\$host\$\" ]," "$(grep paths global.json | sed 's/^ *//')"
rm -rf "${other:?}"
check "json_escape: backslash, quote, tab" 'a\\b\"c\td' "$(json_escape "$(printf 'a\\b"c\td')")"
odd="$(mktemp -d)/we\"ird\\dir"; mkdir -p "$odd/sdk/$SDKV" && cp .dotnet/dotnet "$odd/dotnet" && printf 'Microsoft.NET.Workload.Mono.ToolChain.net10\n' > "$odd/sdk/$SDKV/KnownWorkloadManifests.txt"
run3b="$("$SCRIPT" --skip-sdk --dir "$odd" --no-default-feeds --maui-branch none --feeds https://api.nuget.org/v3/index.json --manifests-only 2>&1)"; rc=$?
check "quote and backslash in --dir: exit code" "0" "$rc"
check "quote and backslash in --dir: global.json is valid JSON naming the folder" "$odd" "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["sdk"]["paths"][0])' global.json 2>&1)"
out="$("$SCRIPT" --clean --dir "$odd" 2>&1)"; rc=$?
check "quote and backslash in --dir: --clean removes its global.json" "0 no-global.json" "$rc $(ls global.json 2>/dev/null || echo no-global.json)"
rm -rf "${odd%/*}"

echo "== --list-workloads (manifests discovered on nuget.org, RC1 band, no SDK download)"
wm="$(mktemp -d)"
printf '{\n  // a comment\n  "workloads": {\n    "maui": { "packs": [ "a", ], },\n    "runtimes-x": { "abstract": true, },\n  },\n}\n' > "$wm/WorkloadManifest.json"
check "manifest workload ids: comments, trailing commas, abstract skipped" "maui" "$(manifest_workloads "$wm/WorkloadManifest.json" | tr '\n' ' ' | sed 's/ $//')"
rm -rf "${wm:?}"
: > "$FAKE_LOG"
run6="$("$SCRIPT" --list-workloads --version 11.0.100-rc.1.26425.128 --no-default-feeds --feeds https://api.nuget.org/v3/index.json --maui-branch none 2>&1)"; rc=$?
echo "$run6" | sed 's/^/     | /'
check "list-workloads: exit code" "0" "$rc"
check "list-workloads: band from the version" "SDK 11.0.100-rc.1.26425.128 (band 11.0.100-rc.1)" "$(echo "$run6" | grep '^SDK ')"
check "list-workloads: maui manifest found on nuget.org" "  microsoft.net.sdk.maui: 11.0.0-rc.1.26451.6  (nuget.org)" "$(echo "$run6" | grep '^  microsoft.net.sdk.maui:')"
check "list-workloads: maui workloads listed" "1" "$(echo "$run6" | grep -A1 '^  microsoft.net.sdk.maui:' | tail -1 | grep -c -w 'maui')"
check "list-workloads: toolchain workloads listed" "1" "$(echo "$run6" | grep -A1 '^  microsoft.net.workload.mono.toolchain.current:' | tail -1 | grep -c -w 'wasm-tools')"
check "list-workloads: abstract-only manifest says so" "1" "$(echo "$run6" | grep -A1 '^  microsoft.net.workload.emscripten.current:' | tail -1 | grep -c 'abstract workloads only')"
check "list-workloads: no dotnet call" "0" "$(wc -l < "$FAKE_LOG" | tr -d ' ')"
run7="$("$SCRIPT" --list-workloads 2>&1)"; rc=$?
check "list-workloads without a channel: exit 1" "1" "$rc"

echo "== --clean"
echo '{ "sdk": { "version": "x", "paths": [ ".dotnet", "$host$" ] } }' > global.json
out="$("$SCRIPT" --clean 2>&1)"; rc=$?
check "exit code"            "0" "$rc"
check "folder removed"       "" "$(ls -d .dotnet 2>/dev/null)"
check "global.json pointing at it removed" "" "$(ls global.json 2>/dev/null)"
check "clean logs both"      "2" "$(echo "$out" | grep -c '^Removed ')"
mkdir -p notdotnet/stuff; : > notdotnet/stuff/file
out="$("$SCRIPT" --clean --dir notdotnet 2>&1)"; rc=$?
check "refuses a folder that is not a .NET folder: exit 1" "1" "$rc"
check "refuses: folder untouched" "file" "$(ls notdotnet/stuff)"
mkdir -p other-sdk/sdk/1.0.0
echo '{ "sdk": { "paths": [ ".elsewhere", "$host$" ] } }' > global.json
out="$("$SCRIPT" --clean --dir other-sdk 2>&1)"; rc=$?
check "clean by sdk/ marker: exit 0" "0" "$rc"
check "unrelated global.json kept" "global.json" "$(ls global.json)"

cd /; rm -rf "${root:?}"

# ---- the feeds, GitHub and the SDK hosts, from a local server --------------------------------------------------------
srv="$(mktemp -d)"; srv="$(cd "$srv" && pwd -P)"; mkdir -p "$srv/www"
cat > "$srv/server.py" <<'PY'
# serves ./www; /dnceng/down* answers 503; the port goes to ./port
import functools, http.server, os, sys
os.chdir(sys.argv[1])
class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/dnceng/down"): self.send_error(503)
        else: super().do_GET()
    def log_message(self, *a): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory="www"))
with open("port.tmp", "w") as f: f.write(str(server.server_port))
os.rename("port.tmp", "port")
server.serve_forever()
PY
python3 -I "$srv/server.py" "$srv" & server=$!
trap 'kill "$server" 2>/dev/null' EXIT
for _ in $(seq 50); do [ -f "$srv/port" ] && break; sleep 0.1; done
W="http://127.0.0.1:$(cat "$srv/port")"
feed() { mkdir -p "$srv/www/dnceng/$1/nuget/v3" && echo '{}' > "$srv/www/dnceng/$1/nuget/v3/index.json"; }
cat > "$srv/manifest.py" <<'PY'
# manifest.py WWW FEED ID BAND VERSION "WORKLOADS" [REPO SHA "PACK/VERSION ..." XCODE]: a manifest package on FEED (nuget.org or
# a dnceng name); manifest.py WWW FEED ID VERSION: only the index entry of another package
import json, os, sys, zipfile
www, feed, ident = sys.argv[1:4]
pkg, version = (ident, sys.argv[4]) if len(sys.argv) == 5 else (f"{ident}.manifest-{sys.argv[4]}", sys.argv[5])
d = f"{www}/nuget.org/{pkg}" if feed == "nuget.org" else f"{www}/dnceng/{feed}/nuget/v3/flat2/{pkg}"
os.makedirs(f"{d}/{version}", exist_ok=True)
index = f"{d}/index.json"
versions = json.load(open(index))["versions"] if os.path.exists(index) else []
with open(index, "w") as f: json.dump({"versions": versions + [version]}, f)
if len(sys.argv) == 5: sys.exit()
workloads = sys.argv[6]
repo, sha, packs, xcode = (sys.argv[7:11] + [""] * 4)[:4]
packs = {p.split("/")[0]: {"kind": "sdk", "version": p.split("/")[1]} for p in packs.split()}
if packs: packs["Aliased.Pack"] = {"kind": "sdk", "version": "1.0.0", "alias-to": {"osx-arm64": "Real.Pack.osx"}}
source = f'<repository type="git" url="https://github.com/{repo}" branch="b" commit="{sha}" />' if repo else ""
with open(f"{d}/{version}/{pkg}.nuspec", "w") as f: f.write(f"<package><metadata><id>{pkg}</id>{source}</metadata></package>")
with zipfile.ZipFile(f"{d}/{version}/{pkg}.{version}.nupkg", "w") as z:
    z.writestr("data/WorkloadManifest.json", json.dumps({"version": version, "workloads": {w: {} for w in workloads.split()}, "packs": packs}))
    if xcode: z.writestr("data/WorkloadDependencies.json", json.dumps({ident: {"workload": {"version": version}, "xcode": {"version": f"[{xcode},)", "recommendedVersion": xcode}}}))
PY
manifest() { python3 -I "$srv/manifest.py" "$srv/www" "$@"; }
package() { manifest "$@"; }   # FEED ID VERSION
A=aaaaaaaa11111111111111111111111111111111; B=bbbbbbbb22222222222222222222222222222222; C=cccccccc33333333333333333333333333333333
sdk=microsoft.net.sdk; mono=microsoft.net.workload.mono.toolchain.current
for f in dotnet11 dotnet12 general-testing darc-pub-dotnet-dotnet-aaaaaaaa darc-pub-dotnet-dotnet-aaaaaaaa-1 darc-pub-dotnet-macios-cccccccc darc-pub-dotnet-maui-bbbbbbbb; do feed $f; done
manifest nuget.org $sdk.android 11.0.100 37.2.65 "android" dotnet/android $A
manifest nuget.org $sdk.ios 11.0.100 27.2.40 "ios"
manifest nuget.org $sdk.maui 11.0.100 11.0.0 "maui maui-android"
manifest nuget.org $mono 11.0.100 11.0.101 "wasm-tools"
# a maui with a pack next to it, one of a previous major on an isolated feed its NuGet.config names, and one nowhere
package dotnet11 real.pack.osx 1.0.0; package general-testing real.pack.osx 1.0.0
package dotnet11 microsoft.maui.sdk 11.0.30; package general-testing microsoft.maui.sdk 11.0.30
package darc-pub-dotnet-macios-cccccccc microsoft.ios.sdk.net10 26.5.1
mauipacks="Microsoft.Maui.Sdk/11.0.30 Microsoft.iOS.Sdk.net10/26.5.1"
manifest dotnet11 $sdk.maui 11.0.100 11.0.30-ci.inflight.1 "maui maui-android" dotnet/maui $B "$mauipacks Not.Anywhere/1.2.3"
manifest general-testing $sdk.maui 12.0.100-alpha.1 12.0.0-ci.main.1 "maui" dotnet/maui $B "$mauipacks"
manifest dotnet12 $sdk.ios 12.0.100-alpha.1 27.2.9-net12-p1 "ios"
mkdir -p "$srv/www/raw/dotnet/maui/$B"
for f in darc-pub-dotnet-macios-cccccccc darc-pub-dotnet-macios-gone0000 dotnet10; do
  echo "<add key=\"$f\" value=\"https://pkgs.dev.azure.com/dnceng/public/_packaging/$f/nuget/v3/index.json\" />"; done > "$srv/www/raw/dotnet/maui/$B/NuGet.config"
mkdir -p "$srv/www/nuget.org/microsoft.netcore.app.ref" && echo '{"versions":["10.0.16","11.0.1"]}' > "$srv/www/nuget.org/microsoft.netcore.app.ref/index.json"
# the script's main, with every service replaced by the local one
local_run() { ( DNCENG="$W/dnceng"; NUGET_ORG="$W/nuget.org/index.json"; NUGET_ORG_FLAT="$W/nuget.org"; RAW_GITHUB="$W/raw"; SDK_HOSTS=("$W/released" "$W/daily")
  GITHUB_API="$W/api"; FEEDS_API="$W/${SEARCH:-search}"; INSTALL_SCRIPT_URL="$W/dotnet-install.sh"; RETRY_DELAY=0; installed_xcode() { echo 27.2; }; set -euo pipefail; main "$@" ) 2>&1; }
# fake_sdk DIR VERSION COMMIT RUNTIME: an SDK folder as the archive leaves it, with a fake dotnet
fake_sdk() {
  mkdir -p "$1/sdk/$2" "$1/shared/Microsoft.NETCore.App/$4"
  printf '%s\n%s\n' "$3" "$2" > "$1/sdk/$2/.version"
  printf 'Microsoft.NET.Sdk.Android\nMicrosoft.NET.Sdk.iOS\nMicrosoft.NET.Sdk.Maui\nMicrosoft.NET.Workload.Mono.ToolChain.Current\n' > "$1/sdk/$2/KnownWorkloadManifests.txt"
  echo "<Project><PropertyGroup><BundledNETCoreAppPackageVersion>$4</BundledNETCoreAppPackageVersion></PropertyGroup></Project>" > "$1/sdk/$2/Microsoft.NETCoreSdk.BundledVersions.props"
  printf '#!/usr/bin/env bash\necho "$*" >> "$FAKE_LOG"\n' > "$1/dotnet"; chmod +x "$1/dotnet"
}
# bundled DIR BAND ID VERSION WORKLOAD: a manifest already in the folder
bundled() { mkdir -p "$1/sdk-manifests/$2/$3/$4" && echo "{ \"version\": \"$4\", \"workloads\": { \"$5\": {} } }" > "$1/sdk-manifests/$2/$3/$4/WorkloadManifest.json"; }
export FAKE_LOG="$srv/calls.log"
# the feeds of the last workload install, by name
sources() { grep '^workload install' "$FAKE_LOG" | tail -1 | grep -o -- '--source [^ ]*' | sed -E "s#--source $W/##; s#^dnceng/##; s#/.*##" | tr '\n' ' ' | sed 's/ $//'; }

echo "== servicing SDK (final version number): provenance feeds, nothing downgraded"
p="$srv/svc"; mkdir -p "$p"; cd "$p"; : > "$FAKE_LOG"
fake_sdk .dotnet 11.0.102 $A 11.0.2
bundled .dotnet 11.0.100 $mono 11.0.102 wasm-tools; bundled .dotnet 11.0.100 $mono 11.0.101 wasm-tools
bundled .dotnet 11.0.100 $sdk.ios 27.2.50 ios; bundled .dotnet 11.0.100 $sdk.android 37.2.10 android
out="$(local_run --skip-sdk --workloads maui,android)"; rc=$?
echo "$out" | sed 's/^/     | /'
m=.dotnet/sdk-manifests/11.0.100
check "exit code" "0" "$rc"
check "the SDK's own runtime manifest stays, alone, though nuget.org has another" "11.0.102" "$(ls $m/$mono)"
check "a bundled manifest newer than the feeds' is kept" "27.2.50" "$(ls $m/$sdk.ios)"
check "an older bundled manifest is replaced" "37.2.65" "$(ls $m/$sdk.android)"
check "the newest maui, from dotnet11" "11.0.30-ci.inflight.1" "$(ls $m/$sdk.maui)"
check "sources: the feeds of the SDK's commit and the one with the pack the others lack" \
  "nuget.org dotnet11 darc-pub-dotnet-dotnet-aaaaaaaa darc-pub-dotnet-dotnet-aaaaaaaa-1 darc-pub-dotnet-macios-cccccccc" "$(sources)"
check "a pack that is nowhere is reported, and only that" "      ! not.anywhere 1.2.3 is on none of the feeds: a workload that needs it will not install" "$(echo "$out" | grep '  ! ')"
out="$(local_run --skip-sdk --workloads maui,android)"
check "second run: nothing changes" "3" "$(echo "$out" | grep -c '(present)')"

echo "== NuGet.config: the same feeds, its own package folder"
config() { python3 -I -c 'import sys, xml.etree.ElementTree as e; t = e.parse(sys.argv[1]).getroot(); print(" ".join(a.get("key") for a in t.find("packageSources")), "|", t.find("config/add").get("value"))' "$1"; }
check "written: the feeds of the install, packages inside the folder" "nuget.org dotnet11 darc-pub-dotnet-dotnet-aaaaaaaa darc-pub-dotnet-dotnet-aaaaaaaa-1 darc-pub-dotnet-macios-cccccccc | .dotnet/nuget-packages" "$(config NuGet.config)"
echo '<configuration />' > mine.config; mkdir -p "$srv/mine" "$srv/none"; cp -R .dotnet "$srv/mine/"; cp -R .dotnet "$srv/none/"; mv mine.config "$srv/mine/nuget.config"
out="$(cd "$srv/mine" && local_run --skip-sdk --manifests-only)"
check "one that is not ours: untouched" "<configuration />" "$(cat "$srv/mine/nuget.config")"
check "one that is not ours: what to add is printed" "1 1" "$(echo "$out" | grep -c '<add key="dotnet11" value="http') $(echo "$out" | grep -c 'globalPackagesFolder" value=".dotnet/nuget-packages"')"
out="$(cd "$srv/none" && local_run --skip-sdk --manifests-only --no-nuget-config)"
check "--no-nuget-config: global.json only" ".dotnet global.json" "$(ls -A "$srv/none" | tr '\n' ' ' | sed 's/ $//')"
rm -f "$srv/none/global.json"; out="$(cd "$srv/none" && local_run --skip-sdk --manifests-only --no-global-json)"
check "--no-global-json: neither" ".dotnet" "$(ls -A "$srv/none")"
out="$(cd "$srv/mine" && local_run --clean)"
check "--clean keeps one that is not ours" "nuget.config" "$(ls -A "$srv/mine")"
cp -R "$p" "$srv/ours"; out="$(cd "$srv/ours" && local_run --clean)"
check "--clean removes ours" "" "$(ls -A "$srv/ours")"
mkdir -p "$srv/odd"; cp -R .dotnet "$srv/odd/a&b--c"; out="$(cd "$srv/odd" && local_run --skip-sdk --manifests-only --dir 'a&b--c')"
check "a folder name with & and --: valid XML" "a&b--c/nuget-packages" "$(config "$srv/odd/NuGet.config" | sed 's/.*| //')"
out="$(cd "$srv/odd" && local_run --clean --dir 'a&b--c')"
check "and --clean still knows it" "" "$(ls -A "$srv/odd")"

echo "== a workload no manifest defines, a feed that is down: the run ends, nothing installed"
: > "$FAKE_LOG"; cp global.json before.json
out="$(local_run --skip-sdk --workloads maui,no-such,nor-this)"; rc=$?
check "undefined workload: exit 1" "1" "$rc"
check "undefined workload: named, with what there is" "1" "$(echo "$out" | grep -c 'defines: no-such, nor-this\. Nothing was installed; the workloads it has: android ios maui maui-android wasm-tools')"
check "undefined workload: no dotnet call" "0" "$(wc -l < "$FAKE_LOG" | tr -d ' ')"
check "undefined workload: global.json untouched" "" "$(diff global.json before.json)"
out="$(local_run --skip-sdk --workloads maui --feeds "$W/dnceng/down/nuget/v3/index.json")"; rc=$?
check "feed down (503): exit 1" "1" "$rc"
check "feed down: says which and why" "1" "$(echo "$out" | grep -c 'no usable answer from .*/dnceng/down/.*HTTP 503')"
check "feed down: no dotnet call" "0" "$(wc -l < "$FAKE_LOG" | tr -d ' ')"
check "feed down: manifests untouched" "37.2.65" "$(ls $m/$sdk.android)"

echo "== --maui-branch, --no-default-feeds"
: > "$FAKE_LOG"
out="$(local_run --skip-sdk --no-default-feeds --feeds "$W/nuget.org/index.json" --maui-branch $B --workloads maui)"
check "branch feeds added, no provenance, no default feeds" "darc-pub-dotnet-macios-cccccccc nuget.org" "$(sources)"
out="$(local_run --skip-sdk --maui-branch no-such-branch)"; rc=$?
check "unknown branch: exit 1" "1" "$rc"

echo "== 11.0.2xx: the 11.0.100 manifests until the band has its own"
p="$srv/2xx"; mkdir -p "$p"; cd "$p"; : > "$FAKE_LOG"
fake_sdk .dotnet 11.0.200-preview.26610.126 $C 11.0.0; bundled .dotnet 11.0.100 $sdk.maui 11.0.0 maui
out="$(local_run --skip-sdk --workloads maui)"; rc=$?
check "exit code" "0" "$rc"
check "band" "SDK 11.0.200-preview.26610.126 (band 11.0.200) in $p/.dotnet" "$(echo "$out" | grep '^SDK ')"
check "maui updated in the 11.0.100 folder" "11.0.30-ci.inflight.1" "$(ls .dotnet/sdk-manifests/11.0.100/$sdk.maui)"
check "no empty 11.0.200 folder" "11.0.100" "$(ls .dotnet/sdk-manifests)"
check "maui installed" "1" "$(grep -c '^workload install maui ' "$FAKE_LOG")"
manifest dotnet11 $sdk.maui 11.0.200 11.0.200-own maui
out="$(local_run --skip-sdk --workloads maui)"
check "its own band wins once published" "11.0.200-own" "$(ls .dotnet/sdk-manifests/11.0.200/$sdk.maui)"

echo "== alpha: maui only exists as a CI build"
p="$srv/alpha"; mkdir -p "$p"; cd "$p"; : > "$FAKE_LOG"
fake_sdk .dotnet 12.0.100-alpha.1.26615.101 $C 12.0.0-alpha.1.26615.101; bundled .dotnet 11.0.100-rc.1 $sdk.maui 11.0.0-rc.1.9 maui
out="$(local_run --skip-sdk --workloads maui,ios)"; rc=$?
check "exit code" "0" "$rc"
check "maui from the CI feed" "1" "$(echo "$out" | grep -c "$sdk.maui: 12.0.0-ci.main.1  (general-testing)")"
check "the CI feed is a source because a manifest came from it" "nuget.org dotnet12 general-testing darc-pub-dotnet-macios-cccccccc" "$(sources)"
check "the older band's maui is left alone" "11.0.0-rc.1.9" "$(ls .dotnet/sdk-manifests/11.0.100-rc.1/$sdk.maui)"
manifest general-testing $sdk.maui 12.0.100-alpha.1 12.0.0-ci.main.2 maui
out="$(local_run --skip-sdk --workloads maui)"
check "a newer CI build replaces the one in the folder" "12.0.0-ci.main.2" "$(ls .dotnet/sdk-manifests/12.0.100-alpha.1/$sdk.maui)"

echo "== a released SDK: nuget.org only"
check "is_released: final, prerelease, daily" "yes no no" "$(for u in "${SDK_HOSTS[0]}/Sdk/11.0.101" "${SDK_HOSTS[0]}/Sdk/11.0.100-rc.1.5" "${SDK_HOSTS[1]}/Sdk/11.0.102-servicing.5"; do is_released "$u" && echo yes || echo no; done | tr '\n' ' ' | sed 's/ $//')"
mkdir -p "$srv/www/released/Sdk/11.0.101"; echo "sdk_commit=\"$A\" sdk_version=\"11.0.101\"" > "$srv/www/released/Sdk/11.0.101/productCommit-linux-x64.txt"
out="$(local_run --list-workloads --version 11.0.101)"; rc=$?
check "exit code" "0" "$rc"
check "one feed" "1 1" "$(echo "$out" | grep -c '^  http') $(echo "$out" | grep -c '^  http.*/nuget.org/')"
check "the released maui, not the newer CI one" "1" "$(echo "$out" | grep -c "$sdk.maui: 11.0.0  (nuget.org)")"

echo "== --platform-fixes: the newest builds of the release branches, for the Xcode there is"
commits() { mkdir -p "$srv/www/api/repos/$1" && python3 -I -c 'import json, sys; print(json.dumps([{"sha": s, "parents": [{"sha": "f" * 40}]} for s in sys.argv[1:]]))' "${@:2}" > "$srv/www/api/repos/$1/commits"; }
sha() { printf "$1%.0s" $(seq 40); }
commits dotnet/macios "$(sha 1)" "$(sha 2)" "$(sha 3)" "$(sha 4)" "$(sha 5)"; commits dotnet/android "$(sha 6)" "$(sha 7)"
for n in 2 3 4 5; do feed darc-pub-dotnet-macios-$(sha $n | cut -c1-8); done; feed darc-pub-dotnet-android-66666666; feed darc-pub-dotnet-android-77777777
manifest darc-pub-dotnet-macios-22222222 $sdk.ios 11.0.100 27.3.9 ios dotnet/macios "$(sha 2)" "" 27.3
manifest darc-pub-dotnet-macios-33333333 $sdk.ios 11.0.100 27.3.8 ios dotnet/macios "$(sha 3)" "" 27.3
manifest darc-pub-dotnet-macios-44444444 $sdk.ios 11.0.100 27.2.60 ios dotnet/macios "$(sha 4)" "" 27.2
manifest darc-pub-dotnet-macios-55555555 $sdk.ios 11.0.100 27.2.55 ios dotnet/macios "$(sha 5)" "" 27.2
manifest darc-pub-dotnet-android-66666666 $sdk.android 11.0.100 37.2.99 android dotnet/android "$(sha 6)"
manifest darc-pub-dotnet-android-77777777 $sdk.android 11.0.100 37.2.98 android dotnet/android "$(sha 7)"
p="$srv/fixes"; mkdir -p "$p"; cd "$p"; : > "$FAKE_LOG"; m=.dotnet/sdk-manifests/11.0.100
fake_sdk .dotnet 11.0.102 $A 11.0.2; bundled .dotnet 11.0.100 $mono 11.0.102 wasm-tools
out="$(local_run --skip-sdk --workloads ios)"
check "without it: the released ones" "27.2.40 37.2.65" "$(ls $m/$sdk.ios) $(ls $m/$sdk.android)"
out="$(local_run --skip-sdk --platform-fixes --workloads ios)"; rc=$?
check "exit code" "0" "$rc"
check "ios: the newest for Xcode 27.2, past the ones for 27.3" "27.2.60" "$(ls $m/$sdk.ios)"
check "android: the newest" "37.2.99" "$(ls $m/$sdk.android)"
check "sources: the feeds of those two commits" "nuget.org dotnet11 darc-pub-dotnet-dotnet-aaaaaaaa darc-pub-dotnet-dotnet-aaaaaaaa-1 darc-pub-dotnet-android-66666666 darc-pub-dotnet-macios-44444444 darc-pub-dotnet-macios-cccccccc" "$(sources)"
out="$(local_run --skip-sdk --workloads ios)"
check "a later run without it keeps them" "27.2.60 37.2.99" "$(ls $m/$sdk.ios) $(ls $m/$sdk.android)"
check "no Xcode note when they match" "0" "$(echo "$out" | grep -c 'made for Xcode')"
manifest nuget.org $sdk.ios 11.0.100 27.3.20 ios "" "" "" 27.3
out="$(local_run --skip-sdk --workloads ios)"
check "an ios for another Xcode: said so" "1" "$(echo "$out" | grep -c '! made for Xcode 27.3, this Mac has 27.2')"
out="$(local_run --skip-sdk --platform-fixes --workloads ios)"
check "with it, the one for this Xcode wins over a higher one, on a feed or in the folder" "27.2.60" "$(ls $m/$sdk.ios)"
rm -rf .dotnet; fake_sdk .dotnet 11.0.102 $A 11.0.2; bundled .dotnet 11.0.100 $mono 11.0.102 wasm-tools; : > "$FAKE_LOG"
mv "$srv/www/nuget.org/$sdk.ios.manifest-11.0.100/index.json" "$srv/ios.json"; echo '{"versions":["27.2.40"]}' > "$srv/www/nuget.org/$sdk.ios.manifest-11.0.100/index.json"
out="$(local_run --skip-sdk --platform-fixes --manifests-only)"; out="$(local_run --skip-sdk --workloads ios)"
check "manifests first, packs in a later run: their feeds are still sources" "darc-pub-dotnet-android-66666666 darc-pub-dotnet-macios-44444444" "$(sources | tr ' ' '\n' | grep -E 'android|macios-4' | sort | tr '\n' ' ' | sed 's/ $//')"
check "and in NuGet.config" "1" "$(grep -c 'key="darc-pub-dotnet-macios-44444444"' NuGet.config)"
mv "$srv/ios.json" "$srv/www/nuget.org/$sdk.ios.manifest-11.0.100/index.json"
cd "$srv/alpha"; out="$(local_run --skip-sdk --platform-fixes --workloads ios)"
check "prerelease band: nothing to add" "1" "$(echo "$out" | grep -c 'platform-fixes: nothing to add')"

echo "== the same SDK version built again"
p="$srv/rebuild"; mkdir -p "$p"; cd "$p"; : > "$FAKE_LOG"
build="$srv/www/daily/Sdk/11.0.102-servicing.2"; mkdir -p "$build"
echo "sdk_commit=\"$A\" sdk_version=\"11.0.102\"" > "$build/productCommit-linux-x64.txt"
# a dotnet-install that leaves a version it finds alone, as the real one does
{ echo 'while [ $# -gt 0 ]; do case "$1" in --install-dir) d="$2"; shift ;; esac; shift; done'
  echo '[ -d "$d/sdk/11.0.102" ] && { echo "already installed"; exit 0; }'; declare -f fake_sdk; echo "fake_sdk \"\$d\" 11.0.102 $A 11.0.2"; } > "$srv/www/dotnet-install.sh"
fake_sdk .dotnet 11.0.102 $C 11.0.2
record=.dotnet/metadata/workloads/InstalledPacks/v1/Some.Runtime.Pack
mkdir -p .dotnet/packs/Some.Runtime.Pack/11.0.2 .dotnet/packs/Some.Runtime.Pack/10.0.16 $record/11.0.2 .dotnet/sdk/11.0.101 \
  .dotnet/nuget-packages/microsoft.netcore.app.ref/11.0.2 .dotnet/nuget-packages/microsoft.netcore.app.ref/1.0.0
mv "$srv/www/dotnet-install.sh" "$srv/good.sh"; echo 'echo "download failed" >&2; exit 1' > "$srv/www/dotnet-install.sh"
out="$(local_run --version 11.0.102-servicing.2 --manifests-only)"; rc=$?
check "the new build does not arrive: exit 1" "1" "$rc"
check "the old one is still whole" "$C 10.0.16 11.0.2" "$(head -1 .dotnet/sdk/11.0.102/.version) $(ls .dotnet/packs/Some.Runtime.Pack | tr '\n' ' ' | sed 's/ $//')"
mv "$srv/good.sh" "$srv/www/dotnet-install.sh"
out="$(local_run --version 11.0.102-servicing.2 --manifests-only)"; rc=$?
check "exit code" "0" "$rc"
check "said so" "1" "$(echo "$out" | grep -c 'is the build of commit cccccccc, today.s is aaaaaaaa: replacing it')"
check "the new build is in place" "$A" "$(head -1 .dotnet/sdk/11.0.102/.version)"
check "packs and records of the old build removed, others kept" "10.0.16" "$(ls .dotnet/packs/Some.Runtime.Pack; ls $record)"
check "its packages in the folder's cache removed too" "1.0.0" "$(ls .dotnet/nuget-packages/microsoft.netcore.app.ref)"
check "another SDK in the folder kept" "11.0.101 11.0.102" "$(ls .dotnet/sdk | tr '\n' ' ' | sed 's/ $//')"
out="$(local_run --version 11.0.102-servicing.2 --manifests-only)"
check "same build again: kept" "0" "$(echo "$out" | grep -c 'replacing it')"
out="$(local_run --version 9.9.999 --manifests-only)"; rc=$?
check "a build that does not exist: exit 1" "1" "$rc"
out="$(local_run --list-workloads --version 11.0.102-servicing.2)"; rc=$?
check "list-workloads on a daily: exit 0" "0" "$rc"
out="$(SEARCH=dnceng/down local_run --list-workloads --version 11.0.102-servicing.2)"; rc=$?
check "list-workloads, the feed search is down: exit 1, no list" "1 0" "$rc $(echo "$out" | grep -c '^Install:')"
cd /; kill "$server" 2>/dev/null; wait "$server" 2>/dev/null; rm -rf "${srv:?}"

echo; echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
