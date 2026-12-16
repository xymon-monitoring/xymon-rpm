# Upstream: what this packaging adds, and what it waits on

The spec builds the `xymon-monitoring/xymon` tree **with no patches; fixes
belong upstream.** This file says what `rpm/sources/` adds to that tree, and
which of it upstream now ships itself.

## The files in `rpm/sources/`

Upstream `main` (4.3.32) generates a systemd unit from the build's paths
(`tools/xymonlaunch.service.DIST`, [xymon#415](https://github.com/xymon-monitoring/xymon/pull/415))
and carries a preset, a tmpfiles file and a defaults file beside it as
samples, which `make install` does not place. It ships no SELinux policy, and
its only logrotate files are in its own unmaintained `rpm/` and `debian/`.
The stable channel builds 4.3.31, which has none of these.

The *Origin* column compares each file with upstream's `devel` branch, where
most started; `tests/docs.sh` checks it. The last column says what `main`
ships, and so what can go once the stable channel builds 4.3.32.

| File | Origin | Why it is here | Upstream `main` (4.3.32) |
| --- | --- | --- | --- |
| `xymonlaunch.service` | adapted from `devel` | the unit for a 4.3.31 build. Eleven directives are verbatim from `devel`'s; `ExecStart` calls `xymonlaunch-run`, the server's kill moves to its drop-in, the `xymon-client.service` alias goes, and `/etc/sysconfig/xymon-client` replaces `/etc/default/xymonlaunch` | generates its own, which 4.3.32 builds use; this file goes with 4.3.31 |
| `xymonlaunch-run`, `xymonlaunch-server.conf`, `xymonlaunch-client.conf`, `xymonlaunch-generated-client.conf` | written here | the role dispatch: one unit, from `xymon-client`, runs the server tree when `server.conf` is installed and the client tree otherwise; the client role first waits up to `XYMONCLIENT_WAIT` seconds for its server. `xymonlaunch-generated-client.conf` is the client's drop-in over upstream's unit; `xymonlaunch-server.conf` serves the server on both | nothing equivalent; packaging policy, stays |
| `xymonlaunch.service.preset` | byte-identical to `devel`'s | the one line that enables the unit, shipped only in the server package, so a fresh client does not start against the baked-in `XYMSRV` | the same line as a sample; ours stays for the server-only placement |
| `xymon-tmpfiles.conf` | adapted from `devel` | creates `/run/xymon` (pidfiles and `rrd` sockets from 4.3.32, [xymon#219](https://github.com/xymon-monitoring/xymon/pull/219)) and recreates `/var/cache/xymon/www/{rep,snap}` if `/var/cache` is cleared | a sample with the `/run/xymon` lines only; ours stays for the cache lines |
| `xymonlaunch.default`, `xymon-client.default` | adapted from `devel` | name this packaging's paths; `xymon-client.default` also documents `XYMONCLIENT_WAIT` | a `xymonlaunch.default` sample; ours stay for their paths and settings |
| `xymon.logrotate` | adapted from `devel` | rotates with `copytruncate`, because 4.3.31's `xymonlaunch` does not pass `SIGHUP` to its tasks | `SIGHUP` reaches the tasks marked `SENDHUP` ([xymon#172](https://github.com/xymon-monitoring/xymon/pull/172)); a postrotate reload becomes possible once stable builds 4.3.32 |
| `xymon-sysctl.conf` | byte-identical to `devel`'s | the backfeed-queue tunables | nothing equivalent |
| `xymon.te` | adapted from `devel` | the server's policy module; adds `xymon_port_t` for port 1984 ([selinux.md](selinux.md)) | nothing equivalent |
| `xymon-client.te` | copied from `devel` | the client's policy module | nothing equivalent |
| `clientupdate` | written here | stands in for upstream's: a packaged client is updated by the package manager, not by a tarball its server pushes. Deleting upstream's instead would need `xymonclient.sh` patched, or every run logs the missing program | upstream's `clientupdate`; ours stays, as policy |
| `xymon.sysusers` | written here | declares the `xymon` user and group, which is packaging policy ([xymon#413](https://github.com/xymon-monitoring/xymon/pull/413) was closed on that ground) | nothing equivalent; stays |

## Gaps sent back upstream

The upstream pull requests this packaging waits on, and the build and install
compensations they would retire, are tracked with their state in one issue,
[xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109),
and nowhere else; README *Differences in 4.3.31* says what still differs on a
host until stable builds 4.3.32. `tests/docs.sh` and `tests/compensations.sh`
find the issue through this link, the one place its number is written.

A merged pull request's row stays, marked `merged`, until the change that
consumes it, and goes with that change. For a build feature that change waits
until the stable channel builds a release that has it. Until then the spec
uses the feature where the source has it and keeps its workaround for 4.3.31:
it sets `INSTALLSTATICWWWDIR` (xymon#414), and keeps the hand-rolled static
`mv`+`ln` loop that 4.3.31 needs.

## Where the packaging should eventually live

Once the spec is stable, the intent is to move it and the build workflow into
`xymon-monitoring/xymon`, the convention Debian packaging follows; this
repository would remain the publishing target. Upstream already carries two
unmaintained packagings, `rpm/` (which still installs SysV init scripts) and
`debian/`; deciding what happens to them is part of any move.

`rpm/terabithia/` archives, for provenance only and never built, the
reference spec and documentation from <https://repo.terabithia.org/rpms/xymon/>;
their source RPM is attached to the
[`terabithia-4.3.30-1-reference`](https://github.com/xymon-monitoring/xymon-rpm/releases/tag/terabithia-4.3.30-1-reference)
release.
