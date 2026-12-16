# The SELinux policy

The targeted policy has no contexts for `/usr/lib/xymon` or `/var/lib/xymon`,
so on an enforcing host the daemons and CGIs are denied. The packages add
labels in `%posttrans` (the spec explains each) and two policy modules,
`rpm/sources/xymon.te` and `xymon-client.te`, taken from upstream's `devel`.

## The labels

They are set only when `semanage` is installed. Both packages recommend it
(`policycoreutils-python-utils`), so a default `dnf install` brings it; with
`rpm -i`, or with weak dependencies off, nothing is labeled.

| Path or port | Label | Without it |
| --- | --- | --- |
| `/usr/lib/xymon/server/bin`, `client/bin` | `bin_t` | the daemons run in `init_t` and cannot reach xymond, their temp files or the network tests' ports |
| `server/bin/cgiwrap` | `httpd_sys_script_exec_t` | every CGI is a hard link to it, so `bin_t` would make them all run as `httpd_t` |
| `cgi-bin`, `cgi-secure` | `httpd_sys_script_exec_t` | httpd will not run the CGIs |
| `/var/lib/xymon/www`, `/usr/share/xymon`, `/var/cache/xymon` | `httpd_sys_content_t` | httpd will not serve the pages, or reach `rep` and `snap` |
| `/var/cache/xymon/www/rep`, `snap` | `httpd_sys_rw_content_t` | reports and snapshots cannot be written |
| `/var/lib/xymon/rrd` | `httpd_sys_content_t` | graphs cannot read their data |
| `/var/lib/xymon/tmp` (4.3.31), `/run/xymon` (4.3.32) | `httpd_sys_rw_content_t` | graphs cannot flush pending updates |
| `/var/lib/xymon/hist`, `histlogs`, `hostdata` | `httpd_sys_content_t` | history pages and earlier client reports are refused; reports lack history |
| `/etc/xymon/critical.cfg`, `critical.cfg.bak`, `xymonpasswd` | `httpd_sys_rw_content_t` | the critical-systems editor and the user pages cannot save |
| TCP port 1984 | `xymon_port_t` | the CGIs cannot query xymond |

Port 1985, xymond's TLS port from 4.3.32, needs no label: the CGIs still
query xymond on 1984, and xymond and the clients run as
`unconfined_service_t`, which may use any port.

Removing a package removes its rules; `client/bin` keeps its label while
`xymon-client` is installed.

## The modules

Built by default; a `--without selinux` build leaves them out, and port 1984
then stays unlabeled. `xymon.te` defines `xymon_port_t` and lets only the CGIs
connect to it (the `httpd_can_network_connect` boolean would let every httpd
script reach any port). It also lets the CGIs flush the RRD sockets and read
`var_log_t` files (acknowledgements, notifications), and fping use its temp
files. `xymon-client.te` lets `ifconfig` append to the client's temp files.
`%post` tries to load them into `targeted` and `minimum` and ignores a
failure, so a container or a host with SELinux disabled installs normally.

**The `mls` policy is not supported.** The modules need
`unconfined_service_t` and the `initrc_*` types, which only `targeted` and
`minimum` define, so `semodule` refuses them under `mls`.

## What has been tested enforcing

Tested by hand on enforcing VMs, `targeted` policy unless noted:

- [xymon-rpm#103](https://github.com/xymon-monitoring/xymon-rpm/pull/103):
  fresh servers on AlmaLinux 8, 9, 10 and Fedora 44; client-only hosts on
  AlmaLinux 9 and Fedora 44; on AlmaLinux 9, an upgrade from unlabeled
  packages and both role changes of the layout then current; Fedora 44's
  `minimum` policy, installed permissive, because every rpm scriptlet fails
  under `minimum` enforcing.
- the `/run/xymon` label from
  [xymon-rpm#121](https://github.com/xymon-monitoring/xymon-rpm/pull/121), on
  AlmaLinux 9.8, once the rule named `/var/run/xymon` (`semanage` refuses `/run`).
- [xymon-rpm#147](https://github.com/xymon-monitoring/xymon-rpm/pull/147):
  the `hist`, `histlogs`, `hostdata` and CGI-written file labels, on
  AlmaLinux 9.9, fresh and upgraded from 4.3.31: history pages, user pages,
  an acknowledgement, a report, a snapshot and a graph, with no AVC.

The current layout, where the server requires `xymon-client`, has **not yet
been tested under SELinux enforcing**. CI compiles the modules on every
target but runs nothing enforcing. To test a host:

```sh
getenforce                                  # Enforcing
dnf install xymon httpd && systemctl enable --now httpd xymonlaunch
ps -eZ | grep -E ' (xymond|xymonlaunch)$'   # unconfined_service_t, not init_t
# use the web pages: history, graph, ack, report, snapshot, critical editor
ausearch -m avc -ts recent                  # --input-logs when not on a terminal
```

Report any AVC, and what caused it, as a `xymon-monitoring/xymon-rpm` issue.

## Known issue

The `httpd_cache_t` rules (`rpm/sources/xymon.te:9-11`, `53-55`) are unused:
`rep` and `snap` are labeled `httpd_sys_rw_content_t`. They should go.
