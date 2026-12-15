#!/bin/bash
# Relance les jobs d'une exécution que GitHub n'a jamais servis faute de Mac, puis attend le résultat
# et recommence tant qu'il le faut (workflow « Fork · Relance faute de Mac »).
#
# Un job que GitHub ne sert pas (« The job was not acquired by Runner of type hosted even after
# multiple attempts ») est annulé au bout de 15 min et ne repart jamais seul : il reste rouge jusqu'à
# un « Re-run » à la main. Ce script le fait à sa place. Il ne relance jamais :
#   - un job vraiment exécuté (échec de compilation ou de test : c'est au code de changer) ;
#   - une exécution annulée par une plus récente (nouveau push : la récente fait foi) ;
#   - une branche qui a avancé depuis (son nouveau commit a sa propre exécution) ;
#   - au-delà de MAX_ATTEMPTS tentatives.
# Une relance faite avec le jeton du workflow ne redéclenche aucun workflow : d'où l'attente sur place.
#
#   fork/rerun-unserved.sh <id d'exécution>
#
# Environnement : GH_REPO (owner/repo), GH_TOKEN, MAX_ATTEMPTS (8), POLL_SECONDS (60),
# DRY_RUN=1 pour seulement dire ce qui serait fait (une passe, aucune relance).
set -euo pipefail

# (Pas d'apostrophe ni de parenthèse dans ces messages : le bash 3.2 de macOS les lit mal.)
RUN="${1:?usage : fork/rerun-unserved.sh ID_EXECUTION}"
: "${GH_REPO:?GH_REPO manquant, au format owner/repo}"
MAX_ATTEMPTS="${MAX_ATTEMPTS:-8}"
POLL_SECONDS="${POLL_SECONDS:-60}"
DRY_RUN="${DRY_RUN:-0}"

api() { local path="$1"; shift; gh api "repos/$GH_REPO/$path" "$@"; }

# « tentative<TAB>statut<TAB>événement<TAB>branche<TAB>commit » de l'exécution.
run_state() {
    api "actions/runs/$RUN" --jq '[.run_attempt, .status, .event, .head_branch, .head_sha] | map(tostring) | join("\t")'
}

# Le nombre de jobs de la tentative $1 annulés sans machine, avec le motif de GitHub.
unserved_jobs() {
    local attempt="$1" count=0 id name messages
    while IFS=$'\t' read -r id name; do
        [ -n "$id" ] || continue
        messages="$(api "check-runs/$id/annotations" --jq '.[].message' 2>/dev/null || true)"
        if grep -q 'was not acquired by Runner' <<<"$messages"; then
            echo "  jamais servi : $name" >&2
            count=$((count + 1))
        fi
    done < <(api "actions/runs/$RUN/attempts/$attempt/jobs" \
        --jq '.jobs[] | select(.conclusion == "cancelled" and ((.runner_name // "") == "")) | [.id, .name] | map(tostring) | join("\t")')
    echo "$count"
}

while :; do
    IFS=$'\t' read -r attempt status event branch sha < <(run_state)
    if [ "$status" != completed ]; then
        [ "$DRY_RUN" = 1 ] && { echo "Exécution $RUN en cours (tentative $attempt) : rien à décider."; exit 0; }
        sleep "$POLL_SECONDS"
        continue
    fi
    echo "Exécution $RUN, tentative $attempt terminée ($event, $branch)."
    count="$(unserved_jobs "$attempt")"
    if [ "$count" -eq 0 ]; then
        echo "Aucun job privé de machine : rien à relancer."
        exit 0
    fi
    if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
        echo "::warning::$count job(s) toujours sans machine après $attempt tentatives : relance à la main (Re-run)."
        exit 0
    fi
    # Pour un push ou une PR de ce dépôt : la branche n'a pas avancé depuis.
    if [ "$event" = push ] || [ "$event" = pull_request ]; then
        head="$(api "branches/$branch" --jq .commit.sha 2>/dev/null || true)"
        if [ -n "$head" ] && [ "$head" != "$sha" ]; then
            echo "La branche $branch a avancé (${head:0:7}) : son nouveau commit a sa propre exécution."
            exit 0
        fi
    fi
    if [ "$DRY_RUN" = 1 ]; then
        echo "DRY_RUN : relancerait $count job(s) (tentative $((attempt + 1)) sur $MAX_ATTEMPTS)."
        exit 0
    fi
    echo "Relance de $count job(s) : tentative $((attempt + 1)) sur $MAX_ATTEMPTS."
    gh run rerun "$RUN" --failed --repo "$GH_REPO"
    # La nouvelle tentative doit exister avant d'attendre sa fin.
    for _ in $(seq 1 30); do
        sleep 10
        IFS=$'\t' read -r next _ < <(run_state)
        [ "$next" -gt "$attempt" ] && break
    done
done
