# Where things live, and how to run them

Every host has the **client**, `xymon-client`. A **server** adds `xymon`,
which requires the client of the same build. Both roles run one service,
`xymonlaunch.service`, so the commands below are the same everywhere. A
server monitors itself through its own client, run from `tasks.cfg`.

## The layout

What `xymon-client` installs, on every host:

```
/etc/xymon-client/              xymonclient.cfg (XYMSRV), clientlaunch.cfg, localclient.cfg
├── clientlaunch.d/             drop-ins: extra client tasks
└── xymonclient.d/              drop-ins: extra client settings
/etc/sysconfig/xymon-client     XYMONCLIENT_WAIT, MACHINEDOTS, SERVEROSTYPE
/etc/logrotate.d/xymon
/usr/lib/xymon/client/bin/      xymonclient.sh, logfetch, xymonlaunch, xymond_client …
/usr/lib/xymon/client/ext/  local/   your own extension scripts
/usr/lib/systemd/system/xymonlaunch.service   + xymonlaunch.service.d/client.conf
/var/log/xymon/                 xymonclient.log …
```

What `xymon` adds on a server:

```
/etc/xymon/                     hosts.cfg, tasks.cfg, xymonserver.cfg, alerts.cfg,
├── hosts.d/ tasks.d/ alerts.d/ …     analysis.cfg, graphs.cfg … and their drop-ins
├── web/                        page headers, footers, forms
└── xymonpasswd  xymongroups    web logins (owned by apache)
/etc/sysconfig/xymonlaunch      XYMONLAUNCHOPTS
/etc/httpd/conf.d/xymon-apache.conf   serves /xymon, /xymon-cgi/, /xymon-seccgi/
/usr/lib/systemd/system/xymonlaunch.service.d/server.conf
/usr/lib/xymon/server/bin/      xymond, xymongen, xymonnet …
/usr/lib/xymon/cgi-bin/  cgi-secure/   web CGIs (cgi-secure needs a login)
/usr/share/xymon/www/           gifs/ help/ menu/ (static web content)
/var/lib/xymon/                 rrd/ hist/ histlogs/ hostdata/ acks/ www/ …
/var/cache/xymon/www/           rep/ snap/ (on-demand reports, safe to delete)
/run/xymon/                     pidfiles and xymond_rrd's sockets (from 4.3.32)
/usr/bin/xymon  /usr/bin/xymoncmd  /usr/sbin/xymonlaunch   for use by hand
```

The programs write nothing under `/usr/lib`: their configuration and state are
reached through symlinks into `/etc` and `/var`. Only your own scripts go
there, in `client/ext/`.
4.3.31 keeps pidfiles in `/var/log/xymon` and sockets in `/var/lib/xymon/tmp`.

**Your own files** go in the `*.d` drop-in directories: no package owns them,
so they survive upgrades and removal. An edited shipped file stops upgrading;
rpm leaves the new one beside it as `.rpmnew`, to merge by hand.

## Running the service

```sh
systemctl status xymonlaunch
systemctl restart xymonlaunch          # or start, stop
journalctl -u xymonlaunch -f
```

Logs are in `/var/log/xymon/`. A client's `xymonlaunch` has no `--log`, so
its own messages go to the journal.

At start, a client waits for its server (`XYMSRV`) to answer a ping, at most
`XYMONCLIENT_WAIT` seconds (default 90, 0 for none; in
`/etc/sysconfig/xymon-client`). No wait on a server or with `XYMSRV="0.0.0.0"`.

