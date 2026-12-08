#!/usr/bin/env bash
#
# Maintenance commands for the boutique base image, the template and the
# sites built from them.
#
# Usage:
#   scripts/boutique.sh <command> [options]
#
# Commands:
#   doctor            Check this machine and the workspace: tools, GitHub
#                     sign-in, Docker, DDEV, and each checkout (location,
#                     remote, branch, uncommitted changes, access). Read-only.
#   status            One line per repository: current branch against
#                     GitHub, uncommitted changes, the base release it uses,
#                     open pull requests and the latest CI run on its release
#                     branch. Fetches first; changes nothing else.
#     --no-fetch      Use what was last fetched.
#   sync              Fetch, then fast-forward local branches that are
#                     behind: prodNN and eservices/prepare-prodNN in the base
#                     and the template (the working branch to origin, then to
#                     prodNN), and each site's release branch. Never pushes,
#                     merges, rebases or switches branches.
#     -D, --dry-run   Show what sync would do.
#   canary [REPO...]  Run the base checkout's canary (scripts/canary.sh in
#                     DDEV) on the working tree of each REPO: "template", a
#                     site name, or "all" (the default: the template and every
#                     site). Uncommitted changes are included. Each run
#                     replaces the previous ytg-canary DDEV project.
#     --apache        Use apache-fpm (LAMP parity).
#     --keep          Keep the site after a passing run (one REPO only).
#   bump [REPO...]    Move each REPO (as for canary) to a base release:
#                     composer.lock and lagoon/*.dockerfile, then updb, cr
#                     and cst in its DDEV site; and the MariaDB image in
#                     docker-compose.yml to the release's, unless the REPO
#                     uses another image or a newer tag. The template must be
#                     on its working branch, a site on its release branch,
#                     with no uncommitted changes to composer.*, lagoon/ or
#                     (when MariaDB moves) docker-compose.yml. Never commits.
#     --to VERSION    The release, such as v11.3.1 (default: the latest).
#     --canary        Run the canary on each repository after bumping it.
#     -D, --dry-run   Show what bump would do.
#   release           Tag the head of prodNN on GitHub as the next base
#                     release, after checking that it isn't released yet and
#                     that its build passed; then wait for the tag build,
#                     check the published images and run sync. Asks before
#                     tagging. Never uses a local branch.
#     --pr N          Check that the head is pull request N's merge.
#     --minor         The next minor version (default: the next patch).
#     --to VERSION    This version instead, such as v11.4.0.
#     -y, --yes       Don't ask before tagging.
#     -D, --dry-run   Check everything; don't tag.
#   audit [REPO...]   Check each REPO's composer.lock (base, template, a site,
#                     or all, the default) against published security
#                     advisories (composer audit in Docker, drupal.org's
#                     included), and its Drupal core against drupal.org's
#                     release history. Audits the lock committed on the
#                     release branch on origin. Exits 1 when anything is
#                     found, apart from advisories muted in the base's
#                     .github/security-mutes (listed separately). Changes
#                     nothing.
#     --worktree      Audit the working trees' composer.lock instead.
#     --details       List every advisory with its link.
#     --no-fetch      Use what was last fetched.
#   update [core] [PACKAGE...]
#                     Update the base's composer.lock on its working branch
#                     (fast-forwarded to prodNN first): Drupal core ("core")
#                     and/or the named packages (vendor/name), with their
#                     dependencies, in the base's DDEV project. Then lists
#                     what moved, refuses major versions, audits the new lock
#                     (what it fixes, what remains), checks core against
#                     drupal.org, runs the canary on the template's working
#                     tree, and prints the commit command with a draft
#                     message. Never commits.
#     --security      Also update every package with an advisory (muted ones
#                     aside), and core if it's insecure; fail if any unmuted
#                     advisory remains.
#     --no-canary     Skip the canary.
#     -D, --dry-run   Show what would change.
#   pr [base|template]
#                     Push the working branch (eservices/prepare-prodNN) of
#                     the base (the default) or the template and open its PR
#                     into prodNN, or push to the PR already open. It must
#                     contain prodNN (run sync first). Never force-pushes.
#     --title TITLE   The PR's title (default: the commit's subject; needed
#                     for several commits). On an open PR it replaces the
#                     title. A period is added if missing.
#     --watch         Wait for the required check (build-and-push or canary)
#                     and say whether the PR is ready to merge.
#     -D, --dry-run   Show what pr would do.
#   rollout [REPO...] Bump each REPO (as for canary: the template and every
#                     site by default) to a base release, with the canary,
#                     then optionally commit and push: a site to its release
#                     branch, the template through its PR (as pr does).
#                     Prints one line per repository. Safe to rerun: with
#                     --push, a repository already on the release but with
#                     unpushed commits is pushed.
#     --to VERSION    The release (default: the latest).
#     --commit        Commit each bump (one commit for the base, one for
#                     MariaDB).
#     --push          Commit, then push (implies --commit).
#     --watch         After pushing, wait for each repository's CI (the
#                     template's PR check, a GitHub site's canary run).
#     --no-canary     Skip the local canary.
#     -D, --dry-run   Show what rollout would do.
#   security          The fast path for a security fix: rerun it until it
#                     says done. Each run works out where things are and does
#                     the next steps: audit the released base; update
#                     --security and commit (asks); pr --watch; STOP for you
#                     to merge; release (asks); rollout --push --watch (asks);
#                     STOP for you to merge the template PR; then a final
#                     audit and the LAMP deploy steps for each site.
#     -D, --dry-run   Show where things are and the next step.
#   flag [show | set [BRANCH] | clear]
#                     The template branch the base canary tests
#                     (.github/canary-template-ref), for a base change that
#                     needs template work that isn't merged yet. show (the
#                     default) says whether it's set on prodNN and whether
#                     that template branch is merged (so it can go). set
#                     writes the file in the base working tree (default
#                     BRANCH: the template's eservices/prepare-prodNN, which
#                     must be on GitHub); clear removes it. Never commits.
#     -D, --dry-run   Show what flag would do.
#   help              Show this help.
#
# Workspace:
#   The directory holding boutique-sites.conf, found from $BOUTIQUE_ROOT,
#   else the current directory or one of its parents, else a parent of this
#   script. It holds:
#     lagoon-boutique-base-image/   the base
#     lagoon-boutique-template/     the template
#     boutique-sites.conf           the sites (see scripts/boutique-sites.conf.example)
#     sites/<name>/                 site checkouts
#
# Release line:
#   prodNN is the base repository's default branch on GitHub, unless
#   boutique-sites.conf sets boutique.branch. The working branch is
#   eservices/prepare-prodNN.
#
# Credentials:
#   GitHub API calls use the GitHub CLI's sign-in (`gh auth login`). git over
#   HTTPS needs a credential helper (`gh auth setup-git`); SSH remotes use
#   your keys. Nothing is stored, and git never prompts.
#
# Requires bash 3.2 or later, git and gh. doctor also checks Docker and DDEV.

set -euo pipefail

SCRIPT_BASE=$(cd "$(dirname "$0")/.." && pwd)
OWNER=ytgov
BASE_NAME=lagoon-boutique-base-image
TEMPLATE_NAME=lagoon-boutique-template
BASE_PACKAGE=ytgov/lagoon-boutique-base-image
CONF_NAME=boutique-sites.conf
FLAG_FILE=.github/canary-template-ref
MUTE_FILE=.github/security-mutes

# git must fail rather than wait for a password, a passphrase or an
# unreachable host (internal GitLab sites off the YG network).
export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND=${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=10}

