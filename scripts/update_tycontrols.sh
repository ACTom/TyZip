#!/usr/bin/env bash
# Keep the TyControls the build compiles against in step with its repository.
#
# TyZip follows TyControls' **main** while 4.x is in development: the 4.x form
# model (the form holds its title bar and controls; TTyFormSurface is gone) and
# the list-view fix #253 that the archive drag-out needs are only there. Once
# TyControls tags 4.0, pin that tag instead — pass it as the argument:
#
#   scripts/update_tycontrols.sh                 # pull main and rebuild the package
#   scripts/update_tycontrols.sh v4.0.0          # check out a tag/ref and rebuild
#   TYCONTROLS=/path/to/checkout scripts/update_tycontrols.sh
#
# Rebuilding matters: TyZip.lpi requires the registered `tycontrols` package, so
# pulling the source alone leaves the old units in lib/ and the app keeps linking
# them. The default Lazarus config is rebuilt always, the release one
# (scripts/release.sh) when it exists, so both build modes see the same source.
# The arm64 units are built on demand by the cross build (scripts/ci.sh,
# scripts/release.sh) and need no separate step here.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FPCUP="${FPCUP:-$HOME/fpcupdeluxe}"
LAZARUSDIR="$FPCUP/lazarus"
LAZBUILD="$LAZARUSDIR/lazbuild"
PCP_DEFAULT="$FPCUP/config_lazarus"
PCP_RELEASE="$FPCUP/config_lazarus_release"
TC="${TYCONTROLS:-$HOME/Projects/TyControls}"
REF="${1:-}"

die() { echo "update_tycontrols.sh: $*" >&2; exit 1; }

[ -d "$TC/.git" ] || die "no TyControls git checkout at $TC (set TYCONTROLS=/path/to/checkout)"
[ -x "$LAZBUILD" ] || die "lazbuild not found: $LAZBUILD"
[ -f "$PCP_DEFAULT/environmentoptions.xml" ] || die "Lazarus config not found: $PCP_DEFAULT"

cd "$TC"
[ -z "$(git status --porcelain)" ] || die "TyControls checkout is dirty; commit or stash first"

if [ -n "$REF" ]; then
  git fetch --tags origin
  git checkout "$REF"
else
  git checkout main
  git pull --ff-only origin main
fi

COMMIT="$(git rev-parse --short=8 HEAD)"
SUBJECT="$(git log -1 --format='%cs %s')"
echo "TyControls: $COMMIT — $SUBJECT"

build_pcp() {
  local pcp="$1" log
  log="$(mktemp "${TMPDIR:-/tmp}/tycontrols-build.XXXXXX")"
  if ! "$LAZBUILD" --lazarusdir="$LAZARUSDIR" --pcp="$pcp" "$TC/tycontrols.lpk" \
       >"$log" 2>&1; then
    echo "update_tycontrols.sh: building tycontrols.lpk failed for $(basename "$pcp")" >&2
    tail -n 30 "$log" >&2
    rm -f "$log"
    exit 1
  fi
  rm -f "$log"
  echo "  package rebuilt: $(basename "$pcp")"
}

build_pcp "$PCP_DEFAULT"
if [ -f "$PCP_RELEASE/environmentoptions.xml" ]; then
  build_pcp "$PCP_RELEASE"
else
  echo "  release config not present ($PCP_RELEASE): skipped"
fi

# The trigger for the policy above, so it cannot be missed: 4.0 is where TyZip
# stops following main. Nothing acts on it automatically — the tag has to be
# checked out deliberately, and docs/BUILDING.md updated in the same change.
FOUR="$(git tag --sort=-v:refname | grep -E '^v?4\.0' | head -n 1 || true)"
if [ -n "$FOUR" ]; then
  if [ "$(git describe --tags --exact-match 2>/dev/null || true)" = "$FOUR" ]; then
    echo "  pinned to the TyControls 4.0 release ($FOUR)"
  else
    echo
    echo "NOTE: TyControls has tagged $FOUR. TyZip follows main only until 4.0 ships;"
    echo "      pin it with: scripts/update_tycontrols.sh $FOUR"
    echo "      and update the dependency row in docs/BUILDING.md."
  fi
fi

echo
echo "Next: scripts/build_app.sh, then tests/run_all.sh (and scripts/ci.sh before a release)."
