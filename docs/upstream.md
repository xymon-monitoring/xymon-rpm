# Upstream: what this packaging adds, and what it sends back

The spec builds the `xymon-monitoring/xymon` tree **with no patches at
all; fixes belong upstream.** This repository and that one are separate
on purpose: packaging iterates faster than a source tree can review it.
This file records what had to be written here because upstream has no
equivalent. It also points to the issue tracking which of those gaps are
being closed upstream, so the spec can delete its workaround.

## How the upstream ref is selected

The build clones `https://github.com/xymon-monitoring/xymon.git` and
checks out `XYMON_REF`. The `workflow_dispatch` input `xymon_ref` sets it,
and it defaults to `main`. It accepts:

- a branch, tag or sha;
- a pull request, as `pr/NNN` or `refs/pull/NNN/head`, fetched explicitly,
  since a plain clone does not carry `refs/pull/*`;
- a `preview-X.Y.Z-N` tag, fetched from
  [xymon-experimental](https://github.com/xymon-monitoring/xymon-experimental),
  where previews are made.

The source tarball is `git archive` of the checked-out `HEAD`, so no tree
modification ever happens between clone and build. It is made with the recipe
of upstream's release workflow (`tar.umask=0022`, `gzip -n -9`), so for a
release it is byte for byte the tarball the release publishes, and matches its
`.sha256`. A release build checks it: it fetches the release's `.sha256` and
fails if the hashes differ, or if it cannot fetch it. A release from before
4.3.31, the first published with a `.sha256`, has none, and gets a warning
instead; from 4.3.31 on, a missing `.sha256` fails too -- the release is not
published yet, its workflow running on the tag push while the nightly
dispatch builds as soon as the tag exists -- and the next night's dispatch
tries again.

## Where the files in `rpm/sources/` come from

Upstream `main` now carries a systemd unit -- `tools/xymonlaunch.service.DIST`
and its preset, generated from the build's paths by
[xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) (merged,
4.3.32). It still ships no SELinux integration, and its two logrotate files
live only in its own unmaintained `rpm/` and `debian/` packagings (described
below). The `devel` (4.4) branch carries a hand-written
`tools/xymonlaunch.service`, its preset and `xymon-tmpfiles.conf` (by J.C.
Cleaver). Which of the two this packaging ships is feature-detected at build
time. A source that carries xymon#415's generated unit -- a 4.3.32 source, and
a preview that integrates xymon#415 before it merges -- has `make install` place it
(`INSTALLSYSTEMDDIR`/`INSTALLENVDIR` set in `%build`), and this packaging's
differences from it ride in the `xymonlaunch.service.d` drop-ins, which
systemctl composes over the generated base: `ExecStart` dispatches the role
through `xymonlaunch-run`, `RuntimeDirectoryPreserve=yes` keeps `/run/xymon`
across restarts, the `Alias` is restored, and `client.conf` (on every host)
reverts the kill to `KillMode=control-group` (so the client kills its children)
with its own `EnvironmentFile`; on a server, `server.conf` sets the kill back. A source without it (4.3.31, no `.service.DIST`) ships
the hand-maintained copy and the drop-ins below instead; those are adapted from
`devel` where one existed, and written here where none did. The keying is on
the generated file, not the version: the `.service.DIST` template and its build
variables are 4.3.32-only, so a 4.3.31 build generates nothing and falls to the
copy, while a 4.3.32 build or preview consumes the generated unit. Nothing in
this repository waits on an upstream merge to work.

The drop-in composition was checked on a booted systemd: the kill reverts to
`control-group` for the client while the server keeps `process`, the `ExecStart`
override and both `EnvironmentFile`s compose, and `RuntimeDirectoryPreserve=yes`
keeps `/run/xymon` across a stop. The one check the `build` CI cannot run, since
it packages the rpm without booting systemd, is a live end-to-end smoke test:
start a real `xymonlaunch`, stop it, confirm the child tree dies.

That unit already wraps `xymoncmd` around `xymonlaunch
--no-daemon`, the conclusion this packaging reached independently by testing.
[xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) carried it to
`main`, with paths substituted from the build rather than hardcoded, so it
serves a source install and any packaging, not only RPM. Only
the four differences this packaging makes to the unit remain:

- `ExecStart` calls `xymonlaunch-run`, for role dispatch;
- the kill semantics move into the server's drop-in;
- `Alias=xymon-client.service` is dropped, because one unit serves both roles;
- the second `EnvironmentFile` is `/etc/sysconfig/xymon-client`.

| File | Origin | Why | Upstream PR |
| --- | --- | --- | --- |
| `xymonlaunch.service` | adapted from `devel` | eleven directives are verbatim from `devel`'s `tools/xymonlaunch.service`, including the `xymoncmd` wrapping; the four that differ are listed above | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) |
| `xymonlaunch-run`, `xymonlaunch-server.conf`, `xymonlaunch-client.conf` | written here | the role dispatch itself. `xymonlaunch-run` picks the tree by which role's drop-in is present and runs `xymoncmd xymonlaunch --no-daemon`; the drop-ins carry what differs. All three exist because one unit, from `xymon-client`, serves both the client-only host and the server that adds `xymon` | — packaging-only |
| `xymonlaunch.service.preset` | byte-identical to `devel`'s | one line, the same one. What is ours is shipping it *only* in the server package: a fresh client must not enable itself against the baked-in `XYMSRV` | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) |
| `clientupdate` | written here | stands in for upstream's `clientupdate` in `xymon-client`: a packaged client is updated by the package manager, not by a tarball its server pushes. Deleting upstream's instead, as Terabithia does (TBT 8), needs `xymonclient.sh` patched too, or every client run logs the missing program; the script's header has the detail | — packaging-only |
| `xymon.sysusers` | written here | declares the `xymon` system user and group. Which account a package creates is packaging policy; [xymon#413](https://github.com/xymon-monitoring/xymon/pull/413) proposed it upstream and was closed on that ground | — packaging-only |
| `xymon-tmpfiles.conf` | adapted from `devel` | `devel`'s two lines create `/run/xymon`, where [xymon#219](https://github.com/xymon-monitoring/xymon/pull/219) (4.3.32) puts pidfiles and `rrd` control sockets, through the `XYMONRUNDIR` the spec sets; four added lines recreate `/var/cache/xymon/www/{rep,snap}` if `/var/cache` is cleared (xymon-rpm#132) | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) |
| `xymon-sysctl.conf` | byte-identical to `devel`'s | the backfeed-queue tunables; `main` has no equivalent | — none |
| `xymon.logrotate` | adapted from `devel` | the `devel` copy's postrotate HUPs `xymonlaunch`, which `main` does not relay yet; `copytruncate` until it does | [xymon#172](https://github.com/xymon-monitoring/xymon/pull/172) (the `SENDHUP` enabler) |
| `xymon-client.default`, `xymonlaunch.default` | adapted from `devel` | both name this packaging's config paths instead of upstream's; `xymon-client.default` also documents `XYMONSERVERS`, which only patched clients read | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) (`xymonlaunch.default` only) |
| `xymon.te` | adapted from `devel` | the server's policy module, built and loaded by default; adds `xymon_port_t`, the type `%posttrans` gives port 1984 so the CGIs may reach xymond (see [docs/selinux.md](selinux.md)) | — packaging-only |
| `xymon-client.te` | copied from `devel` | the client's policy module, built and loaded by default | — packaging-only |

## Gaps sent back upstream

The upstream pull requests this packaging waits on, and the state of each,
are tracked in one issue,
[xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109),
not here. Their state changes every time one moves, and a document only
changes when someone edits it. That issue is the only copy. It lists the build
and install compensations and the runtime shortfalls, each row naming the pull
request and what it would add. README *Known gaps* says what each shortfall
means on a host.

When its pull request merges, a row is marked `merged`. It stays until the
change that consumes it, and goes with that change. For a build feature, that
change waits for the release carrying it, because the stable channel builds
the last release.

`tests/docs.sh` and `tests/compensations.sh` read the issue's body and find it
through the link above. So that link is the one place its number is written.

The spec adopts each feature as it lands, in a pull request of its own. For
example,
[xymon-rpm #4](https://github.com/xymon-monitoring/xymon-rpm/pull/4) sets
`INSTALLSTATICWWWDIR` (xymon#414, from 4.3.32), and keeps the hand-rolled
static `mv`+`ln` loop as a fallback, since 4.3.31 ignores the setting and
the stable channel still builds it; the loop goes once that channel builds
4.3.32.

`rpm/terabithia/` archives the reference spec and the documentation published
beside it at <https://repo.terabithia.org/rpms/xymon/>, for provenance only;
it is never built. The source RPM they describe, `xymon-4.3.30-1.el8.src.rpm`,
is too large for the tree and is attached to the
[`terabithia-4.3.30-1-reference`](https://github.com/xymon-monitoring/xymon-rpm/releases/tag/terabithia-4.3.30-1-reference)
release instead.

## Drift detection

Two nightly schedules catch upstream moving underneath this packaging:

- **`build.yml`** rebuilds `main` (cron `17 0 * * *`). If an upstream
  change moves an install path or a configure flag, the build goes red
  the next day rather than at the next release.
- **`docs-drift.yml`** runs `tests/compensations.sh`, then `tests/docs.sh`
  (cron `47 0 * * *`). It also runs on `workflow_dispatch`, and on pushes to
  `main` touching a document, a spec, a checker or the workflow itself.
  `docs.sh` parses the origin column above out of this file and tests it
  against `devel`. It parses the state column out of the tracking issue and
  tests it against the pull requests. So a merged PR or a file newly landed
  on `devel` reports here, rather than leaving a stale sentence or row. It is
  a separate workflow on purpose: a stale doc is worth a red run, not a held
  release, so it must not gate publishing.

## Where the packaging should eventually live

Packaging lives here so it can iterate without a review round per change.
Once the spec is stable, the intent is to move it and the build workflow into
`xymon-monitoring/xymon`, the convention Debian packaging follows. This
repository would remain the publishing target. Upstream already carries two
unmaintained packagings of its own. Its `rpm/xymon.spec` still installs SysV
init scripts; its last real change was in 2014, and a 2026 commit only added a
commented-out `BuildRequires`. Its `debian/` was last changed in 2019.
Deciding what happens to those is part of any move.
