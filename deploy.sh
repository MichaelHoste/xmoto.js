#!/bin/bash
# Deploy a commit of XMoto.js to a server with rsync.
#
# Usage: ./deploy.sh <user@host> [--sub <dir>] [--branch <name> | --commit <ref> | --uncommitted] [--path <dir>] [--dry-run]
#
#   <user@host>     SSH destination (ex. deploy@xmoto.io)
#   --sub <dir>     Deploy into a subdirectory of the app (ex. planck => js.xmoto.io/planck/).
#                   Without it, deploy to the app directory itself (js.xmoto.io).
#   --branch <name> Branch to deploy, as pushed on origin (fetched first). If it was never
#                   pushed, the local branch is deployed.
#   --commit <ref>  Commit (or tag) to deploy.
#   --uncommitted   Deploy the current commit (HEAD) + uncommitted changes to tracked files
#                   (to test something on the server before committing it).
#                   Without any of these, deploy the current commit (HEAD).
#                   Only committed files are deployed: uncommitted changes are ignored
#                   (except with --uncommitted) and untracked/ignored files never are.
#   --path <dir>    App directory on the server (default: /home/deploy/apps/xmoto_js)
#   --dry-run       Show what would change on the server, without changing anything.
#
# Directories on the server that are not part of the deployed commit (ex. instances
# deployed with --sub) are kept, everything else not in the commit is deleted.
#
# The deployed commit (and branch) is shown at the bottom of index.html, with a link
# to the commit on the repository.
#
# Examples:
#   ./deploy.sh deploy@xmoto.io
#   ./deploy.sh deploy@xmoto.io --sub planck --commit f1baaf9c51872284f5cd59970ce2fa5ca4bf19bc
#   ./deploy.sh deploy@xmoto.io --sub planck --branch planck-migration

set -euo pipefail

usage() {
  sed -n '3,/^$/s/^# \{0,1\}//p' "$0"
  exit 1
}

host=""
sub=""
branch=""
commit=""
app_path="/home/deploy/apps/xmoto_js"
dry_run=""
uncommitted=""

while [ $# -gt 0 ]; do
  case "$1" in
    --sub)     sub="${2:?--sub needs a directory}";       shift 2 ;;
    --branch)  branch="${2:?--branch needs a branch}";    shift 2 ;;
    --commit)  commit="${2:?--commit needs a commit}";    shift 2 ;;
    --path)    app_path="${2:?--path needs a directory}"; shift 2 ;;
    --uncommitted) uncommitted="yes";                     shift   ;;
    --dry-run) dry_run="--dry-run";                       shift   ;;
    -h|--help) usage ;;
    -*)        echo "Unknown option: $1" >&2; usage ;;
    *)         [ -z "$host" ] || usage; host="$1";        shift   ;;
  esac
done

