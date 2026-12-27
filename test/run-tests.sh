#!/bin/bash
# Runs the extension in headless GNOME Shell for each GNOME version, in Fedora
# containers. Usage: test/run-tests.sh [GNOME_VERSION...]   (default: all)
set -uo pipefail
cd "$(dirname "$0")/.."

declare -A FEDORA=([45]=39 [46]=40 [47]=41 [48]=42 [49]=43 [50]=44 [51]=45)
VERSIONS=("$@")
[ ${#VERSIONS[@]} -eq 0 ] && VERSIONS=(45 46 47 48 49 50 51)

declare -A RESULT
for v in "${VERSIONS[@]}"; do
    fed=${FEDORA[$v]:-}
    if [ -z "$fed" ]; then echo "Unknown GNOME version $v"; RESULT[$v]=UNKNOWN; continue; fi
    image=localhost/calendar-event-location-test:f$fed
    echo "=== GNOME $v (Fedora $fed)"
    if ! podman image exists "$image" &&
       ! podman build -q -t "$image" --build-arg FEDORA="$fed" -f test/Containerfile test/; then
        RESULT[$v]="BUILD FAILED"; continue
    fi
    if podman run --rm --security-opt label=disable -v "$PWD:/src:ro" "$image" \
            bash /src/test/in-container.sh; then
        RESULT[$v]=PASS
    else
        RESULT[$v]=FAIL
    fi
done

echo; echo "=== Summary"
status=0
for v in "${VERSIONS[@]}"; do
    printf '  GNOME %-3s %s\n' "$v" "${RESULT[$v]}"
    [ "${RESULT[$v]}" = PASS ] || status=1
done
exit $status
