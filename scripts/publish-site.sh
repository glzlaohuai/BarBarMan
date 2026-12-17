#!/bin/zsh
#
# Publishes the product page: copies docs/ into the public repository that GitHub Pages
# serves at the address in docs/CNAME, and pushes it. Nothing is built; docs/ is the site.
#
#   scripts/publish-site.sh
#
# Environment:
#   ALLOW_DIRTY=1   publish docs/ although it has uncommitted changes (rehearsals).
#   SITE_REMOTE     push somewhere other than the real site repository (rehearsals),
#                   e.g. a scratch repository made with `git init --bare`.
#
# Only the contents of docs/ leave this Mac. The site repository is a copy and is replaced
# wholesale: anything edited there by hand is gone after the next run.
#
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

SITE_REPO="glzlaohuai/barbarman-site"
SITE_REMOTE="${SITE_REMOTE:-https://github.com/$SITE_REPO.git}"

fail() { print -u2 -P "%F{red}error:%f $1"; exit 1; }

# Without this file in the published copy, GitHub Pages drops the custom domain and the
# site silently moves back to github.io.
[[ -s docs/CNAME ]] || fail "docs/CNAME is missing or empty."
DOMAIN="$(<docs/CNAME)"

# Every GitHub address on the pages must open for a visitor who is not signed in. The source
# repository is private, and anything inside it, its releases included, is a 404 for everyone
# else: that is how the download button once led nowhere while looking fine to its author.
URLS=(${(u)${(f)"$(grep -rhoE 'https://github\.com/[^"<> )]+' docs || true)"}})
for url in $URLS; do
  code="$(curl -s -o /dev/null -L --max-time 20 -w '%{http_code}' "$url" || true)"
  [[ "$code" == 200 ]] || fail "$url answers ${code:-nothing} to a visitor who is not signed in."
done
print "${#URLS} GitHub addresses on the pages, all open to visitors."

REVISION="$(git rev-parse --short HEAD)"
if [[ -n "$(git status --porcelain -- docs)" ]]; then
  [[ -n "${ALLOW_DIRTY:-}" ]] \
    || fail "docs/ has uncommitted changes. What is published should be reproducible from a commit."
  REVISION+=", with uncommitted changes"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git init --quiet --initial-branch main "$WORK/site"
git -C "$WORK/site" remote add origin "$SITE_REMOTE"

# Start from what is published now, so that the push is one commit on top of it. Asking for
# `main` by name rather than cloning: a clone follows the remote's HEAD, and when that points
# anywhere else the clone comes back empty and everything looks new.
STATUS=0
git -C "$WORK/site" ls-remote --exit-code --heads origin main >/dev/null || STATUS=$?
case $STATUS in
  0) git -C "$WORK/site" fetch --quiet --depth 1 origin main
     git -C "$WORK/site" checkout --quiet -B main FETCH_HEAD ;;
  2) ;;  # Reachable, but nothing has ever been published: this will be its first commit.
  *) fail "cannot read $SITE_REMOTE." ;;
esac

rsync -a --delete --exclude .git --exclude .DS_Store docs/ "$WORK/site/"
git -C "$WORK/site" add -A
if git -C "$WORK/site" diff --cached --quiet; then
  print "The website is already up to date."
  exit 0
fi
git -C "$WORK/site" commit --quiet -m "Update the website ($REVISION)"
git -C "$WORK/site" push --quiet origin main
print "Published. https://$DOMAIN updates in a minute or two."
