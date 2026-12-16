# Xymon RPM packages

Official RPM packaging for [Xymon](https://github.com/xymon-monitoring/xymon),
built from the upstream tree with **no source patches** — the spec has zero
`Patch:` lines. Anything Xymon itself needs is fixed upstream, not here.

> [!WARNING]
> **Highly experimental.** New packaging with no production use. Package
> layout, versioning, and repository structure may still change without
> notice — do not point production machines at it yet.

## Packages

| Package | Contents |
| --- | --- |
| `xymon` | the server; requires `xymon-client`, which it runs on itself |
| `xymon-client` | the client, on every host, the server included; ships `xymond_client` too, so a client can analyse thresholds locally (`--local`) |
| `xymon-devel` | headers, static libraries, and a pkg-config file (`xymon.pc`) for building modules; pulls in `pcre2-devel` |
| `xymon-tools` | optional server diagnostics, requiring `xymon` of the same build: xymonstackio, xymonlocator, xymonavailability, xymonloadhosts, xymonnetprobe, and their manual page `xymontools(1)` |

A server is a client with the server added: `xymon` requires `xymon-client`
of the same build, and each file belongs to one of the two. See
[docs/deployment-strategies.md](docs/deployment-strategies.md) for why, and
how Debian, Terabithia and FreeBSD packaged the same split.

`xymon-devel` and `xymon-tools` exist because Xymon's own build discards
both: `make install` ships no headers or libraries, and the tools it builds
are installed only by an opt-in `make install-tools`.

## Installing

**4.3.31 is the first release.** The stable channel carries it as `4.3.31-1`,
and the repo file enables that channel, so `dnf install xymon` works as soon as
the repo file is in place.

Snapshots of `main` and previews (see
[Previews](#previews-of-the-next-release-and-of-each-milestone)) have channels
of their own, shipped disabled because following a pre-release is a per-host
decision: each stanza has `enabled=0` and, in a comment, the command that
enables it. Enable one only to track something newer than the release.

Published for **x86_64 only**; do not install the repo file on aarch64 or any
other architecture. It enables the stable channel, which has no tree there,
and the 404 fails every `dnf` transaction on the machine, Xymon or not.

The procedures below fetch the repo file directly, with no package or URL to
look up. The landing page links the alternative, `xymon-release`: a small
package carrying the same file and the signing key, so rpm verifies the key
against the package's signature instead of you trusting it on first fetch.
Its filename carries a version, which ages, so it is linked there rather than
named here.

Packages and repository metadata are signed. Verify the key against this
fingerprint (see [docs/signing.md](docs/signing.md)):

```
Xymon Project (RPM signing key)
BD24 FB87 154D 561B 66F6  66DF 639D E923 AA08 904A
```

The server's web pages need a web server, which the packages do not pull
in: they require only `httpd-filesystem`, so another server can be
configured instead. For Apache, after `dnf install xymon`:

```sh
dnf install httpd && systemctl enable --now httpd
```

Every host runs the same unit, `xymonlaunch.service`, which picks the server
or client role by which package is installed. A client-only host sets the
server address (`XYMSRV`) in `/etc/xymon-client/xymonclient.cfg`, then runs
`systemctl enable --now xymonlaunch`. Changing a host's role is installing or
removing the server; a running service switches role by itself:

```sh
dnf install xymon     # promote a client to the server
dnf remove xymon      # demote a server to a client
```

Demoting also needs `XYMSRV` set afterwards. `dnf remove xymon-client` on a
server removes the server too, which requires it. Where every file lives, and
everyday admin tasks, are in [docs/admin-guide.md](docs/admin-guide.md).

**No in-place upgrade from the previous layout.** Up to the 4.3.32
snapshots of December 2026, `xymon` shipped the client tree itself and
conflicted with `xymon-client`. The new packages refuse to upgrade such a
server in place, and say so; nothing is changed. Back up `/etc/xymon` and
`/etc/xymon-client`, run `dnf remove xymon && dnf install xymon`, and put
your configuration back. A client-only host upgrades as usual.

### Snapshots, on EL 8, 9 and 10

```sh
# config-manager lives in dnf-plugins-core, which EL does not install by
# default. On a server this arrives anyway with epel-release; name it so a
# client-only host works too.
dnf install dnf-plugins-core

# Server only, and not where Xymon comes from -- these packages are in
# neither EPEL nor Fedora. It is for fping, which the server pulls and which
# no RHEL repository carries, neither base nor CRB.
dnf install epel-release

curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
dnf config-manager --set-enabled xymon-snapshot

dnf install xymon          # server
dnf install xymon-client   # client only
```

### Snapshots, on Fedora

`config-manager` takes a different argument under dnf5, and ships in
`dnf5-plugins` rather than in dnf5 itself. fping is in Fedora's base, so there
is no EPEL step at all.

```sh
# config-manager is a dnf5 plugin, recommended by dnf5 rather than required:
# present on a full Fedora install, absent on fedora-minimal and wherever
# install_weak_deps=false. Named the way dnf5 names it when it is missing.
dnf install 'dnf5-command(config-manager)'

curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
dnf config-manager setopt xymon-snapshot.enabled=1

dnf install xymon          # server
dnf install xymon-client   # client only
```

### Releases

The repo file enables the stable channel itself, so the `config-manager` line
goes, and on EL so does the reason a client-only host needed
`dnf-plugins-core`. Split by family because neither block runs whole on the
other family.

#### On EL 8, 9 and 10

```sh
# Server only, for fping -- see the snapshot block above.
dnf install epel-release

curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo

dnf install xymon          # server
dnf install xymon-client   # client only
```

#### On Fedora

```sh
curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo

dnf install xymon          # server
dnf install xymon-client   # client only
```

### Previews of the next release and of each milestone

A **preview** is a test build of an upcoming release: xymon's `main` plus the
open pull requests of that milestone and of the unreleased ones before it,
most not reviewed yet. A pull request that does not merge with the others is
left out; xymon-experimental's build report names it.
[xymon-experimental](https://github.com/xymon-monitoring/xymon-experimental/releases)
publishes a preview once its test lanes pass. For testing, not production.

| | Built from | Channel | Version, e.g. |
| --- | --- | --- | --- |
| release | an upstream `rel-X.Y.Z` tag | `xymon` (enabled) | `4.3.31-1` |
| snapshot | upstream `main`, nightly | `xymon-snapshot` | `4.3.32-0.202611091355git2dcad5d.…` |
| preview | a xymon-experimental preview | `xymon-preview-next`, `xymon-preview` | `4.3.32-0.preview3.…` |

Two preview channels, both shipped disabled. Enable **one**, and **not together
with `xymon-snapshot`**: a snapshot of the same version sorts above a preview,
so dnf would install the snapshot.

| Channel | Holds | Enable it to |
| --- | --- | --- |
| `xymon-preview-next` | the next release's previews alone: the lowest milestone with a preview and no release yet (4.3.32 today) | follow the release that is coming — **the usual choice** |
| `xymon-preview` | the 2 newest previews of every unreleased milestone | test a given milestone |

`xymon-preview-next` moves on to the following milestone by itself once the
release is in the stable channel, as Homebrew's `xymon-server-preview` does.

```sh
dnf config-manager --set-enabled xymon-preview-next      # dnf4: EL
dnf config-manager setopt xymon-preview-next.enabled=1   # dnf5: Fedora

dnf install xymon            # the next release's latest preview
```

```sh
dnf config-manager --set-enabled xymon-preview           # dnf4: EL
dnf config-manager setopt xymon-preview.enabled=1        # dnf5: Fedora

dnf install xymon            # the newest milestone's latest preview
dnf install xymon-4.3.32     # 4.3.32's latest preview
```

`config-manager` needs `dnf-plugins-core` (EL) or `dnf5-command(config-manager)`
(Fedora), as in the snapshot procedures above. A preview's `Release` starts with
`0.`, so when its milestone is released, `X.Y.Z-1` in the stable channel
outranks every preview of it.

A preview reaches the channels through the nightly **previews** workflow
(01:47 UTC, often started hours later by GitHub). It takes the newest
published preview of each unreleased milestone not in the channel yet, and
builds it like `main`: every target, signed, with the same tests, except
`upgrade.sh` from the snapshot channel, which a preview would read as a
downgrade. A preview superseded the
same day is skipped; a failed build is tried again the next night.

### Trying a snapshot without a host

A container is enough to try a snapshot or a preview, if it runs systemd.
The scriptlets that enable and reload services are guarded on
`/run/systemd/system`, so without an init they are skipped and what you wanted
to try never runs. The `fedora:44` image ships no systemd; derive one that
has it, as CI does:

```sh
docker build -t fedora-systemd - <<'EOF'
FROM fedora:44
RUN dnf -y install systemd && dnf clean all
CMD ["/usr/lib/systemd/systemd"]
EOF
docker run -d --name snap --hostname xy-snap --privileged --cgroupns=host \
  -v /sys/fs/cgroup:/sys/fs/cgroup:rw fedora-systemd
docker exec -it snap bash
# then the Fedora procedure above, unchanged, inside the container
```

**Install Xymon inside the running container, not in a `Dockerfile`.** `%post`
writes `XYMONSERVERHOSTNAME` from the hostname it sees. In an image build that
is the builder's, frozen into the layer, and the server then monitors a
machine that does not exist. In a running container it reads the real one.
An image is the right shape for deploying rather than trying, and wants an
entrypoint that redoes the host-specific configuration at start;
[roadmap.md](docs/roadmap.md) has the detail.

## Targets

| Target | Container | Published |
| --- | --- | --- |
| `el8` | `almalinux:8` | yes |
| `el9` | `almalinux:9` | yes |
| `el10` | `almalinux:10` | yes |
| `fc43` | `fedora:43` | yes |
| `fc44` | `fedora:44` | yes |
| `stream9` | `quay.io/centos/centos:stream9` | no — canary |
| `stream10` | `quay.io/centos/centos:stream10` | no — canary |
| `fedora-rawhide` | `fedora:rawhide` | no — canary |

EL builds run on AlmaLinux, a rebuild of *released* RHEL, so they cannot
need a symbol version RHEL lacks. The dist tag carries no vendor marker, so
an `.el8` package runs on RHEL, Rocky, Oracle and Alma alike. CentOS Stream
previews the next RHEL minor, so it is a canary alongside rawhide: allowed
to fail, never published. Images are pinned so a moving tag cannot silently
change the dist tag. Fedora is carried at N and N-1.

## Layout

```
rpm/xymon.spec      the spec; no patches (map: docs/spec-structure.md)
rpm/xymon-release.spec  the bootstrap repo/key package (noarch, no dist tag)
rpm/sources/        runtime integration (unit, drop-ins, logrotate, sysusers, ...)
rpm/terabithia/     archived reference material, not built
build/              publish.sh signs and folds packages into the published tree;
                    mkrepofile.sh and mkindex.sh generate the .repo file and index
docs/               admin-guide, deployment-strategies, upstream, signing,
                    selinux, spec-structure, build-pipeline, testing, roadmap
tests/              see Testing
```

## Versioning

Four channels, which must sort correctly or dnf does the wrong thing silently;
`xymon-preview-next` holds a subset of `xymon-preview`'s packages.

| Built from | Version | Release |
| --- | --- | --- |
| tag `rel-X.Y.Z` | `X.Y.Z` | `<n>%{?dist}`, default `1` |
| `main` | upstream's `include/version.h`, without its `-dev` | `0.<datetime>git<sha>.<pkgdate>p<pkgsha>%{?dist}` |
| tag `preview-X.Y.Z-N` (xymon-experimental) | `X.Y.Z` | `0.preview<N>.<pkgdate>p<pkgsha>%{?dist}` |

A snapshot is a *pre-release of the next version* (`Release` starts with
`0.`). It names the upstream commit, then the last commit here that could
change a package: one touching `rpm/`, `build/` or `.github/`. That second
pair matters because a published NEVRA is immutable: without it a
packaging-only fix rebuilds the same NEVRA and never ships. Keying on `HEAD`
instead would mint a new NEVRA for every docs commit, so docs-only pushes
skip the build. The two datetimes (UTC, to the minute) do the ordering:
rpm compares the shas as text, which means nothing. Until Nov 2026 the
upstream half was a date alone, so two commits of one day were ordered by
their shas. Twelve digits outrank those eight, so the old builds upgrade.

```
4.3.30-1
 -> 4.3.31-0.202607300915git3a07523.202607301210pab12cd3   upgrade
 -> 4.3.31-0.202607301640gitdeadbee.202607301210pab12cd3   upgrade (upstream moved)
 -> 4.3.31-0.202607301640gitdeadbee.202608011535p9f8e7d6   upgrade (packaging moved)
 -> 4.3.31-1                                               upgrade (release lands)
```

Snapshot users are absorbed into the stable channel when the release lands.
Once xymon tags `rel-X.Y.Z`, the nightly `previews` workflow builds it into
the stable channel. It does so only for a milestone xymon-experimental has
published a preview of; otherwise the build has to be dispatched by hand.
A packaging-only fix to a *released* version ships by re-dispatching the same
tag with `releasenum` bumped, giving `X.Y.Z-2`. `tests/vercmp.sh` asserts all
of this in CI.

A snapshot's `Version` is the one upstream's `include/version.h` names:
`4.3.32-dev` since the 4.3.31 release, because xymon's `RELEASING.md` bumps it
after each release. `tests/vercmp.sh` fails a build of `main` whose version is
not ahead of the newest release tag, so a missed bump cannot strand snapshot
users below the stable build.

### Commit documentation separately

Documentation is `**.md` and `docs/**`. Everything else is code — **including
comments inside `rpm/`, `build/` and `.github/`**, because the packaging half
of the version is keyed on those paths: a comment-only edit there mints a new
NEVRA for a byte-identical package. `tests/` is not, so a tests-only edit
mints no NEVRA.

The build skips only when the *whole push* is documentation: GitHub matches
`paths-ignore` per push, not per commit. Splitting commits does not by itself
save a build, but split them anyway: it keeps history revertable and makes a
free docs-only push possible.

## Retention

The stable channel keeps everything forever: people pin versions and roll
back. The snapshot channel keeps the newest **10 upstream commits** per
directory, and of each only its newest packaging rebuild, to stay within
GitHub Pages limits. The **build** workflow can override the number for one
run with `snapshot_keep`, or republish the channel from that run alone with
`snapshot_reset`.

Counting upstream commits rather than published runs is what makes those slots
worth having. Rolling back on a snapshot channel means going back to a
different state of Xymon; an older packaging of the state you already have is
not that. So a morning of packaging merges can no longer spend every slot on
one upstream commit.

The preview channel keeps the newest **2 previews** of each unreleased
milestone per directory, each in its newest packaging rebuild only
(`XYMON_PREVIEW_KEEP` in `build/publish.sh`). A milestone's previews go once
its release is in the stable channel. `xymon-preview-next` is rebuilt from
those on every publish.

Pruning removes whole builds, never single packages: every package of a build
goes together, or the repo resolves to a missing dependency. Each removal is
named in the publish log, with which rule dropped it.

## Known gaps

Runtime shortfalls waiting on upstream: what each one means on a host. Where
each upstream pull request stands is tracked in
[xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109),
with the build and install gaps this packaging compensates for.

- **The preprocessor channel is still dropped** — `CPPFLAGS`, where Debian's
  `dpkg-buildflags` ships `_FORTIFY_SOURCE`. Fedora and EL fold FORTIFY into
  `CFLAGS`, so RPM builds are covered and this is a Debian gap, tracked in
  [xymon#444](https://github.com/xymon-monitoring/xymon/issues/444). The RPM
  half closed with
  [xymon#163](https://github.com/xymon-monitoring/xymon/pull/163); the spec's
  `%build` says how.
- `/run/xymon`, which `xymon-tmpfiles.conf` creates, holds the server's
  pidfiles and `xymond_rrd`'s control sockets only from 4.3.32:
  [xymon#219](https://github.com/xymon-monitoring/xymon/pull/219) added
  `XYMONRUNDIR`, which the spec sets. It merged on upstream `main` on
  8 Nov 2026 and is in no release yet: snapshots built since then and 4.3.32
  previews have it. The 4.3.31 release keeps them in the log directory and
  `/var/lib/xymon/tmp`. The client does not use it. An upgrade keeps the
  `xymonserver.cfg` already installed, which has no `XYMONRUNDIR` when it
  dates from 4.3.31, so `%post` adds the line to it when it is missing.
- `ExecReload` sends `SIGHUP`, which `xymonlaunch` acts on itself but does not
  relay to its children until
  [xymon#172](https://github.com/xymon-monitoring/xymon/pull/172), so use
  `systemctl restart` to reach the daemons; the logrotate `copytruncate` sits
  behind the same gate.
- On an SELinux-enforcing host, `%post` loads the packages' policy modules
  and `%posttrans` labels the daemons, the CGIs, the web and RRD trees and
  port 1984. The labeling runs only when `semanage` is installed: a default
  `dnf install` brings it as a weak dependency, an `rpm -i` does not.
  Validated on AlmaLinux 8, 9 and 10 and Fedora 44; CI runs nothing
  enforcing. Xymon does not run under the `mls` policy. The modules
  still carry unused `httpd_cache_t` rules for `/var/cache/xymon`: `rep` and
  `snap` live there but are labeled `httpd_sys_rw_content_t`.
  Details, and how to report a denial, in [docs/selinux.md](docs/selinux.md).
- `XYMONSERVERHOSTNAME` is baked as `localhost` and rewritten from `uname -n`
  in `%post`, because a package must not carry the build host's name.

## Testing

How the suites are layered and how to run one is in
[docs/testing.md](docs/testing.md); the full pipeline is in
[docs/build-pipeline.md](docs/build-pipeline.md).

Every build runs `rpmspec -P` (a lua scriptlet with a `#` comment fails the
spec parse), `vercmp.sh` on the `Release` strings, and three suites over the
built rpms:

| | |
| --- | --- |
| `vercmp.sh` | the version ordering above, snapshots and previews included |
| `packages.sh` | the server requiring the client of its build, no file in both packages, the unit only in the client, each role owning only its drop-in and the server's kill winning when both are installed, no host waiting for the network, no config under `/usr`, the three packages of a server upgrade carrying the refusal of the previous layout |
| `install.sh` | installs the client alone, promotes it with `dnf install xymon`, serves the URLs — static content through its symlinks, a 404 for a missing file, the secure CGI answering 401 — then demotes it with `dnf remove xymon` |
| `publish.sh` | publishes into a temporary tree with a throwaway key: the stable channel usable before its first release, snapshots and previews each in their channel, a NEVRA never overwritten, both retentions dropping whole builds, `xymon-preview-next` holding the lowest unreleased milestone and moving on after a release, a reset sparing stable |

Three more run on one EL and one Fedora target. Publishing waits on all of
them, and on the `lint` job:

| | |
| --- | --- |
| `systemd.sh` | under a real init (the only place scriptlets test, since without PID 1 every `systemctl` is swallowed by `\|\| :`) — enablement, promotion and demotion switching the running role, a reinstall that leaves the service running, drop-ins and teardown |
| `upgrade.sh` | installs the published build. On the current layout it seeds admin state, upgrades to this build and proves nothing was lost — the only suite starting from a non-empty root, so the only one exercising `%pretrans`. On the previous layout it proves the upgrade is refused with nothing changed, and that removing and reinstalling works |
| `monitoring.sh` | starts a server, lets its own client report, and asserts the data is analysed into `cpu`, `disk`, `memory` and `procs` — with the board checked *before* any client runs, so a query that always returns something cannot pass |

The last one earned its place immediately. A fresh install shipped `hosts.cfg`
naming `localhost` while the server's own client reported under `uname -n`, and
`xymond_client` silently discards a report whose host it cannot find. The host
stayed green from the network tests while no threshold was ever evaluated.

Two more run on their own workflow, `docs-drift.yml`: nightly, and on every
push to `main` that touches the docs, the specs or a checker.

- `compensations.sh` checks that every `xymon#NNN` the spec cites is still
  held by a tracker.
- `docs.sh` checks that [docs/upstream.md](docs/upstream.md) still matches the
  source: the PR table's states, that every file its provenance table calls
  copied from `devel` still compares equal, and that the PRs named
  order-independent are exactly the open ones.

They report drift without gating publishing: a stale sentence is worth a red
run, not a held release. Separately, the build workflow rebuilds `main`
nightly as an upstream drift detector: a moved install path or configure flag
goes red the next day rather than at the next release.

## Building a branch or a pull request

Actions → **build** → *Run workflow* with a ref: `main` (default), `devel`,
`pr/163`, `preview-4.3.32-1`, or any sha or tag. Only three kinds of ref
publish; everything else produces downloadable artifacts only:

- `main`;
- a dispatched `rel-*` tag, which is the release flow;
- a dispatched `preview-*` tag from xymon-experimental, unless its release
  there is still a draft; it goes to `xymon-preview` and, for the next
  release, `xymon-preview-next`.

The run logs the exact commit built. The `releasenum` input re-releases a tag
with packaging fixes (see Versioning).

## Building locally

```sh
dnf -y install rpm-build rpmdevtools dnf-plugins-core
# On EL, rrdtool-devel and c-ares-devel need EPEL and CRB (PowerTools on EL8):
dnf -y install epel-release
dnf config-manager --set-enabled crb || dnf config-manager --set-enabled powertools
rpmdev-setuptree
# The 4.3.31 release; for the next version, check out main and use the
# version in its include/version.h, without the -dev.
git clone --branch rel-4.3.31 https://github.com/xymon-monitoring/xymon.git src
git -C src archive --format=tar --prefix=xymon-4.3.31/ HEAD \
  | gzip -9 > ~/rpmbuild/SOURCES/xymon-4.3.31.tar.gz
cp rpm/sources/* ~/rpmbuild/SOURCES/
dnf -y builddep rpm/xymon.spec
rpmbuild -ba rpm/xymon.spec --define 'baseversion 4.3.31'
```

## Contributing

Changes go through a pull request. The rules are in
[CONTRIBUTING.md](CONTRIBUTING.md). It first settles which repository a change
belongs in, since this one is not always the answer. It then covers how a
title and a description are written, when a change may merge without a
review, and what counts as saying how you tested it. [AGENTS.md](AGENTS.md)
adds what a coding agent needs on top of those, and `CLAUDE.md` imports it for
Claude Code.

## Relationship to upstream

Packaging lives here so it can iterate without a review round per change; the
intent is to move it into `xymon-monitoring/xymon` once the spec is stable.
What `rpm/sources/` contains and why, the upstream PRs that would let the spec
drop its workarounds, and that plan in full are in
[docs/upstream.md](docs/upstream.md).

## License

This repository's own work — the specs, the build, publish and test
scripts, the workflows, the documentation and the `rpm/sources/` files
written here — is GPL-2.0-or-later. The `LICENSE` file is the GPL version 2
text that applies.

Two things keep their own terms:

- **Xymon itself**, which the packages contain, is GPL version 2 with an
  explicit exemption for linking with OpenSSL, and includes a few files
  under BSD-like terms or in the public domain; its `README` and `COPYING`
  say which. The `License:` tag in `rpm/xymon.spec` describes that, not
  this repository.
- **The `rpm/sources/` files copied or adapted from Xymon's `devel` branch**
  keep Xymon's GPL version 2. [docs/upstream.md](docs/upstream.md) says which
  files those are.
