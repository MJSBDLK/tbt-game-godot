#!/usr/bin/env bash
#
# Commit wrapper — the flag-visible way to opt into the pre-commit tests.
#
#   tools/hooks/commit.sh --tests -m "message"   # runs GUT + mockup check
#   tools/hooks/commit.sh -m "message"           # plain commit, no tests
#
# `--tests` just sets RUN_TESTS=1 for the commit; everything else is passed
# through to `git commit` unchanged. Equivalent: RUN_TESTS=1 git commit ...
set -euo pipefail

tests=0
args=()
for arg in "$@"; do
	case "$arg" in
		--tests) tests=1 ;;
		*) args+=("$arg") ;;
	esac
done

if [ "$tests" = 1 ]; then
	RUN_TESTS=1 exec git commit "${args[@]}"
fi
exec git commit "${args[@]}"
