#!/usr/bin/env bash

dir_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# shellcheck source=common.sh
source "${dir_path}/common.sh"
set +e

: "${CHANGED_CHARTS:?CHANGED_CHARTS is required}"

fail=0
services=(gateway zero-trust-bastion zt-portal zero-trust-web-access k8s-webhook)
work="$(mktemp -d)"

while IFS= read -r chart_path; do
  [[ -z "${chart_path}" ]] && continue
  chart="$(basename "${chart_path}")"
  compgen -G "${chart_path}/tests/*_test.yaml" > /dev/null || continue
  for service in "${services[@]}"; do
    select_charts_for_service "${service}" "true"
    [[ " ${selected_charts[*]} " == *" ${chart} "* ]] || continue
    copy="${work}/${service}/${chart}"
    if ! mkdir -p "${work}/${service}" || ! cp -R "${chart_path}" "${copy}"; then
      echo "FAIL - ${chart}: could not copy the chart for the ${service} replay"
      fail=1
      continue
    fi
    if ! (bump_chart_release_versions "${copy}" "${chart}" "${service}" "patch" "99.0.0") > /dev/null; then
      echo "FAIL - ${chart}: the ${service} release bump did not apply"
      fail=1
      continue
    fi
    if helm unittest "${copy}"; then
      echo "ok   - ${chart} passes its tests after a ${service} release bump"
    else
      echo "FAIL - ${chart} fails its tests after a ${service} release bump"
      fail=1
    fi
  done
done <<< "${CHANGED_CHARTS}"

rm -rf "${work}"
exit "${fail}"
