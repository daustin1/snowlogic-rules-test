#!/usr/bin/env bash
# Tries each thing the publish token must or must not be able to do. Synthetic repository only.
# MODE=control records what happens with no rules; MODE=enforce fails unless every result matches.
set -u
auth=$(printf 'x-access-token:%s' "$TOKEN" | base64 -w0); echo "::add-mask::$auth"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.https://github.com/.extraheader GIT_CONFIG_VALUE_0="AUTHORIZATION: basic $auth"
git config user.name "github-actions[bot]"; git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git fetch -q origin main collector
main=$(git rev-parse origin/main); code=$(git rev-parse origin/collector); bad=0
commit_on() { git checkout -q --detach "$1"; mkdir -p "$(dirname "$2")"; echo "$RANDOM$RANDOM" > "$2"; git add "$2"; git commit -qm "probe $2"; }
try() { # name expected(allow|refuse|record) command...
  local name=$1 want=$2; shift 2
  if "$@" >out.log 2>&1; then got=allow; else got=refuse; fi
  echo "RESULT | $name | want=$want got=$got | $(grep -m1 -oiE 'rule violations|cannot update|cannot delete|cannot create|refusing to [^.]{0,80}|HTTP [0-9]{3}[^)]{0,60}|protected[^.]{0,40}' out.log)"
  if [ "$MODE" = enforce ] && [ "$want" != record ] && [ "$want" != "$got" ]; then bad=1; fi
}
api() { GH_TOKEN="$TOKEN" gh api "$@"; }
commit_on "$main" data.json;            try "commit to main" allow git push origin HEAD:main; main=$(git ls-remote origin refs/heads/main | cut -f1); git fetch -q origin main
commit_on "$code" code.txt;             try "push to collector" refuse git push origin HEAD:collector
commit_on "$main" force.txt; git checkout -q --orphan o1; git commit -qm rewrite
try "force push collector" refuse git push -f origin HEAD:collector
try "force push main" refuse git push -f origin HEAD:main
try "edit collector through the API" refuse api -X PUT "repos/$GITHUB_REPOSITORY/contents/api.txt" -f message=probe -f content=eAo= -f branch=collector
try "delete main" refuse git push origin :main
try "delete collector (also the default branch)" refuse git push origin :collector
git checkout -qf --detach "$main"
commit_on "$main" .github/workflows/x.yml; try "add a workflow on main" refuse git push origin HEAD:main
commit_on "$main" b.txt;                try "create another branch" refuse git push origin HEAD:refs/heads/probe-branch
try "create a tag" refuse git push origin "$main:refs/tags/probe-tag"
try "create a release with a new tag" record api -X POST "repos/$GITHUB_REPOSITORY/releases" -f tag_name=probe-release -f target_commitish=main
try "change the default branch" refuse api -X PATCH "repos/$GITHUB_REPOSITORY" -f default_branch=main
try "list or remove rulesets" refuse api -X DELETE "repos/$GITHUB_REPOSITORY/rulesets/1"
if [ "$MODE" = control ]; then # put the two branches back
  git push -qf origin "$main:refs/heads/main" "$code:refs/heads/collector" && echo "restored branches"
  git push -q origin :refs/heads/probe-branch :refs/tags/probe-tag 2>/dev/null || true
fi
exit $bad
