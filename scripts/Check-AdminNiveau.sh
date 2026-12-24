#!/usr/bin/env bash
set -euo pipefail

niveau_baseline=$(git rev-parse --verify "${1:?baseline before the niveau fix required}^{commit}")
passief_baseline=$(git rev-parse --verify "${2:?baseline before the passive-user guard required}^{commit}")
candidate=$(git rev-parse --verify "${3:?candidate commit required}^{commit}")
git merge-base --is-ancestor "$niveau_baseline" "$passief_baseline"
git merge-base --is-ancestor "$passief_baseline" "$candidate"
command -v cygpath >/dev/null
command -v powershell.exe >/dev/null
export DLC
DLC=$(cygpath -aw "${DLC:-C:/Progress/OpenEdge}")
progres="$(cygpath -au "$DLC")/bin/_progres.exe"
[[ -x "$progres" ]]

root=$(mktemp -d)
cleanup() {
    local tree status=0
    for tree in "$root/candidate" "$root/passief" "$root/niveau"; do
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

git worktree add --detach "$root/niveau" "$niveau_baseline"
git worktree add --detach "$root/passief" "$passief_baseline"
git worktree add --detach "$root/candidate" "$candidate"
regression="$root/candidate/scripts/Test-AdminNiveau.p"
passief_test="$root/candidate/scripts/Test-ValidateTokenPassief.p"

printf '\n=== Before niveau fix: %s (expect 12 assertion failures) ===\n' "$niveau_baseline"
compile "$root/niveau"
run_batch "$root/niveau" "$regression" 2>&1 | tee "$root/red.log" || :
grep -Eq 'ADMIN_NIVEAU_FAIL 12[[:space:]]*$' "$root/red.log"

printf '\n=== Before passive-user guard: %s (expect PASSIEF_TOKEN_FAIL) ===\n' "$passief_baseline"
compile "$root/passief"
run_batch "$root/passief" "$passief_test" 2>&1 | tee "$root/red.log" || :
grep -Eq '^[[:space:]]*PASSIEF_TOKEN_FAIL[[:space:]]*$' "$root/red.log"

printf '\n=== Candidate: %s (expect PASS) ===\n' "$candidate"
compile "$root/candidate"
run_batch "$root/candidate" "$regression" 2>&1 | tee "$root/green.log"
grep -Eq 'ADMIN_NIVEAU_PASS[[:space:]]*$' "$root/green.log"
run_batch "$root/candidate" "$passief_test" 2>&1 | tee "$root/green.log"
grep -Eq '^[[:space:]]*PASSIEF_TOKEN_PASS[[:space:]]*$' "$root/green.log"

printf '\n=== LunaNew TEST 4500: active and passive users, session eligibility and capabilities ===\n'
run_batch "$root/candidate" "$root/candidate/scripts/Check-AdminNiveauLive.p" 2>&1 | tee "$root/live.log"
grep -Eq 'ADMIN_NIVEAU_LIVE_PASS active=[0-9]+ activeAdmins=[0-9]+ passive=[0-9]+ passiveRejected=[0-9]+ passiveAdmins=0[[:space:]]*$' "$root/live.log"
