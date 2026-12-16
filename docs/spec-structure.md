# How the spec is laid out

`rpm/xymon.spec` is one spec, about 1,090 lines, that builds four packages from the
upstream tree with no patches. It reads long because `%install` and the
scriptlets compensate for what upstream does not yet provide
([upstream.md](upstream.md) names the upstream PRs that would retire each).
The spec's inline comments say *why*; this map says *where*.

## Landmarks

| Where | What |
| --- | --- |
| **header** (top) | build knobs `--without selinux` (policy modules, on by default) and `--with xymonping` (setuid helper, off by default: fping is used); the globals `xymonhome` (`/usr/lib/xymon`) and `dropindir`/`serverconf`/`clientconf`, the role drop-ins (`server.conf` is what `xymonlaunch-run` picks the server role by) |
| **`%create_xymon_account`** | the `xymon` user and group, expanded into both packages' `%pre`: `%sysusers_create_compat` from `xymon.sysusers`, or `groupadd`/`useradd` on EL8, whose rpm predates the sysusers macros |
| **`%package` blocks** | `xymon`, `client`, `devel`, `tools`, each with its `%description`. `xymon` `Requires:` `xymon-client` of the same build (a server is the client plus the server); `xymon-client` obsoletes and provides the former `xymon-client-local`, whose `xymond_client` it ships for local analysis. The `%pretrans` of `xymon`, `xymon-client` and `xymon-tools` refuse an in-place upgrade of a server from the previous, self-contained layout (`refuse_old_layout`) |
| **`%build`** | configures and builds upstream, passing `%{optflags}` and `%{build_ldflags}` through the environment (the comment says why not the make command line); compiles the SELinux `.pp` per `targeted`/`minimum` unless `--without selinux` |
| **`%install`** | the compensation layer, each workaround's comment naming its upstream PR: static web content split off the writable tree (`#414`), client config moved to `/etc/xymon-client` with its drop-in directories (`#411`), a hand-written `xymon.pc` (`#410`). Also the systemd unit and role drop-ins (`#415`, cited in upstream.md, not the spec), and, as policy rather than compensation, the httpd config moved where httpd reads it, the sysusers file and the SELinux modules |
| **scriptlets** | `%pretrans` (lua: the refusal of the previous layout, then the layout migrations), `%pre` (account), **`%post`** (systemd preset, tmpfiles, the `localhost`→`uname -n` rewrite, `semodule` load), **`%posttrans`** (`semanage` file and port labeling, the httpd reload), `%preun`/`%postun`, and the parallel `client` set |
| **`%files`** | one block per package; `%client_tree_filelist` ships the client tree, its config and both drop-in directories in `xymon-client` only |

## See also

- [upstream.md](upstream.md) — where `rpm/sources/` files come from, and the
  upstream PRs that would shrink `%install`
- [selinux.md](selinux.md) — the `%build`/`%post`/`%posttrans` SELinux path in detail
- README *Versioning* — how `Version`/`Release` are computed at build time