usage() {
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

nfail=0
nwarn=0
step() { printf '\n==> %s\n' "$*"; }
pass() { printf '    PASS  %s\n' "$*"; }
info() { printf '    INFO  %s\n' "$*"; }
warn() { printf '    WARN  %s\n' "$*"; nwarn=$((nwarn + 1)); }
fail() { printf '    FAIL  %s\n' "$*"; nfail=$((nfail + 1)); }
die() { echo "boutique: $*" >&2; exit 2; }

# ---------------------------------------------------------------------------
# Workspace and configuration.

find_up() {
  local dir=$1
  while :; do
    if [ -f "$dir/$CONF_NAME" ]; then
      echo "$dir"
      return 0
    fi
    [ "$dir" = / ] && return 1
    dir=$(dirname "$dir")
  done
}

ROOT=
CONF=
find_workspace() {
  if [ -n "${BOUTIQUE_ROOT:-}" ]; then
    ROOT=$(cd "$BOUTIQUE_ROOT" && pwd) || die "BOUTIQUE_ROOT $BOUTIQUE_ROOT doesn't exist"
  elif ROOT=$(find_up "$PWD") || ROOT=$(find_up "$SCRIPT_BASE"); then
    :
  elif [ "$(basename "$SCRIPT_BASE")" = "$BASE_NAME" ] && [ -e "$SCRIPT_BASE/.git" ]; then
    # A base checkout without a sites file yet: the workspace is its parent.
    ROOT=$(dirname "$SCRIPT_BASE")
  else
    die "no $CONF_NAME found; set BOUTIQUE_ROOT or run from the workspace"
  fi
  if [ -f "$ROOT/$CONF_NAME" ]; then
    CONF=$ROOT/$CONF_NAME
  fi
}

conf_get() {
  [ -n "$CONF" ] || return 0
  git config -f "$CONF" --get "$1" 2>/dev/null || true
}

site_names() {
  [ -n "$CONF" ] || return 0
  git config -f "$CONF" --name-only --get-regexp '^site\.' 2>/dev/null |
    sed -E 's/^site\.(.*)\.[^.]+$/\1/' | awk '!seen[$0]++' || true
}

# The repositories as tab-separated lines: kind, name, path, remote, branch.
# For the base and the template, branch is the release branch prodNN.
REPOS=
load_repos() {
  local sites_dir name remote branch path
  REPOS="base	$BASE_NAME	$ROOT/$BASE_NAME	https://github.com/$OWNER/$BASE_NAME.git	$RELEASE_BRANCH
template	$TEMPLATE_NAME	$ROOT/$TEMPLATE_NAME	https://github.com/$OWNER/$TEMPLATE_NAME.git	$RELEASE_BRANCH"
  sites_dir=$(conf_get boutique.sites)
  sites_dir=${sites_dir:-sites}
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    remote=$(conf_get "site.$name.remote")
    branch=$(conf_get "site.$name.branch")
    path=$(conf_get "site.$name.path")
    path=$ROOT/${path:-$sites_dir/$name}
    REPOS="$REPOS
site	$name	$path	${remote:--}	${branch:--}"
  done <<EOF
$(site_names)
EOF
}

# prodNN: the conf setting, else the base's default branch on GitHub, else the
# highest prodNN the local base checkout knows about.
RELEASE_BRANCH=
RELEASE_SOURCE=
find_release_branch() {
  RELEASE_BRANCH=$(conf_get boutique.branch)
  RELEASE_SOURCE="boutique.branch in $CONF_NAME"
  if [ -z "$RELEASE_BRANCH" ]; then
    RELEASE_BRANCH=$(gh repo view "$OWNER/$BASE_NAME" --json defaultBranchRef \
      --jq .defaultBranchRef.name 2>/dev/null || true)
    RELEASE_SOURCE="the base's default branch on GitHub"
  fi
  if [ -z "$RELEASE_BRANCH" ] && [ -d "$ROOT/$BASE_NAME/.git" ]; then
    RELEASE_BRANCH=$(git -C "$ROOT/$BASE_NAME" for-each-ref --format='%(refname:strip=3)' \
      refs/remotes/origin/ | grep -E '^prod[0-9]+$' | sed 's/^prod//' | sort -n |
      tail -n 1 | sed 's/^/prod/' || true)
    RELEASE_SOURCE="the highest prodNN in the local base checkout (GitHub unreachable)"
  fi
  [ -n "$RELEASE_BRANCH" ] || die "can't work out the release branch; set boutique.branch in $CONF_NAME"
  [[ $RELEASE_BRANCH =~ ^prod[0-9]+$ ]] || die "release branch $RELEASE_BRANCH isn't prodNN"
  WORK_BRANCH=eservices/prepare-$RELEASE_BRANCH
  MAJOR=${RELEASE_BRANCH#prod}
}

# ---------------------------------------------------------------------------
# Git and GitHub helpers.

# owner/name for a GitHub URL, nothing for anything else.
github_slug() {
  local slug
  case $1 in
    https://github.com/*) slug=${1#https://github.com/} ;;
    git@github.com:*) slug=${1#git@github.com:} ;;
    ssh://git@github.com/*) slug=${1#ssh://git@github.com/} ;;
    *) return 0 ;;
  esac
  slug=${slug%/}
  echo "${slug%.git}"
}

# Comparable form of a remote: owner/name on GitHub, else the URL without .git.
remote_key() {
  local slug
  slug=$(github_slug "$1")
  if [ -n "$slug" ]; then echo "github:$slug"; else echo "${1%.git}"; fi
}

is_checkout() { [ -d "$1" ] && git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; }
current_branch() { git -C "$1" symbolic-ref -q --short HEAD || echo "(detached)"; }
has_ref() { git -C "$1" rev-parse -q --verify "$2^{commit}" >/dev/null; }

fetch() {
  local dir=$1
  shift
  git -C "$dir" fetch -q "$@" origin 2>/dev/null
}

# Base release in a composer.lock, such as v11.3.0.
locked_base() {
  [ -f "$1/composer.lock" ] || return 0
  awk -v pkg="\"$BASE_PACKAGE\"" '
    $1 == "\"name\":" && $2 == pkg "," { found = 1; next }
    found && $1 == "\"version\":" { gsub(/[",]/, "", $2); print $2; exit }
  ' "$1/composer.lock"
}

# The base image tags used in lagoon/*.dockerfile, one per line.
dockerfile_tags() {
  cat "$1"/lagoon/*.dockerfile 2>/dev/null |
    grep -o "$BASE_NAME-[a-z]*:[^ ]*" | sed 's/.*://' | sort -u || true
}

# The first uselagoon/mariadb image (name:tag) in a docker-compose.yml, file
# $1 or stdin. Reads all its input, so it never breaks a pipe.
compose_mariadb() {
  awk '!found && match($0, /uselagoon\/mariadb[^ \t"]+/) {
    print substr($0, RSTART, RLENGTH); found = 1 }' "${1:--}" 2>/dev/null || true
}

# The latest vMAJOR.x.y tag in the base checkout.
# The template branch named in $FLAG_FILE: in DIR's commit REV, or in its
# working tree when REV is empty. Empty when the file isn't there.
flag_value() {
  local content
  if [ -n "$2" ]; then
    content=$(git -C "$1" show "$2:$FLAG_FILE" 2>/dev/null) || return 0
  else
    [ -f "$1/$FLAG_FILE" ] || return 0
    content=$(cat "$1/$FLAG_FILE")
  fi
  sed -e 's/[[:space:]]//g' -e '/^#/d' -e '/^$/d' <<<"$content" | sed -n 1p
}

latest_release() {
  [ -d "$ROOT/$BASE_NAME/.git" ] || return 0
  git -C "$ROOT/$BASE_NAME" tag -l "v$MAJOR.*" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' |
    sed 's/^v//' | sort -t . -k 1,1n -k 2,2n -k 3,3n | tail -n 1 | sed 's/^/v/' || true
}

# ---------------------------------------------------------------------------
# doctor

check_tools() {
  step "Tools"
  pass "bash $BASH_VERSION"
  if command -v git >/dev/null; then
    pass "$(git --version)"
  else
    fail "git is not installed"
  fi
  if ! command -v gh >/dev/null; then
    fail "GitHub CLI (gh) is not installed: https://cli.github.com"
  elif gh auth status --hostname github.com >/dev/null 2>&1; then
    pass "gh signed in to github.com as $(gh api user --jq .login 2>/dev/null || echo '?')"
  else
    fail "gh isn't signed in to github.com: run gh auth login"
  fi
  if [ -n "$(git config --get-urlmatch credential.helper https://github.com 2>/dev/null || true)" ]; then
    pass "git has a credential helper for https://github.com"
  else
    warn "git has no credential helper for https://github.com: run gh auth setup-git (or use SSH remotes)"
  fi
  if ! command -v docker >/dev/null; then
    fail "Docker is not installed"
  elif docker info >/dev/null 2>&1; then
    pass "Docker is running"
  else
    fail "Docker isn't running: start it"
  fi
  if command -v ddev >/dev/null; then
    pass "$(ddev --version 2>/dev/null | head -n 1)"
  else
    fail "DDEV is not installed: https://ddev.com"
  fi
}

check_platform() {
  step "Platform"
  case $(uname -s) in
    Darwin) pass "macOS $(sw_vers -productVersion 2>/dev/null || true) ($(uname -m))" ;;
    Linux)
      if grep -qi microsoft /proc/version 2>/dev/null; then
        pass "WSL ($(uname -m))"
        case $ROOT in
          /mnt/*) warn "the workspace is on the Windows filesystem ($ROOT): move it into the Linux filesystem for DDEV" ;;
        esac
      else
        pass "Linux ($(uname -m))"
      fi
      ;;
    *) warn "untested platform: $(uname -s)" ;;
  esac
}

check_workspace() {
  local name
  step "Workspace: $ROOT"
  if [ -z "$CONF" ]; then
    warn "no $CONF_NAME: copy $BASE_NAME/scripts/$CONF_NAME.example to $ROOT/$CONF_NAME"
  elif ! git config -f "$CONF" --list >/dev/null 2>&1; then
    fail "$CONF_NAME can't be read: $(git config -f "$CONF" --list 2>&1 >/dev/null | head -n 1)"
  else
    pass "$CONF_NAME lists $(site_names | grep -c . || true) site(s)"
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      [ -n "$(conf_get "site.$name.remote")" ] || fail "site $name has no remote in $CONF_NAME"
      [ -n "$(conf_get "site.$name.branch")" ] || fail "site $name has no branch in $CONF_NAME"
    done <<EOF
$(site_names)
EOF
  fi
  info "release branch $RELEASE_BRANCH (from $RELEASE_SOURCE), working branch $WORK_BRANCH"
}

check_repo() {
  local kind=$1 name=$2 dir=$3 remote=$4 branch=$5 origin current slug role dirty
  step "$name ($kind)"
  if [ "$remote" = - ] || [ "$branch" = - ]; then
    return 0 # Reported under Workspace.
  fi
  if [ ! -e "$dir" ]; then
    warn "missing: git clone -b $branch $remote ${dir#"$ROOT"/}"
    return 0
  fi
  if ! is_checkout "$dir"; then
    fail "${dir#"$ROOT"/} isn't a git checkout"
    return 0
  fi
  pass "checkout at ${dir#"$ROOT"/}"

  origin=$(git -C "$dir" remote get-url origin 2>/dev/null || true)
  if [ -z "$origin" ]; then
    fail "no origin remote"
  elif [ "$(remote_key "$origin")" != "$(remote_key "$remote")" ]; then
    fail "origin is $origin, expected $remote"
  elif git -C "$dir" ls-remote -q --exit-code origin HEAD >/dev/null 2>&1; then
    pass "origin $origin is reachable"
  else
    warn "can't reach origin $origin (credentials, VPN or YG network?)"
  fi

  current=$(current_branch "$dir")
  if [ "$kind" = site ]; then
    if [ "$current" = "$branch" ]; then
      pass "on $branch"
    else
      warn "on $current, not its release branch $branch"
    fi
  elif [ "$current" = "$WORK_BRANCH" ] || [ "$current" = "$branch" ]; then
    pass "on $current"
  else
    warn "on $current, not $WORK_BRANCH or $branch"
  fi
  has_ref "$dir" "origin/$branch" || warn "origin/$branch not fetched or doesn't exist"

  dirty=$(git -C "$dir" status --porcelain 2>/dev/null | grep -c . || true)
  if [ "$dirty" = 0 ]; then
    pass "no uncommitted changes"
  else
    warn "$dirty uncommitted change(s)"
  fi

  if [ -f "$dir/.ddev/config.yaml" ]; then
    pass "DDEV project $(awk '$1 == "name:" { print $2; exit }' "$dir/.ddev/config.yaml")"
  else
    warn "no DDEV project (.ddev/config.yaml)"
  fi

  slug=$(github_slug "$remote")
  if [ -n "$slug" ]; then
    role=$(gh api "repos/$slug" --jq '.permissions // empty |
      if .admin then "admin" elif .maintain then "maintain" elif .push then "write"
      elif .triage then "triage" elif .pull then "read" else empty end' 2>/dev/null || true)
    if [ -n "$role" ]; then
      info "your GitHub role on $slug: $role"
    else
      warn "can't read $slug on GitHub with your gh sign-in"
    fi
  fi
}

cmd_doctor() {
  [ $# -eq 0 ] || die "doctor takes no options"
  check_tools
  check_platform
  check_workspace
  while IFS='	' read -r kind name dir remote branch <&3; do
    check_repo "$kind" "$name" "$dir" "$remote" "$branch"
  done 3<<EOF
$REPOS
EOF
  echo
  if [ "$nfail" -gt 0 ]; then
    echo "$nfail problem(s) and $nwarn warning(s)"
    exit 1
  fi
  echo "No problems ($nwarn warning(s))"
}

# ---------------------------------------------------------------------------
# status

cmd_status() {
  local do_fetch=1 notes='' latest kind name dir remote branch
  local current upstream counts ahead behind tree locked tags base prs ci slug unreleased workflow
  local legend='' leg_origin=0 leg_star=0 leg_bang=0
  while [ $# -gt 0 ]; do
    case $1 in
      --no-fetch) do_fetch=0; shift ;;
      *) die "unknown status option: $1" ;;
    esac
  done

  if [ "$do_fetch" = 1 ]; then
    echo "Fetching..."
    while IFS='	' read -r kind name dir remote branch <&3; do
      is_checkout "$dir" || continue
      if [ "$kind" = base ]; then
        fetch "$dir" --tags || notes="$notes
$name: fetch failed, showing what was last fetched"
      else
        fetch "$dir" || notes="$notes
$name: fetch failed, showing what was last fetched"
      fi
    done 3<<EOF
$REPOS
EOF
  fi
  latest=$(latest_release)

  echo
  echo "Release branch $RELEASE_BRANCH, latest base release ${latest:-none}"
  echo
  printf '%-30s %-26s %-9s %-6s %-10s %-4s %s\n' REPOSITORY BRANCH ORIGIN TREE BASE PRS "CI ON RELEASE BRANCH"
  while IFS='	' read -r kind name dir remote branch <&3; do
    if [ "$remote" = - ] || [ "$branch" = - ] || ! is_checkout "$dir"; then
      printf '%-30s %s\n' "$name" "(not checked out; run scripts/boutique.sh doctor)"
      continue
    fi
    current=$(current_branch "$dir")

    # Commits ahead (+) and behind (-) the branch's upstream.
    upstream=-
    if counts=$(git -C "$dir" rev-list --left-right --count 'HEAD...@{upstream}' 2>/dev/null); then
      read -r ahead behind <<<"$counts"
      if [ "$ahead" = 0 ] && [ "$behind" = 0 ]; then
        upstream="="
      else
        upstream="+$ahead/-$behind"
        leg_origin=1
      fi
    fi

    if [ -z "$(git -C "$dir" status --porcelain 2>/dev/null)" ]; then tree=clean; else tree=dirty; fi

    # The base release: the latest tag for the base, else the locked release,
    # marked * if it isn't the latest and ! if the Dockerfiles disagree.
    if [ "$kind" = base ]; then
      base=${latest:--}
      if [ -n "$latest" ] && has_ref "$dir" "origin/$branch"; then
        unreleased=$(git -C "$dir" rev-list --first-parent --count "$latest..origin/$branch" 2>/dev/null || echo 0)
        [ "$unreleased" = 0 ] || notes="$notes
$name: origin/$branch has $unreleased commit(s) since $latest"
      fi
      if git -C "$dir" cat-file -e "origin/$branch:$FLAG_FILE" 2>/dev/null; then
        notes="$notes
$name: $FLAG_FILE is set on origin/$branch ($(flag_value "$dir" "origin/$branch"); see scripts/boutique.sh flag)"
      fi
      if [ -f "$dir/$FLAG_FILE" ] && [ "$current" != "$branch" ]; then
        notes="$notes
$name: $FLAG_FILE is set on $current"
      fi
    else
      locked=$(locked_base "$dir")
      base=${locked:--}
      if [ -n "$locked" ] && [ -n "$latest" ] && [ "$locked" != "$latest" ]; then
        base="$base*"
        leg_star=1
        notes="$notes
$name: uses base $locked; $latest is released"
      fi
      tags=$(dockerfile_tags "$dir")
      if [ -n "$tags" ] && [ "$tags" != "${locked#v}" ]; then
        base="$base!"
        leg_bang=1
        notes="$notes
$name: lagoon/*.dockerfile use $(echo "$tags" | tr '\n' ' ')but composer.lock has $locked"
      fi
    fi

    prs=-
    ci=-
    slug=$(github_slug "$remote")
    if [ -n "$slug" ]; then
      prs=$(gh pr list -R "$slug" --state open --json number --jq length 2>/dev/null || echo '?')
      # The base's image build, else the canary every site copies from the
      # template.
      if [ "$kind" = base ]; then workflow=docker-build.yml; else workflow=canary.yml; fi
      ci=$(gh run list -R "$slug" -w "$workflow" -b "$branch" -L 1 --json status,conclusion,event \
        --jq '.[0] // empty | (if .status == "completed" then .conclusion else .status end) + " (" + .event + ")"' \
        2>/dev/null || echo '?')
      ci=${ci:--}
    fi

    printf '%-30s %-26s %-9s %-6s %-10s %-4s %s\n' "$name" "$current" "$upstream" "$tree" "$base" "$prs" "$ci"
  done 3<<EOF
$REPOS
EOF

  if [ -n "$notes" ]; then
    echo
    echo "Notes:"
    printf '%s\n' "$notes" | sed '/^$/d; s/^/  - /'
  fi
  # A legend only for the markers shown above.
  [ "$leg_origin" = 0 ] || legend="ORIGIN: commits ahead (+) and behind (-) the branch on origin."
  if [ "$leg_star" = 1 ] || [ "$leg_bang" = 1 ]; then
    legend="${legend:+$legend }BASE:"
    [ "$leg_star" = 0 ] || legend="$legend * not the latest release"
    [ "$leg_star" = 0 ] || [ "$leg_bang" = 0 ] || legend="$legend,"
    [ "$leg_bang" = 0 ] || legend="$legend ! Dockerfiles disagree with composer.lock"
    legend="$legend."
  fi
  if [ -n "$legend" ]; then
    echo
    echo "$legend"
  fi
}

# ---------------------------------------------------------------------------
# sync

DRY_RUN=0
pushes=

# Fast-forwards local branch $2 in checkout $1 to $3 if it's behind.
fast_forward() {
  local dir=$1 branch=$2 target=$3 old new count
  if ! has_ref "$dir" "refs/heads/$branch"; then
    info "$branch: no local branch"
    return 0
  fi
  if ! has_ref "$dir" "$target"; then
    warn "$branch: $target doesn't exist"
    return 0
  fi
  old=$(git -C "$dir" rev-parse "refs/heads/$branch")
  new=$(git -C "$dir" rev-parse "$target^{commit}")
  if [ "$old" = "$new" ]; then
    pass "$branch is up to date with $target"
    return 0
  fi
  if git -C "$dir" merge-base --is-ancestor "$new" "$old"; then
    info "$branch has $(git -C "$dir" rev-list --count "$new..$old") commit(s) not in $target"
    return 0
  fi
  if ! git -C "$dir" merge-base --is-ancestor "$old" "$new"; then
    warn "$branch has diverged from $target; left as it is"
    return 0
  fi
  count=$(git -C "$dir" rev-list --count "$old..$new")
  if [ "$DRY_RUN" = 1 ]; then
    info "would fast-forward $branch to $target ($count commit(s))"
    return 0
  fi
  if [ "$(current_branch "$dir")" = "$branch" ]; then
    if ! git -C "$dir" merge -q --ff-only "$new" 2>/dev/null; then
      warn "$branch: git refused to fast-forward to $target (uncommitted changes in the way?)"
      return 0
    fi
  else
    git -C "$dir" update-ref -m "boutique sync: fast-forward to $target" "refs/heads/$branch" "$new" "$old"
  fi
  pass "fast-forwarded $branch to $target ($count commit(s))"
}

# shellcheck disable=SC2120  # release calls it with no options
cmd_sync() {
  local kind name dir remote branch
  while [ $# -gt 0 ]; do
    case $1 in
      -D|--dry-run) DRY_RUN=1; shift ;;
      *) die "unknown sync option: $1" ;;
    esac
  done

  while IFS='	' read -r kind name dir remote branch <&3; do
    step "$name"
    if [ "$remote" = - ] || [ "$branch" = - ] || ! is_checkout "$dir"; then
      warn "not checked out or not configured; run scripts/boutique.sh doctor"
      continue
    fi
    if [ "$kind" = base ]; then
      fetch "$dir" --tags || { warn "fetch failed; skipped"; continue; }
    else
      fetch "$dir" || { warn "fetch failed; skipped"; continue; }
    fi
    fast_forward "$dir" "$branch" "origin/$branch"
    if [ "$kind" != site ]; then
      if has_ref "$dir" "origin/$WORK_BRANCH"; then
        fast_forward "$dir" "$WORK_BRANCH" "origin/$WORK_BRANCH"
      fi
      fast_forward "$dir" "$WORK_BRANCH" "origin/$branch"
      # Suggest a push only when it would be a fast-forward on GitHub.
      if has_ref "$dir" "refs/heads/$WORK_BRANCH" && has_ref "$dir" "origin/$WORK_BRANCH" &&
        git -C "$dir" merge-base --is-ancestor "origin/$WORK_BRANCH" "$WORK_BRANCH" &&
        [ "$(git -C "$dir" rev-list --count "origin/$WORK_BRANCH..$WORK_BRANCH")" != 0 ]; then
        pushes="$pushes
  git -C ${dir#"$ROOT"/} push origin $WORK_BRANCH"
      fi
    fi
  done 3<<EOF
$REPOS
EOF

  echo
  if [ -n "$pushes" ]; then
    echo "Local working branches are ahead of GitHub. sync doesn't push; to push them:$pushes"
  fi
  [ "$DRY_RUN" = 1 ] && echo "Dry run: nothing was changed."
  return 0
}

# ---------------------------------------------------------------------------
# Helpers for canary and bump: the template and the sites they work on.

# The REPOS lines for the named repositories ("template" or a site name), or
# for the template and every site when there are no names or the name "all".
CHILDREN=
select_children() {
  local want line kind name found
  CHILDREN=
  if [ $# -eq 0 ] || { [ $# -eq 1 ] && [ "$1" = all ]; }; then
    CHILDREN=$(printf '%s\n' "$REPOS" | awk -F '\t' '$1 != "base"')
    return 0
  fi
  for want in "$@"; do
    [ "$want" = template ] && want=$TEMPLATE_NAME
    if [ "$want" = base ] || [ "$want" = "$BASE_NAME" ]; then
      die "the base is what canary and bump test the others against; name the template or a site"
    fi
    found=
    while IFS= read -r line; do
      IFS='	' read -r kind name _ <<<"$line"
      if [ "$name" = "$want" ] && [ "$kind" != base ]; then
        found=$line
        break
      fi
    done <<EOF
$REPOS
EOF
    [ -n "$found" ] || die "unknown repository $want: use template, all or a site in $CONF_NAME"
    CHILDREN="${CHILDREN:+$CHILDREN
}$found"
  done
}

need_docker() {
  command -v ddev >/dev/null || die "DDEV is not installed"
  docker info >/dev/null 2>&1 || die "Docker isn't running: start it"
}

# The base checkout canary and bump use, described in one line.
describe_base() {
  local dir=$ROOT/$BASE_NAME desc
  is_checkout "$dir" || die "no base checkout at $dir"
  desc="$(current_branch "$dir") at $(git -C "$dir" rev-parse --short HEAD)"
  [ -z "$(git -C "$dir" status --porcelain 2>/dev/null)" ] || desc="$desc, with uncommitted changes"
  echo "$desc"
}

# True if version $1 (vX.Y.Z) is older than $2.
version_lt() {
  [ "$1" != "$2" ] &&
    [ "$(printf '%s\n%s\n' "${1#v}" "${2#v}" | sort -t . -k 1,1n -k 2,2n -k 3,3n | head -n 1)" = "${1#v}" ]
}

# ---------------------------------------------------------------------------
# canary

# Runs the base checkout's canary on checkout $2 (named $1). Its output
# streams through; the result is its exit status.
run_canary() {
  local name=$1 dir=$2
  shift 2
  echo
  echo "---- canary: $name (${dir#"$ROOT"/}) ----"
  "$ROOT/$BASE_NAME/scripts/canary.sh" ddev --template "$dir" "$@"
}

cmd_canary() {
  local opts=() targets=() results='' kind name dir remote branch count
  while [ $# -gt 0 ]; do
    case $1 in
      --apache|--keep) opts+=("$1"); shift ;;
      -*) die "unknown canary option: $1" ;;
      *) targets+=("$1"); shift ;;
    esac
  done
  select_children "${targets[@]+"${targets[@]}"}"
  count=$(printf '%s\n' "$CHILDREN" | grep -c . || true)
  case " ${opts[*]+"${opts[*]}"} " in
    *" --keep "*) [ "$count" = 1 ] || die "--keep needs one repository: each run replaces the previous canary site" ;;
  esac
  need_docker

  echo "Candidate base: $BASE_NAME on $(describe_base)"
  while IFS='	' read -r kind name dir remote branch <&3; do
    if ! is_checkout "$dir"; then
      results="$results
    FAIL  $name: not checked out (run scripts/boutique.sh doctor)"
      nfail=$((nfail + 1))
      continue
    fi
    if run_canary "$name" "$dir" "${opts[@]+"${opts[@]}"}" </dev/null; then
      results="$results
    PASS  $name"
    else
      results="$results
    FAIL  $name"
      nfail=$((nfail + 1))
    fi
  done 3<<EOF
$CHILDREN
EOF

  step "Canary results (candidate base: $(describe_base))"
  printf '%s\n' "$results" | sed '/^$/d'
  echo
  echo "Each repository is tested as it is in its working tree, against the base checkout."
  echo "A site's own CI tests the base release in its composer.lock instead."
  [ "$nfail" = 0 ] || exit 1
}

# ---------------------------------------------------------------------------
# bump

BUMP_LOG=

# True if image $1 (name:tag) is published. Docker first; for a public
# ghcr.io image, also ghcr.io's anonymous API, in case Docker holds stale
# ghcr.io credentials (then `docker manifest inspect` gets "denied").
image_published() {
  local image=$1 repo tag token
  docker manifest inspect "$image" >/dev/null 2>&1 && return 0
  case $image in
    ghcr.io/*:*) ;;
    *) return 1 ;;
  esac
  repo=${image#ghcr.io/} tag=${repo##*:} repo=${repo%:*}
  token=$(curl -fsS --max-time 20 "https://ghcr.io/token?scope=repository:$repo:pull" 2>/dev/null |
    sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
  [ -n "$token" ] || return 1
  curl -fsS -o /dev/null --max-time 20 -H "Authorization: Bearer $token" \
    -H 'Accept: application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.docker.distribution.manifest.v2+json' \
    "https://ghcr.io/v2/$repo/manifests/$tag" 2>/dev/null
}

# Runs composer ARGS in DDEV project $1, with the gh token as COMPOSER_AUTH
# for this run only (Composer reads vcs repositories through the GitHub API).
# Prints the output with the token blanked out: DDEV echoes a failing
# command, environment included.
ddev_composer() {
  local dir=$1 token out rc=0
  shift
  token=$(gh auth token 2>/dev/null || true)
  if [ -n "$token" ]; then
    out=$(cd "$dir" && ddev exec env "COMPOSER_AUTH={\"github-oauth\":{\"github.com\":\"$token\"}}" \
      composer "$@" 2>&1) || rc=$?
    out=${out//"$token"/<gh-token>}
  else
    out=$(cd "$dir" && ddev exec composer "$@" 2>&1) || rc=$?
  fi
  printf '%s\n' "$out"
  return "$rc"
}

# Moves checkout $2 (kind $1, name $3, release branch $4) to base $5: the
# lock and the Dockerfiles, and the MariaDB image in docker-compose.yml to the
# one in that release's docker-compose.yml.
bump_repo() {
  local kind=$1 dir=$2 name=$3 branch=$4 version=$5
  local expected current locked tags tmp
  local base_done=0 db_have db_want db_new=''
  # What this bump changes (or, in a dry run, would): for rollout.
  BUMP_BASE=0 BUMP_DB=''
  step "$name"
  if ! is_checkout "$dir"; then
    fail "not checked out (run scripts/boutique.sh doctor)"
    return 0
  fi

  # The template moves on its working branch, a site on its release branch.
  if [ "$kind" = template ]; then expected=$WORK_BRANCH; else expected=$branch; fi
  current=$(current_branch "$dir")
  if [ "$current" != "$expected" ]; then
    fail "on $current: switch to $expected first"
    return 0
  fi
  if [ "$kind" = template ] && has_ref "$dir" "origin/$branch" &&
    ! git -C "$dir" merge-base --is-ancestor "origin/$branch" HEAD; then
    fail "$expected is behind origin/$branch: run scripts/boutique.sh sync first"
    return 0
  fi
  if [ -n "$(git -C "$dir" status --porcelain -- composer.json composer.lock lagoon 2>/dev/null)" ]; then
    fail "composer.json, composer.lock or lagoon/ has uncommitted changes: commit or discard them first"
    return 0
  fi

  locked=$(locked_base "$dir")
  tags=$(dockerfile_tags "$dir")
  if [ -z "$locked" ]; then
    fail "composer.lock doesn't lock $BASE_PACKAGE"
    return 0
  fi
  [ "$locked" = "$version" ] && [ "$tags" = "${version#v}" ] && base_done=1
  if [ "$base_done" = 0 ] && version_lt "$version" "$locked"; then
    fail "locked to $locked, newer than $version; bump doesn't downgrade"
    return 0
  fi

  # MariaDB follows the release's docker-compose.yml, when the site uses the
  # same image and isn't already on a newer tag.
  db_have=$(compose_mariadb "$dir/docker-compose.yml")
  db_want=$(git -C "$ROOT/$BASE_NAME" show "$version:docker-compose.yml" 2>/dev/null | compose_mariadb)
  if [ -z "$db_have" ] || [ -z "$db_want" ] || [ "$db_have" = "$db_want" ]; then
    :
  elif [ "${db_have%:*}" != "${db_want%:*}" ]; then
    warn "docker-compose.yml uses ${db_have%:*}, the base ${db_want%:*}: left as it is"
  elif version_lt "${db_want##*:}" "${db_have##*:}"; then
    info "docker-compose.yml has MariaDB ${db_have##*:}, newer than the base's ${db_want##*:}: left as it is"
  else
    db_new=$db_want
  fi
  if [ -n "$db_new" ] && [ -n "$(git -C "$dir" status --porcelain -- docker-compose.yml 2>/dev/null)" ]; then
    fail "docker-compose.yml has uncommitted changes: commit or discard them first"
    return 0
  fi

  if [ "$base_done" = 1 ] && [ -z "$db_new" ]; then
    pass "already on $version"
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then
    if [ "$base_done" = 0 ]; then
      info "would move from $locked (Dockerfiles: $(echo "$tags" | tr '\n' ' ' | sed 's/ $//')) to $version"
    else
      info "already on $version"
    fi
    [ -z "$db_new" ] || info "would move docker-compose.yml's MariaDB from ${db_have##*:} to ${db_new##*:}"
    BUMP_BASE=$((1 - base_done)) BUMP_DB=${db_new##*:}
    return 0
  fi

  if [ "$base_done" = 0 ]; then
    bump_base "$dir" "$version" || return 0
  else
    pass "already on $version"
  fi

  if [ -n "$db_new" ]; then
    tmp=$(mktemp)
    sed "s#${db_have//./\\.}#$db_new#" "$dir/docker-compose.yml" >"$tmp"
    cat "$tmp" >"$dir/docker-compose.yml"
    rm -f "$tmp"
    if [ "$(compose_mariadb "$dir/docker-compose.yml")" = "$db_new" ]; then
      pass "docker-compose.yml: MariaDB ${db_new##*:}"
    else
      fail "docker-compose.yml still has $(compose_mariadb "$dir/docker-compose.yml")"
      return 0
    fi
  fi

  if [ "$RUN_CANARY" = 1 ]; then
    if [ "$base_done" = 1 ]; then
      info "canary skipped: only docker-compose.yml changed, which DDEV and the canary don't use"
    elif run_canary "$name" "$dir" </dev/null; then
      pass "canary passed"
    else
      fail "canary failed"
    fi
  fi
  BUMP_BASE=$((1 - base_done)) BUMP_DB=${db_new##*:}
  [ "$base_done" = 1 ] || BUMPED="$BUMPED
  git -C ${dir#"$ROOT"/} add composer.lock lagoon && git -C ${dir#"$ROOT"/} commit -m \"Update the base image to $version.\""
  [ -z "$db_new" ] || BUMPED="$BUMPED
  git -C ${dir#"$ROOT"/} add docker-compose.yml && git -C ${dir#"$ROOT"/} commit -m \"Update MariaDB to ${db_new##*:}.\""
}

# The lock and Dockerfile part of bump_repo, then updb and cst in the local
# site. Returns non-zero (after reporting) when bump_repo should stop.
bump_base() {
  local dir=$1 version=$2 locked tags image changes out f tmp
  # The images must be published before the Dockerfiles point at them.
  while IFS= read -r image; do
    [ -n "$image" ] || continue
    if ! image_published "$image${version#v}"; then
      fail "image $image${version#v} isn't published (has the $version tag build finished?)"
      return 1
    fi
  done <<EOF
$(cat "$dir"/lagoon/*.dockerfile | grep -oE "[^[:space:]]*$BASE_NAME-[a-z]+:" | sort -u || true)
EOF

  if ! (cd "$dir" && ddev describe -j 2>/dev/null) | grep -q '"status": *"running"'; then
    info "starting DDEV"
    (cd "$dir" && ddev start >>"$BUMP_LOG" 2>&1) || { fail "ddev start failed (see $BUMP_LOG)"; return 1; }
  fi

  echo "    ...  composer update $BASE_PACKAGE to $version"
  if ! out=$(ddev_composer "$dir" update "$BASE_PACKAGE" --with "$BASE_PACKAGE:${version#v}" -W --no-interaction); then
    printf '%s\n' "$out" >>"$BUMP_LOG"
    fail "composer update failed (see $BUMP_LOG); restore with: git -C ${dir#"$ROOT"/} checkout -- composer.lock"
    return 1
  fi
  printf '%s\n' "$out" >>"$BUMP_LOG"
  # On macOS DDEV syncs files with Mutagen, so the new lock can reach the
  # host a little later. (A project without Mutagen has nothing to sync.)
  (cd "$dir" && ddev mutagen sync >/dev/null 2>&1) || true
  locked=$(locked_base "$dir")
  if [ "$locked" != "$version" ]; then
    fail "composer.lock has $BASE_PACKAGE $locked after the update, not $version (see $BUMP_LOG)"
    return 1
  fi
  pass "composer.lock: $BASE_PACKAGE $version"
  # Other packages the update moved (-W updates the base's dependencies too).
  changes=$(printf '%s\n' "$out" | grep -E '^  - (Upgrading|Downgrading|Locking|Removing) ' |
    grep -v '): ' | grep -v " $BASE_PACKAGE " | sed 's/^  - //' || true)
  if [ -n "$changes" ]; then
    printf '%s\n' "$changes" | while IFS= read -r line; do info "also: $line"; done
  fi

  for f in "$dir"/lagoon/*.dockerfile; do
    grep -qE "$BASE_NAME-[a-z]+:" "$f" || continue
    tmp=$(mktemp)
    sed -E "s#($BASE_NAME-[a-z]+):[^[:space:]]+#\\1:${version#v}#g" "$f" >"$tmp"
    cat "$tmp" >"$f"
    rm -f "$tmp"
  done
  tags=$(dockerfile_tags "$dir")
  if [ "$tags" = "${version#v}" ]; then
    pass "lagoon/*.dockerfile: :${version#v}"
  else
    fail "lagoon/*.dockerfile still have $(echo "$tags" | tr '\n' ' ')"
    return 1
  fi

  # The local site, if there is one, picks up the new code.
  if ! (cd "$dir" && ddev drush status --field=bootstrap 2>/dev/null) | grep -q Successful; then
    warn "no installed local site: skipped updb and cst"
  else
    out=$(cd "$dir" && ddev drush updatedb -y 2>&1) || { fail "drush updatedb failed:"; printf '%s\n' "$out" | sed 's/^/          /'; return 1; }
    if grep -q 'No pending updates' <<<"$out"; then
      pass "drush updatedb: no pending updates"
    else
      info "drush updatedb ran updates:"
      printf '%s\n' "$out" | sed 's/^/          /'
    fi
    (cd "$dir" && ddev drush cache:rebuild -q) || warn "drush cache:rebuild failed"
    out=$(cd "$dir" && ddev drush config:status 2>&1) || true
    if grep -q 'No differences' <<<"$out"; then
      pass "drush config:status: no differences"
    else
      fail "drush config:status shows differences (an update changed config? export and review it):"
      printf '%s\n' "$out" | sed 's/^/          /'
    fi
  fi
}

RUN_CANARY=0
BUMPED=
BUMP_BASE=0
BUMP_DB=

# Release $1 (default: $2, the latest) as vMAJOR.x.y, checked against the
# base's tags; dies if there's no such release.
resolve_release() {
  local version=${1:-$2}
  [ -n "$version" ] || die "no v$MAJOR.x.y release in the base checkout"
  version=v${version#v}
  [[ $version =~ ^v$MAJOR\.[0-9]+\.[0-9]+$ ]] || die "$version isn't a v$MAJOR.x.y release (release branch $RELEASE_BRANCH)"
  git -C "$ROOT/$BASE_NAME" rev-parse -q --verify "refs/tags/$version" >/dev/null ||
    die "the base has no tag $version"
  echo "$version"
}

cmd_bump() {
  local version='' targets=() latest kind name dir remote branch
  while [ $# -gt 0 ]; do
    case $1 in
      --to) [ $# -ge 2 ] || die "--to needs a version"; version=$2; shift 2 ;;
      --to=*) version=${1#--to=}; shift ;;
      --canary) RUN_CANARY=1; shift ;;
      -D|--dry-run) DRY_RUN=1; shift ;;
      -*) die "unknown bump option: $1" ;;
      *) targets+=("$1"); shift ;;
    esac
  done
  select_children "${targets[@]+"${targets[@]}"}"

  fetch "$ROOT/$BASE_NAME" --tags || warn "couldn't fetch the base's tags; using what was last fetched"
  latest=$(latest_release)
  version=$(resolve_release "$version" "$latest")
  [ "$DRY_RUN" = 1 ] || need_docker

  echo "Bumping to base $version${latest:+ (latest: $latest)}"
  if [ "$RUN_CANARY" = 1 ]; then
    echo "Candidate base for --canary: $BASE_NAME on $(describe_base)"
  fi
  BUMP_LOG=$(mktemp "${TMPDIR:-/tmp}/boutique-bump.XXXXXX")
  while IFS='	' read -r kind name dir remote branch <&3; do
    bump_repo "$kind" "$dir" "$name" "$branch" "$version" </dev/null
  done 3<<EOF
$CHILDREN
EOF

  echo
  if [ "$DRY_RUN" = 1 ]; then
    rm -f "$BUMP_LOG"
    echo "Dry run: nothing was changed."
    [ "$nfail" = 0 ] || exit 1
    return 0
  fi
  if [ -n "$BUMPED" ]; then
    echo "Nothing is committed. Review the changes, then commit each bump:$BUMPED"
  fi
  if [ "$nfail" -gt 0 ]; then
    echo
    if [ -s "$BUMP_LOG" ]; then
      echo "$nfail problem(s); Composer output is in $BUMP_LOG"
    else
      rm -f "$BUMP_LOG"
      echo "$nfail problem(s)"
    fi
    exit 1
  fi
  rm -f "$BUMP_LOG"
}

# ---------------------------------------------------------------------------
# release

cmd_release() {
  local pr='' minor=0 yes=0 version='' dir=$ROOT/$BASE_NAME slug=$OWNER/$BASE_NAME
  local head sha short out state base existing latest next x y z answer run_id kind
  while [ $# -gt 0 ]; do
    case $1 in
      --pr) [ $# -ge 2 ] || die "--pr needs a number"; pr=${2#\#}; shift 2 ;;
      --pr=*) pr=${1#--pr=}; pr=${pr#\#}; shift ;;
      --minor) minor=1; shift ;;
      --to) [ $# -ge 2 ] || die "--to needs a version"; version=$2; shift 2 ;;
      --to=*) version=${1#--to=}; shift ;;
      -y|--yes) yes=1; shift ;;
      -D|--dry-run) DRY_RUN=1; shift ;;
      *) die "unknown release option: $1" ;;
    esac
  done
  [ -z "$version" ] || [ "$minor" = 0 ] || die "--to and --minor don't go together"
  is_checkout "$dir" || die "no base checkout at $dir"

  step "What to release"
  fetch "$dir" --tags || die "couldn't fetch the base from GitHub"
  head=$(git -C "$dir" rev-parse -q --verify "origin/$RELEASE_BRANCH^{commit}") ||
    die "the base has no origin/$RELEASE_BRANCH"

  # Always the head of prodNN on GitHub, never a local branch. --pr checks
  # that the head is that PR's merge.
  if [ -n "$pr" ]; then
    [[ $pr =~ ^[0-9]+$ ]] || die "--pr needs a pull request number, not $pr"
    out=$(gh pr view "$pr" -R "$slug" --json state,baseRefName,mergeCommit \
      --jq '[.state, .baseRefName, (.mergeCommit.oid // "-")] | @tsv' 2>/dev/null) ||
      die "couldn't read PR #$pr"
    IFS=$'\t' read -r state base sha <<<"$out"
    [ "$state" = MERGED ] || die "PR #$pr is $state, not merged"
    [ "$base" = "$RELEASE_BRANCH" ] || die "PR #$pr was merged into $base, not $RELEASE_BRANCH"
    if [ "$sha" != "$head" ]; then
      if git -C "$dir" merge-base --is-ancestor "$sha" "$head" 2>/dev/null; then
        echo "origin/$RELEASE_BRANCH has commits after PR #$pr's merge:" >&2
        git -C "$dir" log --oneline --no-decorate "$sha..$head" | sed 's/^/  /' >&2
        die "release the branch head (leave out --pr) once you've checked them"
      fi
      die "PR #$pr's merge commit ${sha:0:7} isn't on origin/$RELEASE_BRANCH"
    fi
  else
    sha=$head
    pr=$(gh api "repos/$slug/commits/$sha/pulls" --jq "[.[] | select(.merged_at != null and .base.ref == \"$RELEASE_BRANCH\")][0].number // empty" 2>/dev/null || true)
  fi
  short=${sha:0:7}
  if [ -n "$pr" ]; then
    pass "origin/$RELEASE_BRANCH at $short, the merge of PR #$pr"
  else
    warn "origin/$RELEASE_BRANCH at $short isn't a merged pull request's commit"
  fi
  info "$(git -C "$dir" log -1 --format=%s "$sha")"
  existing=$(git -C "$dir" tag --points-at "$sha" -l 'v*' | tr '\n' ' ' | sed 's/ $//')
  [ -z "$existing" ] || die "$short is already released as $existing"

  # The next version: a patch by default.
  latest=$(latest_release)
  if [ -n "$version" ]; then
    next=v${version#v}
  elif [ -z "$latest" ]; then
    die "no v$MAJOR.x.y release yet: give the first one with --to v$MAJOR.0.0"
  else
    IFS=. read -r x y z <<<"${latest#v}"
    if [ "$minor" = 1 ]; then next=v$x.$((y + 1)).0; else next=v$x.$y.$((z + 1)); fi
  fi
  [[ $next =~ ^v$MAJOR\.[0-9]+\.[0-9]+$ ]] ||
    die "$next isn't a v$MAJOR.x.y version (release branch $RELEASE_BRANCH; the major must match it)"
  ! git -C "$dir" rev-parse -q --verify "refs/tags/$next" >/dev/null || die "the tag $next already exists"
  [ -z "$latest" ] || version_lt "$latest" "$next" || die "$next isn't newer than $latest"
  pass "version $next (latest: ${latest:-none})"
  if [ -n "$latest" ]; then
    info "commits since $latest:"
    git -C "$dir" log --oneline --no-decorate "$latest..$sha" | sed 's/^/          /'
  fi

  # The branch build on that commit must have passed.
  out=$(gh run list -R "$slug" -w docker-build.yml -c "$sha" -e push --json headBranch,status,conclusion \
    --jq "[.[] | select(.headBranch == \"$RELEASE_BRANCH\")][0] | [.status, (.conclusion // \"\")] | @tsv" 2>/dev/null || true)
  state='' x=''
  [ -z "$out" ] || IFS=$'\t' read -r state x <<<"$out"
  if [ "$state" = completed ] && [ "$x" = success ]; then
    pass "build-and-push passed on $short"
  elif [ -z "$state" ]; then
    die "no $RELEASE_BRANCH build for $short yet (https://github.com/$slug/actions)"
  elif [ "$state" != completed ]; then
    die "the $RELEASE_BRANCH build for $short is $state: wait for it"
  else
    die "the $RELEASE_BRANCH build for $short ended in $x: don't release it"
  fi
  if git -C "$dir" cat-file -e "$sha:$FLAG_FILE" 2>/dev/null; then
    warn "$FLAG_FILE is in this commit, so the tag build's canary uses template $(flag_value "$dir" "$sha")"
  fi

  if [ "$DRY_RUN" = 1 ]; then
    echo
    echo "Dry run: would tag $short as $next and push it. Nothing was changed."
    [ "$nfail" = 0 ] || exit 1
    return 0
  fi
  if [ "$yes" = 0 ]; then
    [ -t 0 ] || die "no terminal to ask on: pass --yes to tag without asking"
    printf '\nTag %s as %s and push it? A tag can'\''t be moved or deleted. [y/N] ' "$short" "$next"
    read -r answer
    case $answer in
      y|Y|yes|YES) ;;
      *) echo "Nothing was tagged."; exit 1 ;;
    esac
  fi

  step "Tag"
  git -C "$dir" tag -a "$next" -m "$next" "$sha"
  if ! git -C "$dir" push -q origin "refs/tags/$next"; then
    git -C "$dir" tag -d "$next" >/dev/null
    die "pushing $next failed; the local tag was removed"
  fi
  pass "pushed $next ($short)"

  step "Tag build"
  run_id=
  for _ in $(seq 1 24); do
    run_id=$(gh run list -R "$slug" -w docker-build.yml -b "$next" -L 1 --json databaseId \
      --jq '.[0].databaseId // empty' 2>/dev/null || true)
    [ -n "$run_id" ] && break
    sleep 5
  done
  if [ -z "$run_id" ]; then
    fail "no build for $next after 2 minutes: check https://github.com/$slug/actions"
    exit 1
  fi
  info "waiting for https://github.com/$slug/actions/runs/$run_id"
  if gh run watch "$run_id" -R "$slug" --exit-status --compact -i 15 >/dev/null 2>&1; then
    pass "the $next build passed"
  else
    fail "the $next build failed: fix it and release the next patch version (tags are immutable)"
    exit 1
  fi
  if docker info >/dev/null 2>&1; then
    for kind in cli nginx fpm; do
      if image_published "ghcr.io/$slug-$kind:${next#v}"; then
        pass "ghcr.io/$slug-$kind:${next#v} is published"
      else
        fail "ghcr.io/$slug-$kind:${next#v} isn't published"
      fi
    done
  else
    warn "Docker isn't running: the published images weren't checked"
  fi

  # shellcheck disable=SC2119  # sync with no options
  cmd_sync
  echo "Released $next. Next: scripts/boutique.sh bump --to $next --canary"
  [ "$nfail" = 0 ] || exit 1
}

# ---------------------------------------------------------------------------
# audit

AUDIT_IMAGE=composer:2.9.8

# Version of package $2 in lock file $1 (packages or packages-dev).
lock_version() {
  [ -f "$1" ] || return 0
  awk -v pkg="\"$2\"" '
    $1 == "\"name\":" && $2 == pkg "," { found = 1; next }
    found && $1 == "\"version\":" { gsub(/[",]/, "", $2); print $2; exit }
  ' "$1"
}

# drupal.org's core release history: "supported<TAB>10.6.,11.3.,..." and
# "release<TAB>VERSION<TAB>TERMS" lines; TERMS includes "Insecure" for a
# release with a published security fix after it. Empty when offline.
core_feed() {
  curl -fsS --max-time 20 https://updates.drupal.org/release-history/drupal/current 2>/dev/null |
    tr '>' '\n' | awk '
      /<\/supported_branches$/ { s = $0; sub(/<\/supported_branches$/, "", s); print "supported\t" s }
      /^<release$/ { v = ""; t = "" }
      /<\/version$/ { v = $0; sub(/<\/version$/, "", v) }
      /<\/value$/ { x = $0; sub(/<\/value$/, "", x); t = t (t == "" ? "" : ",") x }
      /^<\/release$/ { print "release\t" v "\t" t }' || true
}

# One word for core version $1 against $CORE_FEED, then the latest release
# in its minor: "ok 11.4.14", "insecure 11.4.14", "behind 11.4.15",
# "unsupported 10.4.9", or "unknown -".
core_state() {
  local v=$1 minor latest terms supported
  minor=${v%.*}
  if [ -z "$CORE_FEED" ] || [ -z "$v" ]; then echo "unknown -"; return 0; fi
  supported=$(printf '%s\n' "$CORE_FEED" | awk -F '\t' '$1 == "supported" { print $2 }')
  latest=$(printf '%s\n' "$CORE_FEED" | awk -F '\t' -v m="$minor." '
    $1 == "release" && index($2, m) == 1 && $2 ~ /^[0-9]+\.[0-9]+\.[0-9]+$/ { print $2 }' |
    sort -t . -k 3,3n | tail -n 1)
  terms=$(printf '%s\n' "$CORE_FEED" | awk -F '\t' -v v="$v" '$1 == "release" && $2 == v { print $3 }')
  case ",$supported," in
    *",$minor.,"*) ;;
    *) echo "unsupported ${latest:--}"; return 0 ;;
  esac
  case ",$terms," in
    *,Insecure,*) echo "insecure ${latest:--}" ;;
    *) if [ -n "$latest" ] && [ "$latest" != "$v" ]; then echo "behind $latest"; else echo "ok $v"; fi ;;
  esac
}

# Advisories muted in the base's $MUTE_FILE (working tree): one per line,
# "ADVISORY-ID YYYY-MM-DD reason", muted through that date. Sets MUTES and
# EXPIRED_MUTES to "ID<TAB>DATE<TAB>reason" lines; warns about bad lines.
load_mutes() {
  local file=$ROOT/$BASE_NAME/$MUTE_FILE today id until reason n=0
  MUTES=
  EXPIRED_MUTES=
  [ -f "$file" ] || return 0
  today=$(date -u +%Y-%m-%d)
  while read -r id until reason || [ -n "$id" ]; do
    n=$((n + 1))
    case $id in ''|'#'*) continue ;; esac
    if ! [[ $until =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || [ -z "$reason" ]; then
      warn "$MUTE_FILE line $n: expected \"ADVISORY-ID YYYY-MM-DD reason\"; not muted"
      continue
    fi
    if [[ $until < $today ]]; then
      EXPIRED_MUTES="$EXPIRED_MUTES$id	$until	$reason
"
    else
      MUTES="$MUTES$id	$until	$reason
"
    fi
  done <"$file"
}

# The lines of audit_lock output $2 whose advisory (field 4) is muted ($1
# "muted") or isn't ("open").
mute_pick() {
  printf '%s\n' "$2" | awk -F '\t' -v which="$1" '
    NR == FNR { if ($1 != "") m[$1] = 1; next }
    NF && (($4 in m) == (which == "muted"))' <(printf '%s\n' "$MUTES") -
}

# Formats `composer audit --format=json` (audit.json) against composer.lock
# as package, version, dev?, advisory, criticality, summary, link.
# shellcheck disable=SC2016  # PHP code, expanded by PHP
AUDIT_PHP='<?php
$a = json_decode(file_get_contents("audit.json"), true);
$l = json_decode(file_get_contents("composer.lock"), true);
if (!is_array($a)) { fwrite(STDERR, "unreadable audit output\n"); exit(2); }
$v = []; $dev = [];
foreach ($l["packages"] ?? [] as $p) { $v[$p["name"]] = $p["version"]; }
foreach ($l["packages-dev"] ?? [] as $p) { $v[$p["name"]] = $p["version"]; $dev[$p["name"]] = true; }
foreach (($a["advisories"] ?: []) as $pkg => $list) {
  foreach ($list as $x) {
    $t = $x["title"] ?? "";
    if (preg_match("/ - (Highly critical|Critical|Moderately critical|Less critical|Not critical) - (.+?)(?: - SA-[A-Z]+-[0-9-]+)?$/", $t, $m)) {
      [$crit, $what] = [$m[1], $m[2]];
    } else {
      [$crit, $what] = [$x["severity"] ?? "", $t];
    }
    echo implode("\t", [$pkg, $v[$pkg] ?? "?", isset($dev[$pkg]) ? "dev" : "", $x["advisoryId"] ?? "?",
      $crit ?: "-", preg_replace("/\\s+/", " ", $what), $x["link"] ?? ""]), "\n";
  }
}
'

# Audits $2/composer.json and composer.lock (a scratch copy) in Docker; prints
# the formatted advisories. Fails if Composer couldn't audit.
audit_lock() {
  local dir=$1 token auth=()
  printf '%s' "$AUDIT_PHP" >"$dir/format.php"
  token=$(gh auth token 2>/dev/null || true)
  [ -z "$token" ] || auth=(-e "COMPOSER_AUTH={\"github-oauth\":{\"github.com\":\"$token\"}}")
  # composer.json's config.audit.ignore (Composer's own, for its update
  # blocking) is dropped from the copy: only $MUTE_FILE mutes, with a date.
  docker run --rm "${auth[@]+"${auth[@]}"}" -v "$dir:/app" -w /app "$AUDIT_IMAGE" sh -c '
    php -r '\''$j = json_decode(file_get_contents("composer.json")); if (isset($j->config->audit->ignore)) { unset($j->config->audit->ignore); file_put_contents("composer.json", json_encode($j, JSON_UNESCAPED_SLASHES)); }'\'' || exit 2
    composer audit --locked --format=json --abandoned=ignore --no-interaction >audit.json 2>audit.err
    [ -s audit.json ] || { cat audit.err >&2; exit 2; }
    php format.php' 2>>"$AUDIT_LOG"
}

cmd_audit() {
  local worktree=0 nofetch=0 details=0 targets=() want line kind name dir remote branch found ref
  local work locked base state latest corecol rows='' findings='' n nrepo=0 nbad=0 out
  local refhead='RELEASE BRANCH' core_legend=0 muted mutedfind='' m id until reason hits
  while [ $# -gt 0 ]; do
    case $1 in
      --worktree) worktree=1; shift ;;
      --no-fetch) nofetch=1; shift ;;
      --details) details=1; shift ;;
      -*) die "unknown audit option: $1" ;;
      *) targets+=("$1"); shift ;;
    esac
  done
  if ! command -v docker >/dev/null || ! docker info >/dev/null 2>&1; then
    die "Docker isn't running: start it"
  fi

  # base, template, site names or all (the default: every repository).
  if [ ${#targets[@]} -eq 0 ] || { [ ${#targets[@]} -eq 1 ] && [ "${targets[0]}" = all ]; }; then
    AUDIT_REPOS=$REPOS
  else
    AUDIT_REPOS=
    for want in "${targets[@]}"; do
      [ "$want" = base ] && want=$BASE_NAME
      [ "$want" = template ] && want=$TEMPLATE_NAME
      found=
      while IFS= read -r line; do
        IFS='	' read -r kind name _ <<<"$line"
        [ "$name" = "$want" ] && { found=$line; break; }
      done <<EOF
$REPOS
EOF
      [ -n "$found" ] || die "unknown repository $want: use base, template, all or a site in $CONF_NAME"
      AUDIT_REPOS="${AUDIT_REPOS:+$AUDIT_REPOS
}$found"
    done
  fi

  load_mutes
  CORE_FEED=$(core_feed)
  [ -n "$CORE_FEED" ] || warn "couldn't read drupal.org's core release history; the DRUPAL CORE column is unknown"
  AUDIT_LOG=$(mktemp "${TMPDIR:-/tmp}/boutique-audit.XXXXXX")
  work=$(mktemp -d "${TMPDIR:-/tmp}/boutique-audit.XXXXXX")
  if [ "$worktree" = 1 ]; then
    echo "Auditing the working trees' composer.lock."
  else
    echo "Auditing composer.lock as committed on each release branch on origin."
  fi

  while IFS='	' read -r kind name dir remote branch <&3; do
    [ -n "$name" ] || continue
    if [ "$remote" = - ] || [ "$branch" = - ] || ! is_checkout "$dir"; then
      rows="$rows$name	-	-	-	not checked out
"
      nbad=$((nbad + 1))
      continue
    fi
    mkdir -p "$work/$name"
    if [ "$worktree" = 1 ]; then
      ref=$(current_branch "$dir")
      cp "$dir/composer.json" "$dir/composer.lock" "$work/$name/" 2>/dev/null || {
        rows="$rows$name	$ref	-	-	no composer.lock
"; nbad=$((nbad + 1)); continue; }
    else
      [ "$nofetch" = 1 ] || fetch "$dir" || warn "$name: fetch failed; using what was last fetched"
      ref=origin/$branch
      # A checkout without a remote-tracking branch (CI) has the local one.
      if ! has_ref "$dir" "$ref" && has_ref "$dir" "refs/heads/$branch"; then ref=$branch; fi
      if ! git -C "$dir" show "$ref:composer.lock" >"$work/$name/composer.lock" 2>/dev/null ||
        ! git -C "$dir" show "$ref:composer.json" >"$work/$name/composer.json" 2>/dev/null; then
        rows="$rows$name	$ref	-	-	no composer.lock on $ref
"
        nbad=$((nbad + 1))
        continue
      fi
    fi
    nrepo=$((nrepo + 1))
    if [ "$kind" = base ]; then base=-; else base=$(lock_version "$work/$name/composer.lock" "$BASE_PACKAGE"); fi
    locked=$(lock_version "$work/$name/composer.lock" drupal/core)
    read -r state latest <<<"$(core_state "$locked")"
    case $state in
      ok) corecol=$locked ;;
      behind) corecol="$locked (latest $latest)" ;;
      insecure) corecol="$locked INSECURE (latest $latest)"; nbad=$((nbad + 1)); core_legend=1 ;;
      unsupported) corecol="$locked UNSUPPORTED"; nbad=$((nbad + 1)); core_legend=1 ;;
      *) corecol="${locked:--}" ;;
    esac
    if ! out=$(audit_lock "$work/$name"); then
      rows="$rows$name	$ref	${base:--}	$corecol	audit failed (see $AUDIT_LOG)
"
      nbad=$((nbad + 1))
      continue
    fi
    n=0
    m=0
    muted=$(mute_pick muted "$out")
    out=$(mute_pick open "$out")
    if [ -n "$muted" ]; then
      m=$(printf '%s\n' "$muted" | wc -l | tr -d ' ')
      mutedfind="$mutedfind$(printf '%s\n' "$muted" | sed "s/^/$name	/")
"
    fi
    if [ -n "$out" ]; then
      n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
      nbad=$((nbad + 1))
      findings="$findings$(printf '%s\n' "$out" | sed "s/^/$name	/")
"
    fi
    [ "$m" = 0 ] || n="$n ($m muted)"
    rows="$rows$name	$ref	${base:--}	$corecol	$n
"
  done 3<<EOF
$AUDIT_REPOS
EOF
  rm -rf "$work"

  echo
  [ "$worktree" = 0 ] || refhead='WORKING TREE'
  printf '%-30s %-26s %-9s %-34s %s\n' REPOSITORY "$refhead" BASE 'DRUPAL CORE' ADVISORIES
  printf '%s' "$rows" | while IFS='	' read -r name ref base corecol n; do
    printf '%-30s %-26s %-9s %-34s %s\n' "$name" "$ref" "$base" "$corecol" "$n"
  done

  # One line per package and installed version (worst rating first), or
  # with --details one entry per advisory; each with the repositories.
  if [ -n "$findings" ]; then
    echo
    echo "Advisories:"
    printf '%s' "$findings" | awk -F '\t' -v details="$details" '
      function rank(c) {
        c = tolower(c)
        if (c == "highly critical") return 6
        if (c == "critical") return 5
        if (c == "high") return 4
        if (c == "moderately critical" || c == "medium") return 3
        if (c == "less critical" || c == "low") return 2
        if (c == "not critical") return 1
        return 0
      }
      function add(list, item) { return index(", " list ", ", ", " item ", ") ? list : list (list == "" ? "" : ", ") item }
      {
        pkg = $2 " " $3 ($4 == "dev" ? " (dev only)" : "")
        if (!(pkg in seen)) { seen[pkg] = 1; pkgs[++np] = pkg; worst[pkg] = -1 }
        prepos[pkg] = add(prepos[pkg], $1)
        if (rank($6) > worst[pkg]) { worst[pkg] = rank($6); wlabel[pkg] = $6 }
        key = pkg "\t" $5
        if (!(key in aseen)) { aseen[key] = 1; count[pkg]++; ids[pkg] = add(ids[pkg], $5)
          sub(/^CVE-[0-9]+-[0-9]+: /, "", $7)
          entry[pkg] = entry[pkg] sprintf("      %s  %s: %s\n        %s\n", $5, ($6 == "-" ? "unrated" : $6), $7, $8) }
      }
      END {
        # Worst first, then in the order found.
        for (i = 1; i <= np; i++) order[i] = i
        for (i = 2; i <= np; i++) for (j = i; j > 1 && worst[pkgs[order[j]]] > worst[pkgs[order[j - 1]]]; j--) {
          t = order[j]; order[j] = order[j - 1]; order[j - 1] = t }
        for (i = 1; i <= np; i++) {
          p = pkgs[order[i]]
          printf "  %-40s %3d  %-20s in: %s\n", p, count[p], (wlabel[p] == "-" ? "unrated" : wlabel[p]), prepos[p]
          if (details == 1) printf "%s", entry[p]
          else if (count[p] <= 3) printf "      %s\n", ids[p]
        }
      }'
    [ "$details" = 1 ] || echo "  (--details lists every advisory with its link)"
  fi

  # Expired mutes report their advisories above again; mutes whose
  # advisory wasn't found can go (once no repository needs them).
  if [ -n "$EXPIRED_MUTES" ]; then
    echo
    echo "Expired mutes (in $BASE_NAME/$MUTE_FILE; fix the advisory, or renew the mute):"
    while IFS='	' read -r id until reason; do
      [ -n "$id" ] || continue
      printf '  %-26s expired %s: %s\n' "$id" "$until" "$reason"
    done <<<"$EXPIRED_MUTES"
  fi
  if [ -n "$MUTES" ]; then
    echo
    echo "Muted (in $BASE_NAME/$MUTE_FILE; not counted above):"
    while IFS='	' read -r id until reason; do
      [ -n "$id" ] || continue
      hits=$(printf '%s' "$mutedfind" | awk -F '\t' -v id="$id" '$5 == id { print $2 " " $3 "\t" $1 }')
      if [ -n "$hits" ]; then
        printf '  %-26s until %s  %s  in: %s\n' "$id" "$until" \
          "$(cut -f 1 <<<"$hits" | sort -u | paste -sd , - | sed 's/,/, /g')" \
          "$(cut -f 2 <<<"$hits" | sort -u | paste -sd , - | sed 's/,/, /g')"
      else
        printf '  %-26s until %s  not found in the repositories audited\n' "$id" "$until"
      fi
      printf '      %s\n' "$reason"
    done <<<"$MUTES"
  fi

  if [ "$core_legend" = 1 ]; then
    echo
    echo "DRUPAL CORE: INSECURE means drupal.org has a security release after this one; UNSUPPORTED, no"
    echo "security support for that minor. drupal.org: https://www.drupal.org/security"
  fi
  if [ "$nbad" -gt 0 ]; then
    [ -s "$AUDIT_LOG" ] || rm -f "$AUDIT_LOG"
    exit 1
  fi
  rm -f "$AUDIT_LOG"
  echo
  if [ -n "$mutedfind" ]; then
    echo "No advisories in $nrepo repositories, apart from the muted ones."
  else
    echo "No advisories in $nrepo repositories."
  fi
}

# ---------------------------------------------------------------------------
# update

# "name<TAB>version" for every package in lock file $1, sorted.
lock_packages() {
  awk '/^            "name": / { n = $2; gsub(/[",]/, "", n) }
       /^            "version": / { v = $2; gsub(/[",]/, "", v); print n "\t" v }' "$1" 2>/dev/null | sort
}

# The major version of $1: 2.0.2 -> 2, v7.4.24 -> 7, 8.x-3.1 -> 3.
major_of() {
  local v=${1#v}
  case $v in
    8.x-*) v=${v#8.x-} ;;
  esac
  echo "${v%%.*}"
}

# "A", "A and B", "A, B and C".
join_and() {
  local n=$# out='' i=0 x
  for x in "$@"; do
    i=$((i + 1))
    if [ "$i" = 1 ]; then out=$x
    elif [ "$i" = "$n" ]; then out="$out and $x"
    else out="$out, $x"
    fi
  done
  echo "$out"
}

# A display name for package $1 in a commit message: Symfony, Twig, Guzzle,
# or the package's name without its vendor (a Drupal project's machine name).
package_label() {
  case $1 in
    symfony/*) echo Symfony ;;
    twig/*) echo Twig ;;
    guzzlehttp/*) echo Guzzle ;;
    *) echo "${1#*/}" ;;
  esac
}

# Advisory IDs on stdin, one per line, as "SA-CORE-2026-017, 018 and 019":
# drupal.org's IDs only, each group's later numbers shortened, groups
# separated by commas.
sa_list() {
  local groups=() prefix last='' ids=() x
  while IFS= read -r x; do
    case $x in SA-*-[0-9][0-9][0-9][0-9]-*) ;; *) continue ;; esac
    prefix=${x%-*}-
    if [ "$prefix" != "$last" ]; then
      [ ${#ids[@]} -eq 0 ] || groups+=("$(join_and "${ids[@]}")")
      ids=("$x")
      last=$prefix
    else
      ids+=("${x#"$prefix"}")
    fi
  done <<EOF
$(sort -u)
EOF
  [ ${#ids[@]} -eq 0 ] || groups+=("$(join_and "${ids[@]}")")
  [ ${#groups[@]} -eq 0 ] || { x=$(printf '%s, ' "${groups[@]}"); echo "${x%, }"; }
}

cmd_update() {
  local security=0 canary=1 core=0 pkgs=() targets=() dir=$ROOT/$BASE_NAME x p
  local work before_ids after_ids fixed=() remaining before after changes='' corenew coreold
  local state latest names=() subject out new majors='' muted
  while [ $# -gt 0 ]; do
    case $1 in
      core) core=1; shift ;;
      --security) security=1; shift ;;
      --no-canary) canary=0; shift ;;
      -D|--dry-run) DRY_RUN=1; shift ;;
      -*) die "unknown update option: $1" ;;
      */*) pkgs+=("$1"); shift ;;
      *) die "$1 isn't core or a vendor/package name" ;;
    esac
  done
  [ "$core" = 1 ] || [ ${#pkgs[@]} -gt 0 ] || [ "$security" = 1 ] ||
    die "name what to update: core, packages (vendor/name), or --security"
  is_checkout "$dir" || die "no base checkout at $dir"
  [ "$(current_branch "$dir")" = "$WORK_BRANCH" ] ||
    die "the base is on $(current_branch "$dir"): switch to $WORK_BRANCH first"
  [ -z "$(git -C "$dir" status --porcelain -- composer.json composer.lock 2>/dev/null)" ] ||
    die "the base's composer.json or composer.lock has uncommitted changes: commit or discard them first"
  need_docker

  step "$BASE_NAME on $WORK_BRANCH"
  fetch "$dir" --tags || warn "couldn't fetch; using what was last fetched"
  has_ref "$dir" "origin/$WORK_BRANCH" && fast_forward "$dir" "$WORK_BRANCH" "origin/$WORK_BRANCH"
  fast_forward "$dir" "$WORK_BRANCH" "origin/$RELEASE_BRANCH"
  if [ "$DRY_RUN" = 0 ] && ! git -C "$dir" merge-base --is-ancestor "origin/$RELEASE_BRANCH" HEAD; then
    die "$WORK_BRANCH doesn't contain origin/$RELEASE_BRANCH and can't be fast-forwarded to it: sort that out first"
  fi

  load_mutes
  CORE_FEED=$(core_feed)
  AUDIT_LOG=$(mktemp "${TMPDIR:-/tmp}/boutique-update.XXXXXX")
  work=$(mktemp -d "${TMPDIR:-/tmp}/boutique-update.XXXXXX")
  mkdir -p "$work/before" "$work/after"
  cp "$dir/composer.json" "$dir/composer.lock" "$work/before/"
  coreold=$(lock_version "$dir/composer.lock" drupal/core)

  # What's vulnerable now, to know what an update fixes (and, with
  # --security, what to update: not the muted ones).
  if ! before=$(audit_lock "$work/before"); then
    rm -rf "$work"
    die "composer audit failed (see $AUDIT_LOG)"
  fi
  before_ids=$(printf '%s\n' "$before" | awk -F '\t' 'NF { print $4 }' | sort -u)
  muted=$(mute_pick muted "$before")
  before=$(mute_pick open "$before")
  [ -z "$muted" ] || info "muted in $MUTE_FILE: $(printf '%s\n' "$muted" | awk -F '\t' '{ print $1 " (" $4 ")" }' | sort -u | tr '\n' ' ' | sed 's/ $//')"
  read -r state latest <<<"$(core_state "$coreold")"
  info "Drupal core $coreold ($state${latest:+, latest $latest})"
  if [ -n "$before" ]; then
    info "advisories now: $(printf '%s\n' "$before" | awk -F '\t' 'NF { print $1 }' | sort -u | tr '\n' ' ' | sed 's/ $//')"
  else
    pass "no advisories in composer.lock${muted:+ apart from the muted ones}"
  fi
  if [ "$security" = 1 ]; then
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      if [ "$p" = drupal/core ]; then core=1; else pkgs+=("$p"); fi
    done <<EOF
$(printf '%s\n' "$before" | awk -F '\t' 'NF { print $1 }' | sort -u)
EOF
    [ "$state" = insecure ] && core=1
  fi
  if [ "$core" = 1 ]; then
    while IFS= read -r p; do
      [ -n "$p" ] && targets+=("$p")
    done <<EOF
$(grep -oE '"drupal/core[a-z-]*": "' "$dir/composer.json" | sed 's/"//g; s/: $//' | sort -u)
EOF
    targets+=(drupal/core)
  fi
  targets+=("${pkgs[@]+"${pkgs[@]}"}")
  if [ ${#targets[@]} -eq 0 ]; then
    rm -rf "$work" "$AUDIT_LOG"
    echo
    echo "Nothing to update: no advisories and an up-to-date core."
    return 0
  fi

  step "composer update"
  info "${targets[*]} -W"
  if ! (cd "$dir" && ddev describe -j 2>/dev/null) | grep -q '"status": *"running"'; then
    info "starting DDEV"
    (cd "$dir" && ddev start >>"$AUDIT_LOG" 2>&1) || { rm -rf "$work"; die "ddev start failed (see $AUDIT_LOG)"; }
  fi
  if [ "$DRY_RUN" = 1 ]; then
    out=$(ddev_composer "$dir" update "${targets[@]}" -W --dry-run --no-interaction) || true
    # Only the lock file operations, not installing into vendor/.
    out=$(printf '%s\n' "$out" | awk '/^(Installing dependencies from lock file|Package operations)/ { exit }
      /^  - (Upgrading|Downgrading|Removing|Locking) / { sub(/^  - /, "    would: "); print }')
    if [ -n "$out" ]; then printf '%s\n' "$out"; else info "nothing would change"; fi
    rm -rf "$work" "$AUDIT_LOG"
    echo
    echo "Dry run: nothing was changed."
    return 0
  fi
  if ! out=$(ddev_composer "$dir" update "${targets[@]}" -W --no-interaction); then
    printf '%s\n' "$out" >>"$AUDIT_LOG"
    (cd "$dir" && ddev mutagen sync >/dev/null 2>&1) || true
    rm -rf "$work"
    if grep -q 'because they are affected by security advisories' <<<"$out"; then
      fail "Composer won't resolve against the insecure packages in composer.lock: run update --security first, or add --security to this update. For a muted advisory with no fixed release, add it to config.audit.ignore in composer.json too (see the README's \"Muting an advisory\")"
    elif grep -qi 'could not apply patch\|cannot apply patch' <<<"$out"; then
      fail "a patch no longer applies: see $AUDIT_LOG"
    else
      fail "composer update failed: see $AUDIT_LOG"
    fi
    echo "    restore with: git -C ${dir#"$ROOT"/} checkout -- composer.lock"
    exit 1
  fi
  printf '%s\n' "$out" >>"$AUDIT_LOG"
  (cd "$dir" && ddev mutagen sync >/dev/null 2>&1) || true

  # What moved.
  changes=$(join -t '	' -a 2 -e - -o '0,1.2,2.2' <(lock_packages "$work/before/composer.lock") \
    <(lock_packages "$dir/composer.lock") | awk -F '\t' '$2 != $3')
  changes="$changes$(join -t '	' -v 1 -o '0,1.2' <(lock_packages "$work/before/composer.lock") \
    <(lock_packages "$dir/composer.lock") | awk -F '\t' '{ printf "\n%s\t%s\t(removed)", $1, $2 }')"
  changes=$(printf '%s\n' "$changes" | sed '/^$/d')
  if [ -z "$changes" ]; then
    rm -rf "$work" "$AUDIT_LOG"
    pass "already up to date: composer.lock didn't change"
    [ -z "$before" ] || { fail "advisories remain: $(printf '%s\n' "$before" | awk -F '\t' '{ print $4 }' | sort -u | tr '\n' ' ')"; exit 1; }
    return 0
  fi
  while IFS='	' read -r p x new; do
    info "$p $x -> $new"
    if [ "$x" != - ] && [ "$new" != "(removed)" ] && [ "$(major_of "$x")" != "$(major_of "$new")" ]; then
      majors="$majors $p"
    fi
  done <<EOF
$changes
EOF
  if [ -n "$majors" ]; then
    fail "major version change:$majors. Majors are done deliberately; restore with: git -C ${dir#"$ROOT"/} checkout -- composer.lock"
  fi
  corenew=$(lock_version "$dir/composer.lock" drupal/core)
  if [ "$corenew" != "$coreold" ]; then
    read -r state latest <<<"$(core_state "$corenew")"
    case $state in
      ok) pass "Drupal core $corenew (the latest)" ;;
      behind) warn "Drupal core $corenew; $latest is released (is composer.json holding it back?)" ;;
      *) fail "Drupal core $corenew is $state" ;;
    esac
  fi

  step "Advisories after"
  cp "$dir/composer.json" "$dir/composer.lock" "$work/after/"
  if ! after=$(audit_lock "$work/after"); then
    fail "composer audit failed (see $AUDIT_LOG)"
    after=
  fi
  after_ids=$(printf '%s\n' "$after" | awk -F '\t' 'NF { print $4 }' | sort -u)
  after=$(mute_pick open "$after")
  while IFS= read -r x; do
    [ -n "$x" ] || continue
    grep -qxF "$x" <<<"$after_ids" || fixed+=("$x")
  done <<EOF
$before_ids
EOF
  if [ ${#fixed[@]} -gt 0 ]; then
    x=$(printf '%s\n' "${fixed[@]}" | sa_list)
    out=$(printf '%s\n' "${fixed[@]}" | grep -vc '^SA-' || true)
    pass "fixes ${#fixed[@]} advisories${x:+: $x}${x:+$( [ "$out" = 0 ] || echo " and $out others")}"
  fi
  if [ -n "$after" ]; then
    remaining=$(printf '%s\n' "$after" | awk -F '\t' 'NF { print $1 " (" $4 ")" }' | sort -u | tr '\n' ' ')
    if [ "$security" = 1 ]; then fail "advisories remain: $remaining"; else warn "advisories remain: $remaining"; fi
  else
    pass "no advisories in composer.lock${muted:+ apart from the muted ones}"
  fi
  rm -rf "$work"

  if [ "$canary" = 1 ]; then
    if run_canary "$TEMPLATE_NAME" "$ROOT/$TEMPLATE_NAME" </dev/null; then
      pass "canary passed"
    else
      fail "canary failed"
    fi
  fi

  # A draft commit message: core, then the other updated packages by label
  # (Symfony, Twig, a Drupal project), then the drupal.org advisories fixed.
  [ "$corenew" = "$coreold" ] || names+=("Drupal core to $corenew")
  for p in "${pkgs[@]+"${pkgs[@]}"}"; do
    grep -q "^$p	" <<<"$changes" || continue
    x=$(package_label "$p")
    case " ${names[*]+"${names[*]}"} " in *" $x "*) ;; *) names+=("$x") ;; esac
  done
  [ ${#names[@]} -gt 0 ] || names+=("$(package_label "$(printf '%s\n' "$changes" | head -n 1 | cut -f 1)")")
  subject="Update $(join_and "${names[@]}")"
  if [ ${#fixed[@]} -gt 0 ]; then
    x=$(printf '%s\n' "${fixed[@]}" | sa_list)
    if [ -n "$x" ]; then subject="$subject for $x"; else subject="$subject for ${#fixed[@]} security advisories"; fi
  fi

  echo
  echo "Nothing is committed. Review the change (edit the message if needed), then commit:"
  echo "  git -C ${dir#"$ROOT"/} add composer.lock && git -C ${dir#"$ROOT"/} commit -m \"$subject.\""
  echo "Then push $WORK_BRANCH, open the PR into $RELEASE_BRANCH, merge, and run: scripts/boutique.sh release"
  if [ "$nfail" -gt 0 ]; then
    echo
    echo "$nfail problem(s); Composer output is in $AUDIT_LOG"
    exit 1
  fi
  rm -f "$AUDIT_LOG"
}

# ---------------------------------------------------------------------------
# pr

# Prints "STATUS CONCLUSION" of the latest check run named NAME on commit
# SHA (e.g. "in_progress " or "completed success"), or nothing if none.
check_run_state() {
  gh api "repos/$1/commits/$2/check-runs?check_name=$3&filter=latest" \
    --jq '.check_runs[0] | select(. != null) | "\(.status) \(.conclusion // "")"' 2>/dev/null || true
}

cmd_pr() {
  local which=base title='' watch=0 dir name slug check count subjects number url existing
  local i state review merge out sha
  while [ $# -gt 0 ]; do
    case $1 in
      base|template) which=$1; shift ;;
      --title) [ $# -ge 2 ] || die "--title needs a title"; title=$2; shift 2 ;;
      --title=*) title=${1#--title=}; shift ;;
      --watch) watch=1; shift ;;
      -D|--dry-run) DRY_RUN=1; shift ;;
      -*) die "unknown pr option: $1" ;;
      *) die "pr is for the base or the template (sites work on their release branch): not $1" ;;
    esac
  done
  if [ "$which" = base ]; then
    name=$BASE_NAME check=build-and-push
  else
    name=$TEMPLATE_NAME check=canary
  fi
  dir=$ROOT/$name slug=$OWNER/$name
  is_checkout "$dir" || die "no $which checkout at $dir"

  step "$name: $WORK_BRANCH into $RELEASE_BRANCH"
  fetch "$dir" || die "couldn't fetch $name"
  has_ref "$dir" "refs/heads/$WORK_BRANCH" || die "$name has no local $WORK_BRANCH"
  if ! git -C "$dir" merge-base --is-ancestor "origin/$RELEASE_BRANCH" "$WORK_BRANCH"; then
    die "$WORK_BRANCH is behind origin/$RELEASE_BRANCH: run scripts/boutique.sh sync first (or merge it yourself if they've diverged)"
  fi
  if has_ref "$dir" "origin/$WORK_BRANCH" &&
    ! git -C "$dir" merge-base --is-ancestor "origin/$WORK_BRANCH" "$WORK_BRANCH"; then
    die "origin/$WORK_BRANCH has commits $WORK_BRANCH doesn't: pull them first (pr never force-pushes)"
  fi
  count=$(git -C "$dir" rev-list --count "origin/$RELEASE_BRANCH..$WORK_BRANCH")
  [ "$count" != 0 ] || die "$WORK_BRANCH has nothing that isn't in $RELEASE_BRANCH"
  subjects=$(git -C "$dir" log --format=%s --reverse "origin/$RELEASE_BRANCH..$WORK_BRANCH")
  info "$count commit(s):"
  printf '%s\n' "$subjects" | sed 's/^/          /'
  if [ "$(current_branch "$dir")" = "$WORK_BRANCH" ] && [ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]; then
    warn "uncommitted changes in the working tree aren't part of the PR"
  fi
  if git -C "$dir" cat-file -e "$WORK_BRANCH:$FLAG_FILE" 2>/dev/null; then
    warn "$FLAG_FILE is set: the PR's canary uses template $(flag_value "$dir" "$WORK_BRANCH")"
  fi

  existing=$(gh pr list -R "$slug" --head "$WORK_BRANCH" --base "$RELEASE_BRANCH" --state open \
    --json number,url --jq '.[0] | select(. != null) | "\(.number) \(.url)"' 2>/dev/null || true)
  if [ -z "$existing" ]; then
    # A title: the commit's subject, or --title for several commits. Titles
    # end with a period.
    if [ -z "$title" ]; then
      [ "$count" = 1 ] || die "$count commits: give the PR a title with --title"
      title=$subjects
    fi
    case $title in *.) ;; *) title="$title." ;; esac
    info "title: $title"
  else
    info "PR #${existing%% *} is already open; pushing updates it"
    if [ -n "$title" ]; then
      case $title in *.) ;; *) title="$title." ;; esac
      info "new title: $title"
    fi
  fi

  if [ "$DRY_RUN" = 1 ]; then
    echo
    if [ -z "$existing" ]; then
      echo "Dry run: would push $WORK_BRANCH and open the PR. Nothing was changed."
    else
      echo "Dry run: would push $WORK_BRANCH to PR #${existing%% *}. Nothing was changed."
    fi
    return 0
  fi

  if [ "$(git -C "$dir" rev-parse "$WORK_BRANCH")" = "$(git -C "$dir" rev-parse -q --verify "origin/$WORK_BRANCH" 2>/dev/null || true)" ]; then
    pass "origin/$WORK_BRANCH is up to date"
  else
    git -C "$dir" push -q origin "refs/heads/$WORK_BRANCH:refs/heads/$WORK_BRANCH" || die "push failed"
    pass "pushed $WORK_BRANCH"
  fi
  if [ -n "$existing" ]; then
    number=${existing%% *} url=${existing#* }
    if [ -n "$title" ]; then
      if gh pr edit "$number" -R "$slug" --title "$title" >/dev/null 2>&1; then
        pass "retitled PR #$number"
      else
        warn "couldn't retitle PR #$number"
      fi
    fi
  else
    url=$(gh pr create -R "$slug" -B "$RELEASE_BRANCH" -H "$WORK_BRANCH" -t "$title" -b "" 2>&1) ||
      die "gh pr create failed: $url"
    url=$(printf '%s\n' "$url" | grep -E '^https://' | tail -n 1)
    number=${url##*/}
    pass "opened PR #$number"
  fi
  info "$url"

  if [ "$watch" = 1 ]; then
    step "Checks"
    # Follow the check on the commit just pushed, not the PR's checks: right
    # after a push those can still be the previous head's, or none at all.
    # The check run can take a moment to appear; then poll until it
    # completes (up to an hour).
    sha=$(git -C "$dir" rev-parse "$WORK_BRANCH")
    state=''
    for _ in $(seq 1 24); do
      state=$(check_run_state "$slug" "$sha" "$check")
      [ -n "$state" ] && break
      sleep 5
    done
    if [ -z "$state" ]; then
      fail "no $check check on ${sha:0:7} after 2 minutes: see $url/checks"
    else
      info "waiting for $check on ${sha:0:7}"
      for _ in $(seq 1 180); do
        case $state in completed*) break ;; esac
        sleep 20
        state=$(check_run_state "$slug" "$sha" "$check")
      done
      case $state in
        'completed success') pass "$check passed" ;;
        completed*) fail "$check ${state#completed }: see $url/checks" ;;
        *) fail "$check still ${state:-unknown} after an hour: see $url/checks" ;;
      esac
    fi
    out=$(gh pr view "$number" -R "$slug" --json mergeStateStatus,reviewDecision \
      --jq '[.mergeStateStatus, (.reviewDecision // "")] | @tsv' 2>/dev/null || true)
    IFS='	' read -r merge review <<<"$out"
    case $merge in
      CLEAN) pass "ready to merge" ;;
      BLOCKED)
        if [ "$review" = APPROVED ]; then info "blocked: see the PR"
        else info "needs an approval (maintainers and administrators can merge their own once the check passes)"; fi ;;
      *) info "merge state: ${merge:-unknown}" ;;
    esac
  fi

  echo
  if [ "$which" = base ]; then
    echo "Next: approve and merge PR #$number, then: scripts/boutique.sh release --pr $number"
  else
    echo "Next: merge PR #$number once its canary passes, then: scripts/boutique.sh sync"
  fi
  [ "$nfail" = 0 ] || exit 1
}

