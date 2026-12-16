# Deployment strategies: how Xymon packagings split server and client

Upstream's `./configure --server` build produces the server *together with*
its client tree (`XYMONCLIENTHOME = $(XYMONTOPDIR)/client`), because the
server monitors itself through it. The `--client` build differs only by
`-DCLIENTONLY`, which strips server-only code; its client has nothing the
server build's lacks. A fleet wants one server and many client-only hosts,
so each packaging decides what a "client package" is.

## Debian: split one build, re-attach with a dependency

One `--server` build. The client tree goes into `xymon-client`, and `xymon`
pulls it back with `Depends: xymon-client (>= 4.3.30-2)`, so a server ends
up with the tree the build made. One `/etc/xymon` holds both roles' config.
`xymond_client` lives in `client/bin` (Debian #903614), and seven links in
`server/bin` point into `client/bin`.

The cost is at runtime: two services, `xymon` and `xymon-client`, and the
client one carries a guard so it does not double-report on a server. Since
4.3.30-4 (trixie) each is a systemd unit beside its SysV script; the unit's
guard is `ExecCondition=test ! -x /usr/lib/xymon/server/bin/xymond`, the
script's `[ -x /usr/lib/xymon/server/bin/xymond ] && exit 0`.

## Terabithia: self-contained server, standalone client

Two builds (a client build set aside, then a server build). The server
package embeds its own client and declares no relation to `xymon-client`.
The exclusion is implicit: both ship `/usr/bin/xymon`, `/usr/sbin/xymonlaunch`
and others, so rpm refuses to install both with raw file-conflict errors.
Both use the same unit name, so no guard is needed. The scriptlets carry
literal "this is a hack" comments.

## FreeBSD: two ports, no relationship

Two independent ports and builds. `xymon-client` is a real `CLIENTONLY=yes`
build; `xymon-server` drops `client`/`install-client` from its build.
Different paths, co-installable, separate rc scripts. Nothing stops both
running, or a server running with no client: coordination is the admin's.

## This packaging: Debian's split, one unit

- **One `--server` build**; both packages ship from it.
- **`xymon-client` on every host**: the client tree, its configuration in
  `/etc/xymon-client`, and the unit. **`xymon` adds the server** and
  `Requires: xymon-client` of the same version-release. No file is in both
  packages. The server tree keeps upstream's own copies of the programs both
  trees install (`xymonlaunch`, `xymoncmd`, `xymon`, …), with the server's
  compiled-in home; only `xymond_client` is a link, from `server/bin` into
  `client/bin`.
- **One unit, `xymonlaunch.service`**, shipped by `xymon-client`. Its
  `ExecStart` runs `xymonlaunch-run`, which runs the server tree's
  `xymonlaunch` when the server's drop-in `server.conf` exists and the
  client's otherwise, in the foreground. `server.conf` sets
  `KillMode=process` and `SendSIGKILL=no`, so xymond's children finish their
  checkpoints on stop. Double-reporting cannot happen, so there is no guard.
- **No host waits for `network-online.target`**: a wait in the client's
  drop-in would reach every server too, and a later drop-in cannot remove a
  dependency. The client role instead waits in `xymonlaunch-run` until its
  server answers a ping (at most `XYMONCLIENT_WAIT` seconds, 90 by default).
- **Role change is `dnf install xymon` / `dnf remove xymon`.** The
  scriptlets act on install, upgrade and erase. Installing the server
  applies its enable preset and restarts a running client into the server
  role; removing it stops the server, then starts the client role if the
  unit is enabled. An upgrade changes no role.

From 20 Aug 2026 (`1141ee2`) `xymon` was self-contained: it shipped the
client tree, its config and the unit, and conflicted with `xymon-client`,
which shipped the same files again, so every client file had two owners.
The current layout keeps its single unit and returns to the dependency.
Servers from that layout are refused an in-place upgrade; the admin removes
and reinstalls ([admin-guide.md](admin-guide.md) *Upgrading from the
previous layout*).

## Side by side

| | Debian | Terabithia | FreeBSD | here |
| --- | --- | --- | --- | --- |
| Builds | 1 | 2 | 2 | 1 |
| Server self-contained | no | yes | no (ships no client) | no |
| Server ↔ client relation | `Depends` | implicit conflict | none | `Requires:` same build |
| Server on a client host | layers on top | fails, file conflicts | coexists silently | layers on top |
| Units | 2 + guard | 1 | 2 rc scripts | 1, no guard |
| Double-reporting | guarded | impossible | possible | impossible |
| Role change | maintainer scripts | scriptlet hacks | manual | `dnf install`/`remove xymon` |

## Where the files land

Upstream installs everything under one `XYMONTOPDIR`, `server/` and
`client/` side by side, and leaves each packager to decide how far to bend
towards the FHS.

| | here | Debian | Terabithia | FreeBSD (`…` = `${PREFIX}/www`) |
| --- | --- | --- | --- | --- |
| Server config | `/etc/xymon/` | `/etc/xymon/` | `/etc/xymon/` | `…/xymon/server/etc/` |
| Client config | `/etc/xymon-client/` | `/etc/xymon/` | `/etc/xymon-client/` | `…/xymon/client/etc/` |
| Server binaries | `/usr/lib/xymon/server/bin/` | same | `/usr/libexec/xymon/`, `/usr/sbin/` | `…/xymon/server/bin/` |
| Client binaries | `/usr/lib/xymon/client/bin/` | same | `/usr/libexec/xymon-client/` | `…/xymon/client/bin/` |
| Static web assets | `/usr/share/xymon/www/` | `/usr/share/xymon/` | `/usr/share/xymon/static/` | `…/xymon/server/www/` |
| Generated pages | `/var/lib/xymon/www/` | `/var/lib/xymon/www/` | `/var/www/xymon/` | `…/xymon/server/www/` |
| Server data / logs | `/var/lib/xymon/`, `/var/log/xymon/` | same | same | `…/xymon/data/`, `…/data/logs/` |

Terabithia rewrites the layout wholesale (`perl` path rewrites, 344 `Patch:`
lines). Debian keeps upstream's `/usr/lib/xymon` tree but moves config to
`/etc/xymon` and static assets to `/usr/share/xymon`.

**Here, upstream's own symlinks do the work.** The tree stays as the
`--server` build lays it out, and links redirect what must not live in
`/usr/lib`: `server/etc → /etc/xymon`, `server/www → /var/lib/xymon/www`,
`server/tmp → /var/lib/xymon/tmp`, and for the client `client/etc →
/etc/xymon-client`, `client/logs → /var/log/xymon`, `client/tmp → /var/tmp`.
No patches, no path rewriting. Up to 4.3.31 the build makes only the
server's links and the spec makes the client's by hand; from 4.3.32
`INSTALLCLIENT*DIR` ([xymon#411](https://github.com/xymon-monitoring/xymon/pull/411))
has the build make them.

The `www` tree holds three lifecycles:

| | what | lives in |
| --- | --- | --- |
| `gifs`, `help`, `menu` | static, shipped, never changed on a host | `/usr/share/xymon/www` |
| `html`, `notes`, `wml` | state the daemons write | `/var/lib/xymon/www` |
| `rep`, `snap` | regenerable reports and snapshots | `/var/cache/xymon/www` |

The static three and `rep`/`snap` are each symlinked back into
`/var/lib/xymon/www`, so every `/xymon/` URL and on-disk path still works,
including in a `xymonserver.cfg` kept from an older install. httpd needs no
extra config: the generated one sets `FollowSymLinks`. The `help` link is
load-bearing up to 4.3.31, whose pages derive the help directory from
`XYMONNOTESDIR`. From 4.3.32 upstream does both moves itself:
`INSTALLSTATICWWWDIR` ([xymon#414](https://github.com/xymon-monitoring/xymon/pull/414))
for the static three and `XYMONCACHEWWWDIR`
([xymon#443](https://github.com/xymon-monitoring/xymon/pull/443)) for
`rep`/`snap`; the spec sets both and keeps its hand-made moves for 4.3.31.
[xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109)
tracks them.

`/usr/share/xymon/www` rather than Debian's flat `/usr/share/xymon`: the
`www` subdirectory mirrors the served `/var/lib/xymon/www` and leaves
`/usr/share/xymon` free for non-web data. A packaging that does not split
the tree (a source install, FreeBSD) leaves the static three in the `www`
tree, `INSTALLSTATICWWWDIR`'s default.
