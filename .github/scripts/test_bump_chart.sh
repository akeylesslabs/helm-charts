#!/usr/bin/env bash

dir_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
repo_root="$(cd "${dir_path}/../.." && pwd)"
# shellcheck source=common.sh
source "${dir_path}/common.sh"
set +e

fail=0
work="$(mktemp -d)"

field() {
  extract_chart_field "$1" "$2"
}

check() {
  local desc="$1" got="$2" expected="$3"
  if [[ "${got}" == "${expected}" ]]; then
    echo "ok   - ${desc}"
  else
    echo "FAIL - ${desc}: expected [${expected}] got [${got}]"
    fail=1
  fi
}

bump() {
  local chart="$1" service="$2" target="$3" app="$4"
  local copy="${work}/${service}-${chart}"
  mkdir -p "${copy}"
  cat "${repo_root}/charts/${chart}/Chart.yaml" > "${copy}/Chart.yaml"
  (bump_chart_release_versions "${copy}" "${chart}" "${service}" "${target}" "${app}") > /dev/null
  echo "${copy}"
}

next_patch() {
  bump_version "$1" patch
  echo "${new_version}"
}

gw="${repo_root}/charts/akeyless-gateway"
copy="$(bump akeyless-gateway zero-trust-bastion patch 9.9.9)"
check "gateway, zero-trust-bastion: chart version patch bump" "$(field "${copy}" version)" "$(next_patch "$(field "${gw}" version)")"
check "gateway, zero-trust-bastion: sraVersion" "$(field "${copy}" sraVersion)" "9.9.9"
check "gateway, zero-trust-bastion: gatewayVersion unchanged" "$(field "${copy}" gatewayVersion)" "$(field "${gw}" gatewayVersion)"
check "gateway, zero-trust-bastion: appVersion" "$(field "${copy}" appVersion)" "$(field "${gw}" gatewayVersion)_9.9.9"

copy="$(bump akeyless-gateway gateway patch 9.9.9)"
check "gateway, gateway: gatewayVersion" "$(field "${copy}" gatewayVersion)" "9.9.9"
check "gateway, gateway: appVersion" "$(field "${copy}" appVersion)" "9.9.9_$(field "${gw}" sraVersion)"

sra="${repo_root}/charts/akeyless-secure-remote-access"
copy="$(bump akeyless-secure-remote-access zt-portal patch 9.9.9)"
check "sra, zt-portal: ztpVersion" "$(field "${copy}" ztpVersion)" "9.9.9"
check "sra, zt-portal: appVersion" "$(field "${copy}" appVersion)" "$(field "${sra}" ztbVersion)_9.9.9"

zwa="${repo_root}/charts/akeyless-zero-trust-web-access"
copy="$(bump akeyless-zero-trust-web-access zero-trust-web-access minor 9.9.9)"
check "zero-trust-web-access: chart version minor bump" "$(field "${copy}" version)" "$(bump_version "$(field "${zwa}" version)" minor; echo "${new_version}")"
check "zero-trust-web-access: appVersion" "$(field "${copy}" appVersion)" "9.9.9"

rm -rf "${work}"

if [[ "${fail}" -eq 0 ]]; then
  echo "All bump_chart_release_versions tests passed"
else
  echo "bump_chart_release_versions tests FAILED"
  exit 1
fi