# ---------------------------------------------------------------------------
# rollout

# True if checkout $2 (kind $1) has commits to push: a site's release branch
# $3 ahead of origin, or the template's working branch ahead of prodNN.
unpushed_commits() {
  local kind=$1 dir=$2 branch=$3 range
  if [ "$kind" = template ]; then
    range=origin/$RELEASE_BRANCH..$WORK_BRANCH
  else
    has_ref "$dir" "origin/$branch" || return 1
    range=origin/$branch..$branch
  fi
  [ "$(git -C "$dir" rev-list --count "$range" 2>/dev/null || echo 0)" != 0 ]
}

cmd_rollout() {
  local version='' targets=() latest commit=0 push=0 watch=0 kind name dir remote branch slug
  local before rows='' watches='' change result sha number run_id line ok ncommitted=0
  RUN_CANARY=1
  while [ $# -gt 0 ]; do
    case $1 in
      --to) [ $# -ge 2 ] || die "--to needs a version"; version=$2; shift 2 ;;
      --to=*) version=${1#--to=}; shift ;;
      --commit) commit=1; shift ;;
      --push) commit=1; push=1; shift ;;
      --watch) watch=1; shift ;;
      --no-canary) RUN_CANARY=0; shift ;;
      -D|--dry-run) DRY_RUN=1; shift ;;
      -*) die "unknown rollout option: $1" ;;
      *) targets+=("$1"); shift ;;
    esac
  done
  [ "$watch" = 0 ] || [ "$push" = 1 ] || die "--watch needs --push: there's no CI to wait for until the bumps are pushed"
  select_children "${targets[@]+"${targets[@]}"}"
  fetch "$ROOT/$BASE_NAME" --tags || warn "couldn't fetch the base's tags; using what was last fetched"
  latest=$(latest_release)
  version=$(resolve_release "$version" "$latest")
  [ "$DRY_RUN" = 1 ] || need_docker

  echo "Rolling out base $version${latest:+ (latest: $latest)}"
  if [ "$RUN_CANARY" = 1 ]; then
    # The canary installs the base checkout, not the tag, so they should match.
    if [ -n "$(git -C "$ROOT/$BASE_NAME" status --porcelain -- composer.json composer.lock patches scripts/canary.sh 2>/dev/null)" ] ||
      ! git -C "$ROOT/$BASE_NAME" diff --quiet "$version" HEAD -- composer.json composer.lock patches scripts/canary.sh 2>/dev/null; then
      warn "the canary tests the base checkout ($(describe_base)), which differs from $version"
    fi
  else
    if [ "$push" = 1 ]; then warn "--no-canary: nothing is tested before pushing"
    elif [ "$commit" = 1 ]; then warn "--no-canary: nothing is tested before committing"; fi
  fi
  BUMP_LOG=$(mktemp "${TMPDIR:-/tmp}/boutique-bump.XXXXXX")

  while IFS='	' read -r kind name dir remote branch <&3; do
    before=$nfail
    slug=$(github_slug "$remote")
    # A site pushes its release branch, so it mustn't be behind origin.
    if [ "$push" = 1 ] && [ "$kind" = site ] && is_checkout "$dir"; then
      fetch "$dir" || warn "$name: fetch failed; using what was last fetched"
      if has_ref "$dir" "origin/$branch" && ! git -C "$dir" merge-base --is-ancestor "origin/$branch" HEAD; then
        step "$name"
        fail "$branch is behind origin/$branch: run scripts/boutique.sh sync first"
        rows="$rows$name	-	not bumped
