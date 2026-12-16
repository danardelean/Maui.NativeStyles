#!/usr/bin/env bash
# install-dotnet-nightly.sh: a .NET nightly SDK and any of its workloads in a folder of your choice.
#
# Nothing is written to the machine-wide .NET install: the SDK, its runtime, the workload manifests and packs all land
# in one folder (default ./.dotnet), and a global.json in the current directory makes the regular `dotnet` command
# pick that SDK up from there ("sdk.paths", a .NET 10 SDK host feature). Run it again to update: a newer daily is
# installed next to the old one, the manifests are refreshed, global.json is re-pinned (--prune drops the old SDKs).
# --clean removes the folder and the global.json that points at it.
#
# Builds (`dotnet build`, the IDE) find the SDK, the workload manifests and the packs through global.json. The
# `dotnet workload ...` commands do not: they look at the folder of the dotnet executable that runs them, so run them
# as DIR/dotnet workload list (or put DIR first on PATH).
#
# Usage: install-dotnet-nightly.sh [options]
#   -d, --dir DIR             install folder (default: ./.dotnet)
#   -c, --channel CHANNEL     daily-build channel, a release/* branch of dotnet/dotnet without the prefix (see
#                             --list-channels); required unless --version or --skip-sdk is given
#       --list-workloads      show the manifests of the channel's band on the feeds and the workload ids each defines,
#                             without downloading the SDK (with --channel or --version), and exit
#   -q, --quality QUALITY     daily | preview | ga (default: daily)
#   -v, --version VERSION     an exact SDK version instead of the newest build of the channel
#   -w, --workloads LIST      workloads to install, comma-separated: maui, ios, android, maui-android, wasm-tools,
#                             aspire ... (default: none, the SDK and the refreshed manifests only)
#   -b, --maui-branch BRANCH  also search the feeds that the NuGet.config of this dotnet/maui branch lists (default: none;
#                             the feeds normally follow from the builds themselves, see "How it works")
#       --platform-fixes      iOS, Mac Catalyst, macOS, tvOS and Android from the newest builds of the release branches of
#                             dotnet/macios and dotnet/android instead of the newest released ones; of the Apple builds,
#                             the newest one made for the Xcode on this Mac
#   -f, --feeds LIST          extra NuGet v3 feeds to search for manifests and packs, comma-separated
#       --no-default-feeds    search only --feeds and --maui-branch: not the dotnet<major> feed, nuget.org, the isolated
#                             feeds of the builds' own commits, nor the CI feed
#       --compat-runtime VER  runtime version for the previous major's compat manifests. By default they are patched
#                             only when the runtime they reference is not on nuget.org yet, to the newest one that is;
#                             an explicit VER is always applied
#       --no-global-json      do not write global.json, nor NuGet.config, in the current directory
#       --no-nuget-config     do not write NuGet.config in the current directory
#       --skip-sdk            do not (re)install the SDK; use the newest one already in DIR
#       --manifests-only      stop after placing the manifests (no workload install)
#       --prune               remove older SDK, runtime and host versions from DIR
#       --list-channels       show the channels that currently have daily builds, with today's SDK version, and exit
#       --clean               remove DIR and, in the current directory, the global.json that points at it and the
#                             NuGet.config written for it, and exit
#   -h, --help
#
# Requires: bash 3.2+, curl, unzip, perl. macOS or Linux (Apple workloads need macOS).
#
# How it works
#   1. SDK: the official dotnet-install script, --install-dir DIR, nothing on PATH.
#   2. Feeds: the dotnet<major> feed and nuget.org, plus the isolated feeds found from the builds' own provenance. A build
#      with a final version number (an SDK 11.0.102 before its release day) is not on dotnet<major>: it goes to a feed named
#      after its commit, darc-pub-<owner>-<repo>-<commit>, and the commit is in sdk/<version>/.version. Every workload
#      manifest package names its repository and commit too, and the NuGet.config of that commit lists the isolated feeds of
#      the older packs the manifest still refers to; a feed is used when it has a pack that the others lack. Nothing depends on how the branches of the day are called.
#      A released final SDK (-q ga, or its exact version) needs nuget.org only, and gets nothing newer from elsewhere.
#   3. Manifests: for every manifest id the SDK lists (KnownWorkloadManifests.txt) the newest package of the SDK's own
#      version band (<id>.Manifest-<band>, or an earlier release band's: an 11.0.2xx SDK uses the 11.0.100 ones until it
#      has its own) is placed in sdk-manifests/<band>/, what dotnet/maui's own build does. Builds of the band's own
#      prerelease lane (its rc.N or preview.N label) win over other lanes that publish into the band, a manifest the SDK
#      brought is never replaced by an older one, and those of the SDK's own build (the runtime ones) stay as they are.
#      A workload that only exists as a CI build (maui for an alpha) is taken from the CI feed.
#   4. Compat manifests: the *-net<previous> workloads (pulled in by maui, ios, android, wasm-tools for apps on the
#      previous .NET) reference the previous runtime the SDK was built with, often a servicing release that reaches
#      nuget.org only on Patch Tuesday. They are pointed at the newest public one instead; they are not used to build
#      for the new .NET anyway.
#   5. Packs: `dotnet workload install` with --skip-manifest-update (exactly the manifests placed above) from the same
#      feeds plus nuget.org. `dotnet workload clean` drops packs of replaced manifests.
#   6. NuGet.config: a restore needs the same feeds, and its packages go to DIR/nuget-packages instead of the cache of the
#      whole machine: before its release day a servicing runtime already has its final version number, and a copy of it left
#      in that cache would later stand in for the released one. An existing NuGet.config is left alone (what to add to it is
#      printed).
set -euo pipefail

INSTALL_SCRIPT_URL="https://builds.dotnet.microsoft.com/dotnet/scripts/v1/dotnet-install.sh"
NUGET_ORG="https://api.nuget.org/v3/index.json"
NUGET_ORG_FLAT="https://api.nuget.org/v3-flatcontainer"
DNCENG="https://pkgs.dev.azure.com/dnceng/public/_packaging"
BUILDS_TABLE_URL="https://raw.githubusercontent.com/dotnet/dotnet/main/docs/builds-table.md"
AKAMS_CHANNELS_URL="https://raw.githubusercontent.com/dotnet/arcade/main/src/Microsoft.DotNet.Build.Tasks.Feed/src/model/PublishingConstants.cs"
FEEDS_API="https://feeds.dev.azure.com/dnceng/public/_apis/packaging/feeds"
GITHUB_API="https://api.github.com"
RAW_GITHUB="https://raw.githubusercontent.com"
SDK_HOSTS=(https://builds.dotnet.microsoft.com/dotnet https://ci.dot.net/public)
CI_FEED="general-testing"   # where dotnet/maui's main branch publishes
CURL=(curl -sSL --max-time 60)
RETRY_DELAY=2

log() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# HTTP. GET prints the body and then the status on a line of its own (000 when nothing answered); timeouts, 429 and 5xx
# are tried again.
http_get() {
  local out code try
  for try in 1 2 3 4; do
    out="$("${CURL[@]}" -w '\n%{http_code}' "$1" 2>/dev/null || true)"; code="${out##*$'\n'}"
    case "$code" in 000|429|5??) [ "$try" = 4 ] || sleep "$((try * RETRY_DELAY))" ;; *) break ;; esac
  done
  printf '%s\n' "$out"
}
# The body of URL, nothing for a 404. Any other answer ends the run: a feed that is down must not pass for a feed that
# does not have the package. (In $(...) only the subshell ends: callers add `|| exit 1`.)
get_text() {
  local out code; out="$(http_get "$1")"; code="${out##*$'\n'}"
  case "$code" in
    200) printf '%s\n' "${out%$'\n'*}" ;;
    404) ;;
    *) die "no usable answer from $1 (HTTP $code): nothing was decided on it, run the script again" ;;
  esac
}

