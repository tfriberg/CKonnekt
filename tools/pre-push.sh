#!/bin/zsh
# Runs the tests before a push gets out of the machine.
#
# Nothing else runs them: this repository's origin is Forgejo, which has no
# workflow runner here, and `.github/workflows/ci.yml` needs a GitHub remote
# that this clone does not have. A test that nobody runs is dead weight, so
# the hook is what keeps the suite honest.
#
#   git push                  runs `swift test` (a few seconds)
#   PUSH_FULL=1 git push      also builds and installs the app, then runs
#                             the app's own self-test
#   SKIP_TESTS=1 git push     skips everything, for a documentation-only push
#
# Install it once per clone:
#
#   ln -sf ../../tools/pre-push.sh .git/hooks/pre-push
set -u

if [[ "${SKIP_TESTS:-0}" == "1" ]]; then
    echo "pre-push: skipped (SKIP_TESTS=1)"
    exit 0
fi

here=${0:A:h}
root=${here:h}
cd "$root" || exit 1

echo "pre-push: swift test"
if ! swift test --scratch-path "$HOME/Library/Developer/CKonnekt/test-build"; then
    echo
    echo "pre-push: the unit tests failed, so the push was stopped."
    echo "          Fix them, or push with SKIP_TESTS=1 if this is not code."
    exit 1
fi

if [[ "${PUSH_FULL:-0}" == "1" ]]; then
    echo "pre-push: building and installing the app"
    if ! ./build.sh; then
        echo "pre-push: the build failed, so the push was stopped."
        exit 1
    fi
    echo "pre-push: the app's self-test"
    if ! tools/selftest.sh; then
        echo "pre-push: the self-test failed, so the push was stopped."
        exit 1
    fi
fi

exit 0