"
        continue
      fi
    fi
    bump_repo "$kind" "$dir" "$name" "$branch" "$version" </dev/null
    if [ "$nfail" -gt "$before" ]; then
      rows="$rows$name	-	FAILED (see above)
"
      continue
    fi
    change=
    [ "$BUMP_BASE" = 0 ] || change=$version
    [ -z "$BUMP_DB" ] || change="${change:+$change, }MariaDB $BUMP_DB"
    if [ -z "$change" ]; then
      # Already on the release; with --push, still push commits a previous
      # run (or you) made and didn't push.
      if [ "$push" = 1 ] && unpushed_commits "$kind" "$dir" "$branch"; then
        change="(unpushed commits)"
        info "on $version with unpushed commits"
      else
        rows="$rows$name	-	already on $version
"
        continue
      fi
    fi
    if [ "$DRY_RUN" = 1 ]; then
      result=bump
      [ "$commit" = 0 ] || result="$result, commit"
      if [ "$push" = 1 ]; then
        if [ "$kind" = template ]; then result="$result, push and PR"; else result="$result, push"; fi
      fi
      rows="$rows$name	$change	would $result
"
      continue
    fi
    if [ "$commit" = 0 ]; then
      rows="$rows$name	$change	bumped, not committed
"
      continue
    fi
    [ "$change" != "(unpushed commits)" ] || BUMP_BASE=0 BUMP_DB=

    # One commit per change, as bump prints them.
    ok=1
    if [ "$BUMP_BASE" = 1 ]; then
      git -C "$dir" add composer.lock lagoon &&
        git -C "$dir" commit -q -m "Update the base image to $version." || ok=0
    fi
    if [ "$ok" = 1 ] && [ -n "$BUMP_DB" ]; then
      git -C "$dir" add docker-compose.yml &&
        git -C "$dir" commit -q -m "Update MariaDB to $BUMP_DB." || ok=0
    fi
    if [ "$ok" = 0 ]; then
      fail "git commit failed"
      rows="$rows$name	$change	FAILED to commit