# Version band of an SDK version: the patch number rounded down to the hundred and the preview/rc/alpha label kept,
# the build number and an rtm/servicing label dropped (X.Y.Zpp-<label>.N.<build> -> X.Y.Z00-<label>.N). A label directly
# followed by the build number (X.Y.200-preview.<build>, the dailies of a later release band) names no lane: dropped too.
band_of() { echo "$1" | sed -E 's/^([0-9]+\.[0-9]+\.[0-9])[0-9][0-9](-(preview|rc|alpha)\.[0-9]{1,2}(\.|$))?.*$/\100\2/; s/\.$//'; }
# The bands whose manifests an SDK of BAND can use, best first: its own, then the earlier release bands of the same X.Y
bands_for() {
  local base n; base="${1%%-*}"; n="${base##*.}"; n="${n%00}"
  echo "$1"
  while [ "$n" -gt 1 ]; do n=$((n - 1)); echo "${base%.*}.${n}00"; done
}
# Prerelease label of a band (rc.N, preview.N, alpha.N), empty for a release band
label_of() { case "$1" in *-*) echo "${1#*-}" ;; *) echo "" ;; esac; }
# The regular expression a version of that lane matches: the label itself, and for a preview the short form of the Apple
# manifests too (...-net11-p7); empty for a release band
lane_pattern() {
  case "$1" in
    "") ;;
    preview.*) echo "(preview\.${1#*.}|-p${1#*.})([^0-9]|\$)" ;;
    *) echo "${1%.*}\.${1#*.}([^0-9]|\$)" ;;
  esac
}
major_of() { echo "${1%%.*}"; }

# NuGet v3 flat container: <feed>/flat2/<id>/index.json lists the versions, <feed>/flat2/<id>/<v>/<id>.<v>.nupkg is the package.
flat() {
  case "$1" in
    "$NUGET_ORG") echo "$NUGET_ORG_FLAT" ;;
    *) echo "${1%/index.json}/flat2" ;;
  esac
}
versions() {
  local body; body="$(get_text "$(flat "$1")/$2/index.json")" || exit 1
  echo "$body" | tr -d ' \r\n' | grep -o '"versions":\[[^]]*\]' | grep -o '"[^"]*"' | tr -d '"' | grep -v -x versions || true
}