`systemctl reload` sends `SIGHUP` to `xymonlaunch`. On 4.3.31 it stops there:
use `restart`. From 4.3.32,
[xymon#172](https://github.com/xymon-monitoring/xymon/pull/172) passes it on to
the tasks `tasks.cfg` marks `SENDHUP`.

## Client tasks

- **Point it at the server.** Set `XYMSRV` in
  `/etc/xymon-client/xymonclient.cfg` and restart. It ships as `127.0.0.1`,
  right only on a server. Several servers: `XYMSERVERS="ip1 ip2"`, `XYMSRV="0.0.0.0"`.
- **Enable at boot.** A fresh client is not enabled, so that it does not
  report to `127.0.0.1`: `systemctl enable --now xymonlaunch`.
- **Set the reported name.** `MACHINEDOTS` in `/etc/sysconfig/xymon-client`
  must match the name in the server's `hosts.cfg`. `SERVEROSTYPE` picks the OS
  collector. Both default from `uname`.
- **Add a check.** A script in `/usr/lib/xymon/client/ext/`, and a `[name]`
  stanza in a file of your own in `/etc/xymon-client/clientlaunch.d/`.
- **Analyse locally.** Put rules in `localclient.cfg` and add `--local` to
  the client's entry in `clientlaunch.cfg`. `xymond_client` is part of
  `xymon-client`.

## Server tasks

- **Add a host.** Edit `/etc/xymon/hosts.cfg` (or a file in `hosts.d/`), then
  restart. The name must match what the client reports: Xymon keys hosts by
  name, and several may share an address. A host whose client data matches no entry still shows green from
  the network tests, but its cpu, disk and memory are never analysed.
- **Web access.** The UI is `http://<server>/xymon/`. Only the Apache config
  is installed, not Apache itself. If firewalld runs, its default zone does
  not allow HTTP. For TLS, add `mod_ssl` and the `https` service yourself.

  ```sh
  dnf install httpd && systemctl enable --now httpd
  firewall-cmd --permanent --add-service=http && firewall-cmd --reload
  htpasswd /etc/xymon/xymonpasswd alice     # the login for cgi-secure; -c not needed
  ```

- **Let clients in.** Clients report to TCP port 1984, firewalld's `bb`
  service:

  ```sh
  firewall-cmd --permanent --add-service=bb && firewall-cmd --reload
  ```

- **Clients over TLS** (from 4.3.32): add `--tls-listen` to `[xymond]` in
  `tasks.cfg` (port 1985 by default) and install `/etc/xymon/tls/xymond.pem`
  and `xymond.key`; xymon-tls(7) has the steps. Open the port, or clients on
  `xymons://` go purple. SELinux needs nothing ([selinux.md](selinux.md)).

  ```sh
  firewall-cmd --permanent --add-port=1985/tcp && firewall-cmd --reload
  ```

- **Extra server tasks** go in `/etc/xymon/tasks.d/`. `clientlaunch.d` is not
  read on a server.
- **Server identity.** First install sets `XYMONSERVERHOSTNAME`,
  `XYMONSERVERWWWNAME` (`xymonserver.cfg`) and the `localhost` entry in
  `hosts.cfg` to the host name. Change them if you rename the host.

## Changing a host's role

```sh
dnf install xymon     # client -> server
dnf remove --noautoremove xymon   # server -> client
```

A running service restarts in the new role by itself; when the server is
removed, the client role starts only if the unit is enabled. Installing the
server enables the unit but does not start a stopped one. **After a
demotion, set `XYMSRV`**: it still says `127.0.0.1`. `dnf remove
xymon-client` removes the server too. Keep `--noautoremove`: `xymon-client` came
in as a dependency of `xymon`, and without it dnf removes the client as well.

## Upgrading from the previous layout

In the stable 4.3.31 packages, and in snapshots and previews built before
16 December 2026, `xymon` shipped the client tree itself and conflicted with
`xymon-client`. Such a server cannot be
upgraded in place: `dnf upgrade` stops with a message and leaves the Xymon
packages as they were. Reinstall instead:

```sh
cp -a /etc/xymon /etc/xymon-client /root/     # keep your configuration
dnf remove xymon
dnf install xymon
systemctl enable --now xymonlaunch
```

Then copy back what you had changed from `/root/xymon` and
`/root/xymon-client`. Client-only hosts upgrade normally.

## When something is wrong

| Symptom | Check |
| --- | --- |
| Host missing from the web UI | `hosts.cfg` entry; `MACHINEDOTS` matches; unit running |
| Host green but no cpu, disk or memory | the name the client reports differs from the one in `hosts.cfg` |
| Client runs, no data arrives | `XYMSRV`; port 1984 open on the server; `xymonclient.log` |
| Web UI works on the server only | firewalld `http`/`https` service on the server |
| Nothing running after a role change | unit disabled: `systemctl enable --now xymonlaunch` |

## Repositories

The README describes the release, snapshot and preview repositories and the
version scheme. [deployment-strategies.md](deployment-strategies.md) compares
this packaging with Debian's, Terabithia's and FreeBSD's.