"
      continue
    fi
    if [ "$change" != "(unpushed commits)" ]; then pass "committed"; ncommitted=$((ncommitted + 1)); fi
    if [ "$push" = 0 ]; then
      rows="$rows$name	$change	committed, not pushed
"
      continue
    fi

    if [ "$kind" = template ]; then
      # The template goes through a pull request.
      if BOUTIQUE_ROOT=$ROOT "$0" pr template </dev/null; then
        number=$(gh pr list -R "$slug" --head "$WORK_BRANCH" --base "$RELEASE_BRANCH" --state open \
          --json number --jq '.[0].number // empty' 2>/dev/null || true)
        rows="$rows$name	$change	PR #${number:-?}
"
        [ -z "$number" ] || watches="${watches}pr	$name	$slug	$number
"
      else
        fail "pr failed"
        rows="$rows$name	$change	committed; PR FAILED
"
      fi
    else
      if git -C "$dir" push -q origin "refs/heads/$branch:refs/heads/$branch"; then
        pass "pushed $branch"
        sha=$(git -C "$dir" rev-parse HEAD)
        if [ -n "$slug" ]; then
          rows="$rows$name	$change	pushed
"
          watches="${watches}run	$name	$slug	$sha
"
        else
          # Internal GitLab: no CI; the local canary was the test.
          rows="$rows$name	$change	pushed (no CI; local canary only)
