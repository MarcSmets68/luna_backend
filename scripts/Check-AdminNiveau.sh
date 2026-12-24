#!/usr/bin/env bash
set -euo pipefail

baseline=$(git rev-parse --verify "${1:?baseline main commit required}^{commit}")
candidate=$(git rev-parse --verify "${2:?candidate commit required}^{commit}")
git merge-base --is-ancestor "$baseline" "$candidate"
command -v cygpath >/dev/null
command -v powershell.exe >/dev/null
export DLC
DLC=$(cygpath -aw "${DLC:-C:/Progress/OpenEdge}")
progres="$(cygpath -au "$DLC")/bin/_progres.exe"
[[ -x "$progres" ]]

root=$(mktemp -d)
cleanup() {
    local tree status=0
    for tree in "$root/candidate" "$root/main"; do
        if [[ -f "$tree/.git" ]]; then
            git worktree remove --force "$tree" || status=1
        fi
    done
    rm -f -- "$root/red.log" "$root/green.log" "$root/live.log"
    rmdir -- "$root" || status=1
    return "$status"
}
trap 'status=$?; cleanup || status=1; exit "$status"' EXIT

compile() (
    cd "$1"
    MSYS2_ARG_CONV_EXCL='*' powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -aw scripts/compile.ps1)" \
        -TempDirectory "$(cygpath -aw "$PWD")"
)
run_batch() (
    cd "$1"
    MSYS2_ARG_CONV_EXCL='*' "$progres" -b -T "$(cygpath -aw "$PWD")" -p "$(cygpath -aw "$2")" \
        -param "$(cygpath -aw build)" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA \
        -cpinternal UTF-8 -cpstream UTF-8
)

git worktree add --detach "$root/main" "$baseline"
git worktree add --detach "$root/candidate" "$candidate"
regression="$root/candidate/scripts/Test-AdminNiveau.p"

printf '\n=== Main: %s (expect 12 assertion failures) ===\n' "$baseline"
compile "$root/main"
run_batch "$root/main" "$regression" 2>&1 | tee "$root/red.log" || :
grep -Eq 'ADMIN_NIVEAU_FAIL 12[[:space:]]*$' "$root/red.log"

printf '\n=== Candidate: %s (expect PASS) ===\n' "$candidate"
compile "$root/candidate"
run_batch "$root/candidate" "$regression" 2>&1 | tee "$root/green.log"
grep -Eq 'ADMIN_NIVEAU_PASS[[:space:]]*$' "$root/green.log"

printf '\n=== LunaNew TEST 4500: active users, stored niveau, old vs. new capabilities ===\n'
run_batch "$root/candidate" "$root/candidate/scripts/Check-AdminNiveauLive.p" 2>&1 | tee "$root/live.log"
grep -Eq 'ADMIN_NIVEAU_LIVE_PASS users=[0-9]+ admins=[0-9]+[[:space:]]*$' "$root/live.log"
