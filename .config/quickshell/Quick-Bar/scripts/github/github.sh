#!/bin/bash
# github.sh [année|0] [--force] — profil GitHub de l'utilisateur connecté à `gh`, en JSON (panneau GitHub, CTRL+SUPER+G).
# 0 = les 12 derniers mois. Cache 10 min dans $XDG_RUNTIME_DIR. Sans connexion gh : {"auth":false}.
year=${1:-0}
cache="${XDG_RUNTIME_DIR:-/tmp}/qb-github-$year.json"
if [ "$2" != "--force" ] && [ -s "$cache" ] && [ -n "$(find "$cache" -mmin -10)" ]; then cat "$cache"; exit 0; fi
gh auth status >/dev/null 2>&1 || { echo '{"auth":false}'; exit 0; }
read -r -d '' Q <<'GQL'
query($from: DateTime, $to: DateTime) { viewer {
  login name bio avatarUrl url followers { totalCount }
  repositories(ownerAffiliations: OWNER, first: 100, orderBy: { field: PUSHED_AT, direction: DESC }) {
    totalCount nodes { name description url stargazerCount forkCount isPrivate pushedAt primaryLanguage { name color } } }
  pinnedItems(first: 1, types: REPOSITORY) { nodes { ... on Repository { name } } }
  contributionsCollection(from: $from, to: $to) {
    totalCommitContributions totalPullRequestContributions totalIssueContributions
    contributionCalendar { totalContributions weeks { contributionDays { date contributionCount } } } } } }
GQL
args=(-f query="$Q")
[ "$year" != 0 ] && args+=(-F from="${year}-01-01T00:00:00Z" -F to="${year}-12-31T23:59:59Z")
out=$(gh api graphql "${args[@]}" 2>/dev/null) || { [ -s "$cache" ] && cat "$cache" || echo '{"error":true}'; exit 0; }
printf '%s' "$out" > "$cache.tmp" && mv "$cache.tmp" "$cache"
printf '%s\n' "$out"