"
        fi
      else
        fail "git push failed"
        rows="$rows$name	$change	committed; push FAILED
"
      fi
    fi
  done 3<<EOF
$CHILDREN
EOF

  # Each pushed repository's CI: the template's PR check, a site's push run.
  if [ "$watch" = 1 ] && [ -n "$watches" ]; then
    step "CI"
    while IFS='	' read -r kind name slug line <&3; do
      [ -n "$name" ] || continue
      if [ "$kind" = pr ]; then
        run_id=
        for _ in $(seq 1 24); do
          run_id=$(gh pr checks "$line" -R "$slug" --json name --jq '.[] | select(.name == "canary") | .name' 2>/dev/null || true)
          [ -n "$run_id" ] && break
          sleep 5
        done
        if [ -z "$run_id" ]; then
          fail "$name: no canary check on PR #$line after 2 minutes"
        elif gh pr checks "$line" -R "$slug" --watch --fail-fast -i 20 >/dev/null 2>&1; then
          pass "$name: PR #$line canary passed: merge it"
        else
          fail "$name: PR #$line canary failed: https://github.com/$slug/pull/$line/checks"
        fi
      else
        run_id=
        for _ in $(seq 1 24); do
          run_id=$(gh run list -R "$slug" -w canary.yml -c "$line" -e push -L 1 --json databaseId \
            --jq '.[0].databaseId // empty' 2>/dev/null || true)
          [ -n "$run_id" ] && break
          sleep 5
        done
        if [ -z "$run_id" ]; then
          fail "$name: no canary run for ${line:0:7} after 2 minutes"
        elif gh run watch "$run_id" -R "$slug" --exit-status --compact -i 20 >/dev/null 2>&1; then
          pass "$name: canary passed"
        else
          fail "$name: canary failed: https://github.com/$slug/actions/runs/$run_id"
        fi
      fi
    done 3<<EOF