# stdin: "version<TAB>anything" lines; stdout: the line with the highest version by Semantic Versioning precedence
# (numeric core, a release above its prereleases, prerelease fields compared one by one, numeric < alphanumeric).
pick_highest() {
  perl -e '
    sub cmpv {
      my ($v1, $v2) = @_;
      my ($c1, $p1) = split /-/, $v1, 2; my ($c2, $p2) = split /-/, $v2, 2;
      my @n1 = split /\./, $c1; my @n2 = split /\./, $c2;
      for my $i (0..2) { my $c = ($n1[$i] // 0) <=> ($n2[$i] // 0); return $c if $c; }
      return 0 if !defined $p1 && !defined $p2; return 1 if !defined $p1; return -1 if !defined $p2;
      my @f1 = split /\./, $p1; my @f2 = split /\./, $p2;
      for my $i (0..($#f1 > $#f2 ? $#f1 : $#f2)) {
        my ($x, $y) = ($f1[$i], $f2[$i]);
        return -1 if !defined $x; return 1 if !defined $y;
        my $c = ($x =~ /^\d+$/ && $y =~ /^\d+$/) ? $x <=> $y : ($x =~ /^\d+$/ ? -1 : ($y =~ /^\d+$/ ? 1 : $x cmp $y));
        return $c if $c;
      }
      return 0;
    }
    my @lines = grep { /\S/ } map { chomp; $_ } <STDIN>;
    my ($best) = sort { cmpv((split /\t/, $b)[0], (split /\t/, $a)[0]) } @lines;
    print "$best\n" if defined $best;'
}

# Newest released MAJOR.0.x runtime on nuget.org (Microsoft.NETCore.App.Ref)
newest_public_runtime() {
  # no match is a result (the previous major may have no release yet), not a failure under pipefail
  local all; all="$(versions "$NUGET_ORG" microsoft.netcore.app.ref)" || exit 1
  echo "$all" | { grep -E "^$1\.0\.[0-9]+\$" || true; } | sed 's/$/	/' | pick_highest | cut -f1
}

# True when version A is newer than version B by SemVer precedence
newer_than() { [ "$1" != "$2" ] && [ "$(printf '%s\t\n%s\t\n' "$1" "$2" | pick_highest | cut -f1)" = "$1" ]; }

# The compat manifests of the previous major (*.net<PREV>) under DIR: point their <PREV>.0.x pack versions at VERSION.
# VERSION is the newest public runtime, so a manifest is patched only when the runtime it references is newer than
# that, i.e. not on nuget.org yet; with MODE "force" (an explicit --compat-runtime) any other version is replaced.
patch_compat_manifests() {
  local dir="${1:?}" prev="${2:?}" version="${3:?}" mode="${4:-auto}" manifest current
  for manifest in "$dir"/sdk-manifests/*/microsoft.net.workload.mono.toolchain.net"$prev"/*/WorkloadManifest.json \
                  "$dir"/sdk-manifests/*/microsoft.net.workload.emscripten.net"$prev"/*/WorkloadManifest.json; do
    [ -f "$manifest" ] || continue
    current="$(grep -o "\"version\" *: *\"$prev\.0\.[0-9]*\"" "$manifest" | head -1 | grep -o "$prev\.0\.[0-9]*" || true)"
    [ -n "$current" ] && [ "$current" != "$version" ] || continue
    if [ "$mode" = force ] || newer_than "$current" "$version"; then
      log "  compat manifest $(basename "$(dirname "$(dirname "$manifest")")"): .NET $current -> $version"
      perl -pi -e "s/\"\Q$current\E\"/\"$version\"/g" "$manifest"
    fi
  done
}

# Channels. A channel is an aka.ms name that Arcade's publishing constants (dotnet/arcade, PublishingConstants.cs)
# assign to a build channel: X.Y.1xx for the X.Y.1xx SDK channel, X.Y.1xx-rc2 for its RC 2, X.Y.1xx-preview3 ... The
# .NET builds table (dotnet/dotnet, docs/builds-table.md) links the actively built ones, but it lags behind a branding
# change: when main moves to the next major its column keeps the old name for a while, so the old name serves the new
# major's alphas until the new release branch takes it over. So the candidates are the table's channels plus every SDK
# channel name Arcade declares for those majors and the next one, and each is probed; only the ones that resolve are
# shown (the table's own always are, with ? when they do not).
# A channel's current SDK version is read the way dotnet-install does it: the aka.ms link of the SDK archive redirects
# to the build's own URL, which carries the version (.../Sdk/<version>/dotnet-sdk-<version>-<rid>.tar.gz); a HEAD
# request follows it without downloading. An unknown aka.ms path does not 404 but lands on a Microsoft search page,
# hence the pattern check.
channel_url() {
  local url path="$1/${2:-daily}"
  [ "${2:-daily}" = ga ] && path="$1"
  url="$(curl -sSIL --retry 4 --max-time 60 -o /dev/null -w '%{url_effective}' "https://aka.ms/dotnet/$path/dotnet-sdk-linux-x64.tar.gz" 2>/dev/null || true)"
  case "$url" in */dotnet-sdk-*-linux-x64.tar.gz) echo "$url" ;; esac
}
# The SDK version behind an archive URL; a build with a final version number carries only that in the file name, and its
# own build number in the folder: "11.0.102 (build 11.0.102-servicing.<build>)"
url_version() {
  local version build
  version="$(echo "$1" | sed -E 's#.*/dotnet-sdk-(.+)-linux-x64\.tar\.gz$#\1#')"; build="$(basename "$(dirname "$1")")"
  [ "$version" = "$build" ] && echo "$version" || echo "$version (build $build)"
}
channel_version() { local url; url="$(channel_url "$@")"; [ -n "$url" ] && url_version "$url" || echo "?"; }
# The folder of an exact build: released ones are on builds.dotnet.microsoft.com, dailies on ci.dot.net
version_url() {
  local base text
  for base in "${SDK_HOSTS[@]}"; do
    text="$(get_text "$base/Sdk/$1/productCommit-linux-x64.txt")" || exit 1
    [ -z "$text" ] || { echo "$base/Sdk/$1"; return 0; }
  done
}
# A released final build: its workloads are on nuget.org, what dotnet<major> has besides is unreleased
is_released() { case "$1" in "${SDK_HOSTS[0]}"/Sdk/*-*) return 1 ;; "${SDK_HOSTS[0]}"/*) return 0 ;; *) return 1 ;; esac; }
# The build in a folder of those hosts, as "SDK version<TAB>commit of dotnet/dotnet"
build_of() {
  local text; text="$(get_text "$1/productCommit-linux-x64.txt")" || exit 1
  echo "$text" | sed -n -E 's/.*sdk_commit="([0-9a-f]+)".*sdk_version="([^"]+)".*/\2	\1/p'
}
table_channels() {
  "${CURL[@]}" -f "$BUILDS_TABLE_URL" | grep -o 'aka\.ms/dotnet/[^/)" ]*/daily' | sed 's#aka\.ms/dotnet/##; s#/daily##' | sort -u
}
channel_candidates() {
  local table majors next names m
  table="$(table_channels)"
  [ -n "$table" ] || die "could not read the builds table at $BUILDS_TABLE_URL"
  majors="$(echo "$table" | cut -d. -f1 | sort -un)"
  next=$(( $(echo "$majors" | tail -1) + 1 ))
  names="$("${CURL[@]}" -f "$AKAMS_CHANNELS_URL" 2>/dev/null | grep -o -E '"[0-9]+\.[0-9]+\.[0-9]xx[^"]*"' | tr -d '"' || true)"
  { echo "$table"; for m in $majors $next; do echo "$names" | grep -E "^$m\." || true; done; } | sort -u
}
list_channels() {
  local table ch version
  table="$(table_channels)"
  printf '%-20s %s\n' "channel" "current daily SDK"
  for ch in $(channel_candidates); do
    version="$(channel_version "$ch")"
    if [ "$version" = "?" ]; then echo "$table" | grep -q -x -F "$ch" || continue; fi
    printf '%-20s %s\n' "$ch" "$version"
  done
}

# Remove SDK VERSION and its runtime from DIR, with the packs and manifests of those versions: until its release day a
# servicing SDK is rebuilt under the same final number, and neither dotnet-install nor the workload installer replaces
# what already has the version it looks for
remove_build() {
  local dir="${1:?}" version="${2:?}" runtime
  runtime="$(sed -n 's/.*<BundledNETCoreAppPackageVersion>\([^<]*\)<.*/\1/p' "$dir/sdk/$version/Microsoft.NETCoreSdk.BundledVersions.props" 2>/dev/null | head -1)"
  find "$dir" -type d \( -name "$version" -o -name "${runtime:-$version}" \) -prune -exec rm -rf {} +
}

# NuGet.config in the current directory, for restores with the SDK in REL (the folder as global.json names it). Only a
# file this script wrote is replaced. Reads feeds from the caller.
NUGET_CONFIG_MARK="Written by dotnet-nightly-local"
nuget_config() { ls | grep -i -x 'nuget\.config' | head -1 || true; }
xml_escape() { echo "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/"/\&quot;/g'; }
# A string as JSON string content: backslash, quote and control characters escaped (a folder name can hold any of them)
json_escape() { printf '%s' "$1" | perl -pe 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g; s/\r/\\r/g; s/\n/\\n/g; s/([\x00-\x1f])/sprintf("\\u%04x", ord($1))/ge'; }
write_nuget_config() {
  local rel have f sources=""; rel="$(xml_escape "$1")"; have="$(nuget_config)"
  for f in "${feeds[@]}"; do sources="$sources
    <add key=\"$(xml_escape "$(feed_name "$f")")\" value=\"$(xml_escape "$f")\" />"; done
  if [ -n "$have" ] && ! grep -q -F -- "$NUGET_CONFIG_MARK" "$have"; then
    log "$have is yours and stays as it is. A restore with this SDK needs these in its <packageSources>:$sources"
    log "  and, to keep the packages of this build out of the machine's cache, in its <config>:"
    log "    <add key=\"globalPackagesFolder\" value=\"$rel/nuget-packages\" />"
    return 0
  fi
  cat > "${have:-NuGet.config}" <<XML
<?xml version="1.0" encoding="utf-8"?>
<!-- $NUGET_CONFIG_MARK: every run writes it again, the clean option removes it -->
<configuration>
  <config>
    <add key="globalPackagesFolder" value="$rel/nuget-packages" />
  </config>
  <packageSources>$sources
  </packageSources>
</configuration>
XML
  log "NuGet.config: ${#feeds[@]} feeds, packages in $1/nuget-packages"
}

# Highest version folder under DIR/<sub>
newest_dir() {
  local d
  for d in "${1:?}"/*/; do [ -d "$d" ] || continue; d="${d%/}"; printf '%s\t\n' "${d##*/}"; done | pick_highest | cut -f1
}

# Short name of a feed for the log: the dnceng feed name, or nuget.org
feed_name() { case "$1" in "$NUGET_ORG") echo nuget.org ;; "$DNCENG"/*) echo "${1#"$DNCENG"/}" | cut -d/ -f1 ;; *) echo "$1" ;; esac; }

feed_url() { echo "$DNCENG/$1/nuget/v3/index.json"; }
add_feed() { local f; for f in "${feeds[@]+"${feeds[@]}"}"; do [ "$f" = "$1" ] && return 0; done; feeds+=("$1"); }
# `dotnet workload install` stops at a source that does not exist, so the feeds found by name are checked first
feed_exists() { local body; body="$(get_text "$1")" || exit 1; [ -n "$body" ]; }

# The isolated feeds of a commit of REPO that exist: darc-pub-<owner>-<repo>-<first 8 digits>, then -1, -2 ... when the
# commit was published again
commit_feeds() {
  local name n=0 url
  name="darc-pub-$(echo "$1" | tr / -)-$(echo "$2" | cut -c1-8)"; url="$(feed_url "$name")"
  while feed_exists "$url"; do echo "$url"; n=$((n + 1)); url="$(feed_url "$name-$n")"; done
}
# The dnceng feeds matching PATTERN that the NuGet.config of REPO at REF lists and that still exist
config_feeds() {
  local text f; text="$(get_text "$RAW_GITHUB/$1/$2/NuGet.config")" || exit 1
  for f in $(echo "$text" | grep -o -E 'value="[^"]*/_packaging/[^"]*/nuget/v3/index\.json"' | sed -E 's#.*/_packaging/([^/]*)/.*#\1#' \
      | grep -x -E "$3" || true); do
    f="$(feed_url "$f")"; if feed_exists "$f"; then echo "$f"; fi
  done
}
# The repository and commit a package was built from, "owner/repo<TAB>commit", from its .nuspec (nothing when not stated)
package_source() {
  local text; text="$(get_text "$(flat "$1")/$2/$3/$2.nuspec")" || exit 1
  echo "$text" | tr '\n' ' ' | grep -o '<repository [^>]*>' \
    | sed -n -E 's#.*url="https://github\.com/([^"]*)".*commit="([0-9a-f]+)".*#\1	\2#p; s#.*commit="([0-9a-f]+)".*url="https://github\.com/([^"]*)".*#\2	\1#p' | sed 's/\.git	/	/' || true
}

# The Xcode this Mac builds with, "major.minor" (nothing without one), and the one the manifest in FOLDER is made for
installed_xcode() { xcodebuild -version 2>/dev/null | sed -n 's/^Xcode \([0-9]*\.[0-9]*\).*/\1/p' || true; }
required_xcode() {
  perl -MJSON::PP -0777 -ne 'my $d = eval { decode_json($_) } or exit 0;
    for my $w (values %$d) { if (ref $w eq "HASH" && $w->{xcode}) { print $1 if $w->{xcode}{recommendedVersion} =~ /^(\d+\.\d+)/; last } }' "$1/WorkloadDependencies.json" 2>/dev/null || true
}

# --platform-fixes. The builds of a release branch have final version numbers, so each is on the feed of its commit: the
# version of the manifest of ID and then the feeds of the newest commit of REPO that has it, on the release branch of the
# first of the SDK's bands with one (release/11.0.1xx for 11.0.100); with XCODE, of the newest one made for it. Reads work
# from the caller.
platform_feeds() {
  local repo="$1" id="$2" band="$3" xcode="$4" b branch text sha feed version other=""
  for b in $(bands_for "$band"); do
    branch="release/${b%00}xx"
    text="$(get_text "$GITHUB_API/repos/$repo/commits?sha=$branch&per_page=100")" || exit 1
    for sha in $(echo "$text" | perl -MJSON::PP -0777 -ne 'my $d = eval { decode_json($_) } or exit 0; print "$_->{sha}\n" for @$d'); do
      feed="$(feed_url "darc-pub-$(echo "$repo" | tr / -)-$(echo "$sha" | cut -c1-8)")"
      version="$(versions "$feed" "$id.manifest-$b")" || exit 1
      version="$(echo "$version" | tail -1)"
      [ -n "$version" ] || continue
      if [ -n "$xcode" ]; then
        # builds that start alike (27.3.*) are made for the same Xcode: one look is enough
        case " $other " in *" ${version%.*} "*) continue ;; esac
        download_manifest "$feed" "$id.manifest-$b" "$version"
        [ "$(required_xcode "$work/data")" = "$xcode" ] || { other="$other ${version%.*}"; continue; }
      fi
      echo "$version"; commit_feeds "$repo" "$sha"
      return 0
    done
  done
}

# The feeds to search for manifests, into the caller's `feeds` array: nuget.org, and unless the SDK is a released final build
# (default_feeds=released) dotnet<major> and the isolated feeds of the SDK's own commit, then --platform-fixes, --maui-branch and
# --feeds. Reads band, major, commit, platform_fixes, maui_branch, extra_feeds, default_feeds from the caller, and sets its
# apple_like: how the versions made for the installed Xcode start ("27.2."), with --platform-fixes.
collect_feeds() {
  local f list xcode
  feeds=()
  [ "$default_feeds" = 0 ] || add_feed "$NUGET_ORG"   # first: of a version several feeds have, the public copy is taken
  if [ "$default_feeds" = 1 ]; then
    f="$(feed_url "dotnet$major")"; if feed_exists "$f"; then add_feed "$f"; fi
    if [ -n "$commit" ]; then
      list="$(commit_feeds dotnet/dotnet "$commit")" || exit 1
      for f in $list; do add_feed "$f"; done
    fi
  fi
  if [ "$platform_fixes" = 1 ] && [ -n "$(label_of "$band")" ]; then
    log "--platform-fixes: nothing to add, the builds of a prerelease band are all on dotnet$major"
  elif [ "$platform_fixes" = 1 ]; then
    xcode="$(installed_xcode)"
    list="$(platform_feeds dotnet/android microsoft.net.sdk.android "$band" "")" || exit 1
    list="$(echo "$list" | tail -n +2)"
    [ -n "$list" ] || log "--platform-fixes: no build of dotnet/android for band $band"
    f="$(platform_feeds dotnet/macios microsoft.net.sdk.ios "$band" "$xcode")" || exit 1
    [ -n "$f" ] || log "--platform-fixes: no build of dotnet/macios for band $band${xcode:+ and Xcode $xcode}"
    if [ -n "$f" ] && [ -n "$xcode" ]; then apple_like="$(echo "$f" | head -1)"; apple_like="${apple_like%.*}."; fi
    for f in $list $(echo "$f" | tail -n +2); do add_feed "$f"; done
  fi
  case "$maui_branch" in
    none|auto) ;;
    *) list="$(config_feeds dotnet/maui "$maui_branch" "dotnet$major|dotnet$major-transport|darc-pub-.*")" || exit 1
       [ -n "$list" ] || die "no feeds in the NuGet.config of dotnet/maui's $maui_branch (see --maui-branch)"
       for f in $list; do add_feed "$f"; done ;;
  esac
  for f in $(echo "$extra_feeds" | tr ',' ' '); do add_feed "$f"; done
  [ ${#feeds[@]} -gt 0 ] || die "no feeds to search (see --feeds)"
  log "Feeds:"
  for f in "${feeds[@]}"; do log "  $f"; done
}

# The feed each manifest in the folder came from, DIR/manifest-feeds.txt, a "package version feed" per line. A later run may
# keep a manifest that no feed it searches has (one of --platform-fixes): its packs are still on the feed noted here.
# Both read dir from the caller.
note_feed() {
  local notes="$dir/manifest-feeds.txt"
  { grep -v -F -- "$1 " "$notes" 2>/dev/null || true; echo "$1 $2 $3"; } > "$work/manifest-feeds" && mv "$work/manifest-feeds" "$notes"
}
noted_feed() { awk -v p="$1" -v v="$2" '$1 == p && $2 == v { print $3 }' "$dir/manifest-feeds.txt" 2>/dev/null | tail -1 || true; }

# True when FEED has VERSION of package PKG
has_package() { local all; all="$(versions "$1" "$2")" || exit 1; echo "$all" | grep -q -x -F -- "$3"; }
# The packages behind the packs of a WorkloadManifest.json, "id<TAB>version", lowercase; of a pack with one package per
# host, the first
manifest_packs() {
  perl -MJSON::PP -0777 -ne 's/^\s*\/\/[^\n]*//mg; s/,(\s*[}\]])/$1/g; my $d = eval { decode_json($_) } or exit 0; my %p = %{ $d->{packs} || {} };
    for my $n (sort keys %p) { my $a = $p{$n}{"alias-to"}; my $id = $a && %$a ? $a->{(sort keys %$a)[0]} : $n; print lc($id), "\t$p{$n}{version}\n" }' "$1" | sort -u
}
# Add to `feeds` what the packs of manifest package PKG VERSION, found on FEED and placed in FOLDER, need: FEED itself,
# and for the packs on none of the feeds so far those of the isolated feeds that have them, among the feeds of the commit
# the manifest was built from and the ones the NuGet.config of that commit lists. A manifest on nuget.org is a released one:
# so are its packs. Reads default_feeds from the caller.
add_manifest_feeds() {
  local feed="$1" pkg="$2" version="$3" folder="$4" source repo sha more f id v packs missing="" still before=${#feeds[@]}
  [ "$feed" != "$NUGET_ORG" ] || return 0
  add_feed "$feed"
  if [ "$default_feeds" != 0 ]; then
    packs="$(manifest_packs "$folder/WorkloadManifest.json")"
    while IFS='	' read -r id v; do
      [ -n "$id" ] || continue
      for f in "$feed" "${feeds[@]}"; do if has_package "$f" "$id" "$v"; then continue 2; fi; done
      missing="$missing$id	$v
"
    done <<< "$packs"
    if [ -n "$missing" ]; then
      source="$(package_source "$feed" "$pkg" "$version")" || exit 1
      repo="${source%%	*}"; sha="${source#*	}"; more=""
      if [ -n "$source" ]; then
        more="$(commit_feeds "$repo" "$sha")" || exit 1
        f="$(config_feeds "$repo" "$sha" 'darc-pub-.*')" || exit 1
        more="$more $f"
      fi
      for f in $more; do
        still=""
        while IFS='	' read -r id v; do
          [ -n "$id" ] || continue
          if has_package "$f" "$id" "$v"; then add_feed "$f"; else still="$still$id	$v
"; fi
        done <<< "$missing"
        missing="$still"
        [ -n "$missing" ] || break
      done
    fi
  fi
  for f in "${feeds[@]:$before}"; do log "      + $(feed_name "$f")"; done
  [ -z "$missing" ] || printf '%s' "$missing" | while IFS='	' read -r id v; do log "      ! $id $v is on none of the feeds: a workload that needs it will not install"; done
}

# The newest build of manifest package PKG, as "version<TAB>feed" (empty when none), across the feeds given after HAVE, the
# versions already in the folder (space-separated; "-" stands for their feed unless one of the feeds has them too).
# Builds of the band's own prerelease lane come first: other lanes publish into the band too, and a preview build from
# main can outrank the band's rc build by version alone. With apple_like, only the Apple builds for the installed Xcode
# count, when there are any. Reads apple_like, work from the caller.
select_manifest() {
  local pkg="$1" have="$2" f v list lane; shift 2
  : > "$work/candidates"
  for f in "$@"; do
    list="$(versions "$f" "$pkg")" || exit 1
    for v in $list; do printf '%s\t%s\n' "$v" "$f" >> "$work/candidates"; done
  done
  for v in $have; do cut -f1 "$work/candidates" | grep -q -x -F -- "$v" || printf '%s\t-\n' "$v" >> "$work/candidates"; done
  lane="$(lane_pattern "$(label_of "${pkg##*.manifest-}")")"
  if [ -n "$lane" ] && cut -f1 "$work/candidates" | grep -q -E -- "$lane"; then
    LANE="$lane" awk -F '\t' '$1 ~ ENVIRON["LANE"]' "$work/candidates" > "$work/candidates.lane" && mv "$work/candidates.lane" "$work/candidates"
  fi
  case "$pkg" in microsoft.net.sdk.ios.*|microsoft.net.sdk.maccatalyst.*|microsoft.net.sdk.macos.*|microsoft.net.sdk.tvos.*)
    if [ -n "${apple_like:-}" ]; then
      awk -F '\t' -v like="$apple_like" 'index($1, like) == 1' "$work/candidates" > "$work/candidates.xcode"
      [ ! -s "$work/candidates.xcode" ] || mv "$work/candidates.xcode" "$work/candidates"
    fi ;;
  esac
  pick_highest < "$work/candidates"
}

# The manifest of ID for an SDK of BAND, as "band<TAB>version<TAB>feed" (empty when none): the first of the SDK's bands
# that has one, on the feeds or already under MANIFESTS (an sdk-manifests folder, "" for none). When no feed has one for
# the SDK's own band, the CI feed is searched too. Reads feeds, default_feeds, work from the caller.
find_manifest() {
  local id="$1" band="$2" manifests="$3" b have chosen
  for b in $(bands_for "$band"); do
    have=""; [ -z "$manifests" ] || have="$(ls "$manifests/$b/$id" 2>/dev/null | tr '\n' ' ' || true)"
    chosen="$(select_manifest "$id.manifest-$b" "$have" "${feeds[@]}")" || exit 1
    [ -z "$chosen" ] || [ "${chosen#*	}" = - ] || break
    if [ "$default_feeds" = 1 ] && [ "$b" = "$band" ]; then
      chosen="$(select_manifest "$id.manifest-$b" "$have" "$(feed_url "$CI_FEED")")" || exit 1
    fi
    [ -z "$chosen" ] || break
  done
  [ -z "$chosen" ] || printf '%s\t%s\n' "$b" "$chosen"
}

# Download manifest package PKG VERSION from FEED and leave its data/ folder in $work/data
download_manifest() {
  "${CURL[@]}" -f --retry 4 "$(flat "$1")/$2/$3/$2.$3.nupkg" -o "$work/manifest.nupkg" || die "could not download $2 $3 from $(feed_name "$1")"
  rm -rf "${work:?}/data" && unzip -q -o "$work/manifest.nupkg" 'data/*' -d "$work"
}

# The manifest ids to look for on the feeds, lowercase, one per line: every *.manifest-<band> package the dnceng feeds
# list through their package search (a substring query), plus the ids an SDK of this major lists in its
# KnownWorkloadManifests.txt (nuget.org's search does not return these packages, its flat index does; each id is then
# probed on every feed and the absent ones are skipped). Reads feeds, band, major from the caller.
discover_manifest_ids() {
  local f n list names=""
  for f in "${feeds[@]}"; do
    case "$f" in
      "$DNCENG"/*)
        list="$(get_text "$FEEDS_API/$(feed_name "$f")/packages?packageNameQuery=manifest-$band&api-version=7.1&\$top=500")" || exit 1
        names="$names
$(echo "$list" | tr -d '\r\n' | grep -o '"name": *"[^"]*"' | sed 's/.*"\([^"]*\)"$/\1/' || true)" ;;
    esac
  done
  {
    echo "$names" | tr '[:upper:]' '[:lower:]' | grep -E "\.manifest-$band\$" | grep -v '\.msi\.' | sed "s/\.manifest-$band\$//" || true
    for n in android ios maccatalyst macos tvos maui; do echo "microsoft.net.sdk.$n"; done
    for n in current $(seq 6 $((major - 1)) | sed 's/^/net/'); do
      echo "microsoft.net.workload.mono.toolchain.$n"; echo "microsoft.net.workload.emscripten.$n"
    done
  } | sort -u
}

# The workload ids a WorkloadManifest.json defines, abstract ones excluded, one per line (the files carry // comments
# and trailing commas, which JSON::PP rejects)
manifest_workloads() {
  perl -MJSON::PP -0777 -ne 's/^\s*\/\/[^\n]*//mg; s/,(\s*[}\]])/$1/g; my $d = eval { decode_json($_) } or exit 0;
    for my $w (sort keys %{ $d->{workloads} || {} }) { print "$w\n" unless $d->{workloads}{$w}{abstract} }' "$1"
}

