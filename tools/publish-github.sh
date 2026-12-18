#!/bin/zsh
# Makes the branch that is published on GitHub.
#
# The public copy holds the app and everything needed to build it: the
# sources, the tests, the scripts, the icon, the licences and the files
# that say what the project is. The agent files and the notes from the
# design work stay in the local repository, and so do the files that only
# the local machine needs.
#
# The branch is made locally. Nothing is pushed by this script.
#
# Usage: tools/publish-github.sh [--dry-run] [--author "Name <email>"]
#
#   --dry-run     list what goes into the public copy and stop
#   --author      the identity the public commit is made with. The
#                 repository's own identity is used when it is left out.
set -euo pipefail

here=${0:A:h}
root=${here:h}
branch=publish/github

# The paths that stay out of the public copy.
excluded=(
  AGENTS.md
  CLAUDE.md
  .mailmap
  docs
  tools/allowed-numbers.txt
  tools/publish-github.sh
)

dry_run=0
author_name=""
author_email=""
while (( $# )); do
  case "$1" in
    --dry-run)
      dry_run=1
      shift
      ;;
    --author)
      given=${2:-}
      [[ -n "$given" ]] || { echo "publish failed: --author needs \"Name <email>\""; exit 1; }
      author_name=${given%% <*}
      author_email=${given##*<}
      author_email=${author_email%>}
      shift 2
      ;;
    -h|--help)
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *)
      echo "publish failed: unknown argument $1"
      exit 1
      ;;
  esac
done

cd "$root"

# The files that go into the public copy: everything, less the excluded
# paths. A path that names a folder takes the whole folder with it.
pattern=""
for item in "${excluded[@]}"; do
  escaped=${item//./\\.}
  pattern="${pattern:+$pattern|}${escaped}(/.*)?"
done
wanted=()
while IFS= read -r item; do
  wanted+=("$item")
done < <(git ls-tree -r --name-only HEAD | grep -v -E "^(${pattern})$")

if (( dry_run )); then
  print -r -- "The public copy would hold ${#wanted[@]} files:"
  print -rl -- "${wanted[@]}"
  exit 0
fi

version=$(tr -d '[:space:]' < VERSION)
[[ -n "$version" ]] || { echo "publish failed: empty VERSION"; exit 1; }

# The work happens in a copy of the repository, so the working tree of the
# repository stays where it is.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git clone --quiet --no-hardlinks "$root" "$work/repo"
cd "$work/repo"

git checkout --quiet --orphan "$branch"
git rm -rqf --cached . >/dev/null 2>&1 || true
for item in "${excluded[@]}"; do
  rm -rf -- "$item"
done
# The layout in CONTRIBUTING.md lists the folders of the repository. The
# public copy has no docs folder, so the line that names one goes too.
sed -i '' -e '/^- `docs\/`/{N;d;}' CONTRIBUTING.md
git add -A
git -c user.name="${author_name:-$(git -C "$root" config user.name)}" \
    -c user.email="${author_email:-$(git -C "$root" config user.email)}" \
    commit --quiet -m "CKonnekt $version" -m \
    "The public copy of CKonnekt: a native macOS client for KDE Connect.
This is the source and everything needed to build it on a Mac."

# Bring the branch back into the repository, without touching the files
# that are checked out here. The braces keep zsh from reading the colon
# as a modifier on the branch name.
git -C "$root" fetch --quiet "$work/repo" "+refs/heads/${branch}:refs/heads/${branch}"

echo "made $branch with $(git -C "$root" ls-tree -r --name-only "$branch" | wc -l | tr -d ' ') files"
echo "push it with:"
echo "  git push <the-github-remote> $branch:main"
