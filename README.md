# Xymon RPM packages

Official RPM packaging for [Xymon](https://github.com/xymon-monitoring/xymon),
built from the upstream tree with **no source patches**: the spec has no
`Patch:` line, and anything Xymon itself needs is fixed upstream.

> [!WARNING]
> **Highly experimental.** New packaging with no production use. Package
> layout, versioning, and repository structure may still change without
> notice — do not point production machines at it yet.

## Packages

| Package | Contents |
| --- | --- |
| `xymon-client` | the client, its configuration (`/etc/xymon-client`) and the one service, `xymonlaunch.service`; install it on every host, the server included. It ships `xymond_client` too, so a client can evaluate thresholds locally (`--local`) |
| `xymon` | the server: server tree, web pages, `/etc/xymon`. Requires `xymon-client` of the same build; no file is in both packages |
| `xymon-devel` | headers, static libraries and `xymon.pc` for building modules; pulls in `pcre2-devel` and `openssl-devel`, which the libraries need to link |
| `xymon-tools` | optional server diagnostics (xymonstackio, xymonlocator, xymonavailability, xymonloadhosts, xymonnetprobe, `xymontools(1)`); requires `xymon` of the same build |

The last two collect what Xymon's own `make install` leaves out. Why the
split, and how Debian, Terabithia and FreeBSD did it: [docs/deployment-strategies.md](docs/deployment-strategies.md).

## Installing

**x86_64 only.** Do not install the repo file on another architecture: the
stable channel has no tree there, and the 404 fails every `dnf` transaction
on the machine, Xymon or not.

The repo file defines four channels. Only `xymon`, the stable one, is
enabled; it carries the releases, the first being `4.3.31-1`. The others,
`xymon-snapshot` and the two [previews](#previews) channels, ship disabled,
each with the command that enables it in a comment.

Packages and repository metadata are signed. Verify the key against this
fingerprint (see [docs/signing.md](docs/signing.md)):

```
Xymon Project (RPM signing key)
BD24 FB87 154D 561B 66F6  66DF 639D E923 AA08 904A
```

The procedures below fetch the repo file directly. The landing page also
links `xymon-release`, a package carrying the file and the key. Installing it
trusts the key it carries, as fetching the file does, so check the fingerprint
above either way.

### Releases

On EL 8, 9 and 10:

```sh
# Server only: EPEL for fping, which no RHEL repository carries. On RHEL itself,
# install https://dl.fedoraproject.org/pub/epel/epel-release-latest-N.noarch.rpm
# (N = 8, 9 or 10) instead.
dnf install epel-release
curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
dnf install xymon             # server; pulls in xymon-client, its own client
dnf install xymon-client      # client only
```

On Fedora:

```sh
curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
dnf install xymon             # server; pulls in xymon-client, its own client
dnf install xymon-client      # client only
```

### Snapshots of `main`

On EL 8, 9 and 10:

```sh
dnf install dnf-plugins-core  # config-manager; EL does not install it by default
dnf install epel-release      # server only, for fping
curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
dnf config-manager --set-enabled xymon-snapshot
dnf install xymon             # server; pulls in xymon-client, its own client
dnf install xymon-client      # client only
```

On Fedora:

```sh
dnf install 'dnf5-command(config-manager)'  # absent on fedora-minimal
curl -fsSLo /etc/yum.repos.d/xymon.repo \
  https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
dnf config-manager setopt xymon-snapshot.enabled=1
dnf install xymon             # server; pulls in xymon-client, its own client
dnf install xymon-client      # client only
```

### After installing

The web pages need a web server, which the packages do not pull in (they
require only `httpd-filesystem`, so any server can be configured). For
Apache, after `dnf install xymon`:

```sh
dnf install httpd && systemctl enable --now httpd
```

Every host runs the one unit, `xymonlaunch.service`; it runs the server role
when `xymon` is installed and the client role otherwise. Installing `xymon`
enables it. On a client-only host, set the server address (`XYMSRV`) in
`/etc/xymon-client/xymonclient.cfg`, then `systemctl enable --now xymonlaunch`.
At start the client role waits until `XYMSRV` answers a ping, at most
`XYMONCLIENT_WAIT` seconds (default 90, 0 for none; in
`/etc/sysconfig/xymon-client`); no host waits for `network-online.target`.

To change a host's role, install or remove the server; a running service
switches role by itself:

```sh
dnf install xymon     # promote a client to a server
dnf remove --noautoremove xymon   # demote a server to a client; then set XYMSRV
```

SELinux: `%post` tries to load the policy modules, and `%posttrans` labels
what the packages install when `semanage` is present. This layout has not been tested
under enforcing yet; details, and reporting a denial, in
[docs/selinux.md](docs/selinux.md).

`--noautoremove` matters: a server installed with `dnf install xymon` has
`xymon-client` recorded as a dependency, and a plain `dnf remove xymon` would
remove it too, leaving no Xymon at all. `dnf remove xymon-client` on a server
removes the server too. File
locations and everyday tasks are in [docs/admin-guide.md](docs/admin-guide.md).

**Servers on the previous layout cannot upgrade in place.** In the stable
4.3.31 packages, and in snapshots and previews whose packaging predates
[xymon-rpm#158](https://github.com/xymon-monitoring/xymon-rpm/pull/158)
(16 December 2026; the 4.3.32 previews published so far included),
`xymon` shipped the client tree itself and conflicted with `xymon-client`.
The new packages refuse to upgrade such a server and leave it as it is. Back
up `/etc/xymon` and `/etc/xymon-client`, run `dnf remove xymon && dnf install
xymon && systemctl enable --now xymonlaunch`, and restore your configuration
([admin guide](docs/admin-guide.md#upgrading-from-the-previous-layout)).
Client-only hosts upgrade normally.

### Previews

A **preview** is a test build of an upcoming release, published by
[xymon-experimental](https://github.com/xymon-monitoring/xymon-experimental/releases):
xymon's `main` plus the open, mostly unreviewed pull requests of that
milestone and the unreleased ones before it (one that does not merge is left
out, and named in the build report). For testing, not production.

| Channel | Holds | Enable it to |
| --- | --- | --- |
| `xymon-preview-next` | the previews of the next release only (the lowest unreleased milestone that has one: 4.3.32 today); moves to the following milestone once the release is in the stable channel | follow the coming release — **the usual choice** |
| `xymon-preview` | the 2 newest previews of every unreleased milestone | test a given milestone |

Enable **one**, and never together with `xymon-snapshot`: a snapshot of the
same version sorts above a preview, so dnf would install the snapshot.
`config-manager` is needed as for snapshots.

```sh
dnf config-manager --set-enabled xymon-preview-next      # EL (dnf4)
dnf config-manager setopt xymon-preview-next.enabled=1   # Fedora (dnf5)
dnf install xymon                # the next release's latest preview
# or
dnf config-manager --set-enabled xymon-preview           # EL (dnf4)
dnf config-manager setopt xymon-preview.enabled=1        # Fedora (dnf5)
dnf install xymon                # the newest milestone's latest preview
dnf install xymon-4.3.32         # 4.3.32's latest preview
```

A milestone's release, `X.Y.Z-1`, outranks all its previews. The nightly
**previews** workflow (01:47 UTC) builds each new preview like `main`, with
the same tests except the upgrade from a snapshot, and retries a failed one
the next night.

### Trying a snapshot without a host

A container works if it runs systemd: the scriptlets that enable and reload
services are skipped without `/run/systemd/system`. The `fedora:44` image
has no systemd, so derive one, as CI does:

```sh
docker build -t fedora-systemd - <<'EOF'
FROM fedora:44
RUN dnf -y install systemd && dnf clean all
CMD ["/usr/lib/systemd/systemd"]
EOF
docker run -d --name snap --hostname xy-snap --privileged --cgroupns=host \
  -v /sys/fs/cgroup:/sys/fs/cgroup:rw fedora-systemd
docker exec -it snap bash
# then the Fedora procedure above, inside the container
```

**Install Xymon in the running container, not in a `Dockerfile`:** `%post`
writes the host name it sees into the server's configuration, and in an image
build that is the builder's. Deploying as an image: [xymon-rpm#169](https://github.com/xymon-monitoring/xymon-rpm/issues/169).

## Targets

| Target | Container | Published |
| --- | --- | --- |
| `el8`, `el9`, `el10` | `almalinux:8`, `:9`, `:10` | yes |
| `fc43`, `fc44` | `fedora:43`, `fedora:44` | yes |
| `stream9`, `stream10` | `quay.io/centos/centos:stream9`, `:stream10` | no — canary |
| `fedora-rawhide` | `fedora:rawhide` | no — canary |

EL packages are built and tested on AlmaLinux, which aims at binary
compatibility with RHEL; CI does not install them on RHEL, Rocky or Oracle
Linux. Canaries may fail and are never published.

## Layout

```
rpm/xymon.spec          the spec; no patches (map: docs/spec-structure.md)
rpm/xymon-release.spec  the repo file and key package (noarch, no dist tag)
rpm/sources/            runtime integration (unit, drop-ins, logrotate, sysusers, ...)
rpm/terabithia/         archived reference material, not built
build/                  publish.sh signs and publishes; mkrepofile.sh and
                        mkindex.sh write the .repo file and the landing page
docs/                   admin guide, design notes, pipeline, testing
tests/                  see Testing
```

## Versioning

| Built from | Version | Release |
| --- | --- | --- |
| tag `rel-X.Y.Z` | `X.Y.Z` | `<n>%{?dist}`, default `1` |
| `main` | upstream's `include/version.h`, without its `-dev` | `0.<datetime>git<sha>.<pkgdate>p<pkgsha>%{?dist}` |
| tag `preview-X.Y.Z-N` (xymon-experimental) | `X.Y.Z` | `0.preview<N>.<pkgdate>p<pkgsha>%{?dist}` |

A snapshot or preview is a pre-release (`Release` starts with `0.`), so the
release `X.Y.Z-1` outranks it and dnf moves its users to the stable build.
The second pair names the last commit here touching `rpm/`, `build/` or
`.github/`: a published NEVRA is never rewritten, so a packaging-only fix
needs a new one. The UTC datetimes order the builds; the shas do not.

```
4.3.31-1
 -> 4.3.32-0.202612010915git3a07523.202612011210pab12cd3   upgrade
 -> 4.3.32-0.202612011640gitdeadbee.202612011210pab12cd3   upgrade (upstream moved)
 -> 4.3.32-0.202612011640gitdeadbee.202612021535p9f8e7d6   upgrade (packaging moved)
 -> 4.3.32-1                                               upgrade (release lands)
```

The nightly previews workflow builds a new `rel-X.Y.Z` tag into the stable
channel, but only for a milestone xymon-experimental published a preview of;
otherwise dispatch it by hand. A packaging fix to a release is the same tag
dispatched with `releasenum` bumped (`X.Y.Z-2`). `tests/vercmp.sh` asserts
the ordering, and fails a `main` build whose version is not ahead of the
newest release tag.

A push touching only `**.md` and `docs/**` builds nothing; any other path
builds, and a change in `rpm/`, `build/` or `.github/`, comments included,
mints a new NEVRA. So push documentation separately.

## Retention

| Channel | Keeps |
| --- | --- |
| `xymon` (stable) | everything, so hosts can pin and roll back |
| `xymon-snapshot` | the newest 10 upstream commits per directory, each in its newest packaging rebuild |
| `xymon-preview` | the newest 2 previews per unreleased milestone per directory, newest rebuild each; none once the release is stable, or once the milestone is closed without one |
| `xymon-preview-next` | rebuilt from `xymon-preview` on every publish |

Pruning removes whole builds, never single packages; the publish log names
each. A manual **build** run can override the snapshot count once
(`snapshot_keep`) or republish the snapshot channel from itself alone
(`snapshot_reset`).

## Differences in 4.3.31

The stable channel builds 4.3.31; snapshots and previews build 4.3.32, which
behaves differently on two points. This section goes once stable builds
4.3.32. Upstream changes the spec relies on, such as
[xymon#163](https://github.com/xymon-monitoring/xymon/pull/163) for the
distribution's hardening flags, are tracked in
[xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109).

- **`/run/xymon`.** 4.3.31 keeps the server's pidfiles and `xymond_rrd`'s
  control sockets in `/var/log/xymon` and `/var/lib/xymon/tmp`; from 4.3.32
  they are in `/run/xymon`
  ([xymon#219](https://github.com/xymon-monitoring/xymon/pull/219)). An
  upgrade adds `XYMONRUNDIR` to a kept `xymonserver.cfg` that lacks it.
- **Reload.** On 4.3.31 `systemctl reload` stops at `xymonlaunch`: use
  `systemctl restart`. From 4.3.32
  [xymon#172](https://github.com/xymon-monitoring/xymon/pull/172) passes
  `SIGHUP` on to the tasks `tasks.cfg` marks `SENDHUP`.

## Testing

How to run a suite: [docs/testing.md](docs/testing.md); the pipeline:
[docs/build-pipeline.md](docs/build-pipeline.md). Every target runs
`rpmspec -P` and the first four suites; `el10` and `fc44` also run the last
three. Publishing waits on all of them and on the `lint` job.

| Suite | Asserts |
| --- | --- |
| `vercmp.sh` | the version ordering above, snapshots and previews included |
| `packages.sh` | the server is the client plus the server, no file in both; one unit, from the client; each role's drop-in; enablement policy; no wait for the network; the refusal of the previous layout |
| `install.sh` | client alone, promotion, the web URLs (static content, a 404, the secure CGI answering 401), a module linked with `xymon.pc`, demotion, including of a server installed with `dnf install xymon` |
| `publish.sh` | publishing into a temporary tree with a throwaway key: channels, immutable NEVRAs, both retentions, `xymon-preview-next`, reset |
| `systemd.sh` | under a real init: a fresh client stays down, waits for its server, promotion and demotion switch the running role, reinstall, teardown, httpd reload |
| `upgrade.sh` | from the published build: admin state survives the upgrade; from the previous layout, the refusal changes nothing and remove-and-reinstall works |
| `monitoring.sh` | a server's own client's data reaches `cpu`, `disk`, `memory` and `procs` |

`docs-drift.yml` runs `compensations.sh` (every `xymon#NNN` the spec cites is
tracked) and `docs.sh` ([docs/upstream.md](docs/upstream.md) matches the
upstream source) nightly and on pushes to `main` touching the docs, specs or
checkers; they do not gate publishing. The nightly build of `main` catches
an upstream change to an install path or configure flag the next day.

## Building a branch or a pull request

Actions → **build** → *Run workflow* with a ref: `main` (default), `devel`,
`pr/<number>`, `preview-4.3.32-1`, or any sha or tag. The run logs the exact
commit built. Only `main`, a `rel-*` tag (the release flow) and a
`preview-*` tag whose xymon-experimental release is not a draft publish
(previews to `xymon-preview` and, for the next release, `xymon-preview-next`);
anything else gives downloadable artifacts only.

## Building locally

```sh
dnf -y install rpm-build rpmdevtools dnf-plugins-core
# On EL, rrdtool-devel and c-ares-devel need EPEL and CRB (PowerTools on EL8;
# on RHEL, subscription-manager repos --enable codeready-builder-for-rhel-N-x86_64-rpms):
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

Changes go through a pull request; see [CONTRIBUTING.md](CONTRIBUTING.md),
and [AGENTS.md](AGENTS.md) for coding agents. The packaging is meant to move
into `xymon-monitoring/xymon` once the spec is stable;
[docs/upstream.md](docs/upstream.md) has the plan and the upstream pull
requests that would remove the spec's workarounds.

## License

This repository's own work (specs, scripts, workflows, documentation, and
the `rpm/sources/` files written here) is GPL-2.0-or-later; `LICENSE` is the
GPL version 2 text. Two things keep their own terms:

- **Xymon itself**, which the packages contain: GPL version 2 with an
  OpenSSL linking exemption, plus a few BSD-like or public-domain files (its
  `README` and `COPYING` say which). The spec's `License:` tag,
  `GPL-2.0-only`, is Xymon's, not this repository's.
- **The `rpm/sources/` files copied or adapted from Xymon's `devel`
  branch** keep Xymon's GPL version 2; [docs/upstream.md](docs/upstream.md)
  lists them.