[ -n "$host" ] || usage
modes="${branch:+x}${commit:+x}${uncommitted:+x}"
[ ${#modes} -le 1 ] || { echo "Use only one of --branch, --commit and --uncommitted." >&2; exit 1; }

# What to deploy
if [ -n "$branch" ]; then
  # The branch as pushed on origin (fetched first), or the local branch if it was never pushed
  git fetch --quiet origin "$branch" 2>/dev/null || true
  if git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    ref="refs/remotes/origin/$branch"
    if git show-ref --verify --quiet "refs/heads/$branch" && [ "$(git rev-parse "refs/heads/$branch")" != "$(git rev-parse "$ref")" ]; then
      echo "Note: your local '$branch' differs from origin/$branch, deploying origin/$branch." >&2
    fi
  elif git show-ref --verify --quiet "refs/heads/$branch"; then
    ref="refs/heads/$branch"
  else
    echo "Unknown branch: $branch" >&2; exit 1
  fi
elif [ -n "$commit" ]; then
  ref="$commit"
else
  ref="HEAD"
  branch=$(git symbolic-ref --short --quiet HEAD || true)
  if [ -z "$uncommitted" ] && [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "Warning: you have uncommitted changes, they will NOT be deployed (see --uncommitted)." >&2
  fi
fi

sha=$(git rev-parse --verify --quiet "$ref^{commit}") || { echo "Unknown commit: $ref" >&2; exit 1; }
short_sha=$(git rev-parse --short "$sha")
target="${app_path%/}${sub:+/$sub}"

# What is deployed. With --uncommitted: the files as they would be committed with "git add -u",
# built in a temporary copy of the index (nothing changes locally).
export_tree="$sha"
changes=""
if [ -n "$uncommitted" ]; then
  tmp_index=$(mktemp)
  cp "$(git rev-parse --git-path index)" "$tmp_index"
  GIT_INDEX_FILE="$tmp_index" git add -u
  export_tree=$(GIT_INDEX_FILE="$tmp_index" git write-tree)
  rm -f "$tmp_index"
  [ "$export_tree" = "$(git rev-parse "$sha^{tree}")" ] || changes=" + uncommitted changes"
fi

# Files differing only by case would overwrite each other here (MacOS) but not on the server (Linux)
duplicates=$(git ls-tree -r --name-only "$export_tree" | sort -f | uniq -di)
if [ -n "$duplicates" ]; then
  echo "Error: these files only differ by case from other files, fix them first:" >&2
  echo "$duplicates" >&2
  exit 1
fi

# Repository URL on the web (ex. git@github.com:user/repo.git => https://github.com/user/repo)
repo_url=$(git remote get-url origin 2>/dev/null | sed -E 's#^git@([^:]+):#https://\1/#; s#\.git$##' || true)

if [ -z "$(git branch -r --contains "$sha" 2>/dev/null)" ]; then
  echo "Warning: $short_sha is not pushed, its link on the page won't work until it is." >&2
fi

echo "Deploying $(git log -1 --format='%h %s' "$sha")$changes${branch:+ (branch $branch)}"
echo "       to $host:$target"

# Export the files of the commit (tracked files only) to a temporary directory
build=$(mktemp -d)
chmod 755 "$build" # mktemp creates it as 700, and rsync gives these permissions to a new target directory
trap 'rm -rf "$build"' EXIT
git archive "$export_tree" | tar -x -C "$build"

# Show the deployed commit at the bottom of the page
escape() { sed -e 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
commit_html="$short_sha"
[ -z "$repo_url" ] || commit_html="<a href=\"$repo_url/commit/$sha\">$short_sha</a>"
deploy_info="<div id=\"deploy-info\">" # styled in web/style.css
deploy_info+="Deployed commit $commit_html$changes${branch:+ (branch $(printf '%s' "$branch" | escape))}"
deploy_info+=" on $(date '+%Y-%m-%d %H:%M')</div>"
DEPLOY_INFO="$deploy_info" perl -0pi -e 's#</body>#$ENV{DEPLOY_INFO}\n</body>#i' "$build/index.html"

# Keep the directories on the server that are not part of this commit (ex. other
# instances deployed with --sub): rsync never deletes excluded files.
keep=()
while IFS= read -r dir; do
  if [ -n "$dir" ] && [ ! -e "$build/$dir" ]; then
    echo "  Keeping $target/$dir/ (not part of this commit)"
    keep+=(--exclude "/$dir/")
  fi
done < <(ssh "$host" "cd '$target' 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -printf '%P\n'")

rsync -r --checksum --delete --stats --progress $dry_run \
  --exclude /src --exclude /.gitignore --exclude /deploy.sh --exclude /demo.webp \
  ${keep[@]+"${keep[@]}"} \
  "$build/" "$host:$target"

if [ -z "$dry_run" ]; then
  ssh "$host" "chmod -R a+rX '$target'" # readable files, readable and traversable directories
  echo "Deployed $sha to $host:$target"
fi
