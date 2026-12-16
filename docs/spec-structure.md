# How the spec is laid out

`rpm/xymon.spec` is one spec that builds four packages
from the upstream tree with no patches. It reads long because `%install` and
the scriptlets compensate for what upstream does not yet provide; each
workaround's comment names the upstream pull request that would retire it.
The comments say *why*; this map says *where*.

## Landmarks

| Where | What |
| --- | --- |
| **header** | build knobs `--without selinux` (policy modules, on by default) and `--with xymonping` (setuid helper, off by default: fping is used); the globals `xymonhome` (`/usr/lib/xymon`) and `dropindir`/`serverconf`/`clientconf`, the role drop-ins (`xymonlaunch-run` picks the server role by `server.conf`) |
| **`Source` list** | the files in `rpm/sources/`, grouped by purpose; [upstream.md](upstream.md) says where each comes from |
| **`%client_tree_filelist`** | the client tree, `/etc/xymon-client`, the logrotate file and the sysusers file, all shipped by `xymon-client` only |
| **`%refuse_old_layout`** | the lua check that refuses an in-place upgrade of a server from the previous, self-contained layout (client tree present, `client.conf` absent) |
| **`%migrate_tree`** | the lua `movetree` that clears a directory out of the way before rpm puts a symlink there |
| **`%create_xymon_account`** | the `xymon` user and group, expanded into both `%pre`s: `%sysusers_create_compat` from `xymon.sysusers`, or `groupadd`/`useradd` on EL8, whose rpm predates the sysusers macros |
| **`%package` blocks** | `xymon`, `client`, `devel`, `tools`. `xymon` requires `xymon-client` of the same build; `xymon-client` obsoletes and provides `xymon-client-local`, and ships `xymond_client` for local analysis; `xymon-tools` requires `xymon` |
| **`%build`** | configures and builds upstream, passing `%{optflags}` and `%{build_ldflags}` through the environment (the comment says why not the make command line), with the `INSTALL*DIR` settings that 4.3.32 honours and 4.3.31 ignores; compiles the SELinux `.pp` per `targeted`/`minimum` unless `--without selinux` |
| **`%install`** | the compensation layer: the unit and role drop-ins, generated or hand-kept (xymon#415); static web content split off the writable tree (xymon#414); `rep`/`snap` moved to `/var/cache` (xymon#443); client config moved to `/etc/xymon-client`, as a fallback for 4.3.31 (xymon#411); a hand-written `xymon.pc` (xymon#410). As policy rather than compensation: the httpd config moved where httpd reads it, the `clientupdate` stand-in, the sysusers file and the SELinux modules |
| **scriptlets** | `%pretrans` (lua: `%refuse_old_layout` in `xymon`, `client` and `tools`, then the layout moves in `xymon` and `client`); `%pre` (account); **`%post`** (preset, tmpfiles, the `localhost`→`uname -n` rewrite on install, `XYMONRUNDIR` added on upgrade, the sysctl settings applied, `semodule`); **`%posttrans`** (orphaned help files removed, `semanage` file and port labels, httpd reload, a promoted unit restarted into the server role); `%preun`/`%postun`. The `client` set follows the server's `%files` |
| **`%files`** | one block per package; the preset is in the server's only, so a fresh client stays disabled |

## See also

- [upstream.md](upstream.md): where `rpm/sources/` files come from, and the
  tracking issue for the upstream PRs that would shrink `%install`
- [selinux.md](selinux.md): the SELinux path through `%build`, `%post` and
  `%posttrans`
- README *Versioning*: how `Version` and `Release` are computed at build time