# --list-workloads: the manifests of a channel's band on the feeds and the workload ids each defines, without
# downloading the SDK. The build (version and commit) comes from the channel's archive link (or --version), the band from
# the version, the feeds as for an install. Reads channel, quality, version, maui_branch, extra_feeds, default_feeds, work
# from main.
show_workloads() {
  local url build sdk_version commit band major apple_like="" feeds=() ids id chosen b best best_feed workloads found="" missing=""
  if [ -n "$version" ]; then url="$(version_url "$version")" || exit 1; else url="$(channel_url "$channel" "$quality")"; url="${url%/*}"; fi
  [ -n "$url" ] || die "no SDK archive behind ${version:-https://aka.ms/dotnet/$channel} (see --list-channels)"
  build="$(build_of "$url")" || exit 1
  [ -n "$build" ] || die "no build information in $url"
  if [ "$default_feeds" = 1 ] && is_released "$url"; then default_feeds=released; fi
  sdk_version="${build%%	*}"; commit="${build#*	}"
  band="$(band_of "$sdk_version")"; major="$(major_of "$sdk_version")"
  log "SDK $sdk_version (band $band)${channel:+, channel $channel}"
  collect_feeds
  log "Manifests ($band) and the workloads each defines:"
  ids="$(discover_manifest_ids)" || exit 1
  for id in $ids; do
    chosen="$(find_manifest "$id" "$band" "")" || exit 1
    [ -n "$chosen" ] || continue
    b="$(echo "$chosen" | cut -f1)"; best="$(echo "$chosen" | cut -f2)"; best_feed="$(echo "$chosen" | cut -f3)"
    download_manifest "$best_feed" "$id.manifest-$b" "$best"
    log "  $id: $best  ($(feed_name "$best_feed"))$([ "$b" = "$band" ] || echo ", band $b")"
    workloads="$([ ! -f "$work/data/WorkloadManifest.json" ] || manifest_workloads "$work/data/WorkloadManifest.json" | tr '\n' ' ' | sed 's/ $//')"
    log "      ${workloads:-(abstract workloads only: extended by others)}"
    found="$found $id"
  done
  [ -n "$found" ] || die "no *.manifest-$band package on any of the feeds"
  # the ids an SDK with the mobile workloads knows, so that a lane that lacks one says so
  for id in microsoft.net.sdk.android microsoft.net.sdk.ios microsoft.net.sdk.maccatalyst microsoft.net.sdk.macos microsoft.net.sdk.tvos microsoft.net.sdk.maui; do
    case " $found " in *" $id "*) ;; *) missing="$missing $id" ;; esac
  done
  [ -z "$missing" ] || log "Not on any of the feeds for this band:$missing"
  log "Install: $0 ${channel:+--channel $channel }${version:+--version $version }--workloads <id,id,...>"
}

