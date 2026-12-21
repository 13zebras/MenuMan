#!/usr/bin/env bash
# Tests check-private.sh and its hooks in a throwaway repository, with a made-up private word.
set -euo pipefail
cd "$(dirname "$0")/.."
# So that git never acts on this repository, also when a hook runs this.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)

work=$(mktemp -d "${TMPDIR:-/tmp}/check-private-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
git init --quiet --bare "$work/remote"
git init --quiet --initial-branch=main "$work/repo"
mkdir "$work/repo/scripts"
cp -R scripts/hooks scripts/check-private.sh "$work/repo/scripts/"
cd "$work/repo"
printf '#!/bin/sh\n' >scripts/dev.sh # pre-commit's lint and tests
chmod +x scripts/dev.sh
echo "PRIVATE_WORDS='zorro|10\.9\.[0-9]+'" >scripts/local.sh
echo scripts/local.sh >.gitignore
git config core.hooksPath scripts/hooks
git config user.name tester
git config user.email tester@example.com
git remote add origin "$work/remote"

passes() { "$@" >"$work/output" 2>&1 || { echo "FAILED, should pass: $*" && cat "$work/output" && exit 1; }; }
blocks() {
    ! "$@" >"$work/output" 2>&1 || { echo "FAILED, should be blocked: $*" && exit 1; }
    grep -q "private words" "$work/output" || { echo "FAILED for another reason: $*" && cat "$work/output" && exit 1; }
}

git add .
passes git commit -m "Start"
passes git push origin main

echo "zorros and bizorro are other words" >file
git add file
passes git commit -m "Similar words"
echo "Ask Zorro's friend" >file
git add file
blocks git commit -m "File"
echo "ssh me@10.9.8.7" >file
git add file
blocks git commit -m "Address"
echo "fine" >file
git add file
blocks git commit -m "For Zorro"
blocks git -c user.name="Zorro Z" commit -m "Author"
passes git commit -m "Fine"
passes git push origin main

echo "fine" >zorro.txt
git add zorro.txt
blocks git commit -m "File name"
git commit --quiet --no-verify -m "Not checked"
git rm --quiet zorro.txt
git commit --quiet --no-verify -m "Gone from the files, but not from the history"
blocks git push origin main
blocks git push origin main:new-branch
git reset --quiet --hard origin/main
passes git push origin main:new-branch
git tag -a v1 -m "For Zorro"
blocks git push origin v1

echo "PRIVATE_WORDS='('" >scripts/local.sh
! git commit --quiet --allow-empty -m "Bad list" 2>/dev/null || { echo "FAILED: a broken list lets all through" && exit 1; }
echo "check-private.sh: all passed"
