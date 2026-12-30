#!/bin/bash
# Usage: release.sh [--dry-run]
# Builds the VM package on this Mac and publishes it. semantic-release takes the version (krun-lab-X.Y.Z) and the notes
# from the commits since the last release. Runs here and not in GitHub Actions, because the package needs the
# repositories beside this one and the macOS version it is built for.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(git branch --show-current) == main ]] || { echo "error: check out main first" >&2; exit 1; }
[[ -z $(git status --porcelain -- install .releaserc.json) ]] || { echo "error: uncommitted changes in install/" >&2; exit 1; }
npm ci --prefix install/release --ignore-scripts --no-audit --no-fund
GH_TOKEN=$(gh auth token) exec node install/release/node_modules/semantic-release/bin/semantic-release.js --no-ci "$@"
