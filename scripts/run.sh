#!/usr/bin/env bash
# Runs the Burnrate gate. Configured entirely through BURNRATE_* environment
# variables set by action.yml, so it can also be run and tested locally.
set -uo pipefail

MARKER='<!-- burnrate-report -->'
REPORT="${BURNRATE_REPORT_PATH:-${RUNNER_TEMP:-/tmp}/burnrate-report.md}"
OUT="${GITHUB_OUTPUT:-/dev/null}"

log() { echo "burnrate-action: $*"; }

# 1. Install the CLI.
if [ "${BURNRATE_INSTALL:-cargo}" = "cargo" ]; then
  log "installing burnrate from ${BURNRATE_SOURCE} (${BURNRATE_REF})"
  cargo install --locked --git "${BURNRATE_SOURCE}" --rev "${BURNRATE_REF}" burnrate-cli 2>/dev/null \
    || cargo install --locked --git "${BURNRATE_SOURCE}" --branch "${BURNRATE_REF}" burnrate-cli 2>/dev/null \
    || cargo install --locked --git "${BURNRATE_SOURCE}" --tag "${BURNRATE_REF}" burnrate-cli \
    || { log "could not install burnrate"; exit 2; }
fi
command -v burnrate >/dev/null || { log "burnrate is not on PATH"; exit 2; }

# 2. Run the tests that record measurements.
# Tests run with the crate directory as working directory, so hand them an
# absolute path. Only stale measurement files are removed, never a directory.
case "${BURNRATE_MEASUREMENTS}" in
  /*|[A-Za-z]:*) ;;
  *) BURNRATE_MEASUREMENTS="$(pwd)/${BURNRATE_MEASUREMENTS}" ;;
esac
export BURNRATE_DIR="${BURNRATE_MEASUREMENTS}"
rm -f "${BURNRATE_MEASUREMENTS}"/*.json
log "running tests: ${BURNRATE_TEST_COMMAND}"
env -u GH_TOKEN -u GITHUB_TOKEN bash -c "${BURNRATE_TEST_COMMAND}" \
  || { log "test command failed"; exit 1; }

# 3. Compare. Without a baseline, only report what was measured.
if [ ! -f "${BURNRATE_BASELINE}" ]; then
  log "no baseline at ${BURNRATE_BASELINE}; run 'burnrate baseline' and commit the result"
  burnrate report --from "${BURNRATE_MEASUREMENTS}" --format md > "${REPORT}" || exit 2
  { echo "regressed=false"; echo "report-path=${REPORT}"; } >> "$OUT"
  exit 0
fi

extra=()
[ "${BURNRATE_FAIL_ON_MISSING:-false}" = "true" ] && extra+=(--fail-on-missing)
burnrate compare --from "${BURNRATE_MEASUREMENTS}" --baseline "${BURNRATE_BASELINE}" \
  --threshold "${BURNRATE_THRESHOLDS}" --format md "${extra[@]}" > "${REPORT}"
status=$?
cat "${REPORT}"
if [ "$status" -ge 2 ]; then log "burnrate failed"; exit "$status"; fi
regressed=false; [ "$status" -eq 1 ] && regressed=true
{ echo "regressed=${regressed}"; echo "report-path=${REPORT}"; } >> "$OUT"
[ -n "${GITHUB_STEP_SUMMARY:-}" ] && cat "${REPORT}" >> "${GITHUB_STEP_SUMMARY}"

# 4. Sticky pull request comment.
if [ "${BURNRATE_COMMENT:-true}" = "true" ] && [ -n "${BURNRATE_PR_NUMBER:-}" ]; then
  body="$(printf '%s\n%s' "${MARKER}" "$(cat "${REPORT}")")"
  existing="$(gh api "repos/${BURNRATE_REPOSITORY}/issues/${BURNRATE_PR_NUMBER}/comments" --paginate \
    --jq "[.[] | select(.body | startswith(\"${MARKER}\"))][0].id // empty" 2>/dev/null || true)"
  if [ -n "${existing}" ]; then
    gh api -X PATCH "repos/${BURNRATE_REPOSITORY}/issues/comments/${existing}" -f body="${body}" >/dev/null \
      || log "warning: could not update PR comment"
  else
    gh api -X POST "repos/${BURNRATE_REPOSITORY}/issues/${BURNRATE_PR_NUMBER}/comments" -f body="${body}" >/dev/null \
      || log "warning: could not create PR comment"
  fi
fi

# 5. Optionally refresh the baseline on the default branch via a pull request.
if [ "${BURNRATE_UPDATE_BASELINE:-false}" = "true" ] \
   && [ "${BURNRATE_EVENT_NAME:-}" = "push" ] \
   && [ "${BURNRATE_REF_NAME:-}" = "${BURNRATE_DEFAULT_BRANCH:-main}" ]; then
  burnrate baseline --from "${BURNRATE_MEASUREMENTS}" --out "${BURNRATE_BASELINE}" \
    || { log "could not refresh baseline"; exit 2; }
  if ! git diff --quiet -- "${BURNRATE_BASELINE}"; then
    branch="burnrate/update-baseline"
    orig_ref="$(git symbolic-ref --quiet --short HEAD || git rev-parse HEAD)" || exit 2
    expected="$(git ls-remote --heads origin "refs/heads/${branch}")" || exit 2
    expected="${expected%%$'\t'*}"
    update_rc=0
    if git checkout -B "${branch}" \
      && git --literal-pathspecs add -- "${BURNRATE_BASELINE}" \
      && git -c user.name='github-actions[bot]' \
        -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
        commit -m "chore: update burnrate baseline" \
      && git push --force-with-lease="refs/heads/${branch}:${expected}" origin "${branch}"; then
      existing_pr="$(gh pr list --base "${BURNRATE_REF_NAME}" --head "${branch}" --state open --json number --jq '.[0].number // empty' 2>/dev/null || true)"
      if [ -n "${existing_pr}" ]; then
        log "baseline PR #${existing_pr} already open; updated branch ${branch}"
      else
        gh pr create --base "${BURNRATE_REF_NAME}" --head "${branch}" \
          --title "chore: update burnrate baseline" \
          --body "Automated baseline refresh from Burnrate." 2>/dev/null \
          || log "baseline PR already exists or could not be created"
      fi
    else
      update_rc=2
    fi
    git checkout --quiet "${orig_ref}" || exit 2
    [ "${update_rc}" -eq 0 ] || exit "${update_rc}"
  else
    log "baseline unchanged"
  fi
fi

exit "${status}"
