#!/usr/bin/env bash
# Tests scripts/run.sh against a fake `burnrate` binary. No network needed.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   - $1"; else echo "FAIL - $1 (expected '$3', got '$2')"; fail=1; fi; }

mkdir -p "$tmp/bin" "$tmp/work"
cat > "$tmp/bin/burnrate" <<'FAKE'
#!/usr/bin/env bash
# Fake CLI: `compare` exits with $FAKE_STATUS and prints a markdown line.
case "$1" in
  compare) echo "fake compare report"; exit "${FAKE_STATUS:-0}" ;;
  report) echo "fake report"; exit 0 ;;
  baseline) exit 0 ;;
esac
FAKE
chmod +x "$tmp/bin/burnrate"

run() {
  ( cd "$tmp/work" && PATH="$tmp/bin:$PATH" \
    BURNRATE_INSTALL=path BURNRATE_TEST_COMMAND="${TEST_CMD:-true}" \
    BURNRATE_BASELINE=baseline.json BURNRATE_MEASUREMENTS=m \
    BURNRATE_THRESHOLDS="cpu:+5%" BURNRATE_COMMENT=false \
    BURNRATE_REPORT_PATH="$tmp/report.md" GITHUB_OUTPUT="$tmp/out" \
    bash "$here/scripts/run.sh" >/dev/null 2>&1 )
  echo $?
}

: > "$tmp/out"
check "no baseline passes" "$(run)" 0
echo '{}' > "$tmp/work/baseline.json"
FAKE_STATUS=0 check "clean compare passes" "$(FAKE_STATUS=0 run)" 0
check "regression fails" "$(FAKE_STATUS=1 run)" 1
grep -q "regressed=true" "$tmp/out"; check "regressed output set" "$?" 0
check "cli error propagates" "$(FAKE_STATUS=2 run)" 2
check "failing tests fail the job" "$(TEST_CMD=false run)" 1

mkdir -p "$tmp/work/m"
echo stale > "$tmp/work/m/old.json"
echo keep > "$tmp/work/m/notes.txt"
run >/dev/null
check "stale measurements removed" "$(if [ -e "$tmp/work/m/old.json" ]; then echo present; fi)" ""
check "other files kept" "$(if [ -e "$tmp/work/m/notes.txt" ]; then echo present; fi)" present
# The test command must see the same absolute directory the script reads.
check "tests receive an absolute BURNRATE_DIR" \
  "$(TEST_CMD="[ \"\$BURNRATE_DIR\" = \"\$(pwd)/m\" ]" run)" 0
check "test commands do not inherit publishing credentials" \
  "$(GH_TOKEN=fixture GITHUB_TOKEN=fixture TEST_CMD="[ -z \"\${GH_TOKEN:-}\${GITHUB_TOKEN:-}\" ]" run)" 0

# Baseline update PR tests using a local bare origin repository and stub gh
cat > "$tmp/bin/gh" <<'FAKEGH'
#!/usr/bin/env bash
log_file="${FAKE_GH_LOG:?}"
printf '%s\n' "$*" >> "$log_file"
if [ "$1" = "pr" ] && [ "$2" = "list" ]; then
  echo "${FAKE_GH_EXISTING_PR:-}"
  exit 0
fi
if [ "$1" = "pr" ] && [ "$2" = "create" ]; then
  echo "created" >> "${log_file}.pr_create"
  exit 0
fi
exit 0
FAKEGH
chmod +x "$tmp/bin/gh"

cat > "$tmp/bin/burnrate" <<'FAKEBL'
#!/usr/bin/env bash
case "$1" in
  compare) echo "fake compare report"; exit "${FAKE_STATUS:-0}" ;;
  report) echo "fake report"; exit 0 ;;
  baseline)
    out=""
    shift
    while [ $# -gt 0 ]; do
      if [ "$1" = "--out" ]; then out="$2"; shift 2; else shift; fi
    done
    if [ -n "${FAKE_BASELINE_CONTENT:-}" ] && [ -n "$out" ]; then
      printf '%s\n' "$FAKE_BASELINE_CONTENT" > "$out"
    fi
    exit 0
    ;;
esac
FAKEBL
chmod +x "$tmp/bin/burnrate"

git init --bare --initial-branch=main "$tmp/origin.git" >/dev/null 2>&1
git clone "$tmp/origin.git" "$tmp/repo" >/dev/null 2>&1
(
  cd "$tmp/repo"
  git config user.name "Test"
  git config user.email "test@example.com"
  printf '{"v":1}\n' > baseline.json
  git add baseline.json
  git commit -m "init" >/dev/null 2>&1
  git push -u origin main >/dev/null 2>&1
)

run_baseline() {
  ( cd "$tmp/repo" && PATH="$tmp/bin:$PATH" \
    BURNRATE_INSTALL=path BURNRATE_TEST_COMMAND="true" \
    BURNRATE_BASELINE=baseline.json BURNRATE_MEASUREMENTS=m \
    BURNRATE_THRESHOLDS="cpu:+5%" BURNRATE_COMMENT=false \
    BURNRATE_UPDATE_BASELINE=true BURNRATE_EVENT_NAME=push \
    BURNRATE_REF_NAME=main BURNRATE_DEFAULT_BRANCH=main \
    BURNRATE_REPORT_PATH="$tmp/report.md" GITHUB_OUTPUT="$tmp/out" \
    FAKE_GH_LOG="$tmp/gh_bl.log" \
    bash "$here/scripts/run.sh" >/dev/null 2>&1 )
  echo $?
}

# 1) Baseline unchanged: nothing pushed, no PR created, stays on main
rm -f "$tmp/gh_bl.log" "$tmp/gh_bl.log.pr_create"
check "baseline unchanged exits 0" "$(FAKE_BASELINE_CONTENT='{"v":1}' run_baseline)" 0
check "baseline unchanged does not push branch" "$(git -C "$tmp/origin.git" branch --list burnrate/update-baseline | tr -d ' *')" ""
check "baseline unchanged does not create PR" "$(if [ -e "$tmp/gh_bl.log.pr_create" ]; then echo yes; fi)" ""
check "baseline unchanged stays on main" "$(git -C "$tmp/repo" symbolic-ref --short HEAD)" "main"

# 2) Baseline changed: branch pushed, PR requested, original ref restored
rm -f "$tmp/gh_bl.log" "$tmp/gh_bl.log.pr_create"
check "baseline changed exits 0" "$(FAKE_BASELINE_CONTENT='{"v":2}' run_baseline)" 0
check "baseline changed pushes burnrate/update-baseline" "$(git -C "$tmp/origin.git" branch --list burnrate/update-baseline | tr -d ' *')" "burnrate/update-baseline"
check "baseline changed requests PR creation" "$(cat "$tmp/gh_bl.log.pr_create")" "created"
check "baseline changed restores original ref main" "$(git -C "$tmp/repo" symbolic-ref --short HEAD)" "main"

# 3) Existing PR: branch updated, gh pr create skipped, original ref restored
rm -f "$tmp/gh_bl.log" "$tmp/gh_bl.log.pr_create"
check "baseline existing PR exits 0" "$(FAKE_BASELINE_CONTENT='{"v":3}' FAKE_GH_EXISTING_PR=77 run_baseline)" 0
check "baseline existing PR skips gh pr create" "$(if [ -e "$tmp/gh_bl.log.pr_create" ]; then echo yes; fi)" ""
check "baseline existing PR restores original ref main" "$(git -C "$tmp/repo" symbolic-ref --short HEAD)" "main"

exit $fail
