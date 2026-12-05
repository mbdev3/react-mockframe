#!/usr/bin/env bash
# Builds the demo site and deploys it to the Cloudflare Worker `mockframe-site` (mockframe.matterdevelopment.com).
#
#   scripts/deploy-site.sh
#
# - Ships origin/master only, exactly as GitHub has it: it builds in a fresh detached worktree, never the checkout you
#   run it from (which may hold uncommitted work, or .env files Vite would read). Push (and merge) first.
# - Static Assets only: no Worker code and nothing that runs on its own.
# - Wrangler is pinned and signs in with its own login (`wrangler login`): the CLOUDFLARE_API_TOKEN this Mac's shell
#   carries can only edit DNS, so it is unset here.
#
# Rollback: `env -u CLOUDFLARE_API_TOKEN pnpm dlx wrangler@4.162.0 rollback --name mockframe-site`.
set -euo pipefail

worker=mockframe-site
site=https://mockframe.matterdevelopment.com
wrangler=wrangler@4.162.0
fail() { echo "✗ $*" >&2; exit 1; }

repo="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
git -C "$repo" fetch --quiet origin master
commit="$(git -C "$repo" rev-parse origin/master)"
work="$(mktemp -d -t "$worker-deploy")"
cleanup() { git -C "$repo" worktree remove --force "$work/src" 2>/dev/null || true; rmdir "$work" 2>/dev/null || true; }
trap cleanup EXIT
git -C "$repo" worktree add --quiet --detach "$work/src" "$commit"
cd "$work/src"

envs="$(find . -path ./node_modules -prune -o -name '.env*' -print)"
[ -z "$envs" ] || fail "the build folder has $envs: Vite would read it."

echo "→ installing and building ${commit:0:7}"
CI=true pnpm install --frozen-lockfile --silent
pnpm build
cp cloudflare/_headers src/website/dist/_headers
[ -f src/website/dist/index.html ] || fail "the build has no index.html."

unset CLOUDFLARE_API_TOKEN
deploy() { pnpm dlx "$wrangler" deploy --message "${commit:0:7}"; }
echo "→ deploying ${commit:0:7} to $worker"
# Cloudflare now and then refuses a fine upload ("unknown error"): one retry.
deploy || { echo "! deploy failed, retrying once" >&2; sleep 10; deploy; }

echo "→ checking the live site"
rollback_hint="Roll back with \`env -u CLOUDFLARE_API_TOKEN pnpm dlx $wrangler rollback --name $worker\`."
# Resolve through Cloudflare's DNS over HTTPS: a router that looked the name up while it had no record keeps answering
# "no such host" for a while after a DNS change.
doh=(--doh-url https://cloudflare-dns.com/dns-query)
ua="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
# A new Custom Domain can fail TLS or answer 500 for a minute: a failed connection is one more try, not the end.
check() {
  local path="$1" want="$2" code=""
  for _ in 1 2 3 4 5 6 7 8 9; do
    code="$(curl -s "${doh[@]}" -A "$ua" -o /dev/null --max-time 15 -w '%{http_code}' "$site$path" || true)"
    [ "$code" = "$want" ] && { echo "  $path → $code"; return 0; }
    sleep 10
  done
  fail "$site$path answered ${code:-nothing}, expected $want. $rollback_hint"
}
# The home page must be this build's index.html (it names the build's hashed script), not whatever answered before.
want="$(shasum -a 256 src/website/dist/index.html | cut -d' ' -f1)"
for attempt in 1 2 3 4 5 6 7 8 9; do
  got="$(curl -s "${doh[@]}" -A "$ua" --max-time 15 "$site/" | shasum -a 256 | cut -d' ' -f1 || true)"
  [ "$got" = "$want" ] && { echo "  / serves ${commit:0:7}'s build"; break; }
  [ "$attempt" = 9 ] && fail "$site/ does not serve ${commit:0:7}'s build. $rollback_hint"
  sleep 10
done
check / 200
check /llms.txt 200
check "/$(cd src/website/dist && ls assets/index-*.js | head -1)" 200
check /no-such-page 404
echo "✓ ${commit:0:7} is live on $site"
