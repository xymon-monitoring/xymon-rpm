# Upstream: what this packaging adds, and what it sends back

The spec builds the `xymon-monitoring/xymon` tree **with no patches; fixes
belong upstream.** This file records what had to be written here because
upstream has no equivalent, and where the upstream pull requests that would
retire each workaround are tracked.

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

## Where the files in `rpm/sources/` come from

Upstream `main` carries a systemd unit generated from the build's paths,
`tools/xymonlaunch.service.DIST`, with its preset, tmpfiles and defaults files
([xymon#415](https://github.com/xymon-monitoring/xymon/pull/415), merged for
4.3.32). It ships no SELinux policy, and its only logrotate files are in its
own unmaintained `rpm/` and `debian/` packagings. The `devel` (4.4) branch
carries a hand-written `tools/xymonlaunch.service`, its preset and
`xymon-tmpfiles.conf` (by J.C. Cleaver).

`%install` picks the unit by whether `make install` placed a generated one
(`%build` sets `INSTALLSYSTEMDDIR`/`INSTALLENVDIR`), not by version:

| Source | Unit | This packaging's differences ride in |
| --- | --- | --- |
| one carrying xymon#415: `main` (4.3.32) and its previews | the generated one | `xymonlaunch-generated-server.conf` and `-client.conf`, installed as the `server.conf`/`client.conf` drop-ins |
| 4.3.31, the stable channel's (no `.service.DIST`) | this repository's `xymonlaunch.service` | `xymonlaunch-server.conf` and `-client.conf`, installed under the same names |

Over the generated unit, both drop-ins route `ExecStart` through
`xymonlaunch-run`, set `RuntimeDirectoryPreserve=yes` and restore the
`xymon.service` alias. `client.conf`, installed on every host, reverts the
kill to `KillMode=control-group` and adds `/etc/sysconfig/xymon-client` as an
`EnvironmentFile`; on a server, `server.conf` is read after it and sets the
kill back to `process`. Nothing here waits on an upstream merge to work.

`packages.sh` and, under a booted systemd, `systemd.sh` check the effective
kill per role; no suite checks that stopping the client kills its children.

| File | Origin | Why | Upstream PR |
| --- | --- | --- | --- |
| `xymonlaunch.service` | adapted from `devel` | eleven directives are verbatim from `devel`'s `tools/xymonlaunch.service`. It differs in four: `ExecStart` calls `xymonlaunch-run`, which does the `xymoncmd ... xymonlaunch --no-daemon` wrapping `devel` does inline; `KillMode=process`/`SendSIGKILL=no` move to the server's drop-in; `Alias=xymon-client.service` is dropped, one unit serving both roles; `/etc/default/xymonlaunch` gives way to `/etc/sysconfig/xymon-client` | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) |
| `xymonlaunch-run`, `xymonlaunch-server.conf`, `xymonlaunch-client.conf`, `xymonlaunch-generated-server.conf`, `xymonlaunch-generated-client.conf` | written here | the role dispatch. `xymonlaunch-run` runs the server tree when `server.conf` is installed and the client tree otherwise, the client role first waiting up to `XYMONCLIENT_WAIT` seconds for its server to answer; the drop-ins carry what differs per role. One unit, from `xymon-client`, serves both the client-only host and the server that adds `xymon` | — packaging-only |
| `xymonlaunch.service.preset` | byte-identical to `devel`'s | one line. What is ours is shipping it *only* in the server package: a fresh client must not enable itself against the baked-in `XYMSRV` | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) |
| `clientupdate` | written here | stands in for upstream's `clientupdate` in `xymon-client`: a packaged client is updated by the package manager, not by a tarball its server pushes. Deleting upstream's instead, as Terabithia does (TBT 8), needs `xymonclient.sh` patched too, or every client run logs the missing program; the script's header has the detail | — packaging-only |
| `xymon.sysusers` | written here | declares the `xymon` system user and group. Which account a package creates is packaging policy; [xymon#413](https://github.com/xymon-monitoring/xymon/pull/413) proposed it upstream and was closed on that ground | — packaging-only |
| `xymon-tmpfiles.conf` | adapted from `devel` | `devel`'s two lines create `/run/xymon`, where [xymon#219](https://github.com/xymon-monitoring/xymon/pull/219) (4.3.32) puts pidfiles and `rrd` control sockets through the `XYMONRUNDIR` the spec sets; four added lines recreate `/var/cache/xymon/www/{rep,snap}` if `/var/cache` is cleared (xymon-rpm#132) | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) |
| `xymon-sysctl.conf` | byte-identical to `devel`'s | the backfeed-queue tunables; `main` has no equivalent | — none |
| `xymon.logrotate` | adapted from `devel` | `devel`'s postrotate HUPs `xymonlaunch`, which relays it to its tasks only from 4.3.32; `copytruncate` until the stable channel builds that | [xymon#172](https://github.com/xymon-monitoring/xymon/pull/172) (the `SENDHUP` enabler) |
| `xymon-client.default`, `xymonlaunch.default` | adapted from `devel` | both name this packaging's config paths instead of upstream's; `xymon-client.default` also documents `XYMONCLIENT_WAIT`, and says that `XYMONSERVERS` is read only by other distributions' patched clients | [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415) (`xymonlaunch.default` only) |
| `xymon.te` | adapted from `devel` | the server's policy module, built and loaded by default; adds `xymon_port_t`, the type `%posttrans` gives port 1984 so the CGIs may reach xymond (see [docs/selinux.md](selinux.md)) | — packaging-only |
| `xymon-client.te` | copied from `devel` | the client's policy module, built and loaded by default | — packaging-only |

## Gaps sent back upstream

The upstream pull requests this packaging waits on, build and install
compensations and runtime shortfalls, are tracked with their state in one
issue, [xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109),
and nowhere else; README *Known gaps* says what each shortfall means on a
host. `tests/docs.sh` and `tests/compensations.sh` find the issue through this
link, the one place its number is written.

A merged pull request's row stays, marked `merged`, until the change that
consumes it, and goes with that change. For a build feature that change waits
until the stable channel builds a release that has it. Until then the spec
uses the feature where the source has it and keeps its workaround as a
fallback: it sets `INSTALLSTATICWWWDIR` (xymon#414, from 4.3.32), and keeps
the hand-rolled static `mv`+`ln` loop for 4.3.31, which ignores the setting.

`rpm/terabithia/` archives, for provenance only and never built, the
reference spec and documentation from <https://repo.terabithia.org/rpms/xymon/>;
their source RPM is attached to the
[`terabithia-4.3.30-1-reference`](https://github.com/xymon-monitoring/xymon-rpm/releases/tag/terabithia-4.3.30-1-reference)
release.

## Drift detection

Two nightly schedules catch upstream moving underneath this packaging:

- **`build.yml`** rebuilds `main` (cron `17 0 * * *`), so a moved install
  path or configure flag goes red the next day, not at the next release.
- **`docs-drift.yml`** (cron `47 0 * * *`, dispatch, and pushes to `main` that
  touch a document, a spec, a checker or the workflow) runs
  `tests/compensations.sh`, then `tests/docs.sh`, which tests the origin
  column above against `devel` and the tracking issue's states against the
  pull requests. It is separate from the build on purpose: a stale doc is
  worth a red run, not a held release.

## Where the packaging should eventually live

Once the spec is stable, the intent is to move it and the build workflow into
`xymon-monitoring/xymon`, the convention Debian packaging follows; this
repository would remain the publishing target. Upstream already carries two
unmaintained packagings. Its `rpm/xymon.spec` still installs SysV init
scripts; its last real change was in 2014, and a 2026 commit only added a
commented-out `BuildRequires`. Its `debian/` has had one one-line change since
the 4.3.30 release in 2019. Deciding what happens to those is part of any move.
