#!/usr/bin/env bash
# Keeps private words out of git. The hooks call it. PRIVATE_WORDS in scripts/local.sh lists the words, as an extended
# regular expression such as 'first word|second word'. It matches whole words, in any case.
#   check-private.sh staged           the added lines, the file names, and the author of the commit being made
#   check-private.sh message <file>   a commit message
#   check-private.sh push             everything that a push would send, from the lines that git gives to pre-push
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
[[ ! -r scripts/local.sh ]] || source scripts/local.sh
if [[ -z ${PRIVATE_WORDS:-} ]]; then
    echo "warning: no PRIVATE_WORDS in scripts/local.sh, so nothing is checked for private words" >&2
    exit 0
fi

DIFF=(--unified=0 --text --no-renames --no-color --no-ext-diff --no-textconv)
# The `+++` lines keep the file names in.
added() { LC_ALL=C sed -n '/^+/p'; }

collect() {
    local local_ref local_sha remote_ref remote_sha range
    case $1 in
        staged)
            git var GIT_AUTHOR_IDENT
            git var GIT_COMMITTER_IDENT
            git diff --cached "${DIFF[@]}" | added
            ;;
        message)
            cat "$2"
            ;;
        push)
            while read -r local_ref local_sha remote_ref remote_sha; do
                [[ $local_sha =~ [^0] ]] || continue # deletes a branch
                echo "$remote_ref"
                git cat-file -p "$local_sha" # a tag has its own author and message
                range=$local_sha
                if [[ $remote_sha =~ [^0] ]] && git cat-file -e "$remote_sha" 2>/dev/null; then
                    range=$remote_sha..$local_sha
                fi
                git log --format='%h %an <%ae> %cn <%ce>%n%B' "$range" --
                git log -p -m --format= "${DIFF[@]}" "$range" -- | added
            done
            ;;
        *)
            echo "error: unknown check $1" >&2
            return 1
            ;;
    esac
}

text=$(mktemp "${TMPDIR:-/tmp}/check-private.XXXXXX")
trap 'rm -f "$text"' EXIT
collect "$@" >"$text"
status=0
found=$(LC_ALL=C grep -aiE "(^|[^[:alnum:]])($PRIVATE_WORDS)([^[:alnum:]]|$)" "$text") || status=$?
case $status in
    0)
        echo "error: this would put private words in git (PRIVATE_WORDS in scripts/local.sh):" >&2
        sort -u <<<"$found" | cut -c 1-200 >&2
        exit 1
        ;;
    1) ;;
    *)
        echo "error: PRIVATE_WORDS in scripts/local.sh isn't a valid regular expression" >&2
        exit 1
        ;;
esac
