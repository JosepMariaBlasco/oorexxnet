#!/usr/bin/env bash
# The working environment of ooRexx/.NET, on demand:
#   1. ooRexx: main/trunk at its newest revision, built from SVN into
#      /usr/local (svn export, CMake Release with -DORX_BLD_LVL; subversion,
#      cmake, g++; about two minutes), as the CI does (oorexx-bridges,
#      CONVENTIONS.md, "Which ooRexx": nothing pinned); OOREXX_REV=<n> builds
#      that revision instead. Nothing is done if /usr/local already has it.
#      On macOS (or any system without apt-get) ooRexx 5 must be installed
#      beforehand, `rexx` on the PATH;
#   2. .NET SDKs into $DOTNET_DIR (default /home/claude/dotnet where that is
#      writable, else ~/.dotnet) with Microsoft's dotnet-install.sh (default
#      channels 8.0 and 10.0, the two LTS; DOTNET_CHANNELS to change them).
# Then:  export DOTNET_ROOT=$DOTNET_DIR PATH=$DOTNET_DIR:$PATH
# Usage: setup-env.sh [--no-dotnet]
set -euo pipefail
if [ -z "${DOTNET_DIR:-}" ]; then
  if [ -d /home/claude ] && [ -w /home/claude ]; then DOTNET_DIR=/home/claude/dotnet; else DOTNET_DIR=$HOME/.dotnet; fi
fi
CHANNELS=${DOTNET_CHANNELS:-"8.0 10.0"}
TMP=$(mktemp -d)
U=https://svn.code.sf.net/p/oorexx/code-0/main/trunk
try() { for n in 1 2 3 4 5; do "$@" && return 0; echo "attempt $n failed: $*" >&2; sleep $((n * 10)); done; return 1; }

if command -v apt-get >/dev/null 2>&1; then
  command -v svn >/dev/null 2>&1 && command -v cmake >/dev/null 2>&1 && command -v g++ >/dev/null 2>&1 ||
    { apt-get update -qq && apt-get install -y -qq subversion cmake g++ >/dev/null; }
  if [ -n "${OOREXX_REV:-}" ]; then REV=$(try svn info -r "$OOREXX_REV" --show-item last-changed-revision "$U")
  else REV=$(try svn info --show-item last-changed-revision "$U"); fi
  have=$(rexx -v 2>/dev/null | sed -n '1s/.* r\([0-9]*\).*/\1/p' || true)
  if [ "$have" = "$REV" ]; then
    echo "== ooRexx main/trunk r$REV is already installed"
  else
    echo "== ooRexx main/trunk r$REV from SVN -> /usr/local${have:+ (replacing r$have)}"
    try svn export -q --force -r "$REV" "$U" "$TMP/oorexx"
    cmake -S "$TMP/oorexx" -B "$TMP/oorexx-build" -DCMAKE_BUILD_TYPE=Release -DBUILD_DOCS=OFF \
          -DORX_BLD_LVL="$REV" -DCMAKE_INSTALL_PREFIX=/usr/local >/dev/null
    cmake --build "$TMP/oorexx-build" -j"$(nproc)" >/dev/null
    dpkg -s oorexx >/dev/null 2>&1 && dpkg -r oorexx >/dev/null   # (a package's files would stay)
    cmake --install "$TMP/oorexx-build" >/dev/null
    ldconfig
  fi
elif ! command -v rexx >/dev/null 2>&1; then
  echo "ooRexx 5 (main/trunk) is needed: install it and put its bin/ on the PATH" >&2; exit 1
fi
rexx -v 2>&1 | head -1

[[ "${1:-}" == "--no-dotnet" ]] && exit 0
echo "== .NET SDKs: $CHANNELS -> $DOTNET_DIR"
curl -fsSL -o "$TMP/dotnet-install.sh" https://dot.net/v1/dotnet-install.sh
for ch in $CHANNELS; do
  bash "$TMP/dotnet-install.sh" --channel "$ch" --install-dir "$DOTNET_DIR" >/dev/null
done
DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 "$DOTNET_DIR/dotnet" --list-sdks
echo "== done: export DOTNET_ROOT=$DOTNET_DIR PATH=$DOTNET_DIR:\$PATH"
