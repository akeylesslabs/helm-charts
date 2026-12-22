#!/usr/bin/env bash

set -e

dir_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
source "${dir_path}/common.sh"



service=$(echo "$GITHUB_CONTEXT" | jq -r '.payload.service | select (.!=null)')
major_minor_patch=$(echo "$GITHUB_CONTEXT" | jq -r '.payload.major_minor_patch | select (.!=null)')
app_version=$(echo "$GITHUB_CONTEXT" | jq -r '.payload.app_version | select (.!=null)')

# Validate required environment variables
if [[ -z "${service}" ]]; then
  die "Required environment variable 'service' is not set"
fi

if [[ -z "${major_minor_patch}" ]]; then
  die "Required environment variable 'major_minor_patch' is not set"
fi

if [[ -z "${app_version}" ]]; then
  die "Required environment variable 'app_version' is not set"
fi

# Release gate for the legacy standalone SRA chart. Read from the deployment payload
# (release_legacy_sra), set by the triggering release workflow (e.g. the zero-trust-bastion
# "Release Legacy SRA" input). Missing/empty -> "false", so the bot never auto-releases
# akeyless-secure-remote-access unless the trigger explicitly opts in.
release_legacy_sra=$(echo "$GITHUB_CONTEXT" | jq -r '.payload.release_legacy_sra | select (.!=null)')
release_legacy_sra=$(echo "${release_legacy_sra:-false}" | tr '[:upper:]' '[:lower:]')

select_charts_for_service "${service}" "${release_legacy_sra}"
charts=("${selected_charts[@]}")

if [[ ${#charts[@]} -eq 0 ]]; then
  echo "No charts to release for service '${service}' (RELEASE_LEGACY_SRA=${release_legacy_sra}), the legacy SRA chart is gated off by default, skipping auto-release."
  echo "released=false" >> "${GITHUB_OUTPUT}"
  exit 0
fi

echo "Charts to release for service '${service}' (RELEASE_LEGACY_SRA=${release_legacy_sra}): ${charts[*]}"

# Push the version bump(s) to a dedicated branch instead of main, so the change
# goes through a real pull request (and required reviews/branch protection)
# instead of a direct push. See ASM-21327.
bump_branch="helm-version-bump-${GITHUB_RUN_ID}"
git checkout -b "${bump_branch}"

updated_charts_summary=()
for chart in "${charts[@]}"; do
  if [[ ! -d "$GITHUB_WORKSPACE/charts/${chart}" ]]; then
    die "Chart directory not found: $GITHUB_WORKSPACE/charts/${chart}"
  fi
  
  if [[ ! -f "$GITHUB_WORKSPACE/charts/${chart}/Chart.yaml" ]]; then
    die "Chart.yaml not found in: $GITHUB_WORKSPACE/charts/${chart}"
  fi
  
  pushd "$GITHUB_WORKSPACE/charts/${chart}"
    bump_chart_release_versions "." "${chart}" "${service}" "${major_minor_patch}" "${app_version}"

    git add -A && git commit -m "Updated ${service} helm chart version to latest: ${new_app_version}" || die "Failed to commit changes to git"

    echo "${chart} app version was successfully updated to latest: ${new_app_version}"
    echo "${chart} Helm chart version was updated to: ${new_chart_version}"
    updated_charts_summary+=("${chart} app version: ${new_app_version} Helm chart version: ${new_chart_version}")
  popd
done

# Force-push: a retry of the same workflow run reuses GITHUB_RUN_ID, so a
# stale branch/PR from a prior failed attempt (e.g. the merge step failing)
# must not block this run with a non-fast-forward rejection.
git push -f origin "${bump_branch}" || die "Failed to push ${bump_branch}"

echo "released=true" >> "${GITHUB_OUTPUT}"
echo "bump_branch=${bump_branch}" >> "${GITHUB_OUTPUT}"
echo "new_chart_version=$new_chart_version" >> "${GITHUB_ENV}"
echo "new_chart_version=$new_chart_version" >> "${GITHUB_OUTPUT}"
echo "charts=${charts[*]}" >> "${GITHUB_ENV}"
echo "charts=${charts[*]}" >> "${GITHUB_OUTPUT}"
echo "updated_charts_summary=${updated_charts_summary[*]}" >> "${GITHUB_ENV}"
echo "updated_charts_summary=${updated_charts_summary[*]}" >> "${GITHUB_OUTPUT}"