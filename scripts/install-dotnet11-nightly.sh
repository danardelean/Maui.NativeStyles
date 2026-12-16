#!/usr/bin/env bash
# This repository's defaults for the in-folder nightly installer: the next .NET 11 servicing build (channel 11.0.1xx), to
# try its fixes before they ship, with the maui workload. The SDK goes to ./.dotnet at the repository root, with a
# global.json next to it; both are git-ignored, and --clean removes them.
# Any option of install-dotnet-nightly.sh but --dir can be appended, e.g. --prune, --platform-fixes (unreleased iOS and
# Android builds) or --channel 11.0.2xx.
# install-dotnet-nightly.sh is a copy of install.sh from https://github.com/danardelean/dotnet-nightly-local.
set -euo pipefail
cd "$(dirname "$0")/.."
# The folder is fixed: Directory.Build.props imports .dotnet/nightly.props, which this script writes after the install
for arg in "$@"; do
  case "$arg" in
    -d|--dir|--dir=*)
      echo "error: this script always installs into .dotnet, where Directory.Build.props looks for nightly.props;" \
        "for another folder run scripts/install-dotnet-nightly.sh directly" >&2
      exit 1 ;;
  esac
done
scripts/install-dotnet-nightly.sh --dir .dotnet --channel 11.0.1xx --workloads maui --no-nuget-config "$@"

# What nuget.org cannot provide, for Directory.Build.props to import while the SDK is here: the runtime of a daily build.
# A prerelease build (a version with a label) has it on the dotnet<major> feed. A servicing build (no label) has it only on
# the feed of its commit, and its packages already have the number of the release, so they stay in this folder, out of
# the machine's cache.
[ -f global.json ] && [ -d .dotnet/sdk ] || exit 0
version="$(sed -n 's/.*"version": "\([^"]*\)".*/\1/p' global.json)"
feed=""
case "$version" in
  *-*) feed="https://pkgs.dev.azure.com/dnceng/public/_packaging/dotnet${version%%.*}/nuget/v3/index.json" ;;
  *) feed="https://pkgs.dev.azure.com/dnceng/public/_packaging/darc-pub-dotnet-dotnet-$(head -c 8 ".dotnet/sdk/$version/.version")/nuget/v3/index.json" ;;
esac
cat > .dotnet/nightly.props <<XML
<Project>
  <PropertyGroup>
    <RestoreAdditionalProjectSources>\$(RestoreAdditionalProjectSources);$feed</RestoreAdditionalProjectSources>
    <RestorePackagesPath>\$(MSBuildThisFileDirectory)nuget-packages</RestorePackagesPath>
  </PropertyGroup>
</Project>
XML
echo "Restores: packages in .dotnet/nuget-packages${feed:+, plus the feed $feed}"
