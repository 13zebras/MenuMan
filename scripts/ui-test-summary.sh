#!/usr/bin/env bash
# Shows the results and errors in xcodebuild's test output, which is very long, and counts the tests:
#   xcodebuild … test 2>&1 | scripts/ui-test-summary.sh <test id, or --all>
# Fails if a test failed, or if none ran: xcodebuild says a test id that doesn't exist succeeded. Fails too if a test
# that was asked for by its id was skipped: xcodebuild says it succeeded, but it tested nothing. With --all, skipped
# tests are only counted, since no VM has what every test needs.
# `./scripts/dev.sh test` runs ui-test-summary-test.sh.
set -euo pipefail
awk -v id="${1:?usage: ui-test-summary.sh <test id, or --all>}" '
    /^Test Case|error:|Test skipped/ { print }
    /^Test Case .* passed \(/ { passed++ }
    /^Test Case .* failed \(/ { failed++ }
    /^Test Case .* skipped \(/ { skipped++ }
    END {
        if (passed + failed + skipped == 0) {
            print "error: no UI test ran. Is there a test " id "?"
            exit 1
        }
        printf "UI tests: %d passed, %d failed, %d skipped\n", passed, failed, skipped
        unmet = id == "--all" ? 0 : skipped
        if (unmet) print "error: " unmet " skipped, and tested nothing. Start what the test needs, and run it again."
        exit failed || unmet ? 1 : 0
    }'
