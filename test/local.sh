#!/usr/bin/env bash
# This script replays the "Official" workflow (.github/workflows/official.yml) in
# Docker on the current working tree. Run it before a push. A red CI run costs one of
# the attempts.
#
# Usage: test/local.sh [options] [ubuntu-version ...]
#   ubuntu-version   the matrix versions to run. The default is all the versions of
#                    the matrix
#   --cpuset CPUS    docker --cpuset-cpus, for example 0-7. nproc then matches the
#                    set, thus make -j uses all these CPUs. Two versions can then run
#                    at the same time
#   --rebuild-qt     build the patched Qt again and do not use the cached build
#   --shell          open a shell in the test container and do not run the steps
#   -h, --help       show this text
#
# The host needs only docker. A docker volume caches the Qt build per version. The
# replay uses the cache while the qt submodule and the Qt step of the workflow stay
# the same. Logs and the built .deb files go to /tmp/wk-test/<version>/.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
workflow="$root/.github/workflows/official.yml"
out="/tmp/wk-test"

usage() { sed -n '2,/^set -euo pipefail/p' "$0" | sed '$d; s/^# \{0,1\}//'; }

cpuset=""
rebuild=""
shell=0
versions=()
while [ $# -gt 0 ]; do
    case "$1" in
        --cpuset) [ $# -ge 2 ] || { echo "--cpuset needs a value" >&2; exit 2; }; cpuset="$2"; shift 2 ;;
        --rebuild-qt) rebuild="-e WK_REBUILD_QT=1"; shift ;;
        --shell) shell=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
        *) versions+=("$1"); shift ;;
    esac
done
if [ ${#versions[@]} -eq 0 ]; then
    mapfile -t versions < <(sed -n "s/^[[:space:]]*ubuntu:[[:space:]]*\[\(.*\)\][[:space:]]*$/\1/p" "$workflow" | tr -d "' " | tr ',' '\n')
fi
[ ${#versions[@]} -gt 0 ] || { echo "no matrix versions found in $workflow" >&2; exit 2; }
command -v docker >/dev/null || { echo "docker is not installed" >&2; exit 2; }
[ -e "$root/qt/configure" ] || { echo "the qt submodule is not checked out: git submodule update --init qt" >&2; exit 2; }
qt_tree="$(git -C "$root/qt" stash create 2>/dev/null || true)"
qt_tree="$(git -C "$root/qt" rev-parse "${qt_tree:-HEAD}^{tree}" 2>/dev/null || echo unknown)"
mkdir -p "$out"

failed=()
for v in "${versions[@]}"; do
    name="wkhtmltopdf-test-$v"
    log="$out/$v.log"
    echo "== Ubuntu $v: building the image"
    if ! docker build --build-arg "UBUNTU_VERSION=$v" -t "$name" "$here" >"$out/$v.build.log" 2>&1; then
        tail -n 30 "$out/$v.build.log"
        failed+=("$v (image)")
        continue
    fi
    docker volume create "$name-qt" >/dev/null
    docker rm -f "$name" >/dev/null 2>&1 || true
    args=(--name "$name" -v "$root:/src:ro" -v "$name-qt:/cache" -e "UBUNTU_VERSION=$v" -e "QT_TREE=$qt_tree")
    [ -z "$cpuset" ] || args+=(--cpuset-cpus "$cpuset")
    [ -z "$rebuild" ] || args+=(-e WK_REBUILD_QT=1)
    if [ "$shell" = 1 ]; then
        docker run -it "${args[@]}" --entrypoint bash "$name" -c '/opt/wk-test/entrypoint.sh --prepare; exec bash'
        continue
    fi
    mkdir -p "$out/$v"
    status=0
    docker run "${args[@]}" "$name" 2>&1 | tee "$log" | grep --line-buffered '^===' || status=$?
    docker cp "$name:/work/dist/." "$out/$v/" 2>/dev/null || true
    if [ "$status" = 0 ]; then
        docker rm "$name" >/dev/null
        echo "== Ubuntu $v: PASS, $(ls "$out/$v"/*.deb 2>/dev/null | wc -l) .deb in $out/$v"
    else
        echo "== Ubuntu $v: FAIL, last lines of $log:"
        tail -n 15 "$log" | cut -c1-200
        echo "   the container is kept for debugging: docker exec -it $name bash"
        failed+=("$v")
    fi
done

if [ ${#failed[@]} -gt 0 ]; then
    echo "FAILED: ${failed[*]}"
    exit 1
fi
echo "PASS: ${versions[*]}"
