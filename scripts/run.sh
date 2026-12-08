#!/usr/bin/env bash
# Runs the Burnrate gate. Configured entirely through BURNRATE_* environment
# variables set by action.yml, so it can also be run and tested locally.
set -uo pipefail

MARKER='<!-- burnrate-report -->'
REPORT="${BURNRATE_REPORT_PATH:-${RUNNER_TEMP:-/tmp}/burnrate-report.md}"
OUT="${GITHUB_OUTPUT:-/dev/null}"

log() { echo "burnrate-action: $*"; }

# 1. Install the CLI.
detect_target() {
  if [ -n "${BURNRATE_TARGET:-}" ]; then
    echo "${BURNRATE_TARGET}"
    return 0
  fi
  local os arch
  os="$(uname -s 2>/dev/null || echo unknown)"
  arch="$(uname -m 2>/dev/null || echo unknown)"
  case "${os}:${arch}" in
    Linux:x86_64) echo "x86_64-unknown-linux-gnu" ;;
    Linux:aarch64|Linux:arm64) echo "aarch64-unknown-linux-gnu" ;;
    Darwin:x86_64) echo "x86_64-apple-darwin" ;;
    Darwin:arm64|Darwin:aarch64) echo "aarch64-apple-darwin" ;;
    MINGW*:x86_64|MSYS*:x86_64|CYGWIN*:x86_64|Windows_NT:x86_64) echo "x86_64-pc-windows-msvc" ;;
    *)
      log "unsupported runner platform for release binary: ${os}/${arch} (use burnrate-install: cargo as fallback)"
      return 1
      ;;
  esac
}

compute_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    log "neither sha256sum nor shasum is available to verify release checksum"
    return 1
  fi
}

install_release() {
  local target ext asset base_url dl_dir sums_file archive_file expected actual bin_dir
  target="$(detect_target)" || exit 2
  case "${target}" in
    *windows*) ext="zip" ;;
    *) ext="tar.gz" ;;
  esac
  asset="burnrate-${target}.${ext}"

  if [ -n "${BURNRATE_RELEASE_BASE_URL:-}" ]; then
    base_url="${BURNRATE_RELEASE_BASE_URL%/}"
  else
    local repo_url="${BURNRATE_SOURCE:-https://github.com/burnrate667/burnrate-cli}"
    repo_url="${repo_url%.git}"
    repo_url="${repo_url%/}"
    if [ -z "${BURNRATE_REF:-}" ] || [ "${BURNRATE_REF}" = "main" ] || [ "${BURNRATE_REF}" = "latest" ]; then
      base_url="${repo_url}/releases/latest/download"
    else
      base_url="${repo_url}/releases/download/${BURNRATE_REF}"
    fi
  fi

  dl_dir="$(mktemp -d)"
  sums_file="${dl_dir}/SHA256SUMS"
  archive_file="${dl_dir}/${asset}"
  bin_dir="${RUNNER_TEMP:-${dl_dir}}/burnrate-bin"
  mkdir -p "${bin_dir}"

  log "downloading release asset ${asset} from ${base_url}"
  curl -fsSL "${base_url}/SHA256SUMS" -o "${sums_file}" \
    || { log "failed to download SHA256SUMS from ${base_url}/SHA256SUMS"; rm -rf "${dl_dir}"; exit 2; }
  curl -fsSL "${base_url}/${asset}" -o "${archive_file}" \
    || { log "failed to download release asset ${base_url}/${asset}"; rm -rf "${dl_dir}"; exit 2; }

  expected="$(awk -v f="${asset}" '$2 == f || $2 == ("*" f) || $2 == ("./" f) { print $1; exit }' "${sums_file}")"
  if [ -z "${expected}" ]; then
    log "checksum verification failed: ${asset} not found in SHA256SUMS"
    rm -rf "${dl_dir}"
    exit 2
  fi
  actual="$(compute_sha256 "${archive_file}")" || { rm -rf "${dl_dir}"; exit 2; }
  if [ "${actual}" != "${expected}" ]; then
    log "checksum mismatch for ${asset}: expected ${expected}, got ${actual}"
    rm -rf "${dl_dir}"
    exit 2
  fi

  if [ "${ext}" = "zip" ]; then
    unzip -qo "${archive_file}" -d "${bin_dir}" || { log "failed to extract ${asset}"; rm -rf "${dl_dir}"; exit 2; }
  else
    tar -xzf "${archive_file}" -C "${bin_dir}" || { log "failed to extract ${asset}"; rm -rf "${dl_dir}"; exit 2; }
  fi
  chmod +x "${bin_dir}/burnrate" 2>/dev/null || true
  export PATH="${bin_dir}:${PATH}"
  rm -rf "${dl_dir}"
}

case "${BURNRATE_INSTALL:-cargo}" in
  cargo)
    log "installing burnrate from ${BURNRATE_SOURCE} (${BURNRATE_REF})"
    cargo install --locked --git "${BURNRATE_SOURCE}" --rev "${BURNRATE_REF}" burnrate-cli 2>/dev/null \
      || cargo install --locked --git "${BURNRATE_SOURCE}" --branch "${BURNRATE_REF}" burnrate-cli 2>/dev/null \
      || cargo install --locked --git "${BURNRATE_SOURCE}" --tag "${BURNRATE_REF}" burnrate-cli \
      || { log "could not install burnrate"; exit 2; }
    ;;
  release)
    install_release
    ;;
  path)
    ;;
  *)
    log "unsupported burnrate-install mode: ${BURNRATE_INSTALL} (expected 'cargo', 'release', or 'path')"
    exit 2
    ;;
esac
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
    expected="$(git ls-remote --heads origin "refs/heads/${branch}")" || exit 2
    expected="${expected%%$'\t'*}"
    git checkout -B "${branch}" || exit 2
    git --literal-pathspecs add -- "${BURNRATE_BASELINE}" || exit 2
    git -c user.name='github-actions[bot]' \
      -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
      commit -m "chore: update burnrate baseline" || exit 2
    git push --force-with-lease="refs/heads/${branch}:${expected}" origin "${branch}" || exit 2
    gh pr create --base "${BURNRATE_REF_NAME}" --head "${branch}" \
      --title "chore: update burnrate baseline" \
      --body "Automated baseline refresh from Burnrate." 2>/dev/null \
      || log "baseline PR already exists or could not be created"
  else
    log "baseline unchanged"
  fi
fi

exit "${status}"
