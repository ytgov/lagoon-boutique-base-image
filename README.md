# lagoon-boutique-base-image

The shared Drupal codebase and Docker images for Government of Yukon "boutique"
sites: special-purpose Drupal sites run by eServices. It follows Lagoon's
[base image](https://docs.lagoon.sh/concepts-advanced/base-images/)
technique. Sites build on a tested release of the base instead of each
maintaining its own core, standard modules and images.

© 2026 Government of Yukon / Gouvernement du Yukon

**Contact:** Highways and Public Works, Information and Communications Technology,
eServices for Citizens [eservices@yukon.ca](mailto:eservices@yukon.ca)

## Contents

- [Overview](#overview)
  - [When to use it](#when-to-use-it)
  - [How it's structured](#how-its-structured)
- [Requirements](#requirements)
- [Using the base image](#using-the-base-image)
  - [Sites created from the boutique template](#sites-created-from-the-boutique-template)
  - [Other Drupal sites](#other-drupal-sites)
  - [Keeping a site up to date](#keeping-a-site-up-to-date)
- [Maintaining the base image](#maintaining-the-base-image)
  - [Maintenance commands](#maintenance-commands)
  - [Branches, versions and releases](#branches-versions-and-releases)
  - [Urgent security fixes](#urgent-security-fixes)
  - [Muting an advisory](#muting-an-advisory)
  - [Updating core or modules within a major version](#updating-core-or-modules-within-a-major-version)
  - [Adding or removing a standard module](#adding-or-removing-a-standard-module)
  - [Adding or changing a patch](#adding-or-changing-a-patch)
  - [Updating PHP, the Lagoon images or MariaDB](#updating-php-the-lagoon-images-or-mariadb)
  - [Upgrading to a new major Drupal version](#upgrading-to-a-new-major-drupal-version)
- [Testing with the canary](#testing-with-the-canary)
- [Script reference](#script-reference)
  - [boutique.sh](#boutiquesh)
  - [canary.sh](#canarysh)
- [GitHub repository settings](#github-repository-settings)
- [Security measures](#security-measures)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)
  - [Roles](#roles)
- [Security](#security)
- [License](#license)
- [TODO](#todo)

## Overview

### When to use it

Use the base for any Government of Yukon Drupal site that should follow the
boutique standards: the same Drupal core, Drush, standard contrib modules and
patches, PHP version and Lagoon images as every other boutique site, updated
together.

Don't use it for a site that needs a different Drupal major version than the
current base line, or one that can't use the standard modules. Each site may
require other modules as needed.

### How it's structured

The repository is two things at once:

- **A Composer package**, `ytgov/lagoon-boutique-base-image`. Its
  `composer.json` requires Drupal core (`drupal/core-recommended`), Drush,
  the standard contrib modules and YG's own standard modules (published on
  Packagist: `ytgov/yg-drupal-feedback` and `ytgov/myyukon-drupal-login`), and lists the standard
  patches under `extra.patches`. A site requires this one package instead of core and the
  modules.
- **Three Docker images**, built from `Dockerfile.cli`, `Dockerfile.php` and
  `Dockerfile.nginx` on top of Lagoon's images and published to GitHub
  Container Registry:
  - `ghcr.io/ytgov/lagoon-boutique-base-image-cli`: the codebase with
    Composer and Drush.
  - `ghcr.io/ytgov/lagoon-boutique-base-image-fpm`: PHP-FPM.
  - `ghcr.io/ytgov/lagoon-boutique-base-image-nginx`: Nginx.

A site's own images start `FROM` these and add the site's code. On servers that
don't use the images, `composer install` brings in the same codebase.

**Branches and versions:**

| Branch | Drupal | Release tags | Image tags |
|---|---|---|---|
| `prod11` (default) | 11 | `v11.Y.Z` | `:11.Y.Z`, `:11.Y`, and `:11.x` / `:prod11` for the branch head |

Every build is also tagged `:sha-<commit>`. Sites use release tags
(`^11.0` in Composer, an exact tag such as `:11.3.0` in their Dockerfiles), not
the branch.

The older Drupal 10 lines (`prod`, `prod10`, image tags `:latest` and `:10.x`)
are kept only for sites not yet on Drupal 11 and will be decommissioned.

**Other files:**

- `scripts/canary.sh`: the canary test (see [Testing with the canary](#testing-with-the-canary)
  and [canary.sh](#canarysh)).
- `scripts/boutique.sh` and `scripts/boutique-sites.conf.example`: maintenance commands
  (see [Maintenance commands](#maintenance-commands)).
- `patches/`: patches the base keeps itself (see [patches/README.md](patches/README.md)).
- `.github/workflows/docker-build.yml`: builds, tests and publishes the images.
- `.github/workflows/security-audit.yml`: checks the base's and the template's
  `composer.lock` for security advisories once a day, and opens an issue.
- `.github/workflows/shellcheck.yml`: lints `scripts/*.sh` when they change.
- `.github/dependabot.yml`: weekly update pull requests.
- `.github/security-mutes`: advisories we've decided not to fix for now, each
  until a date (see [Muting an advisory](#muting-an-advisory)).
- `.ddev/`: a DDEV project for working on the base.

## Requirements

- [DDEV](https://ddev.com/) for local work. Run Composer and Drush through it
  (`ddev composer …`, `ddev drush …`).
- [GitHub CLI](https://cli.github.com/) (`gh`) for pull requests and releases.
- Access to GitHub: Composer reads the base from GitHub. If Composer reports
  "Could not authenticate", see [Troubleshooting](#troubleshooting).

The images are built for `linux/amd64`.

> **Apple Silicon:** DDEV works as-is. To build a site's images locally, pass
> `--platform linux/amd64` to `docker build`.

## Using the base image

### Sites created from the boutique template

[lagoon-boutique-template](https://github.com/ytgov/lagoon-boutique-template)
is already set up to use the base. Create the site from it on GitHub ("Use this
template") and follow the template's README. The template provides:

- `composer.json` requiring `ytgov/lagoon-boutique-base-image: ^11.0`, with
  `extra.enable-patching` and `composer-exit-on-patch-failure` set so the base's
  patches apply.
- `lagoon/*.dockerfile` built `FROM` the base images at the same release as
  `composer.lock`.
- Configuration that enables every base module, and the standard settings
  (search, login, breadcrumbs, translation).
- GitHub workflows: a canary run on every push and pull request, and
  Dependabot pull requests for new base releases.

"Use this template" copies files only. Apply the template repository's GitHub
settings (branch rules, security settings) to the new repository by hand.

Deployment steps belong to the site, because they depend on its Lagoon
configuration, settings and environment variables. Document them in the site's
repository.

### Other Drupal sites

To move an existing Drupal 11 site onto the base:

1. In `composer.json`:
   - add the base's repository:
     `{"type": "vcs", "url": "https://github.com/ytgov/lagoon-boutique-base-image.git"}`
   - require `ytgov/lagoon-boutique-base-image: ^11.0`, and remove requirements
     the base already provides (core, Drush, standard modules);
   - set `extra.enable-patching: true` and
     `extra.composer-exit-on-patch-failure: true`;
   - set `minimum-stability: dev` with `prefer-stable: true`.
2. `ddev composer update -W`, then `ddev drush updb` and `ddev drush cex`.
3. Enable the base's modules (they're listed in its `composer.json`), and
   review the template's configuration for the standards to adopt.
4. To build images, start them `FROM` the base images at the release in
   `composer.lock`; copy the template's `lagoon/*.dockerfile` as a starting
   point.
5. Copy the template's `.github/workflows/canary.yml` and
   `.github/dependabot.yml` to get the same checks and update pull requests.

Compare the site with the template (`settings.php`, `all.services.yml`, the
OpenID Connect settings) to pick up the remaining standards.

### Keeping a site up to date

When the base is released, Dependabot opens a pull request on each site that
updates `composer.lock` and the image tags in `lagoon/*.dockerfile` together.
Check the canary result, then merge.

- On those pull requests, use "Update branch" in GitHub, not
  `@dependabot rebase`; Dependabot ignores rebase requests on grouped updates.
- After deploying, run `drush updb`, `drush cim` and `drush cr` as usual. Some
  releases also need `drush locale:check && drush locale:update` (translations)
  or a search reindex.
- A site's canary uses the `scripts/canary.sh` of the release it's on, so new
  checks reach a site with its next base update.

To update by hand: `ddev composer update ytgov/lagoon-boutique-base-image -W`,
then set the same release in `lagoon/*.dockerfile`, and the MariaDB image in
`docker-compose.yml` to the release's. The site canary fails if the lock and
the Dockerfiles disagree. `scripts/boutique.sh bump` does all of it, and checks
the local site (see [Maintenance commands](#maintenance-commands)).

## Maintaining the base image

### Maintenance commands

`scripts/boutique.sh` works across the base, the template and the sites built
from them. It runs on Linux, macOS and WSL with bash 3.2 or later, git and the
GitHub CLI. GitHub access comes from your `gh` sign-in (`gh auth login`, and
`gh auth setup-git` for HTTPS remotes); the script stores no credentials, and
git fails rather than prompting.

| Command | What it does |
|---|---|
| `boutique.sh doctor` | Checks the tools (git, `gh` and its sign-in, Docker, DDEV), the platform, the workspace, and each checkout: location, remote, branch, uncommitted changes, DDEV project and your GitHub role. Read-only. |
| `boutique.sh status` | One line per repository: current branch against GitHub, uncommitted changes, the base release it's locked to (flagged when a newer one exists or the Dockerfiles disagree), open pull requests and the latest CI run on its release branch. Notes unreleased base commits and a set `.github/canary-template-ref`. Fetches first; changes nothing else. |
| `boutique.sh sync` | Fetches, then fast-forwards local branches that are behind: `prodNN` and `eservices/prepare-prodNN` in the base and the template (the working branch to its GitHub copy, then to `prodNN`), and each site's release branch. It never pushes, merges, rebases or switches branches, and leaves diverged branches alone. |
| `boutique.sh canary [REPO...]` | Runs this checkout's canary (`scripts/canary.sh` in DDEV) on the working tree of the template, a site, or `all` (the default), uncommitted changes included, and lists which passed. A site's own CI tests the release in its `composer.lock` instead. |
| `boutique.sh bump [REPO...]` | Moves the template or sites (`all` by default) to a base release (the latest by default): `composer.lock` and the `lagoon/*.dockerfile` tags, then `updb`, `cr` and `cst` in the local DDEV site. It needs the template on its working branch and each site on its release branch, with no uncommitted changes to `composer.*` or `lagoon/`, and the release's images published. It also sets the MariaDB image in `docker-compose.yml` to the release's, unless the repository uses another MariaDB image or a newer tag. It never downgrades or commits, and prints the commit commands (one for the base, one for MariaDB). It can run the canary after each bump. |
| `boutique.sh release` | Tags the head of `prodNN` on GitHub as the next base release (the next patch by default), after checking that it isn't released yet, that it's the merge of the pull request you expect (`--pr`), and that its build passed. It lists the commits since the last release and asks before tagging, then waits for the tag build, checks the three published images and runs `sync`. It never tags a local branch. Maintainers and administrators only (see [Roles](#roles)). |
| `boutique.sh audit [REPO...]` | Checks the `composer.lock` committed on each repository's release branch (`all` by default, the base included) against published security advisories (Composer's audit in Docker, which includes drupal.org's), and its Drupal core against drupal.org's release history (insecure or unsupported). One table, then one line per vulnerable package with the repositories that have it; `--details` lists every advisory. Exits 1 when anything is found, apart from [muted advisories](#muting-an-advisory). Changes nothing. The same check runs on the base and the template once a day (see [Security measures](#security-measures)). |
| `boutique.sh update [core] [PACKAGE...]` | Updates the base's `composer.lock` on its working branch (fast-forwarded to `prodNN` first): Drupal core and/or named packages, with their dependencies, in the base's DDEV project. It lists what moved, refuses major versions, audits the new lock (what it fixes and what remains), runs the canary on the template's working tree, and prints the commit command with a draft message such as "Update Drupal core to 11.4.14, Symfony and Twig for SA-CORE-2026-017, 018 and 019." With `--security` it also updates every package with an advisory (and core if it's insecure), muted ones aside, and fails if any unmuted advisory remains. It never commits. |
| `boutique.sh pr [base\|template]` | Pushes the working branch of the base (the default) or the template and opens its pull request into `prodNN`, titled from the commit (or `--title` for several), or pushes to the one already open (`--title` then retitles it). The branch must contain `prodNN` (run `sync` first); it never force-pushes. With `--watch` it waits for the required check (`build-and-push` or `canary`) and says whether the pull request is ready to merge. |
| `boutique.sh rollout [REPO...]` | Moves the template and every site (or the named ones) to a base release in one go: `bump` with the canary for each, then with `--commit` one commit per change (the base image, MariaDB), and with `--push` each site's release branch pushed and the template's pull request opened (as `pr` does). `--watch` then waits for each repository's CI. It prints one line per repository and is safe to rerun: a repository already on the release with unpushed commits gets pushed. Sites on internal GitLab have no CI, so the local canary is their test. |
| `boutique.sh security` | The fast path for a security fix (see [Urgent security fixes](#urgent-security-fixes)): rerun it until it says done. Each run works out where things are and does the next steps, asking before it commits, tags or rolls out, and stopping for you to merge the base pull request and then the template's. |
| `boutique.sh flag [show\|set [BRANCH]\|clear]` | Sets or clears `.github/canary-template-ref`, the template branch the base canary tests while a base change needs template work that isn't merged yet (see [Adding or removing a standard module](#adding-or-removing-a-standard-module)). `show` (the default) says whether it's set on `prodNN` and whether that template branch is merged yet, so the file can go. `set` writes it in the base working tree (default: the template's `eservices/prepare-prodNN`, which must be on GitHub); `clear` removes it. It prints the commit command and never commits. |

Each command's options are in [boutique.sh](#boutiquesh) under
[Script reference](#script-reference).

**Workspace.** The commands work on a directory laid out like this:

```text
<workspace>/
  lagoon-boutique-base-image/
  lagoon-boutique-template/
  boutique-sites.conf          # copied from scripts/boutique-sites.conf.example
  sites/<name>/                # one checkout per site
```

The workspace is found from `$BOUTIQUE_ROOT`, else the current directory or
one of its parents (wherever `boutique-sites.conf` is), else the parent of the
base checkout running the script. `boutique-sites.conf` lists the sites in
git-config format; [scripts/boutique-sites.conf.example](scripts/boutique-sites.conf.example)
describes the keys. Keep it out of every repository, since it may hold
internal GitLab URLs.

**Running it.** It works from any directory, and always on the whole
workspace. An alias in your shell profile saves typing the path:

```bash
alias boutique="$HOME/src/<workspace>/lagoon-boutique-base-image/scripts/boutique.sh"
boutique status
```

Run the copy in the workspace's base checkout. Sites also have one in
`vendor/ytgov/lagoon-boutique-base-image/scripts/`, but only at the release
they're locked to, which may be older.

**Release line.** `prodNN` is the base repository's default branch on GitHub,
unless `boutique-sites.conf` sets `boutique.branch`. The working branch is
`eservices/prepare-prodNN`.

### Branches, versions and releases

Work happens on a working branch, `eservices/prepare-prodNN`, merged into
`prodNN` by pull request:

1. Bring the working branch up to date: `git merge --ff-only origin/prod11`.
2. Make the change, run the canary locally, push, and open a pull request into
   `prod11` (`scripts/boutique.sh pr --watch` does the push, the pull request
   and the wait for the check). The `build-and-push` check (which runs the canary) must pass, and
   the pull request needs an approval. Maintainers and administrators can merge
   their own pull request once the check passes, using **Merge without waiting
   for requirements to be met** (see [Roles](#roles)).
3. After merging, a maintainer or administrator tags the merged commit:

   ```bash
   scripts/boutique.sh release --pr N -D   # check what would be released
   scripts/boutique.sh release --pr N      # tag, wait for the build, sync
   ```

   It tags `origin/prod11` (never a local branch, which may be behind) and
   stops if that isn't pull request N's merge. Add `--minor` for a minor
   release. By hand, the same is:

   ```bash
   git fetch origin --tags
   sha=$(gh pr view N --json mergeCommit -q .mergeCommit.oid)
   git rev-parse origin/prod11   # must be the same commit
   git tag -a v11.Y.Z -m "v11.Y.Z" "$sha"
   git push origin v11.Y.Z
   ```

   Once the tag's build has passed, publish release notes, including any steps
   sites need after updating:
   `gh release create v11.Y.Z --verify-tag --notes "…"`.
4. Update the template to the new release (lock, Dockerfiles and MariaDB) by
   pull request, and each site on its release branch:
   `scripts/boutique.sh rollout --push --watch` does all of them, or
   `scripts/boutique.sh bump` one at a time. Otherwise sites follow through
   Dependabot.

Versions follow semantic versioning: a patch release (`v11.3.1`) for updates
and fixes, a minor release (`v11.4.0`) for added modules or other new
capabilities. Tags can't be moved or deleted; to fix a bad release, release the
next version.

### Urgent security fixes

When the [security audit](#security-measures) opens an issue, or drupal.org
publishes an advisory for core or a base module:

```bash
scripts/boutique.sh security -D   # where things are and the next step
scripts/boutique.sh security      # rerun until it says done
```

Each run picks up where the last one stopped:

1. `audit` of the released base. If there's nothing to fix and every site is
   on the latest release, it says so and stops.
2. `update --security` on the working branch: updates what's vulnerable (and
   core if it's insecure), audits the result and runs the canary. It asks
   before committing, with a drafted message such as "Update Drupal core to
   11.4.14, Symfony and Twig for SA-CORE-2026-017, 018 and 019."
3. `pr --watch`, then it **stops for you to approve and merge** the pull
   request.
4. `release` (it asks before tagging), then `rollout --push --watch` for the
   template and every site still on an older release (it asks first).
5. It **stops for you to merge** the template's pull request.
6. A final `audit` of everything, and the LAMP deploy steps for each site.

Most of the time is CI (about 10 minutes each for the base pull request, the
tag build, the template's pull request and each site). Composer won't update
anything else while the lock has an insecure core, so other updates wait for
the security release.

### Muting an advisory

Sometimes we decide not to fix an advisory for now: there's no fixed release
yet, the fix needs a major upgrade we're planning separately, or the
vulnerable feature isn't used. To stop it raising alarms meanwhile, add it to
`.github/security-mutes` on the base's working branch, one line per advisory:

```text
# ADVISORY-ID         MUTED THROUGH  why, and who decided
SA-CONTRIB-2026-372   2027-03-01     No fixed release yet; we don't use the affected widget. (A. Person)
```

- The ID is as `scripts/boutique.sh audit` prints it (`SA-CONTRIB-…`,
  `SA-CORE-…`, `GHSA-…`, `PKSA-…`). The reason is required.
- The date is required: the mute lasts through that day, then the advisory is
  reported again. Keep it to 90 days or less, and decide again then: renew
  the date, or fix it.
- One list covers every repository: the base, the template and the sites.
- An insecure or unsupported Drupal core can't be muted.

Commit it with a pull request like any base change (no release is needed).
Then:

- `audit` doesn't count a muted advisory: the ADVISORIES column shows
  `0 (1 muted)`, and the exit status is 0 if nothing else is found. It lists
  muted advisories under "Muted", with their reasons and where they were
  found, and marks a mute whose advisory no longer turns up, so you can remove
  it once no repository needs it. Expired mutes are listed under "Expired
  mutes", and their advisories count again.
- The [scheduled audit](#security-measures) closes its issue when only muted
  advisories remain, and doesn't email about them. When a mute expires, the
  advisory is reported as new.
- `update --security` and `security` leave muted advisories alone.

**Composer still blocks updates.** Composer 2.9 and later won't update
anything in a repository whose `composer.lock` has an advisory it hasn't been
told to ignore, and it doesn't read our mute list. If you need to update a
repository while it has a muted advisory, also add the advisory to that
repository's `composer.json` (the base's, the template's or a site's):

```json
"config": {
    "audit": {
        "ignore": {
            "SA-CONTRIB-2026-372": "Muted in the base's .github/security-mutes until 2027-03-01."
        }
    }
}
```

`boutique.sh audit` ignores that setting, so it can't hide an advisory without
a date. Only `.github/security-mutes` mutes. Remove both entries once the
advisory is fixed.

### Updating core or modules within a major version

1. Update on the working branch:
   - core: `scripts/boutique.sh update core` (by hand:
     `ddev composer update "drupal/core-*" -W`);
   - one module: `scripts/boutique.sh update drupal/<module>`
     (`ddev composer update drupal/<module> -W`);
   - a security fix: use `scripts/boutique.sh security` instead (see
     [Urgent security fixes](#urgent-security-fixes)). It runs
     `update --security` (whatever `scripts/boutique.sh audit` reports, and
     core if it's insecure) and takes the fix through release and rollout.
     Composer won't update anything else while the lock has an insecure core,
     so do that first;
   - a module's new major version: change its constraint in `composer.json`
     first (`update` refuses majors). Dependabot shouldn't propose major
     versions; they're upgraded on purpose.

   `update` runs the canary and audits the result; the manual steps 2 and 3
   still apply.
2. Read the release notes for update hooks, configuration changes and
   dropped patches. If a patch no longer applies, remove or replace it (see
   [patches/README.md](patches/README.md)).
3. Run the canary against the template. If an update changes configuration,
   export it in the template and test with the local template checkout (see
   [canary.sh](#canarysh)).
4. Release as a patch version.

Dependabot proposes these updates weekly; review them the same way.

### Adding or removing a standard module

The base canary requires every base module to be enabled by the template, so
the base and the template change together:

1. Base: `ddev composer require drupal/<module>`. A YG module lives in its own
   public repository as a Composer package of type `drupal-module`, published
   on Packagist (children read only their own `repositories`, so a package the
   base requires must be on Packagist or drupal.org): `ddev composer require
   ytgov/<package>`. The canary counts it as a base module by its
   `extra.installer-name`, else the part of its name after the slash. If the
   template has a custom copy of the module, delete it on the template branch
   in step 2 (same machine name, so its configuration stays).
2. Template: enable and configure the module on its working branch and push
   it (no pull request yet).
3. Point the base canary at that branch: in the base pull request, add a file
   `.github/canary-template-ref` holding the branch name, with
   `scripts/boutique.sh flag set` (it defaults to the template's
   `eservices/prepare-prod11` and checks it's on GitHub). CI then tests the
   pull request, the merge and the release tag against that template branch,
   and warns that the file is there.
4. Open the base pull request, merge it and tag a minor release.
5. Update the template to the release, open its pull request and merge it.
6. Remove `.github/canary-template-ref` in the next base pull request
   (`scripts/boutique.sh flag clear`; there's no need to release for it), so
   the canary goes back to template `prodNN`. Until then, every base build
   tests against the working branch. `scripts/boutique.sh flag` says when the
   template branch is merged, and `status` notes the file while it's set.

Anyone who can merge into `prodNN` (maintainers and administrators) can add
and remove the file; see [Testing with the canary](#testing-with-the-canary).

Removing a module is the reverse: uninstall it in the template first, then
remove it from the base.

### Adding or changing a patch

Patches are listed in `composer.json` under `extra.patches` and referenced by
URL, so that sites can apply them too. See [patches/README.md](patches/README.md)
for how to add, change and remove one. The canary checks that every patch
applies.

### Updating PHP, the Lagoon images or MariaDB

The Lagoon image tags are set in `Dockerfile.cli`, `Dockerfile.php` and
`Dockerfile.nginx`, and the MariaDB image in `docker-compose.yml`. Dependabot
proposes a new Lagoon release for all four in one pull request (the
`lagoon-images` group). The workflow starts the canary's database from the
`docker-compose.yml` image, so it needs no change of its own. When updating
by hand, change all four together.

A PHP version change also means changing `config.platform.php` in
`composer.json` and the PHP version in `.ddev/config.yaml`. Release it as a
minor version, and check that the servers sites deploy to support it.

### Upgrading to a new major Drupal version

A new major version gets its own branch, so sites move when they're ready:

1. Check contrib readiness (the Upgrade Status module) and drop modules that
   won't be ready.
2. Create `prodNN` from the current branch and an
   `eservices/prepare-prodNN` working branch.
3. Raise the constraints in `composer.json` (core, Drush, contrib majors), run
   `ddev composer update -W`, and update patches, the PHP version and the
   Lagoon images as needed.
4. Create the template's `prodNN` branch with matching changes, and name a
   template branch in `.github/canary-template-ref` until it exists on GitHub.
5. Update the branch-specific settings: Dependabot's `target-branch` and the
   repository's default branch (in both repositories), once the new line is
   ready.
6. Release `vNN.0.0`. The major version must match the branch: the canary
   tests a `vNN.*` tag against template branch `prodNN`.

Sites upgrade by applying the template's changes between the two branches
(`git diff prod11 prodNN` in the template), then `composer update`, `drush
updb` and `drush cim`. The previous line stays buildable until its sites have
moved, then is decommissioned.

## Testing with the canary

`scripts/canary.sh` builds a site from the template against a checkout of the
base, installs it from the template's configuration and checks it:

- every base module is enabled, and every base patch is applied;
- no pending database updates, no configuration differences, no status report
  errors and no errors in the log;
- the main pages respond as expected, including the standards (for example,
  OpenID Connect settings are placeholders, and there's no password login once
  Yukon SSO is configured: login display `force_replace`, password reset and
  the JSON login off).

Run it locally before opening a pull request:

```bash
scripts/canary.sh ddev                                   # template from GitHub
scripts/canary.sh ddev --template ../lagoon-boutique-template   # local template
scripts/boutique.sh canary                               # the template and every site in the workspace
```

A failing run keeps the site and `canary.log` for inspection. CI runs the same
script against the newly built image (`docker` mode); a canary failure stops
the images from being published.

CI chooses the template branch to test against: a pull request uses the
template branch with the same name as its target branch, a push to `prodNN`
uses `prodNN`, and a `vNN.x.y` tag uses `prodNN`. The file
`.github/canary-template-ref` overrides all three while a base change needs
template work that isn't merged yet (see
[Adding or removing a standard module](#adding-or-removing-a-standard-module)).
It holds one branch name; blank lines and lines starting with `#` are ignored.
It's a file rather than a repository variable so that it goes through review
with the change that needs it, and so maintainers can set it, not only
administrators. Locally, choose the template branch with the canary's options
(see [canary.sh](#canarysh)).

## Script reference

The help text of the two scripts, as `scripts/boutique.sh help` and
`scripts/canary.sh --help` print it.

### boutique.sh

Maintenance commands for the boutique base image, the template and the sites
built from them. See [Maintenance commands](#maintenance-commands) for the
workspace layout, how to run it and the release line.

```bash
scripts/boutique.sh <command> [options]
```

| Command | What it does |
|---|---|
| `doctor` | Check this machine and the workspace: tools, GitHub sign-in, Docker, DDEV, and each checkout (location, remote, branch, uncommitted changes, access). Read-only. |
| `status` | One line per repository: current branch against GitHub, uncommitted changes, the base release it uses, open pull requests and the latest CI run on its release branch. Fetches first; changes nothing else. |
| `sync` | Fetch, then fast-forward local branches that are behind: `prodNN` and `eservices/prepare-prodNN` in the base and the template (the working branch to origin, then to `prodNN`), and each site's release branch. Never pushes, merges, rebases or switches branches. |
| `canary [REPO...]` | Run the base checkout's canary (`scripts/canary.sh` in DDEV) on the working tree of each REPO: `template`, a site name, or `all` (the default: the template and every site). Uncommitted changes are included. Each run replaces the previous `ytg-canary` DDEV project. |
| `bump [REPO...]` | Move each REPO (as for `canary`) to a base release: `composer.lock` and `lagoon/*.dockerfile`, then `updb`, `cr` and `cst` in its DDEV site; and the MariaDB image in `docker-compose.yml` to the release's, unless the REPO uses another image or a newer tag. The template must be on its working branch, a site on its release branch, with no uncommitted changes to `composer.*`, `lagoon/` or (when MariaDB moves) `docker-compose.yml`. Never commits. |
| `release` | Tag the head of `prodNN` on GitHub as the next base release, after checking that it isn't released yet and that its build passed; then wait for the tag build, check the published images and run `sync`. Asks before tagging. Never uses a local branch. |
| `audit [REPO...]` | Check each REPO's `composer.lock` (`base`, `template`, a site, or `all`, the default) against published security advisories (`composer audit` in Docker, drupal.org's included), and its Drupal core against drupal.org's release history. Audits the lock committed on the release branch on origin. Exits 1 when anything is found, apart from advisories muted in `.github/security-mutes` (see [Muting an advisory](#muting-an-advisory)). Changes nothing. |
| `update [core] [PACKAGE...]` | Update the base's `composer.lock` on its working branch (fast-forwarded to `prodNN` first): Drupal core (`core`) and/or the named packages, with their dependencies, in the base's DDEV project. Lists what moved, refuses major versions, audits the new lock, checks core against drupal.org, runs the canary on the template's working tree, and prints the commit command with a draft message. Never commits. |
| `pr [base\|template]` | Push the working branch (`eservices/prepare-prodNN`) of the base (the default) or the template and open its PR into `prodNN`, or push to the PR already open. It must contain `prodNN` (run `sync` first). Never force-pushes. |
| `rollout [REPO...]` | Bump each REPO (as for `canary`) to a base release with the canary, then optionally commit and push: a site to its release branch, the template through its PR. One line per repository. Safe to rerun: with `--push`, a repository already on the release but with unpushed commits is pushed. |
| `security` | The fast path for a security fix: rerun it until it says done. Each run works out where things are and does the next steps: audit the released base; `update --security` and commit (asks); `pr --watch`; STOP for you to merge; `release` (asks); `rollout --push --watch` (asks); STOP for you to merge the template PR; then a final audit and the LAMP deploy steps for each site. |
| `flag [show\|set [BRANCH]\|clear]` | The template branch the base canary tests (`.github/canary-template-ref`). `show` (the default) says whether it's set on `prodNN` and whether that template branch is merged; `set` writes the file in the base working tree (default BRANCH: the template's `eservices/prepare-prodNN`, which must be on GitHub); `clear` removes it. Never commits. |
| `help` | Show the help. |

| Command | Option | What it does |
|---|---|---|
| `status` | `--no-fetch` | Use what was last fetched. |
| `sync` | `-D`, `--dry-run` | Show what `sync` would do. |
| `canary` | `--apache` | Use apache-fpm (LAMP parity). |
| `canary` | `--keep` | Keep the site after a passing run (one REPO only). |
| `bump` | `--to VERSION` | The release, such as `v11.3.1` (default: the latest). |
| `bump` | `--canary` | Run the canary on each repository after bumping it. |
| `bump` | `-D`, `--dry-run` | Show what `bump` would do. |
| `release` | `--pr N` | Check that the head is pull request N's merge. |
| `release` | `--minor` | The next minor version (default: the next patch). |
| `release` | `--to VERSION` | This version instead, such as `v11.4.0`. |
| `release` | `-y`, `--yes` | Don't ask before tagging. |
| `release` | `-D`, `--dry-run` | Check everything; don't tag. |
| `audit` | `--worktree` | Audit the working trees' `composer.lock` instead. |
| `audit` | `--details` | List every advisory with its link. |
| `audit` | `--no-fetch` | Use what was last fetched. |
| `update` | `--security` | Also update every package with an advisory (muted ones aside), and core if it's insecure; fail if any unmuted advisory remains. |
| `update` | `--no-canary` | Skip the canary. |
| `update` | `-D`, `--dry-run` | Show what would change. |
| `pr` | `--title TITLE` | The PR's title (default: the commit's subject; needed for several commits). On a PR that's already open, it replaces the title. A period is added if missing. |
| `pr` | `--watch` | Wait for the required check (`build-and-push` or `canary`) and say whether the PR is ready to merge. |
| `pr` | `-D`, `--dry-run` | Show what `pr` would do. |
| `rollout` | `--to VERSION` | The release (default: the latest). |
| `rollout` | `--commit` | Commit each bump (one commit for the base, one for MariaDB). |
| `rollout` | `--push` | Commit, then push (implies `--commit`). |
| `rollout` | `--watch` | After pushing, wait for each repository's CI (the template's PR check, a GitHub site's canary run). |
| `rollout` | `--no-canary` | Skip the local canary. |
| `rollout` | `-D`, `--dry-run` | Show what `rollout` would do. |
| `security` | `-D`, `--dry-run` | Show where things are and the next step. |
| `flag` | `-D`, `--dry-run` | Show what `flag` would do. |

**Credentials.** GitHub API calls use the GitHub CLI's sign-in
(`gh auth login`). git over HTTPS needs a credential helper
(`gh auth setup-git`); SSH remotes use your keys. Nothing is stored, and git
never prompts.

**Requires** bash 3.2 or later, git and `gh`. `doctor` also checks Docker and
DDEV; `canary` and `bump` need them, `release` uses Docker to check the
published images, `audit` needs Docker and curl, and `update` needs all of
them.

### canary.sh

Canary test for the base image. Builds a throwaway Drupal site from
lagoon-boutique-template, points its `ytgov/lagoon-boutique-base-image`
dependency at this checkout of the base (the "candidate"), installs it from
the template's config and checks that it is healthy. A failing canary means
the candidate must not be released. See
[Testing with the canary](#testing-with-the-canary) for what it checks.

```bash
scripts/canary.sh ddev [options]
scripts/canary.sh docker --image IMAGE [options]
```

| Mode | What it does |
|---|---|
| `ddev` | Run the site in a DDEV project named `ytg-canary`. Use this on a workstation. `--apache` switches DDEV to apache-fpm (LAMP parity). |
| `docker` | Run composer and drush inside IMAGE, normally the freshly built base CLI image (Lagoon parity), against an existing MariaDB, and serve the HTTP checks with PHP's built-in web server. Used by CI. |

| Option | What it does |
|---|---|
| `--template SRC` | Template git URL or local directory. A local directory is copied as-is, including uncommitted changes. Default: `https://github.com/ytgov/lagoon-boutique-template.git`. |
| `--template-ref REF` | Branch or tag to clone when SRC is a URL. Default: `prod11`. |
| `--workdir DIR` | Empty directory to build the site in. Default: a new temporary directory. |
| `--apache` | `ddev` mode only: use apache-fpm instead of nginx-fpm. |
| `--image IMAGE` | `docker` mode only: image to run composer and drush in. |
| `--keep` | Keep the site (and DDEV project) after a passing run. A failing run is always kept for inspection. |

`docker` mode reads these environment variables:

| Variable | Default |
|---|---|
| `CANARY_DB_HOST` | `127.0.0.1` |
| `CANARY_DB_PORT` | `3306` |
| `CANARY_DB_NAME`, `CANARY_DB_USER`, `CANARY_DB_PASSWORD` | `drupal` |
| `CANARY_DOCKER_NETWORK` | `host` |

On macOS use a user-defined Docker network instead of host networking, with
the database container on it.

## GitHub repository settings

These are the settings on this repository and the template. Use them as the
defaults for every boutique repository: "Use this template" doesn't copy them,
so apply them to each new site repository by hand.

**General**

- Default branch: the release branch (`prod11` here and in the template; the
  site's release branch in a site repository).
- Pull requests are merged with merge commits. Merged branches are kept
  (automatic deletion is off), because working branches are reused.
- "Always suggest updating pull request branches" is on, so pull requests that
  have fallen behind (such as Dependabot's) show an **Update branch** button.

**Rulesets**

| Ruleset | Applies to | Rules |
|---|---|---|
| Release branches | `prod` and `prod[0-9]*` | No deletion or force push. Changes by pull request with 1 approval; approvals are dismissed by new pushes; conversations must be resolved. Administrators and maintainers can bypass these rules, only through a pull request, to merge their own pull requests. |
| Release branches: CI must pass | `prod` and `prod[0-9]*` | The `build-and-push` check must pass. No bypass, so nobody can merge a failing canary. |
| Release tags: admins and maintainers create | `v*` | Only administrators and maintainers create tags. |
| Release tags: immutable | `v*` | Nobody, administrators included, can delete or move a tag. No bypass. |

Don't use a bare `prod*` pattern: it also matches working branches such as
`prod-ci-dependabot`.

**Actions**

- Only GitHub's actions and actions from verified creators may run.
- Every action is pinned to a full commit SHA, with its version in a comment
  (`uses: actions/checkout@<sha> # v7.0.1`), and the repository requires it
  ("Require actions to be pinned to a full-length commit SHA"; the template
  requires it, this repository not yet: see [TODO](#todo)). A version tag
  can be moved to different code; a commit can't. Dependabot updates the
  SHAs and comments.
- The default `GITHUB_TOKEN` is read-only, and workflows can't approve pull
  requests.
- No repository secrets or variables are needed: workflows use
  `GITHUB_TOKEN`, and the canary's template branch override is a committed
  file (`.github/canary-template-ref`).

**Security**

Secret scanning with push protection, Dependabot security updates and private
vulnerability reporting are on (see [Security measures](#security-measures)).

## Security measures

This repository and the canary are the model for child projects. Each site
should keep these measures.

**Repository**

- Secret scanning and push protection stop credentials from being pushed.
- Vulnerabilities are reported privately: through GitHub's private
  vulnerability reporting or by email ([SECURITY.md](SECURITY.md)).
- Dependabot opens security updates as they're published, and version updates
  weekly.
- A scheduled audit (`.github/workflows/security-audit.yml`, daily at 02:07 Yukon time)
  runs `scripts/boutique.sh audit` on the base's and the template's
  `composer.lock`. When it finds an advisory or an insecure Drupal core, it
  opens or updates the issue "Security advisories on prodNN" and the run fails,
  so GitHub emails watchers; new findings are added as comments. It closes the
  issue once everything is clean. Sites aren't included: run
  `scripts/boutique.sh audit` for them. Advisories we've decided not to fix
  for now can be muted until a date (see [Muting an advisory](#muting-an-advisory)).
- Release branches need a reviewed pull request and a passing canary; release
  tags can't be changed once sites depend on them.
- Actions are pinned to commit SHAs, so a compromised action can't change
  what the build runs, and through it the images every site builds on.
- CI has only the permissions it needs: the build job can read the code and
  publish packages, and pull request builds never log in to the registry or
  publish images.

**Code and configuration**

- No secrets in git: `settings.local.php` is ignored, and environment-specific
  credentials (such as OpenID Connect) come from environment variables, with
  placeholders in `config/sync`.
- `composer.lock` is committed, and sites pin exact image tags.
- Patches are referenced by immutable URLs, and Composer stops if one fails to
  apply.
- Drupal's super user is off (`security.enable_super_user: false`).
- In the template: staff sign in with MyYukon; password reset and
  self-registration are off; translation exports (TMGMT XLIFF files) are
  private files.

**Checked by the canary on every build**

- OpenID Connect credentials and endpoints in `config/sync` are placeholders,
  and clients send no `prompt`.
- Password reset is off (`/user/password` returns 403) and anonymous visitors
  can't reach administration pages (`/admin/config` returns 403).
- The status report has no errors, every base patch is applied, active
  configuration matches `config/sync`, and the log has no errors.

## Troubleshooting

- **Composer: "Could not authenticate"** (GitHub API rate limit). Pass a token
  for that run only:

  ```bash
  ddev exec env COMPOSER_AUTH='{"github-oauth":{"github.com":"'$(gh auth token)'"}}' composer …
  ```

- **New settings missing after an update.** Sites installed from configuration
  (`drush site:install --existing-config`) record every update hook as already
  run. When a module adds settings or modules in an update hook, the template's
  configuration may need the result added by hand. The canary's configuration
  check catches most cases.
- **Apple Silicon:** see the note under [Requirements](#requirements).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Changes go through pull requests into
`prodNN`. The scripts must pass shellcheck (CI checks them; locally:
`docker run --rm -v "$PWD:/mnt" -w /mnt koalaman/shellcheck:v0.10.0 scripts/*.sh`)
and run in Bash 3.2, the macOS default (`/bin/bash -n scripts/*.sh` checks
that they parse).

### Roles

| Role | Can |
|---|---|
| Write | Push working branches and open pull requests. Pull requests need an approval from someone else. |
| Maintain | Also merge their own pull requests once the CI check passes (ruleset bypass, through a pull request only), approve others' pull requests (including Dependabot's) and create release tags. That includes adding and removing `.github/canary-template-ref`. |
| Admin | Also change repository settings and rulesets. |

GitHub never lets authors approve their own pull requests; the bypass is how
maintainers and administrators merge theirs. Nobody can bypass the CI check or
change a published tag.

## Security

Don't report security issues publicly. See [SECURITY.md](SECURITY.md).

## License

Unless otherwise noted, the source code of this project is distributed under
the [MIT License](LICENSE).

## TODO

- **Require pinned actions here.** Turn on "Require actions to be pinned to a
  full-length commit SHA" (Settings → Actions → General) once work on older
  branches has finished. Those branches still use action tags, so their
  builds would fail until they're updated from `prodNN`. The release and
  working branches are pinned, and the template already requires it.
- **Retire the Drupal 10 line.** Once its sites have moved to `prod10` (`:10.x`)
  or `prod11`, stop publishing `:latest` from `prod` and freeze the branch.
- **Share more than modules.** Decide how shared configuration reaches sites
  (a recipe, an install profile or config_split), and review the modules many
  sites add themselves as candidates for the base.
- **Settings from the environment.** Load `.env.defaults` and `.env` in
  `settings.php`, using Lagoon's variable names, so servers outside Lagoon
  are configured the same way; then remove the committed empty `.env`.
- **Deployment documentation.** A versioned `docs/DEPLOYMENT.md` for the steps
  every site deploys with.
- **More canary coverage.** Upgrade from the previous release (restore its
  database, then the deploy steps) as well as a fresh install, and a run of
  the real images with docker-compose.
- **Multi-architecture images.** The images are `linux/amd64` only.
- **composer-patches 2.x.** Retry the upgrade; it broke the canary last time.
