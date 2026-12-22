#!/usr/bin/env bash
# Tests ui-test-summary.sh with lines as xcodebuild writes them.
set -euo pipefail
cd "$(dirname "$0")"

line() { echo "Test Case '-[MenuManUITests.HiddenBarClosingTests $1]' $2 (0.079 seconds)."; }
# Usage: expect <exit status> <text in the output> <test id> <xcodebuild's output>
expect() {
    local output status=0
    output=$(echo "$4" | ./ui-test-summary.sh "$3") || status=$?
    [[ $status == "$1" && $output == *"$2"* ]] ||
        { echo "FAILED: wanted status $1 and \"$2\" for $3, got status $status and:" && echo "$output" && exit 1; }
}

noise="Build settings from command line:
Test Suite 'HiddenBarClosingTests' started at 2026-12-22 00:13:55.123.
** TEST SUCCEEDED **"
passed=$(line testOne passed)
skipped="HiddenBarClosingTests.swift:78: -[MenuManUITests.HiddenBarClosingTests testTwo] : Test skipped - PickMenu isn't running
$(line testTwo skipped)"
failed="HiddenBarClosingTests.swift:37: error: -[MenuManUITests.HiddenBarClosingTests testThree] : XCTAssertTrue failed
$(line testThree failed)"
id=MenuManUITests/HiddenBarClosingTests

expect 0 "UI tests: 1 passed, 0 failed, 0 skipped" $id "$noise"$'\n'"$passed"
expect 0 "$passed" $id "$passed"
expect 1 "UI tests: 1 passed, 1 failed, 0 skipped" $id "$passed"$'\n'"$failed"
expect 1 "error: -[MenuManUITests.HiddenBarClosingTests testThree] : XCTAssertTrue failed" --all "$failed"
# The helper app of a test is absent: xcodebuild succeeds, and the test tested nothing.
expect 1 "UI tests: 0 passed, 0 failed, 1 skipped" $id "$noise"$'\n'"$skipped"
expect 1 "UI tests: 1 passed, 0 failed, 1 skipped" $id "$passed"$'\n'"$skipped"
expect 1 "error: 1 skipped, and tested nothing" $id "$passed"$'\n'"$skipped"
expect 1 "Test skipped - PickMenu isn't running" $id "$skipped"
expect 0 "UI tests: 1 passed, 0 failed, 1 skipped" --all "$passed"$'\n'"$skipped"
expect 1 "UI tests: 1 passed, 1 failed, 1 skipped" --all "$passed"$'\n'"$skipped"$'\n'"$failed"
# A test id that doesn't exist, and a build that failed.
expect 1 "error: no UI test ran. Is there a test $id/testNone?" $id/testNone "$noise"
expect 1 "main.swift:1: error: no such module" --all "main.swift:1: error: no such module"
echo "ui-test-summary.sh: all passed"
