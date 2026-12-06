#!/usr/bin/env bash
#
# Runs helm-unittest against a copy of a chart whose version metadata is pinned.
#
# Release bumps change version, appVersion and the *Version annotations in Chart.yaml,
# and chart tests that compare rendered labels, images or snapshots would otherwise
# fail on every bump. In the copy those fields are 0.0.0-test, so the tests assert
# that value and a bump never touches them.
# Run:  bash .github/scripts/helm_unittest_pinned.sh charts/akeyless-gateway [helm unittest args]
# Update snapshots: add -u (or --update-snapshot), the rewritten snapshot files are copied back into the chart.

set -euo pipefail

PINNED_VERSION="0.0.0-test"

chart_dir="${1:?usage: helm_unittest_pinned.sh <chart dir> [helm unittest args]}"
shift

work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT
chart_copy="${work_dir}/$(basename "${chart_dir}")"
cp -R "${chart_dir}" "${chart_copy}"

python3 - "${chart_copy}/Chart.yaml" "${PINNED_VERSION}" <<'PY'
import re
import sys

path, pinned = sys.argv[1], sys.argv[2]
out = []
in_annotations = False
for line in open(path).read().splitlines():
    if re.match(r"^\S", line):
        in_annotations = line.startswith("annotations:")
    if re.match(r"^(version|appVersion):", line):
        line = re.sub(r":.*$", f": {pinned}", line)
    elif in_annotations and re.match(r"^\s+\w*[vV]ersion:", line):
        line = re.sub(r":.*$", f": {pinned}", line)
    out.append(line)
open(path, "w").write("\n".join(out) + "\n")
PY

status=0
helm unittest "$@" "${chart_copy}" || status=$?

# With -u the snapshots are rewritten inside the copy, so bring them back.
update_snapshots=false
for arg in "$@"; do
  case "${arg}" in
    -u | --update-snapshot | --update-snapshot=true) update_snapshots=true ;;
  esac
done
if [[ "${update_snapshots}" == "true" && -d "${chart_copy}/tests/__snapshot__" ]]; then
  cp -R "${chart_copy}/tests/__snapshot__/." "${chart_dir}/tests/__snapshot__/"
fi
exit "${status}"