main() {
  local dir="./.dotnet" channel="" quality="daily" version="" workloads="" maui_branch="none"
  local extra_feeds="" default_feeds=1 compat_runtime="" platform_fixes=0 global_json=1 nuget_config=1 skip_sdk=0 manifests_only=0 prune=0 clean=0 list_workloads=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -d|--dir) dir="$2"; shift 2 ;;
      -c|--channel) channel="$2"; shift 2 ;;
      -q|--quality) quality="$2"; shift 2 ;;
      -v|--version) version="$2"; shift 2 ;;
      -w|--workloads) workloads="$2"; shift 2 ;;
      -b|--maui-branch) maui_branch="$2"; shift 2 ;;
      --platform-fixes) platform_fixes=1; shift ;;
      -f|--feeds) extra_feeds="$2"; shift 2 ;;
      --no-default-feeds) default_feeds=0; shift ;;
      --compat-runtime) compat_runtime="$2"; shift 2 ;;
      --no-global-json) global_json=0; shift ;;
      --no-nuget-config) nuget_config=0; shift ;;
      --skip-sdk) skip_sdk=1; shift ;;
      --manifests-only) manifests_only=1; shift ;;
      --prune) prune=1; shift ;;
      --list-channels) list_channels; return 0 ;;
      --list-workloads) list_workloads=1; shift ;;
      --clean) clean=1; shift ;;
      -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; return 0 ;;
      *) die "unknown option $1 (see --help)" ;;
    esac
  done
  if [ "$clean" = 1 ]; then
    [ -d "$dir" ] || die "$dir does not exist"
    dir="$(cd "$dir" && pwd)"
    # only a folder this script could have made: a dotnet executable or an sdk/ folder inside
    if [ ! -x "$dir/dotnet" ] && [ ! -f "$dir/dotnet.exe" ] && [ ! -d "$dir/sdk" ]; then
      die "$dir does not look like a .NET folder (no dotnet executable, no sdk/): not removing it"
    fi
    rm -rf "${dir:?}"
    log "Removed $dir"
    local rel="$dir"
    case "$dir" in "$PWD"/*) rel="${dir#"$PWD"/}" ;; esac
    if [ -f global.json ] && grep -q -F -- "\"$(json_escape "$rel")\"" global.json; then
      rm -f global.json
      log "Removed global.json (it pointed at $rel)"
    fi
    local config; config="$(nuget_config)"
    if [ -n "$config" ] && grep -q -F -- "$NUGET_CONFIG_MARK" "$config" && grep -q -F -- "value=\"$(xml_escape "$rel")/nuget-packages\"" "$config"; then
      rm -f "$config"
      log "Removed $config (written for $rel)"
    fi
    return 0
  fi
  if [ "$list_workloads" = 1 ]; then
    [ -n "$channel$version" ] || die "choose a channel with --channel (or an exact SDK with --version) to list its workloads"
    work="$(mktemp -d)"
    trap 'rm -rf "${work:?}"' EXIT
    for tool in curl unzip perl; do command -v "$tool" >/dev/null || die "$tool is required"; done
    show_workloads
    return 0
  fi
  if [ "$skip_sdk" = 0 ] && [ -z "$channel" ] && [ -z "$version" ]; then
    die "choose a daily-build channel with --channel (or an exact SDK with --version). The channels with dailies: $0 --list-channels"
  fi
  mkdir -p "$dir"
  dir="$(cd "$dir" && pwd)"
  work="$(mktemp -d)"   # not local: the EXIT trap runs after main returns
  trap 'rm -rf "${work:?}"' EXIT
  for tool in curl unzip perl; do command -v "$tool" >/dev/null || die "$tool is required"; done

  # ---- 1. SDK ----------------------------------------------------------------------------------------------------------
  if [ "$skip_sdk" = 0 ]; then
    local url build installed replaced="" into="$dir"
    if [ -n "$version" ]; then url="$(version_url "$version")" || exit 1; else url="$(channel_url "$channel" "$quality")"; url="${url%/*}"; fi
    [ -n "$url" ] || die "no SDK archive behind ${version:-https://aka.ms/dotnet/$channel} (see --list-channels)"
    if [ "$default_feeds" = 1 ] && is_released "$url"; then default_feeds=released; fi
    build="$(build_of "$url")" || exit 1
    installed="$(head -1 "$dir/sdk/${build%%	*}/.version" 2>/dev/null | tr -d '\r' || true)"
    if [ -n "$build" ] && [ -n "$installed" ] && [ "$installed" != "${build#*	}" ]; then
      log "SDK ${build%%	*} in $dir is the build of commit $(echo "$installed" | cut -c1-8), today's is $(echo "${build#*	}" | cut -c1-8): replacing it"
      replaced="${build%%	*}"; into="$work/sdk"
    fi
    "${CURL[@]}" -f --retry 4 "$INSTALL_SCRIPT_URL" -o "$work/dotnet-install.sh"
    if [ -n "$version" ]; then
      # --version and --quality are mutually exclusive; dailies are served from ci.dot.net/public, one of the script's feeds
      bash "$work/dotnet-install.sh" --version "$version" --install-dir "$into" --no-path
    else
      # resolves https://aka.ms/dotnet/<channel>/<quality>/dotnet-sdk-<os>-<arch>.tar.gz
      bash "$work/dotnet-install.sh" --channel "$channel" --quality "$quality" --install-dir "$into" --no-path
    fi
    if [ -n "$replaced" ]; then
      # the old build goes only now that the new one is here in full: a failed download leaves the folder as it was
      [ -f "$into/sdk/$replaced/.version" ] || die "the new build of SDK $replaced did not arrive; $dir is unchanged"
      remove_build "$dir" "$replaced"
      cp -R "$into/." "$dir/" && rm -rf "${into:?}"
    fi
  fi
  [ -x "$dir/dotnet" ] || die "no dotnet in $dir"
  # The SDK this run installed (an explicit --version stays selected when a newer build is in the folder); with --skip-sdk
  # the newest one in the folder, read from the folder: `dotnet --version` would obey a global.json pinned to an older one
  local sdk_version=""
  if [ "$skip_sdk" = 0 ] && [ -n "${build:-}" ]; then sdk_version="${build%%	*}"; else sdk_version="$(newest_dir "$dir/sdk")"; fi
  [ -n "$sdk_version" ] || die "no SDK in $dir/sdk"
  [ -d "$dir/sdk/$sdk_version" ] || die "SDK $sdk_version is not in $dir/sdk"
  # sdk/<version>/.version: the commit of dotnet/dotnet, the version, the rid, the full build version
  local band major prev commit
  band="$(band_of "$sdk_version")"; major="$(major_of "$sdk_version")"; prev=$((major - 1))
  commit="$(head -1 "$dir/sdk/$sdk_version/.version" 2>/dev/null | tr -d '\r' || true)"
  log "SDK $sdk_version (band $band) in $dir"
  # dotnet commands run from a directory of their own, whose global.json selects this SDK: one up the tree would select
  # another, and so would the newest SDK in the folder
  local run_dir="$work/run"; mkdir -p "$run_dir"
  printf '{ "sdk": { "version": "%s" } }\n' "$sdk_version" > "$run_dir/global.json"
  dotnet() { (cd "$run_dir" && DOTNET_ROOT="$dir" DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 DOTNET_GENERATE_ASPNET_CERTIFICATE=false "$dir/dotnet" "$@"); }

  # ---- 2. Feeds --------------------------------------------------------------------------------------------------------
  local feeds=() f apple_like=""
  collect_feeds

  # ---- 3. Manifests of this band -----------------------------------------------------------------------------------------
  local ids="$work/manifest-ids.txt"
  if [ -f "$dir/sdk/$sdk_version/KnownWorkloadManifests.txt" ]; then
    cp "$dir/sdk/$sdk_version/KnownWorkloadManifests.txt" "$ids"
  elif [ -f "$dir/sdk/$sdk_version/IncludedWorkloadManifests.txt" ]; then
    cp "$dir/sdk/$sdk_version/IncludedWorkloadManifests.txt" "$ids"
  else
    for d in "$dir"/sdk-manifests/*/*/; do [ -d "$d" ] || continue; d="${d%/}"; echo "${d##*/}"; done | grep -v '^workloadsets$' | sort -u > "$ids"
  fi
  log "Manifests ($band):"
  local id b v chosen best best_feed have target d need xcode manifests_changed=0
  while IFS= read -r id || [ -n "$id" ]; do
    id="$(echo "$id" | tr -d '\r' | tr '[:upper:]' '[:lower:]')"
    [ -z "$id" ] && continue
    target="$dir/sdk-manifests/$band/${id:?}"
    if [ -d "$target/$sdk_version" ]; then
      # built together with this SDK (the runtime's manifests): a newer one would pair it with another build's packs
      b="$band"; best="$sdk_version"; best_feed="-"
      log "  $id: $best (the SDK's own)"
    else
      chosen="$(find_manifest "$id" "$band" "$dir/sdk-manifests")" || exit 1
      if [ -z "$chosen" ]; then
        have="$(ls -d "$dir"/sdk-manifests/*/"$id"/*/ 2>/dev/null | tail -1 || true)"
        log "  $id: no $id.manifest-$band on any feed, keeping the SDK's ${have:-<none>}"
        continue
      fi
      b="$(echo "$chosen" | cut -f1)"; best="$(echo "$chosen" | cut -f2)"; best_feed="$(echo "$chosen" | cut -f3)"
      target="$dir/sdk-manifests/${b:?}/${id:?}"
      if [ -d "$target/$best" ]; then
        log "  $id: $best (present)"
      else
        log "  $id: $best  ($(feed_name "$best_feed"))"
        download_manifest "$best_feed" "$id.manifest-$b" "$best"
        mkdir -p "$target/$best" && cp -R "$work/data/." "$target/$best/"
        manifests_changed=1
      fi
    fi
    # the resolver takes the highest version folder, so the chosen one must be the only one
    for d in "$target"/*/; do
      [ "$(basename "$d")" = "$best" ] || { rm -rf "${d:?}"; manifests_changed=1; }
    done
    if [ "$id" = microsoft.net.sdk.ios ]; then
      need="$(required_xcode "$target/$best")"; xcode="$(installed_xcode)"
      [ -z "$need" ] || [ -z "$xcode" ] || [ "$need" = "$xcode" ] || log "      ! made for Xcode $need, this Mac has $xcode: Apple builds will ask for that one"
    fi
    if [ "$best_feed" = - ] && [ "$default_feeds" != 0 ]; then
      best_feed="$(noted_feed "$id.manifest-$b" "$best")"
      if [ -z "$best_feed" ] || ! feed_exists "$best_feed"; then best_feed="-"; fi
    fi
    if [ "$best_feed" != - ]; then
      note_feed "$id.manifest-$b" "$best" "$best_feed"
      add_manifest_feeds "$best_feed" "$id.manifest-$b" "$best" "$target/$best"
    fi
  done < "$ids"
  # manifest versions pinned by an earlier install would override the folders above; the SDK keeps that pin under
  # metadata/workloads/<ProcessArchitecture>/<band>/InstallState (Arm64, X64, ...), so glob over the architecture folder
  rm -f "$dir"/metadata/workloads/*/"$band"/InstallState/default.json

  # ---- 4. Compat manifests of the previous major ---------------------------------------------------------------------------
  if [ -n "$compat_runtime" ]; then
    patch_compat_manifests "$dir" "$prev" "$compat_runtime" force
  else
    compat_runtime="$(newest_public_runtime "$prev")" || exit 1
    if [ -n "$compat_runtime" ]; then patch_compat_manifests "$dir" "$prev" "$compat_runtime"
    else log "  (no public .NET $prev runtime found on nuget.org: compat manifests left as they are)"; fi
  fi

  # ---- 5. Packs ----------------------------------------------------------------------------------------------------------
  local sources=()
  add_feed "$NUGET_ORG"   # packs of released runtimes and tools
  for f in "${feeds[@]}"; do sources+=(--source "$f"); done
  # a workload that no manifest of the SDK's bands defines ends the run before anything is installed: the installer would
  # take it from an older manifest the SDK bundles, or leave it out of a run that looks successful
  local w m known="" undefined=""
  if [ -n "$workloads" ]; then
    known="$(for b in $(bands_for "$band"); do for m in "$dir/sdk-manifests/$b"/*/*/WorkloadManifest.json; do
      if [ -f "$m" ]; then manifest_workloads "$m"; fi; done; done | sort -u)"
    for w in $(echo "$workloads" | tr ',' ' '); do
      echo "$known" | grep -q -x -F -- "$w" || undefined="${undefined:+$undefined, }$w"
    done
    [ -z "$undefined" ] || die "no manifest of band $band defines: $undefined. Nothing was installed; the workloads it has: $(echo "$known" | tr '\n' ' ')"
  fi
  if [ "$manifests_only" = 1 ] || [ -z "$workloads" ]; then
    [ -n "$workloads" ] || log "No workloads requested (-w). Later: $dir/dotnet workload install <id> --skip-manifest-update --skip-sign-check ${sources[*]}"
  else
    # shellcheck disable=SC2046
    dotnet workload install $(echo "$workloads" | tr ',' ' ') --skip-manifest-update --skip-sign-check "${sources[@]}"
    dotnet workload clean >/dev/null 2>&1 || true
    dotnet workload list
  fi
  # MSBuild nodes and compiler servers started by this SDK outlive a build and keep the manifests they loaded: a build
  # after a refresh would still import the targets of a manifest version that is gone
  if [ "$manifests_changed" = 1 ] || { [ "$manifests_only" != 1 ] && [ -n "$workloads" ]; }; then
    dotnet build-server shutdown > /dev/null 2>&1 || true
  fi

  # ---- 6. Prune ----------------------------------------------------------------------------------------------------------
  if [ "$prune" = 1 ]; then
    local sub keep d v
    # SDKs older than the selected one; a newer one stays
    for d in "${dir:?}/sdk"/*/; do
      [ -d "$d" ] || continue; d="${d%/}"; v="${d##*/}"
      [ "$v" = "$sdk_version" ] && continue
      [ "$(printf '%s\t\n%s\t\n' "$v" "$sdk_version" | pick_highest | cut -f1)" = "$sdk_version" ] || continue
      log "  pruning sdk/$v"; rm -rf "${d:?}"
    done
    # runtimes and hosts: the newest of each, but only when the selected SDK is the newest, as an older SDK runs on its own
    if [ "$(newest_dir "$dir/sdk")" = "$sdk_version" ]; then
      for sub in shared/Microsoft.NETCore.App shared/Microsoft.AspNetCore.App host/fxr; do
        [ -d "$dir/$sub" ] || continue
        keep="$(newest_dir "$dir/$sub")"
        for d in "${dir:?}/${sub:?}"/*/; do
          [ -d "$d" ] || continue; d="${d%/}"
          [ "${d##*/}" = "$keep" ] || { log "  pruning $sub/${d##*/}"; rm -rf "${d:?}"; }
        done
      done
    else
      log "  runtimes kept: SDK $sdk_version is not the newest in $dir"
    fi
  fi

  # ---- 7. global.json, NuGet.config ----------------------------------------------------------------------------------------------------
  if [ "$global_json" = 1 ]; then
    local rel="$dir" rel_json sdk_json
    case "$dir" in "$PWD"/*) rel="${dir#"$PWD"/}" ;; esac
    rel_json="$(json_escape "$rel")"; sdk_json="$(json_escape "$sdk_version")"
    cat > global.json <<JSON
{
  "sdk": {
    "version": "$sdk_json",
    "paths": [ "$rel_json", "\$host\$" ],
    "errorMessage": "The .NET SDK $sdk_json was not found in $rel_json: run the install script again."
  }
}
JSON
    log "global.json: SDK $sdk_version from $rel"
    [ "$nuget_config" = 0 ] || write_nuget_config "$rel"
  fi
  log "Manifests in $dir/sdk-manifests:"
  for b in $(bands_for "$band"); do
    for d in "$dir/sdk-manifests/$b"/*/; do
      [ ! -d "$d" ] || [ "$(basename "$d")" = "workloadsets" ] || log "  $b/$(basename "$d"): $(ls "$d" | tr '\n' ' ')"
    done
  done
  log "Workload commands look at the folder of the dotnet that runs them: use $dir/dotnet workload list (builds need nothing)."
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
