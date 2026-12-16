#!/usr/bin/env bash
# This repository's defaults for the in-folder nightly installer: the next .NET 11 servicing build (channel 11.0.1xx), to
# try its fixes before they ship, with the maui workload. The SDK goes to ./.dotnet at the repository root, with a
# global.json next to it; both are git-ignored, and --clean removes them.
# Any option of install-dotnet-nightly.sh can be appended, e.g. --prune, --platform-fixes (unreleased iOS and Android
# builds) or --channel 11.0.2xx.
# install-dotnet-nightly.sh is a copy of install.sh from https://github.com/danardelean/dotnet-nightly-local.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/install-dotnet-nightly.sh --dir .dotnet --channel 11.0.1xx --workloads maui --no-nuget-config "$@"

# What the repository's NuGet.config cannot know, for Directory.Build.props to import while the SDK is here: the runtime of
# a servicing build (a version with no label) is only on the feed of its commit. Its packages already have the number of
# the release, so they stay in this folder, out of the machine's cache.
[ -f global.json ] && [ -d .dotnet/sdk ] || exit 0
version="$(sed -n 's/.*"version": "\([^"]*\)".*/\1/p' global.json)"
feed=""
case "$version" in
  *-*) ;;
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