$watches
EOF
  fi

  echo
  printf '%-30s %-26s %s\n' REPOSITORY CHANGE RESULT
  printf '%s' "$rows" | while IFS='	' read -r name change result; do
    printf '%-30s %-26s %s\n' "$name" "$change" "$result"
  done
  echo
  if [ "$DRY_RUN" = 1 ]; then
    rm -f "$BUMP_LOG"
    echo "Dry run: nothing was changed."
    [ "$nfail" = 0 ] || exit 1
    return 0
  fi
  if [ "$commit" = 0 ] && [ -n "$BUMPED" ]; then
    echo "Nothing is committed. Review the changes, then commit each bump:$BUMPED"
    echo "(or run rollout again with --push to commit and push them)"
  elif [ "$push" = 0 ] && [ "$ncommitted" -gt 0 ]; then
    echo "Committed, not pushed. Run rollout --push to push them (and open the template's PR)."
  fi
  if [ "$nfail" -gt 0 ]; then
    echo
    if [ -s "$BUMP_LOG" ]; then echo "$nfail problem(s); Composer output is in $BUMP_LOG"; else rm -f "$BUMP_LOG"; echo "$nfail problem(s)"; fi
    exit 1
  fi
  rm -f "$BUMP_LOG"
}

# ---------------------------------------------------------------------------
# security

# Runs another boutique command in this workspace.
boutique() { BOUTIQUE_ROOT=$ROOT "$0" "$@"; }

