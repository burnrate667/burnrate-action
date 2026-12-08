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

# Sticky PR comment tests with stub gh on PATH
cat > "$tmp/bin/gh" <<'FAKEGH'
#!/usr/bin/env bash
log_file="${FAKE_GH_LOG:?}"
printf '%s\n' "$*" >> "$log_file"
if [ "$1" = "api" ] && [ "$2" = "user" ]; then
  if [ "${FAKE_GH_USER_FAIL:-0}" = "1" ]; then exit 1; fi
  echo "${FAKE_GH_USER:-burnrate-bot}"
  exit 0
fi
if [ "$1" = "api" ] && [ "$2" = "-X" ]; then
  method="$3"
  endpoint="$4"
  shift 4
  body_out="${FAKE_GH_BODY_OUT:-}"
  for arg in "$@"; do
    case "$arg" in
      body=*) [ -n "$body_out" ] && printf '%s' "${arg#body=}" > "$body_out" ;;
    esac
  done
  echo "${method} ${endpoint}" >> "${log_file}.writes"
  exit 0
fi
if [ "$1" = "api" ]; then
  if [ "${FAKE_GH_LIST_FAIL:-0}" = "1" ]; then exit 1; fi
  echo "${FAKE_GH_EXISTING_ID:-}"
  exit 0
fi
exit 0
FAKEGH
chmod +x "$tmp/bin/gh"

run_comment() {
  ( cd "$tmp/work" && PATH="$tmp/bin:$PATH" \
    BURNRATE_INSTALL=path BURNRATE_TEST_COMMAND="true" \
    BURNRATE_BASELINE=baseline.json BURNRATE_MEASUREMENTS=m \
    BURNRATE_THRESHOLDS="cpu:+5%" BURNRATE_COMMENT=true \
    BURNRATE_REPOSITORY="o/r" BURNRATE_PR_NUMBER="42" \
    BURNRATE_REPORT_PATH="$tmp/report.md" GITHUB_OUTPUT="$tmp/out" \
    FAKE_GH_LOG="$tmp/gh.log" FAKE_GH_BODY_OUT="$tmp/gh.body" \
    bash "$here/scripts/run.sh" >/dev/null 2>&1 )
  echo $?
}

# 1) Create path (no existing comment)
rm -f "$tmp/gh.log" "$tmp/gh.log.writes" "$tmp/gh.body"
check "sticky comment create exits 0" "$(FAKE_GH_EXISTING_ID="" run_comment)" 0
check "sticky comment creates via POST" "$(cat "$tmp/gh.log.writes")" "POST repos/o/r/issues/42/comments"
grep -q 'select((.user.login // "") == "burnrate-bot")' "$tmp/gh.log"
check "sticky comment filters by token user login" "$?" 0

# 2) Update path (existing comment owned by token user)
rm -f "$tmp/gh.log" "$tmp/gh.log.writes" "$tmp/gh.body"
check "sticky comment update exits 0" "$(FAKE_GH_EXISTING_ID="987" run_comment)" 0
check "sticky comment updates via PATCH" "$(cat "$tmp/gh.log.writes")" "PATCH repos/o/r/issues/comments/987"

# 3) Lookup error skips write cleanly
rm -f "$tmp/gh.log" "$tmp/gh.log.writes" "$tmp/gh.body"
check "sticky comment lookup error exits 0" "$(FAKE_GH_LIST_FAIL=1 run_comment)" 0
check "sticky comment lookup error skips POST/PATCH" "$(if [ -e "$tmp/gh.log.writes" ]; then echo wrote; fi)" ""

# 4) Oversized report truncation (>65536 chars)
cat > "$tmp/bin/burnrate" <<'FAKEBIG'
#!/usr/bin/env bash
case "$1" in
  compare) printf '%070000d\n' 0 | tr '0' 'A'; exit 0 ;;
  report) echo "fake report"; exit 0 ;;
  baseline) exit 0 ;;
esac
FAKEBIG
chmod +x "$tmp/bin/burnrate"
rm -f "$tmp/gh.log" "$tmp/gh.log.writes" "$tmp/gh.body"
check "oversized report exits 0" "$(FAKE_GH_EXISTING_ID="" run_comment)" 0
body_len="$(wc -c < "$tmp/gh.body" | tr -d ' ')"
check "oversized report truncated to <=65536" "$([ "$body_len" -le 65536 ] && echo ok || echo "$body_len")" ok
grep -q "See the workflow job summary for the full report." "$tmp/gh.body"
check "oversized report includes job summary note" "$?" 0

exit $fail
