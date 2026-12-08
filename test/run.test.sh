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

# Verify C:-style Windows absolute path is preserved without prepending pwd
check "Windows drive-letter BURNRATE_MEASUREMENTS path preserved" \
  "$( ( cd "$tmp/work" && PATH="$tmp/bin:$PATH" \
    BURNRATE_INSTALL=path BURNRATE_TEST_COMMAND='[ "$BURNRATE_DIR" = "C:/burnrate/m" ]' \
    BURNRATE_BASELINE=missing.json BURNRATE_MEASUREMENTS="C:/burnrate/m" \
    BURNRATE_THRESHOLDS="cpu:+5%" BURNRATE_COMMENT=false \
    BURNRATE_REPORT_PATH="$tmp/report.md" GITHUB_OUTPUT="$tmp/out" \
    bash "$here/scripts/run.sh" >/dev/null 2>&1 ); echo $? )" 0

exit $fail