# y/N question $1 on the terminal; true for yes.
confirm() {
  local answer
  [ -t 0 ] || die "no terminal to ask on: run security in a terminal"
  printf '\n%s [y/N] ' "$1"
  read -r answer
  case $answer in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

# The release a child's committed lock uses: origin/prodNN for the template,
# origin/<release branch> for a site.
committed_base() {
  local kind=$1 dir=$2 branch=$3 ref
  if [ "$kind" = template ]; then ref=origin/$RELEASE_BRANCH; else ref=origin/$branch; fi
  git -C "$dir" show "$ref:composer.lock" 2>/dev/null | awk -v pkg="\"$BASE_PACKAGE\"" '
    $1 == "\"name\":" && $2 == pkg "," { found = 1; next }
    found && $1 == "\"version\":" { gsub(/[",]/, "", $2); print $2; exit }'
}

# The open PR (number) from the working branch into prodNN in repo $1.
open_pr() {
  gh pr list -R "$1" --head "$WORK_BRANCH" --base "$RELEASE_BRANCH" --state open \
    --json number --jq '.[0].number // empty' 2>/dev/null || true
}

# The manual LAMP deploy (the internal deployment wiki is the source of truth,
# with the servers and accounts), for sites $@.
lamp_steps() {
  echo
  echo "Deploy each site where it's hosted. On the YG LAMP servers, as the deploy"
  echo "account, UAT first, then PROD (see the internal deployment wiki):"
  echo "   1. drush config:status        must show no differences"
  echo "   2. take a database snapshot"
  echo "   3. git pull --ff-only"
  echo "   4. composer install --no-dev --optimize-autoloader"
  echo "   5. drush cache:rebuild"
  echo "   6. drush updatedb"
  echo "   7. drush config:import"
  echo "   8. the config split            UAT only"
  echo "   9. the theme build"
  echo "  10. drush cache:rebuild"
  echo "  11. smoke test"
  echo "  The second PROD server runs steps 3, 4 and 9 only."
  echo "Sites: $*"
}

cmd_security() {
  local base=$ROOT/$BASE_NAME bslug=$OWNER/$BASE_NAME tslug=$OWNER/$TEMPLATE_NAME
  local latest head ahead pr tpr subject log kind name dir remote branch v behind=() sites=() n
  while [ $# -gt 0 ]; do
    case $1 in
      -D|--dry-run) DRY_RUN=1; shift ;;
      *) die "unknown security option: $1" ;;
    esac
  done
  is_checkout "$base" || die "no base checkout at $base"
  [ "$DRY_RUN" = 1 ] || need_docker

  step "Where things are"
  if [ "$DRY_RUN" = 1 ]; then
    for dir in "$base" "$ROOT/$TEMPLATE_NAME"; do fetch "$dir" --tags || true; done
  else
    # Fast-forward the local branches past any merges first.
    boutique sync >/dev/null 2>&1 || warn "sync reported a problem; run scripts/boutique.sh sync to see it"
  fi
  latest=$(latest_release)
  head=$(git -C "$base" rev-parse -q --verify "origin/$RELEASE_BRANCH^{commit}") || die "the base has no origin/$RELEASE_BRANCH"
  ahead=$(git -C "$base" rev-list --count "origin/$RELEASE_BRANCH..$WORK_BRANCH" 2>/dev/null || echo 0)
  pr=$(open_pr "$bslug")
  info "base: latest release ${latest:-none}; $RELEASE_BRANCH at ${head:0:7}${pr:+; PR #$pr open}"

  # 1. A base PR in flight: wait for its check, then it's yours to merge.
  if [ -n "$pr" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      echo; echo "Next: scripts/boutique.sh security waits for base PR #$pr's build-and-push, then stops for you to merge it."; return 0
    fi
    boutique pr --watch || true
    echo
    echo "STOP: approve and merge https://github.com/$bslug/pull/$pr, then run scripts/boutique.sh security again."
    return 0
  fi

  # 2. Unmerged work on the base's working branch: open its PR.
  if [ "$ahead" != 0 ]; then
    info "$WORK_BRANCH has $ahead commit(s) not in $RELEASE_BRANCH:"
    git -C "$base" log --oneline --no-decorate "origin/$RELEASE_BRANCH..$WORK_BRANCH" | sed 's/^/          /'
    if [ "$DRY_RUN" = 1 ]; then
      echo; echo "Next: scripts/boutique.sh security pushes $WORK_BRANCH, opens its PR and waits for build-and-push, then stops for you to merge it."; return 0
    fi
    boutique pr --watch || die "pr failed; fix that, then run security again"
    echo
    echo "STOP: approve and merge the base PR, then run scripts/boutique.sh security again."
    return 0
  fi

  # 3. A merged change to what the images contain, not yet released.
  if [ -n "$latest" ] && ! git -C "$base" diff --quiet "$latest" "$head" -- composer.json composer.lock patches \
    Dockerfile.cli Dockerfile.php Dockerfile.nginx docker-compose.yml; then
    info "$RELEASE_BRANCH has changes to the images since $latest"
    if [ "$DRY_RUN" = 1 ]; then
      echo; echo "Next: scripts/boutique.sh security releases it (it asks before tagging)."; return 0
    fi
    boutique release || die "release stopped; run security again when it's sorted"
    latest=$(latest_release)
  fi

  # 4. Advisories in the released base: fix them on the working branch.
  {
    log=$(mktemp "${TMPDIR:-/tmp}/boutique-security.XXXXXX")
    n=0
    boutique audit --no-fetch base >"$log" 2>&1 || n=$?
    if [ "$n" -gt 1 ]; then
      cat "$log"; rm -f "$log"
      die "the audit couldn't run"
    fi
    if [ "$n" = 1 ]; then
      sed -n '/^REPOSITORY/,$p' "$log" | sed '/^$/q'
      sed -n '/^Advisories:/,/^$/p' "$log"
      rm -f "$log"
      if [ "$DRY_RUN" = 1 ]; then
        echo; echo "Next: scripts/boutique.sh security updates them with the canary, asks before committing, and opens the base PR."; return 0
      fi
      log=$(mktemp "${TMPDIR:-/tmp}/boutique-security.XXXXXX")
      if ! boutique update --security | tee "$log"; then
        rm -f "$log"
        die "update --security didn't finish cleanly; see above"
      fi
      subject=$(sed -n 's/.* commit -m "\(.*\)"$/\1/p' "$log" | tail -n 1)
      rm -f "$log"
      [ -n "$subject" ] || die "update changed nothing to commit"
      if ! confirm "Commit the base's composer.lock as \"$subject\"?"; then
        echo "Nothing was committed. Commit it yourself (or discard it), then run security again."
        return 1
      fi
      if ! git -C "$base" add composer.lock || ! git -C "$base" commit -q -m "$subject"; then
        die "git commit failed"
      fi
      pass "committed: $subject"
      boutique pr --watch || die "pr failed; fix that, then run security again"
      echo
      echo "STOP: approve and merge the base PR, then run scripts/boutique.sh security again."
      return 0
    fi
    rm -f "$log"
    pass "base $latest: no advisories, Drupal core secure"
  }

  # 5. Children not yet on the release (the template's PR may be in flight).
  tpr=$(open_pr "$tslug")
  while IFS='	' read -r kind name dir remote branch <&3; do
    [ "$kind" = base ] && continue
    is_checkout "$dir" || { warn "$name: not checked out"; continue; }
    [ "$kind" = site ] && sites+=("$name")
    v=$(committed_base "$kind" "$dir" "$branch")
    if [ "$v" = "$latest" ]; then
      pass "$name: on $latest"
    elif [ -n "$v" ] && version_lt "$latest" "$v"; then
      warn "$name: on $v, newer than the base's latest release $latest"
    elif [ "$kind" = template ] && [ -n "$tpr" ]; then
      info "$name: PR #$tpr open (on ${v:-?} until it's merged)"
    else
      info "$name: on ${v:-?}"
      behind+=("$name")
    fi
  done 3<<EOF
$REPOS
EOF

  if [ ${#behind[@]} -gt 0 ]; then
    if [ "$DRY_RUN" = 1 ]; then
      echo; echo "Next: scripts/boutique.sh security rolls $latest out to $(join_and "${behind[@]}") (it asks first)."; return 0
    fi
    if ! confirm "Bump, test, commit and push $(join_and "${behind[@]}") to $latest?"; then
      echo "Nothing was rolled out."
      return 1
    fi
    boutique rollout --push --watch "${behind[@]}" || warn "rollout reported problems; see above"
    tpr=$(open_pr "$tslug")
  fi
  if [ -n "$tpr" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      echo; echo "Next: you merge the template's PR #$tpr once its canary passes, then run scripts/boutique.sh security again."; return 0
    fi
    echo
    echo "STOP: merge https://github.com/$tslug/pull/$tpr once its canary passes, then run scripts/boutique.sh security again."
    return 0
  fi

  # 6. Everything on the release: the final check, and what's left by hand.
  if [ "$DRY_RUN" = 1 ]; then
    echo; echo "Next: nothing: everything is on $latest. (Run without -D for the final audit.)"; return 0
  fi
  echo
  boutique audit --no-fetch || { echo; echo "The final audit found problems; see above."; return 1; }
  echo
  echo "Done: the base, the template and every site are on $latest."
  [ ${#sites[@]} -eq 0 ] || lamp_steps "${sites[@]}"
}

# ---------------------------------------------------------------------------
# flag: the template branch the base canary tests ($FLAG_FILE), for a base
# change that needs template work that isn't merged yet.

# Whether template branch $1 on GitHub is already in its release branch.
template_merged() {
  git -C "$ROOT/$TEMPLATE_NAME" merge-base --is-ancestor "origin/$1" "origin/$RELEASE_BRANCH"
}

cmd_flag() {
  local action=show ref='' dir=$ROOT/$BASE_NAME tdir=$ROOT/$TEMPLATE_NAME
  local rel cur work origin changed
  while [ $# -gt 0 ]; do
    case $1 in
      show|set|clear) action=$1; shift ;;
      -D|--dry-run) DRY_RUN=1; shift ;;
      -*) die "unknown flag option: $1" ;;
      *)
        if [ "$action" != set ] || [ -n "$ref" ]; then die "usage: flag [show | set [BRANCH] | clear] [-D]"; fi
        ref=$1; shift ;;
    esac
  done
  is_checkout "$dir" || die "no base checkout at $dir"
  is_checkout "$tdir" || die "no template checkout at $tdir"
  rel=${dir#"$ROOT"/}
  fetch "$dir" || die "couldn't fetch $BASE_NAME"
  fetch "$tdir" || die "couldn't fetch $TEMPLATE_NAME"
  cur=$(current_branch "$dir")
  work=$(flag_value "$dir" '')
  origin=$(flag_value "$dir" "origin/$RELEASE_BRANCH")
  changed=$(git -C "$dir" status --porcelain -- "$FLAG_FILE")

  step "Canary template branch ($FLAG_FILE)"
  if [ -n "$origin" ]; then
    info "origin/$RELEASE_BRANCH: template $origin (every base build tests it)"
  else
    info "origin/$RELEASE_BRANCH: not set (base builds test template $RELEASE_BRANCH)"
  fi
  if [ "$work" != "$origin" ] || [ -n "$changed" ]; then
    info "working tree ($cur): ${work:-not set}${changed:+ (uncommitted)}"
  fi

  case $action in
    show)
      [ -n "$origin" ] || return 0
      if ! has_ref "$tdir" "origin/$origin"; then
        warn "template $origin isn't on GitHub: base builds fail at the canary"
      elif template_merged "$origin"; then
        warn "template $origin is merged into $RELEASE_BRANCH: clear the flag (scripts/boutique.sh flag clear) in the next base PR"
      else
        info "template $origin isn't merged into $RELEASE_BRANCH yet: keep the flag until it is"
      fi
      ;;

    set)
      ref=${ref:-$WORK_BRANCH}
      [ "$ref" != "$RELEASE_BRANCH" ] || die "$RELEASE_BRANCH is what the canary tests anyway: use flag clear"
      [ "$cur" = "$WORK_BRANCH" ] || die "the base is on $cur: switch to $WORK_BRANCH first"
      has_ref "$tdir" "origin/$ref" ||
        die "template $ref isn't on GitHub: push it first, without a PR (git -C ${tdir#"$ROOT"/} push origin $ref)"
      if has_ref "$tdir" "refs/heads/$ref" &&
        [ "$(git -C "$tdir" rev-list --count "origin/$ref..$ref")" != 0 ]; then
        warn "the template's local $ref has commits that aren't on GitHub; the canary tests GitHub's"
      fi
      if template_merged "$ref"; then
        warn "template $ref has nothing that isn't in $RELEASE_BRANCH: push the template change first"
      fi
      if [ "$work" = "$ref" ]; then
        pass "already set to $ref"
      elif [ "$DRY_RUN" = 1 ]; then
        echo; echo "Dry run: would set $FLAG_FILE to $ref. Nothing was changed."; return 0
      else
        mkdir -p "$dir/.github"
        printf '%s\n' \
          "# The template branch the base canary tests while a base change needs" \
          "# template work that isn't merged yet. Remove this file in the next base" \
          "# pull request once the template change is merged (scripts/boutique.sh flag clear)." \
          "$ref" >"$dir/$FLAG_FILE"
        pass "set to $ref"
      fi
      [ -n "$(git -C "$dir" status --porcelain -- "$FLAG_FILE")" ] || return 0
      echo
      echo "Nothing is committed. Commit it with the base change, in the same PR:"
      echo "  git -C $rel add $FLAG_FILE && git -C $rel commit -m \"Test the canary against template $ref.\""
      echo "The PR, merge and tag builds then test template $ref (CI warns while the file is there)."
      ;;

    clear)
      [ "$cur" = "$WORK_BRANCH" ] || die "the base is on $cur: switch to $WORK_BRANCH first"
      if [ -f "$dir/$FLAG_FILE" ]; then
        if [ -n "$work" ] && has_ref "$tdir" "origin/$work" && ! template_merged "$work"; then
          warn "template $work isn't merged into $RELEASE_BRANCH yet: base builds may fail at the canary until it is"
        fi
        if [ "$DRY_RUN" = 1 ]; then
          echo; echo "Dry run: would remove $FLAG_FILE. Nothing was changed."; return 0
        fi
        rm "$dir/$FLAG_FILE"
        pass "removed"
      else
        pass "not set in the working tree"
      fi
      [ -n "$(git -C "$dir" status --porcelain -- "$FLAG_FILE")" ] || return 0
      echo
      echo "Nothing is committed. Commit it (no release is needed for this alone), then open the PR:"
      echo "  git -C $rel add $FLAG_FILE && git -C $rel commit -m \"Test the canary against template $RELEASE_BRANCH again.\""
      echo "  scripts/boutique.sh pr --watch"
      ;;
  esac
}

# ---------------------------------------------------------------------------

command=${1:-help}
[ $# -gt 0 ] && shift
case $command in
  help|-h|--help) usage; exit 0 ;;
  doctor|status|sync|canary|bump|release|audit|update|pr|rollout|security|flag) ;;
  *) usage >&2; exit 2 ;;
esac

find_workspace
find_release_branch
load_repos
"cmd_$command" "$@"
