#!/bin/bash
# This script is the container side of test/local.sh. It runs the run steps of the
# official workflow in order, with one bash -e per step, like the GitHub runner.
#   entrypoint.sh            run every step
#   entrypoint.sh --prepare  extract the steps and copy the sources, then exit
set -u

version="${UBUNTU_VERSION:?}"
steps=/tmp/steps
work=/work
export RUNNER_TEMP=/cache

python3 /opt/wk-test/gen_steps.py /src/.github/workflows/official.yml "$steps" "$version" || exit 1

# The mount is read-only and stays clean. The steps work on a copy.
rm -rf "$work"
mkdir -p "$work"
tar --exclude=.git --exclude=.qwen --exclude=.idea -C /src -cf - . | tar -C "$work" -xf -
if [ "${1:-}" = "--prepare" ]; then
    echo "steps in $steps, sources in $work. Run /opt/wk-test/entrypoint.sh for the full replay"
    exit 0
fi

# The Qt build is the slow part. Reuse it while its step and the qt sources are the same.
qt_step="$(grep -l 'qt-src' "$steps"/*.sh | head -n 1)"
qt_step="${qt_step:-/dev/null}"
qt_key="$(sha256sum "$qt_step" | cut -d' ' -f1)-${QT_TREE:-unknown}"
qt_cached=0
if [ -z "${WK_REBUILD_QT:-}" ] && [ -x "$RUNNER_TEMP/qt-build/bin/qmake" ] && [ "$(cat "$RUNNER_TEMP/qt_key" 2>/dev/null)" = "$qt_key" ]; then
    qt_cached=1
else
    rm -rf "$RUNNER_TEMP/qt-src" "$RUNNER_TEMP/qt-build"
fi

for step in "$steps"/*.sh; do
    name="$(basename "$step")"
    if [ "$step" = "$qt_step" ] && [ "$qt_cached" = 1 ]; then
        echo "=== $name (cached Qt build in $RUNNER_TEMP)"
        continue
    fi
    echo "=== $name"
    if ! (cd "$work" && bash -e "$step"); then
        echo "=== FAILED: $name"
        exit 1
    fi
    if [ "$step" = "$qt_step" ]; then
        rm -rf "$RUNNER_TEMP/qt-src"
        echo "$qt_key" > "$RUNNER_TEMP/qt_key"
    fi
done
echo "=== ALL STEPS PASSED on Ubuntu $version"
