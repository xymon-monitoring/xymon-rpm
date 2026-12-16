# The build pipeline

One workflow, `.github/workflows/build.yml`, builds every target, gates on the
tests, and publishes. It runs on:

- every push and pull request that changes more than documentation (`**.md`
  and `docs/**` are ignored);
- a nightly cron, `17 0 * * *`, which catches upstream drift;
- manual dispatch, for any ref (README *Building a branch or a pull request*).

`previews.yml` (nightly, `47 1 * * *`) also dispatches it, for each
xymon-experimental milestone whose build is not in the archive yet: the newest
published preview as `xymon_ref=preview-<milestone>-<n>` while xymon has no
`rel-<milestone>` tag and the milestone is open (one closed without a
release gets nothing, and the publish step drops its previews), then `xymon_ref=rel-<milestone>` until the stable
channel holds it. Nothing else starts a release build automatically; a
maintainer can also dispatch a `rel-*` tag by hand. A failed build is
dispatched again the next night, since the archive records only successes.

Only a build of `main`, of a `rel-*` tag or of a `preview-*` tag publishes;
any other ref leaves artifacts only.

## The job graph

```
lint                               (no container)

rpm (matrix: el8/9/10, fc43/44, stream9/10*, fedora-rawhide*)
 ├─ systemd-lifecycle ┐
 ├─ upgrade           ├─ publish ── pages
 └─ monitoring        ┘
   (* = canary: allowed to fail, never published)
```

`publish` needs `lint`, `rpm` and the three test jobs. `pages` needs a
successful `publish`.

**`lint`** runs `shellcheck -S error` over every shell script this repository
owns, found by shebang, so `rpm/sources/xymonlaunch-run` is linted and the
archived `rpm/terabithia/` is not. The step's comment says why `error` and not
`warning`. `publish` waits on it for the sake of `build/publish.sh`, not the
packages: bash runs a script as it reads it, so a syntax error half way down
would sign and copy part of the tree and then exit, leaving the published
repository half-updated. A new error-level check in a future shellcheck could
hold a publish; that is accepted, because a held release is recoverable and a
half-published repository is not.

**`systemd-lifecycle`, `upgrade` and `monitoring`** run outside the container
matrix, on `el10` and `fc44` only: `systemd-lifecycle` needs PID 1, `upgrade`
a non-empty root (it runs once from the snapshot channel and once from the
stable one), and `monitoring` starts daemons that would disturb the install
test.

Every job in `build.yml` has `timeout-minutes: 30`, far above what any takes,
so a hung mirror fails a job visibly instead of holding it for GitHub's
default 6 hours. Re-running it is the fix.

## What the `rpm` job does, per target

| Step | What it does |
| --- | --- |
| Enable build repositories | EPEL and CRB on EL, for `rrdtool-devel` and `c-ares-devel` |
| Checkout packaging | full history: the packaging commit is half of a snapshot's `Release` |
| Checkout xymon source | resolves `xymon_ref` (*How the upstream ref is selected*, below) |
| Compute version | the release, snapshot or preview `Release` (README *Versioning*) |
| Create source tarball | `git archive` of `HEAD`, made as upstream's release tarball is; for a `rel-*` tag, checked against the release's `.sha256` |
| Parse the spec | `rpmspec -P`, which fails on a lua `#` comment |
| Install build dependencies, Build | `dnf builddep`, `rpmbuild -ba` |
| Verify version ordering, Package checks, Publish checks, Install test | `vercmp.sh`, `packages.sh`, `publish.sh`, `install.sh` ([testing.md](testing.md)) |
| upload-artifact | `pub-<target>`, or `canary-<target>`, which `publish` never downloads |

## How the upstream ref is selected

The build clones `https://github.com/xymon-monitoring/xymon.git` and checks out
`XYMON_REF`, the `workflow_dispatch` input `xymon_ref` (default `main`): a
branch, tag or sha; a pull request as `pr/NNN` or `refs/pull/NNN/head`, fetched
explicitly; or a `preview-X.Y.Z-N` tag, fetched from
[xymon-experimental](https://github.com/xymon-monitoring/xymon-experimental).

The source tarball is `git archive` of the checked-out `HEAD`, made with the
recipe of upstream's release workflow (`tar.umask=0022`, `gzip -n -9`), so for
a `rel-*` tag it is byte for byte the tarball the release publishes. The build
checks it against the release's `.sha256` and fails if they differ or the file
cannot be fetched. A missing `.sha256` only warns for releases before 4.3.31,
which have none; from 4.3.31 on it fails (the release is not published yet),
and the next night's dispatch retries.

## Publishing

`publish` runs only when the run is not a pull request, `github.ref` is
`main`, and `xymon_ref` is empty, `main`, `rel-*` or `preview-*` (the job's
`if:`). A `concurrency` group, `publish-archive`, serialises it. In order it:

1. **Refuse a preview that is not published**: a `preview-*` tag whose
   xymon-experimental release is a draft or missing. The tag is pushed before
   the release is published, and a manual dispatch can name any tag.
2. **Checkout packaging** at `main`'s tip, not the run's sha, so a run queued
   behind a newer one does not regenerate `xymon.repo` and `index.html` from
   an older tree and force-push them over the newer ones.
3. **Check for a signing key**. With none (a fork), every later step is
   skipped and the job stays green.
4. **Download all packages** (`pub-*`) and clone the published tree from the
   archive. A failed clone fails the job: publishing on top of nothing would
   drop every other build from the channels.
5. **Sign and publish**: `build/publish.sh` signs the packages, files each in
   the stable, `xymon-snapshot` or `xymon-preview` channel by its `Release`,
   applies retention and rebuilds `xymon-preview-next`. The step then adds the
   key, `xymon.repo`, the `xymon-release` package and the directory indexes.
6. **Commit and push**: the tree replaces the archive's `main` as one orphan
   commit, force-pushed.
7. **Upload the published tree as a Pages artifact**, without `.git`.

`pages` deploys that artifact, as its own job because the `github-pages`
environment can refuse a deployment and a refusal blocks a whole job. It needs
two repository settings: the environment must allow `main` to deploy, and the
Pages source must be GitHub Actions. Without them `pages` fails or the site
stops updating.

### The archive

`xymon-monitoring/xymon-rpm-archive` holds the published tree as one orphan
commit: `publish`'s state store, and a copy a person can read or restore. It
is a separate repository so that a clone of the packaging does not fetch the
rpms. It is reached with a deploy key, since `github.token` covers only this
repository ([signing.md](signing.md) *Rotating the archive deploy key*).
History is not kept: nothing reads it, and it would keep every package that
retention prunes.

**The archive has a package before the site does**, by under a minute, because
`pages` deploys after the archive push. A 404 from the site in that window is
expected; read `raw.githubusercontent.com/xymon-monitoring/xymon-rpm-archive/main/`
instead. The order is the safe one: if a deployment fails, the next publish
resumes from the saved tree, while the reverse order could rebuild from a stale
tree and unpublish packages. The site changes in one step, so its metadata
never points at missing files.
