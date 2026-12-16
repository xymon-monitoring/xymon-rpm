#
# Xymon RPM package. Built from the xymon-monitoring/xymon tree with no
# patches at all; fixes belong upstream.
#
# This spec file is GPL-2.0-or-later; the License tag below is Xymon's,
# which the packages contain (see README.md *License*).
#
#   release   --define 'baseversion 4.3.31'
#   snapshot  ... --define 'gitsnapshot 0.202607300915git3a07523.202607301210pab12cd3'
#
# CI computes the snapshot string (see build.yml); only its leading 0.
# matters here, and that is what sorts it below the eventual -1 so
# snapshot users are absorbed when the release lands. See README.md.
#
%{!?baseversion: %global baseversion 4.3.31}
# For packaging-only re-releases of a tag: a published NEVRA is
# immutable, so a fix to a released X.Y.Z must ship as -2.
%{!?releasenum: %global releasenum 1}
%{?gitsnapshot: %global xymonrelease %{gitsnapshot}}
%{!?gitsnapshot: %global xymonrelease %{releasenum}}

# Ping helper. fping is the default: upstream's own configure prefers it
# when it finds one, and still calls its bundled xymonping "not yet fully
# stable" (build/fping.sh offers xymonping either way -- what differs is
# which the prompt defaults to). Choosing it drops the setuid bit from the
# xymonping binary, which is still shipped but inert.
#
# The cost is a repository: fping is in no RHEL repo -- not base, not CRB
# -- only EPEL, on every EL version. EL hosts therefore need EPEL enabled
# before the server package will install. Fedora carries it in base.
# --with xymonping restores the setuid helper and drops the dependency.
%bcond_with xymonping

# SELinux policy modules, built by default: the server's declares
# xymon_port_t, which %%posttrans gives to port 1984 so that the CGIs may
# reach xymond without the host-wide httpd_can_network_connect boolean.
# Nothing in CI runs enforcing, so a green build proves only that they
# compile; --without selinux leaves them out. They label no files --
# %%posttrans does that with semanage -- so there is no .fc.
%bcond_without selinux
# Not mls: the server's module requires unconfined_service_t and the
# initrc_* types, which only targeted and minimum define, so semodule
# refuses it there; and without unconfined_service_t the daemons would stay
# in init_t whatever their label. Xymon under mls needs a policy of its own.
%global selinux_variants targeted minimum

# xymon %%excludes the binaries xymon-tools ships, but rpm still gives it
# their /usr/lib/.build-id links, dangling unless xymon-tools is
# installed (xymon-rpm#150). alldebug keeps every such link in the
# -debuginfo packages instead, where nothing is excluded.
%global _build_id_links alldebug

%global xymonhome  %{_prefix}/lib/xymon

# The per-role drop-ins. Named once: %%install, %%files and the scriptlets
# derive their paths from these, and xymonlaunch-run tests the same
# server.conf, so a rename cannot leave a check probing a path no package
# ships.
%global dropindir  %{_unitdir}/xymonlaunch.service.d
%global serverconf %{dropindir}/server.conf
%global clientconf %{dropindir}/client.conf

Name:           xymon
Version:        %{baseversion}
Release:        %{xymonrelease}%{?dist}
Summary:        Xymon network and systems monitor
# Xymon's: GPL version 2, with an exemption for linking with OpenSSL, and
# a few BSD-like and public-domain files (its README, "License").
License:        GPL-2.0-only
URL:            https://github.com/xymon-monitoring/xymon
# The file rpmbuild reads is produced by the build -- a git archive of the
# ref being packaged -- so this URL is never fetched. It is here because it
# is the only line in the spec that says which upstream tree the packages
# come from, and a reader cannot tell that from a bare filename.
#
# GitHub's /archive/<ref>/<filename> form is what keeps both true at once:
# the last component is a filename hint, so the basename stays
# xymon-%%{version}.tar.gz and rpmbuild still finds the local copy, while
# the ref half names the commit or the tag.
#
# gitref is what the build was made from -- the upstream commit for a
# snapshot, the tag itself for a release -- and the build passes it because
# only the build knows: a release tag is rel-X.Y.Z (xymon's RELEASING.md),
# a snapshot names a commit, a preview its preview-X.Y.Z-N tag. Undefined,
# for the hand build in README *Building locally*, it falls back to the
# version, which is a guess -- but that build publishes nothing and its
# reader knows what they checked out.
#
# A preview's tag lives in xymon-experimental, not in xymon, so its source
# URL names that repository.
%{!?gitref: %global gitref %{version}}
%global srcrepo %{lua: if string.find(rpm.expand("%{gitref}"), "^preview%-") then print("https://github.com/xymon-monitoring/xymon-experimental") else print(rpm.expand("%{url}")) end}
Source0:        %{srcrepo}/archive/%{gitref}/%{name}-%{version}.tar.gz

# Runtime integration files; docs/upstream.md tables their provenance and why.
#   ONE unit for both roles, shipped by xymon-client, which every host has;
#   xymonlaunch-run picks the server role when server.conf is installed:
Source1:        xymonlaunch.service
Source3:        xymonlaunch-run
#   what differs between roles, as a drop-in owned by that role's package
#   (the buildroot can hold only one file per path):
Source14:       xymonlaunch-server.conf
Source15:       xymonlaunch-client.conf
#   the same two for the generated unit (xymon#415): its base is upstream's,
#   so only this packaging's differences ride in the drop-ins
Source17:       xymonlaunch-generated-server.conf
Source18:       xymonlaunch-generated-client.conf
Source4:        xymonlaunch.service.preset
Source5:        xymon-tmpfiles.conf
Source6:        xymon.logrotate
Source8:        xymon-client.default
Source7:        xymonlaunch.default
Source11:       xymon-sysctl.conf
#   the policy modules, compiled in %%build; their source ships as %%doc:
Source9:        xymon.te
Source10:       xymon-client.te
#   (no bb.xml: firewalld ships the identical service, bb, on every
#   target, so a copy here was a second one of what the host has)
#   Fedora's rpm generates Requires: user(xymon) for any package owning
#   files with a non-root owner; only sysusers.d generates the Provides.
Source13:       xymon.sysusers
#   replaces upstream's clientupdate: a packaged client is updated by the
#   package manager, never by a tarball its server pushes. Policy, so no
#   upstream PR retires it; the script says why it is not simply deleted.
Source16:       clientupdate

# The client tree, shipped by xymon-client only: the server requires that
# package and runs this same tree on itself.
#
# The config directory is globbed, as the server's is below: whatever
# upstream's client/etc holds gets packaged, rather than a list that silently
# drops what is added to it. It holds three files and, from 4.3.32, the
# drop-in directories clientlaunch.cfg and xymonclient.cfg each declare. An
# unpackaged directory is never reported -- check-files lists
# -type f -o -type l -- so a list would ship without them and say nothing.
#
# Deliberately no xymon#NNN here: nothing upstream deletes this glob, and a
# citation in a spec comment names what would -- to a reader, and to
# tests/compensations.sh, which would ask for the glob to be deleted the day
# that pull request merged. xymon-rpm#66 carries the upstream pull request
# and the decision.
%global client_tree_filelist %{expand:
%{xymonhome}/client
%dir %{_sysconfdir}/xymon-client
%config(noreplace) %{_sysconfdir}/xymon-client/*
%attr(0750,root,xymon) %{xymonhome}/client/bin/logfetch
%attr(0750,root,xymon) %{xymonhome}/client/bin/clientupdate
%config(noreplace) %{_sysconfdir}/logrotate.d/xymon
%{?_sysusersdir:%{_sysusersdir}/xymon.conf}
}

# rpm will not replace a directory with a symlink -- the transaction
# fails on the existing directory -- so layout moves must happen before
# anything is unpacked. Two need it: client/etc -> /etc/xymon-client, and
# the static www trees -> %%{_datadir}/xymon/www, from www/ itself or from
# the flat %%{_datadir}/xymon of the layout before. Contents are carried over,
# so an admin's edited xymonclient.cfg or a custom gif survives; whatever
# the package still ships is overwritten a moment later anyway, and what it
# no longer ships is removed in %%posttrans.
# No in-place upgrade from the layout where xymon also shipped the client
# tree and conflicted with xymon-client: there, a server has the client
# tree (xymonlaunch-run) but not client.conf, which only xymon-client
# ships. Moving the ownership of a running server's files is refused rather
# than half-done. A failed %%pretrans skips only its own package, so every
# package that would join the old server in that transaction carries it:
# the server, the client it requires, and the tools that require it.
%global refuse_old_layout %{expand:
if posix.stat("%{xymonhome}/client/bin/xymonlaunch-run") and
   not posix.stat("%{_unitdir}/xymonlaunch.service.d/client.conf") then
  error("xymon: cannot upgrade in place from the previous package layout.\\n" ..
        "Back up /etc/xymon and /etc/xymon-client, then run\\n" ..
        "  dnf remove xymon && dnf install xymon\\n" ..
        "and restore your configuration. See\\n" ..
        "https://github.com/xymon-monitoring/xymon-rpm/blob/main/docs/admin-guide.md#upgrading-from-the-previous-layout", 0)
end
}

%global migrate_tree %{expand:
-- mkdir -p: posix.mkdir makes one level only, and the new parents
-- (/usr/share/xymon) do not exist yet on a host still running the old
-- layout.
local function mkdirp(path)
  local acc = ""
  for part in string.gmatch(path, "[^/]+") do
    acc = acc .. "/" .. part
    posix.mkdir(acc)
  end
end

local function movetree(old, new)
  local st = posix.stat(old)
  if not (st and st.type == "directory") then return end
  mkdirp(new)
  for i, f in ipairs(posix.dir(old) or {}) do
    if f ~= "." and f ~= ".." then
      local src = old .. "/" .. f
      local dst = new .. "/" .. f
      local sst = posix.stat(src)
      if sst and sst.type == "directory" then
        movetree(src, dst)
      else
        -- Remove the source only once the copy is known to have
        -- landed: deleting on a failed write would destroy whatever
        -- the admin put there.
        local moved = posix.stat(dst) ~= nil
        if not moved then
          local fin = io.open(src, "rb")
          if fin then
            local data = fin:read("*a")
            fin:close()
            local fout = io.open(dst, "wb")
            if fout then
              fout:write(data)
              fout:close()
              moved = posix.stat(dst) ~= nil
            end
          end
        end
        if moved then os.remove(src) end
      end
    end
  end
  -- The path has to be free for the symlink either way. If anything
  -- could not be moved, keep it under .rpmorig rather than delete it.
  if not posix.rmdir(old) then
    os.rename(old, old .. ".rpmorig")
  end
end
}

# Account creation, expanded into both packages' %%pre. xymon-client owns
# the sysusers definition and is installed first, as the server requires
# it; the server's own %%pre is a harmless second call. One definition so
# the two scriptlets cannot drift. (EL8 predates the sysusers rpm macros,
# hence the fallback.)
%global create_xymon_account %{expand:%{?sysusers_create_compat:%sysusers_create_compat %{SOURCE13}}%{!?sysusers_create_compat:
getent group xymon >/dev/null || groupadd -r xymon
getent passwd xymon >/dev/null || useradd -r -g xymon -d %{xymonhome} -s /sbin/nologin -c "Xymon monitor" xymon}
exit 0}

BuildRequires:  gcc
BuildRequires:  make
BuildRequires:  c-ares-devel
BuildRequires:  openldap-devel
BuildRequires:  openssl-devel
BuildRequires:  pcre2-devel
BuildRequires:  rrdtool-devel
BuildRequires:  libtirpc-devel
BuildRequires:  zlib-devel
BuildRequires:  systemd-rpm-macros
%{?systemd_requires}
%if %{with selinux}
BuildRequires:  checkpolicy
BuildRequires:  selinux-policy-devel
Requires(post):   policycoreutils
Requires(postun): policycoreutils
%endif

Requires(pre):  shadow-utils
%{?sysusers_requires_compat}
# A server is a client with the server added: the client tree, its
# configuration and the unit belong to xymon-client, and this package adds
# the server tree, the web and the server's drop-in. Each file has one
# owner. Role changes are dnf install xymon and dnf remove xymon. The same
# build, so the two must stay at the same version.
Requires:       xymon-client = %{version}-%{release}
# Owns the apache group that rep and snap are chgrp'd to, and the
# /etc/httpd/conf.d directory the web config drops into. rpm >= 4.19
# generates a group(apache) requirement from the %%attr on its own, but
# EL8/EL9 rpm does not, and there the dirs would silently fall back to
# root's group.
Requires:       httpd-filesystem
%if %{without xymonping}
# Without the setuid xymonping helper, xymonnet shells out to fping.
Requires:       fping
%endif
# semanage, for the file-context labeling in %%posttrans. Weak on purpose: a
# container or a disabled-SELinux host works without it.
Recommends:     policycoreutils-python-utils

%description
Xymon is a system for monitoring servers, networks and applications. It
polls network services, collects data reported by clients, raises alerts,
and renders the results as a web front-end backed by RRD graphs.

This package contains the server. It requires xymon-client, the client
the server runs on itself and the same package every other host uses:
removing this package turns a server back into a client.

%package client
Summary:        Client for the Xymon network monitor
Requires(pre):  shadow-utils
# Owns the account definition (the sysusers file in the client tree); the
# server requires this package, so the account exists before it installs.
%{?sysusers_requires_compat}
%{?systemd_requires}
%if %{with selinux}
# %%post loads xymon-client.pp with semodule, and %%postun removes it, as
# the server does with its own module: the same ordering requirement.
Requires(post):   policycoreutils
Requires(postun): policycoreutils
%endif
# xymonclient-linux.sh hardcodes ifconfig, netstat and route with no
# ip/ss fallback; without them the ifstat/ports/route sections silently
# arrive empty.
Requires:       net-tools
# The same for uptime, free, ps, top and vmstat: a minimal image has none
# of them, and the cpu, memory and procs columns then never appear, with
# no error anywhere.
Requires:       procps-ng
# The client ships /etc/logrotate.d/xymon; nothing rotates it otherwise.
Recommends:     logrotate
# semanage, for labeling client/bin in %%posttrans; weak for the server's
# reason.
Recommends:     policycoreutils-python-utils
# xymond_client was the xymon-client-local subpackage; it is part of this
# package now, so a host that had it upgrades cleanly and anything that
# required it is still satisfied.
Obsoletes:      xymon-client-local < %{version}-%{release}
Provides:       xymon-client-local = %{version}-%{release}

%description client
Client-side data collection for Xymon. It gathers CPU, memory, filesystem,
process and log data from the local system and reports it to a Xymon
server, which evaluates the data against its configured thresholds.

It also ships xymond_client, so a client can evaluate thresholds locally
rather than on the server: add --local to the client's entry in
clientlaunch.cfg (configured through localclient.cfg). This was the separate
xymon-client-local package.

Install it on every host. On the Xymon server, the xymon package adds the
server to it; either way the host runs one service, xymonlaunch.service.

%package devel
Summary:        Headers and static libraries for building Xymon modules
# A -devel package has to bring what its own headers include, or it
# builds only where Xymon's build dependencies already happen to be --
# which is a build host, not the machine of someone writing a module.
# libxymon.h reaches pcre2.h through lib/loadalerts.h; rrd.h is reached
# only by lib/rrd_api_compat.h, so that one is weak: a module that does
# not touch the RRD API does not need it.
Requires:       pcre2-devel
# From 4.3.32 the archives call OpenSSL (lib/xymontls.c, lib/sendmsg.c), so
# a program linking them needs it too; the .pc lists -lssl -lcrypto, which a
# 4.3.31 build does not need and links harmlessly.
Requires:       openssl-devel
Recommends:     rrdtool-devel
# Convention puts static archives in a -static subpackage, so that the
# packages which linked them can be found and rebuilt when the library
# gets a security fix. That split assumes a shared library exists and
# static is the deliberate alternative; here there is none -- main's
# build has no rule that produces a .so, and XYMONLIBRARY survives only
# as a comment in build/Makefile.* that nothing reads. Splitting would
# leave -devel with headers that link against nothing and -static with
# archives that have no headers, so the archives stay here. This Provides
# records the deviation where a tool can see it, and makes a future split
# a rename rather than a break -- which is what should happen if the
# shared-library work on devel ever reaches main, at which point the .so
# belongs in xymon-libs and this package keeps the headers.
Provides:       xymon-static = %{version}-%{release}

%description devel
Headers and static libraries for building worker modules and other
components against Xymon. Xymon's own build installs neither, so this
package collects them from the build tree. Build against it with:

    cc -I%{_includedir}/xymon/include ... -L%{_libdir}/xymon -lxymon

%package tools
Summary:        Diagnostic tools for the Xymon server
# Its five programs live in server/bin and read the server's configuration
# (xymonloadhosts parses hosts.cfg). Without the server they would create a
# server/ directory on a client-only host and find nothing to inspect.
Requires:       xymon = %{version}-%{release}

%description tools
Small standalone programs for inspecting Xymon's configuration parsing and
internal structures, and for probing a network service by hand:
xymonstackio, xymonlocator, xymonavailability, xymonloadhosts and
xymonnetprobe, described in xymontools(1). Most administrators will not
need them.

%prep
%setup -q

%build
# The distribution's hardening flags, through the environment and not the
# make command line: CFLAGS= on the command line overrides the makefiles'
# `+=` and drops lib/Makefile's -I../include, while the environment is
# what build/Makefile.Linux now reads, taking CFLAGS with `?=` and
# carrying $(LDFLAGS) into every link rule (xymon#163).
#
# Before that, neither channel worked and the packages shipped Xymon's own
# -g -O2 with no FORTIFY, stack-protector or PIE. CFLAGS was assigned with
# a plain `=` and discarded while LDFLAGS survived, so exporting both
# compiled without -fPIC and linked with -pie -- which is why the build
# carried -no-pie, to undo that on Fedora and EL10, whose gcc is built
# --enable-default-pie and whose link died on an R_X86_64_32 relocation
# against non-PIC objects. Objects compiled from %%{optflags} carry -fPIE,
# so the relocation does not arise and the workaround goes with the gap it
# worked around.
export CFLAGS="%{optflags}"
# Guarded: an unconditional export would clear LDFLAGS on any target where
# the macro is undefined, which is worse than leaving it alone.
%{?build_ldflags:export LDFLAGS="%{build_ldflags}"}

# XYMONHOSTNAME is baked as "localhost" because the alternative is the
# build host's name; %%post rewrites it on first install.
#
# USERFPING is not redundant with USEXYMONPING=n: without it build/fping.sh
# probes for fping by *running* it and re-prompts on failure, and with stdin
# at EOF that loop never ends -- the build hangs instead of failing. Setting
# it skips the probe. Ignored when USEXYMONPING=y, so it needs no condition.
#
# XYMONRUNDIR (xymon#219, from 4.3.32): pidfiles and xymond_rrd's control
# sockets, in the directory xymon-tmpfiles.conf creates. Left unset, they go
# to the log directory, which the CGIs may not reach under SELinux. The
# 4.3.31 configure does not ask for it and ignores it.
#
# INSTALLCLIENT{ETC,TMP,LOG}DIR (xymon#411, from 4.3.32): the build puts the
# client's configuration, temporary files and logs there and links each back
# from the client tree. The 4.3.31 configure ignores them too; %%install has
# the fallback, and says why these three places.
#
# INSTALLSYSTEMDDIR and INSTALLENVDIR (xymon#415, from 4.3.32): where `make
# install` places the generated systemd unit, and where that unit reads its
# EnvironmentFile. Set, a 4.3.32 source generates and installs the unit;
# 4.3.31 ignores both and installs none, which %%install detects below and
# falls back to the hand-maintained unit for.
USEXYMONPING=%{?with_xymonping:y}%{!?with_xymonping:n} \
USERFPING=%{_sbindir}/fping \
ENABLESSL=y \
ENABLELDAP=y \
XYMONUSER=xymon \
XYMONTOPDIR=%{xymonhome} \
XYMONVAR=%{_sharedstatedir}/xymon \
XYMONLOGDIR=%{_localstatedir}/log/xymon \
XYMONRUNDIR=/run/xymon \
XYMONHOSTNAME=localhost \
XYMONHOSTIP=127.0.0.1 \
XYMONHOSTURL=/xymon \
XYMONCGIURL=/xymon-cgi \
SECUREXYMONCGIURL=/xymon-seccgi \
CGIDIR=%{xymonhome}/cgi-bin \
SECURECGIDIR=%{xymonhome}/cgi-secure \
HTTPDGID=apache \
MANROOT=%{_mandir} \
INSTALLBINDIR=%{xymonhome}/server/bin \
INSTALLETCDIR=%{_sysconfdir}/xymon \
INSTALLWEBDIR=%{_sysconfdir}/xymon/web \
INSTALLEXTDIR=%{xymonhome}/server/ext \
INSTALLTMPDIR=%{_sharedstatedir}/xymon/tmp \
INSTALLWWWDIR=%{_sharedstatedir}/xymon/www \
INSTALLSTATICWWWDIR=%{_datadir}/xymon/www \
INSTALLCLIENTETCDIR=%{_sysconfdir}/xymon-client \
INSTALLCLIENTTMPDIR=/var/tmp \
INSTALLCLIENTLOGDIR=%{_localstatedir}/log/xymon \
INSTALLSYSTEMDDIR=%{_unitdir} \
INSTALLENVDIR=%{_sysconfdir}/sysconfig \
./configure --server

%make_build PKGBUILD=1

%if %{with selinux}
# Built in a subdirectory so the sed below does not touch the copies
# shipped as documentation. `VERSION` is a literal placeholder in both
# files and has to be substituted before checkmodule will accept them.
mkdir -p selinux-build
cp -p %{SOURCE9} %{SOURCE10} selinux-build/
sed -i 's/\bVERSION\b/%{version}/' selinux-build/*.te
for v in %{selinux_variants}; do
    make -C selinux-build -f /usr/share/selinux/devel/Makefile NAME="$v"
    mv selinux-build/xymon.pp        "selinux-build/xymon.pp.$v"
    mv selinux-build/xymon-client.pp "selinux-build/xymon-client.pp.$v"
    make -C selinux-build -f /usr/share/selinux/devel/Makefile NAME="$v" clean
done
%endif

%install
%make_install INSTALLROOT=%{buildroot} PKGBUILD=1

%if %{with selinux}
for v in %{selinux_variants}; do
    install -Dpm 0644 "selinux-build/xymon.pp.$v" \
        %{buildroot}%{_datadir}/selinux/"$v"/xymon.pp
    install -Dpm 0644 "selinux-build/xymon-client.pp.$v" \
        %{buildroot}%{_datadir}/selinux/"$v"/xymon-client.pp
done
%endif

# systemd: ONE unit for both roles, shipped by xymon-client; the server
# package adds server.conf, and xymonlaunch-run picks the server role when
# it is there.
install -Dpm 0755 %{SOURCE3}  %{buildroot}%{xymonhome}/client/bin/xymonlaunch-run
install -d %{buildroot}%{dropindir}
# The unit itself. On a source that carries xymon#415's generated unit,
# %%make_install above already placed it (paths and EnvironmentFile substituted
# from the build), and this packaging's differences from it ride in the
# drop-ins, which systemctl composes over the generated base: ExecStart
# dispatches the role through xymonlaunch-run, RuntimeDirectoryPreserve keeps
# /run/xymon across restarts, the Alias is restored, and -- client only -- the
# kill reverts to control-group (so the client kills its children) with its own
# EnvironmentFile. On a source that does not (4.3.31, no .service.DIST), ship
# the hand-maintained copy and the drop-ins as before. Keyed on the generated
# file, not the version: a preview integrating xymon#415 is 4.3.32 before it merges,
# and the stable channel stays 4.3.31 until it does.
if [ -f %{buildroot}%{_unitdir}/xymonlaunch.service ]; then
    install -Dpm 0644 %{SOURCE17} %{buildroot}%{serverconf}
    install -Dpm 0644 %{SOURCE18} %{buildroot}%{clientconf}
else
    install -Dpm 0644 %{SOURCE1}  %{buildroot}%{_unitdir}/xymonlaunch.service
    install -Dpm 0644 %{SOURCE14} %{buildroot}%{serverconf}
    install -Dpm 0644 %{SOURCE15} %{buildroot}%{clientconf}
fi
install -Dpm 0644 %{SOURCE4}  %{buildroot}%{_presetdir}/50-xymonlaunch.preset
install -Dpm 0644 %{SOURCE5}  %{buildroot}%{_tmpfilesdir}/xymon.conf
install -Dpm 0644 %{SOURCE6}  %{buildroot}%{_sysconfdir}/logrotate.d/xymon
install -Dpm 0644 %{SOURCE7}  %{buildroot}%{_sysconfdir}/sysconfig/xymonlaunch
install -Dpm 0644 %{SOURCE8}  %{buildroot}%{_sysconfdir}/sysconfig/xymon-client
install -Dpm 0644 %{SOURCE11} %{buildroot}%{_sysctldir}/70-xymon.conf
%if %{defined _sysusersdir}
install -Dpm 0644 %{SOURCE13} %{buildroot}%{_sysusersdir}/xymon.conf
%endif

# Over the built clientupdate, in the client tree xymon-client ships. Its manual pages stay: the web help's index and xymon(7) link the
# HTML copy, so removing it leaves dead links, and the program says for
# itself why it declines when an update is asked for.
install -pm 0755 %{SOURCE16} %{buildroot}%{xymonhome}/client/bin/clientupdate

# xymond_client into the client tree, where xymonclient.sh --local runs it
# ($XYMONHOME/bin) and where upstream's install-localclient puts it for a
# client-only build. A link stays in server/bin for xymond's client channel,
# which runs it from there; the server requires xymon-client, which ships the
# target, so the link always resolves. Debian's split does the same.
mv %{buildroot}%{xymonhome}/server/bin/xymond_client %{buildroot}%{xymonhome}/client/bin/xymond_client
ln -s ../../client/bin/xymond_client %{buildroot}%{xymonhome}/server/bin/xymond_client

# Admin conveniences on $PATH, not used by the unit: xymonlaunch-run
# execs the server tree's binaries directly, so these are for people
# typing xymoncmd or xymon by hand.
install -d %{buildroot}%{_bindir} %{buildroot}%{_sbindir}
ln -sf %{xymonhome}/server/bin/xymon    %{buildroot}%{_bindir}/xymon
ln -sf %{xymonhome}/server/bin/xymoncmd %{buildroot}%{_bindir}/xymoncmd
ln -sf %{xymonhome}/server/bin/xymonlaunch %{buildroot}%{_sbindir}/xymonlaunch

# The build generates this into Xymon's own etc, which no web server
# reads; move it where httpd does. Policy, not an upstream gap: where a
# web server reads its drop-ins, and whether it loads one by itself, is
# each distribution's business (Debian stages it for dh_apache2 instead).
install -d %{buildroot}%{_sysconfdir}/httpd/conf.d
mv %{buildroot}%{_sysconfdir}/xymon/xymon-apache.conf \
   %{buildroot}%{_sysconfdir}/httpd/conf.d/xymon-apache.conf

# The www tree mixes two kinds of thing. gifs, help and menu are shipped
# content that never changes on a running host, so the FHS puts them in
# /usr/share; html, notes, rep, snap and wml are state, and xymongen
# writes generated pages into www itself, so XYMONWWWDIR stays writable
# where it is.
#
# INSTALLSTATICWWWDIR (configured above, xymon#414, from 4.3.32) makes the
# build install the static three into /usr/share/xymon/www and symlink them back
# into the www tree, so every /xymon/ URL and on-disk path still works and
# nothing in xymonserver.cfg or the CGIs learns a second location. httpd
# needs no extra config: the generated one sets FollowSymLinks on the www
# directory, which is what lets it cross into /usr/share (verified -- without
# it the same request is a 403).
# 4.3.31's configure ignores INSTALLSTATICWWWDIR, and the stable channel
# still builds it: there the loop below does the move by hand. Where the
# build already made the link it does nothing; it goes once the stable
# channel builds 4.3.32.
install -d %{buildroot}%{_datadir}/xymon/www
for d in gifs help menu; do
    [ -L %{buildroot}%{_sharedstatedir}/xymon/www/$d ] && continue
    mv %{buildroot}%{_sharedstatedir}/xymon/www/$d %{buildroot}%{_datadir}/xymon/www/$d
    ln -sf %{_datadir}/xymon/www/$d %{buildroot}%{_sharedstatedir}/xymon/www/$d
done

# rep and snap, the on-demand reports and snapshots, are the third kind:
# regenerable, safe to delete, so the FHS puts them in /var/cache. Moved
# and symlinked back like the static three, so the URLs and any
# xymonserver.cfg kept from an older install still land there. From 4.3.32
# XYMONCACHEWWWDIR (xymon#443) names the new place, so the shipped config
# points at it directly; 4.3.31's has no such line and the sed changes
# nothing. xymon-tmpfiles.conf recreates the directories if /var/cache is
# cleared: snapshot.cgi does not make its own (xymon#443).
install -d %{buildroot}%{_localstatedir}/cache/xymon/www
for d in rep snap; do
    mv %{buildroot}%{_sharedstatedir}/xymon/www/$d %{buildroot}%{_localstatedir}/cache/xymon/www/$d
    ln -sf %{_localstatedir}/cache/xymon/www/$d %{buildroot}%{_sharedstatedir}/xymon/www/$d
done
sed -i 's|^XYMONCACHEWWWDIR="[^"]*"|XYMONCACHEWWWDIR="%{_localstatedir}/cache/xymon/www"|' \
    %{buildroot}%{_sysconfdir}/xymon/xymonserver.cfg

# That config points AuthUserFile/AuthGroupFile at these; the build never
# creates them, and without the password file every /xymon-seccgi request
# is a 500. Shipped empty: no user can authenticate until the admin adds
# one with htpasswd.
touch %{buildroot}%{_sysconfdir}/xymon/xymonpasswd
touch %{buildroot}%{_sysconfdir}/xymon/xymongroups

# The modules' source, shipped as %%doc from the build dir --
# %%doc cannot take a %%{SOURCEn} path directly.
cp -p %{SOURCE9} %{SOURCE10} .

# Development files. The build installs neither headers nor the static
# libraries, so take them from the build tree. include/ and lib/ must stay
# siblings: libxymon.h pulls in 52 further headers as "../lib/...", so a
# flat include directory would break on the first #include.
install -d %{buildroot}%{_includedir}/xymon/include \
           %{buildroot}%{_includedir}/xymon/lib \
           %{buildroot}%{_libdir}/xymon
install -pm 0644 include/*.h %{buildroot}%{_includedir}/xymon/include/
install -pm 0644 lib/*.h     %{buildroot}%{_includedir}/xymon/lib/
install -pm 0644 lib/*.a     %{buildroot}%{_libdir}/xymon/

# xymon.pc: ship a pkg-config file with -devel, written by hand. The one
# install-devel generates (xymon#410) has Xymon's home as its prefix, unused
# since includedir and libdir are absolute. The archives are static, so the
# libraries they call go in Libs, not Libs.private: a module links with a
# plain `pkg-config --libs xymon`. They are PCRE2 and OpenSSL, the only
# external symbols the archives leave undefined; zlib, RRD and tirpc are
# needed by Xymon's programs, not by these archives.
mkdir -p %{buildroot}%{_libdir}/pkgconfig
cat > %{buildroot}%{_libdir}/pkgconfig/xymon.pc <<'PC'
prefix=%{_prefix}
includedir=%{_includedir}/xymon
libdir=%{_libdir}/xymon

Name: xymon
Description: Xymon monitoring system libraries and headers
Version: %{version}
Cflags: -I${includedir}/include
Libs: -L${libdir} -lxymon -lxymoncomm -lxymontime -lpcre2-8 -lssl -lcrypto
PC

# Diagnostic tools. The build makes them in its `all` target, but only the
# opt-in install-tools target installs them, so %%make_install above does
# not. Through that target rather than copied by name, so xymon-tools ships
# exactly what upstream installs: not tree, which lib/ builds but does not
# install. It takes INSTALLBINDIR and MANROOT from the configure step.
%{__make} install-tools INSTALLROOT=%{buildroot} PKGBUILD=1

# The client's temporary files and logs belong in /var and its configuration
# in /etc: the FHS wants /usr shareable and read-only, and xymonclient.cfg
# (XYMSRV) is the most-edited file on a client host. Upstream's build has
# always done this for the server -- server/etc -> INSTALLETCDIR -- and from
# 4.3.32 does it for the client, from the INSTALLCLIENT*DIR configured above
# (xymon#411). Every reference to these places, in clientlaunch.cfg and the
# server's tasks.cfg alike, is spelled $XYMONCLIENTHOME/... and resolves
# through the symlink.
#
# 4.3.31's configure ignores INSTALLCLIENT*DIR, and the stable channel still
# builds it: there the block below makes the same moves by hand. Where the
# build already made the etc link it is skipped; it goes once the stable
# channel builds 4.3.32.
if [ ! -L %{buildroot}%{xymonhome}/client/etc ]; then
    rm -rf %{buildroot}%{xymonhome}/client/tmp %{buildroot}%{xymonhome}/client/logs
    ln -sf /var/tmp                %{buildroot}%{xymonhome}/client/tmp
    ln -sf %{_localstatedir}/log/xymon %{buildroot}%{xymonhome}/client/logs

    install -d %{buildroot}%{_sysconfdir}/xymon-client
    mv %{buildroot}%{xymonhome}/client/etc/* %{buildroot}%{_sysconfdir}/xymon-client/
    rmdir %{buildroot}%{xymonhome}/client/etc
    ln -sf %{_sysconfdir}/xymon-client %{buildroot}%{xymonhome}/client/etc

    # The drop-in directories clientlaunch.cfg and xymonclient.cfg each
    # declare, which nothing creates in 4.3.31: xymond/Makefile makes all nine
    # of the server's, and client/Makefile makes these two only from 4.3.32
    # (xymon#411). They are empty -- the point is the directory, not its
    # contents. Without it the only way to add a client task is to edit
    # clientlaunch.cfg, which is %%config(noreplace): an edited copy stops
    # following upstream, and the day the shipped file does change it arrives
    # as a .rpmnew to merge by hand rather than as an upgrade. With the
    # directory, a customisation is a file of the admin's own and the shipped
    # config keeps upgrading. The `optional` in the declaration means a
    # missing directory is skipped silently (lib/stackio.c, dbgprintf rather
    # than errprintf), so nothing says why a drop-in was never read.
    install -d %{buildroot}%{_sysconfdir}/xymon-client/clientlaunch.d \
               %{buildroot}%{_sysconfdir}/xymon-client/xymonclient.d
fi

# Both drop-in directories are in the one buildroot, whoever made them, and
# both belong to xymon-client, so a server has them too. The server's own
# client reads xymonclient.cfg, and with it xymonclient.d. It never reads
# clientlaunch.cfg (the server launches its client from tasks.cfg), so on a
# server a drop-in in clientlaunch.d is unused; extra server tasks belong in
# tasks.d.

%pretrans -p <lua>
%refuse_old_layout
%migrate_tree
movetree("%{xymonhome}/client/etc", "%{_sysconfdir}/xymon-client")
movetree("%{_sharedstatedir}/xymon/www/gifs", "%{_datadir}/xymon/www/gifs")
movetree("%{_sharedstatedir}/xymon/www/help", "%{_datadir}/xymon/www/help")
movetree("%{_sharedstatedir}/xymon/www/menu", "%{_datadir}/xymon/www/menu")
-- The flat layout before it, %{_datadir}/xymon/{gifs,help,menu}: what an
-- admin added there follows into www/.
movetree("%{_datadir}/xymon/gifs", "%{_datadir}/xymon/www/gifs")
movetree("%{_datadir}/xymon/help", "%{_datadir}/xymon/www/help")
movetree("%{_datadir}/xymon/menu", "%{_datadir}/xymon/www/menu")
movetree("%{_sharedstatedir}/xymon/www/rep", "%{_localstatedir}/cache/xymon/www/rep")
movetree("%{_sharedstatedir}/xymon/www/snap", "%{_localstatedir}/cache/xymon/www/snap")

%pretrans client -p <lua>
%refuse_old_layout
-- The client package ships no www tree, so it has only the one move.
%migrate_tree
movetree("%{xymonhome}/client/etc", "%{_sysconfdir}/xymon-client")

%pretrans tools -p <lua>
%refuse_old_layout

%pre
%create_xymon_account

%pre client
%create_xymon_account

%post
# The server's preset enables the unit on install: a server is meant to
# run, unlike a fresh client (see %%files client). That includes a client
# being promoted -- installing the server is the decision to run one.
%systemd_post xymonlaunch.service
%tmpfiles_create %{_tmpfilesdir}/xymon.conf
# The backfeed-queue limits apply now rather than at the next boot.
%sysctl_apply 70-xymon.conf
# Replace the placeholder baked in at build time (see %%build).
#
# hosts.cfg gets the same treatment, and it is not cosmetic. The build
# bakes "localhost" there too, but the server's own client reports under
# uname -n, and xymond_client silently drops a report whose host it
# cannot find: it logs "Client report from host X" and returns before
# running a single check, so cpu, disk, memory and procs never appear
# while the host still shows green from the network tests. A second
# 127.0.0.1 entry for uname -n would work too (Xymon keys hosts by name),
# but renaming the one entry keeps the server listed once.
if [ $1 -eq 1 ]; then
    sed -i -e "s/^XYMONSERVERHOSTNAME=.*/XYMONSERVERHOSTNAME=\"$(uname -n)\"/" \
           -e "s/^XYMONSERVERWWWNAME=.*/XYMONSERVERWWWNAME=\"$(uname -n)\"/" \
        %{_sysconfdir}/xymon/xymonserver.cfg || :
    sed -i -e "s/^\\(127\\.0\\.0\\.1[[:space:]]\\+\\)localhost\\b/\\1$(uname -n)/" \
        %{_sysconfdir}/xymon/hosts.cfg || :
fi
# An upgrade keeps the xymonserver.cfg that is there: the rewrite above makes
# every installed copy a changed one, so rpm never replaces it and the new
# file arrives as .rpmnew. A copy from before 4.3.32 has no XYMONRUNDIR, and
# 4.3.32 then falls back to the log directory for its pidfiles and
# xymond_rrd's control sockets -- where the CGIs may not go under SELinux, so
# a graph is drawn without the updates still pending. Nothing tells an admin
# to merge the .rpmnew, so the one line is added here. Only when it is
# missing: a value the admin set stands. 4.3.31 does not read it, so there
# the line waits for the upgrade that does.
if [ $1 -ge 2 ] && [ -f %{_sysconfdir}/xymon/xymonserver.cfg ] &&
   ! grep -q '^XYMONRUNDIR=' %{_sysconfdir}/xymon/xymonserver.cfg; then
    printf '\n# Added on upgrade by the xymon package; xymonserver.cfg.rpmnew says what it is.\nXYMONRUNDIR="/run/xymon"\n' \
        >> %{_sysconfdir}/xymon/xymonserver.cfg || :
fi
%if %{with selinux}
# Never fatal: a container or a machine with SELinux disabled has no
# working semodule, and failing there would abort an otherwise fine
# installation. Before %%posttrans labels port 1984 with the module's
# xymon_port_t.
for v in %{selinux_variants}; do
    semodule -s "$v" -i %{_datadir}/selinux/"$v"/xymon.pp >/dev/null 2>&1 || :
done
%endif

%posttrans
# Help files shipped up to 4.3.31 and dropped in 4.3.32, which removed
# the Big Brother and Hobbit upgrade path. %%pretrans moved them with the
# rest of help/, out of the old package's path, so erasing it no longer
# finds them and nothing owns them. Named, because once moved a file the
# old package owned cannot be told apart from one the admin added.
for f in Renaming-430.txt bb-to-xymon.html upgrade-to-430.txt; do
    rm -f "%{_datadir}/xymon/www/help/$f"
done

# In %%posttrans, not %%post: semanage comes from a weak dependency, which
# does not order the transaction -- on Fedora 44 dnf installed it after
# this package, %%post found no semanage, and nothing was labeled. By now
# everything the transaction brings is in place.
# Label the tree so it works on an enforcing host: the default policy has
# no contexts for /usr/lib/xymon, so everything there is lib_t and the
# state under /var/lib/xymon var_lib_t.
#  - bin/ as bin_t: systemd has no transition for a lib_t ExecStart, so
#    xymonlaunch and every daemon it starts would stay in init_t, which
#    may not reach xymond's port, the client's temp files or the network
#    tests' ports. From bin_t they run as unconfined_service_t.
#  - cgiwrap back to httpd_sys_script_exec_t, after bin/: every CGI in
#    cgi-bin and cgi-secure is a hard link to it, one inode, so bin_t
#    there would relabel all of them and they would run as httpd_t.
#  - rrd/ readable, and tmp/ and /run/xymon writable, by the CGIs: showgraph
#    reads the RRD files and writes xymond_rrd's rrdctl sockets to flush
#    them -- in tmp/ up to 4.3.31, in XYMONRUNDIR from 4.3.32.
#  - hist/, histlogs/ and hostdata/ readable by the CGIs: the history pages,
#    an availability report or a snapshot, and an earlier client report are
#    all read from them. Left var_lib_t, the history page is refused and a
#    report is built without the history it summarises.
#  - critical.cfg, its backup and xymonpasswd writable by the CGIs: the
#    critical-systems editor and the user pages rewrite them in place. They
#    are apache's by owner already (%%files); etc_t alone still refuses.
#  - port 1984 as xymon_port_t, which the module lets only the CGIs reach.
# /run/xymon is named /var/run/xymon: the policy makes /run equivalent to
# /var/run, and semanage refuses a rule under /run ("conflicts with
# equivalency rule"); the label then applies to /run/xymon, as matchpathcon
# shows.
# Best-effort by design -- semanage only exists where the SELinux tooling
# is installed, and a container or disabled-SELinux host needs none of
# this. An upgrade re-adds rules it already has, which semanage refuses.
if command -v semanage >/dev/null 2>&1; then
    semanage fcontext -a -t httpd_sys_script_exec_t '%{xymonhome}/cgi-bin(/.*)?'    2>/dev/null || :
    semanage fcontext -a -t httpd_sys_script_exec_t '%{xymonhome}/cgi-secure(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_sharedstatedir}/xymon/www(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_datadir}/xymon(/.*)?' 2>/dev/null || :
    # rep and snap moved to /var/cache; the rules an older package added
    # for their /var/lib paths would otherwise outlive it.
    semanage fcontext -d '%{_sharedstatedir}/xymon/www/rep(/.*)?'  2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/www/snap(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_localstatedir}/cache/xymon(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_rw_content_t '%{_localstatedir}/cache/xymon/www/rep(/.*)?'  2>/dev/null || :
    semanage fcontext -a -t httpd_sys_rw_content_t '%{_localstatedir}/cache/xymon/www/snap(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t bin_t '%{xymonhome}/server/bin(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t bin_t '%{xymonhome}/client/bin(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_script_exec_t '%{xymonhome}/server/bin/cgiwrap' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_sharedstatedir}/xymon/rrd(/.*)?'    2>/dev/null || :
    semanage fcontext -a -t httpd_sys_rw_content_t '%{_sharedstatedir}/xymon/tmp(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_rw_content_t '/var/run/xymon(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_sharedstatedir}/xymon/hist(/.*)?'     2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_sharedstatedir}/xymon/histlogs(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_content_t '%{_sharedstatedir}/xymon/hostdata(/.*)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_rw_content_t '%{_sysconfdir}/xymon/critical\.cfg(\.bak)?' 2>/dev/null || :
    semanage fcontext -a -t httpd_sys_rw_content_t '%{_sysconfdir}/xymon/xymonpasswd' 2>/dev/null || :
    restorecon -R %{xymonhome}/cgi-bin %{xymonhome}/cgi-secure \
        %{xymonhome}/server/bin %{xymonhome}/client/bin \
        %{_sharedstatedir}/xymon/www %{_sharedstatedir}/xymon/rrd \
        %{_sharedstatedir}/xymon/tmp %{_datadir}/xymon /run/xymon \
        %{_localstatedir}/cache/xymon \
        %{_sharedstatedir}/xymon/hist %{_sharedstatedir}/xymon/histlogs \
        %{_sharedstatedir}/xymon/hostdata \
        %{_sysconfdir}/xymon/critical.cfg %{_sysconfdir}/xymon/critical.cfg.bak \
        %{_sysconfdir}/xymon/xymonpasswd 2>/dev/null || :
%if %{with selinux}
    semanage port -a -t xymon_port_t -p tcp 1984 2>/dev/null || :
%endif
fi
# A running httpd does not pick up a new conf.d drop-in until it reloads,
# so without this the /xymon UI stays unreachable until the next restart.
# Policy, not an upstream gap: the service name and the init system are
# distribution business. Best-effort because this package requires
# httpd-filesystem, not httpd -- a host without a web server, or a
# container with no PID 1, is fine. try-reload-or-restart reloads if
# httpd is up and does not start it if it is not; a failed reload must
# not abort the install. After the labeling above, so httpd can reach
# the trees it has just been pointed at.
if [ -d /run/systemd/system ]; then
    systemctl try-reload-or-restart httpd.service >/dev/null 2>&1 || :
fi
# A promotion: the unit is still running the client role it started with.
# Restart it into the server role now that the server's files are labeled.
# Keyed on what runs, not on how this transaction got here: anything but the
# server tree's launcher is the client role, running or still waiting for
# its server in xymonlaunch-run.
if [ -d /run/systemd/system ] && systemctl is-active --quiet xymonlaunch.service; then
    pid=$(systemctl show -p MainPID --value xymonlaunch.service 2>/dev/null)
    if [ -n "$pid" ] && ! tr '\0' ' ' < /proc/"$pid"/cmdline 2>/dev/null | grep -q '/server/bin/xymonlaunch'; then
        systemctl daemon-reload >/dev/null 2>&1 || :
        systemctl restart xymonlaunch.service >/dev/null 2>&1 || :
    fi
fi

%preun
# Erase only: a demotion (dnf remove xymon), or the first half of removing
# both packages. The server is stopped here, while server.conf still
# applies: that keeps xymond's children alive through the stop so they
# finish their checkpoints. Enablement belongs to the unit, which is
# xymon-client's: it stays, and %%postun brings the client role up.
if [ $1 -eq 0 ]; then
    systemctl stop xymonlaunch.service >/dev/null 2>&1 || :
fi

%postun
%systemd_postun_with_restart xymonlaunch.service
# A demotion: the client package stays, with the unit. Bring the client role
# up if the unit is enabled; a disabled one stays as the admin left it.
if [ $1 -eq 0 ] && [ -e %{clientconf} ] && [ -d /run/systemd/system ] &&
   systemctl is-enabled --quiet xymonlaunch.service 2>/dev/null; then
    systemctl daemon-reload >/dev/null 2>&1 || :
    systemctl start xymonlaunch.service >/dev/null 2>&1 || :
fi
# The removal half of the %%posttrans reload. The conf.d drop-in is gone, but a
# running httpd keeps serving /xymon from the config it last read, aliased
# to trees just deleted, until something reloads it. Erase only: on an
# upgrade the new package's %%posttrans reloads against the new
# file. Same guard and same best effort as %post.
if [ $1 -eq 0 ] && [ -d /run/systemd/system ]; then
    systemctl try-reload-or-restart httpd.service >/dev/null 2>&1 || :
fi
if [ $1 -eq 0 ] && command -v semanage >/dev/null 2>&1; then
    semanage fcontext -d '%{xymonhome}/cgi-bin(/.*)?'    2>/dev/null || :
    semanage fcontext -d '%{xymonhome}/cgi-secure(/.*)?' 2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/www(/.*)?'      2>/dev/null || :
    semanage fcontext -d '%{_datadir}/xymon(/.*)?'                 2>/dev/null || :
    semanage fcontext -d '%{_localstatedir}/cache/xymon(/.*)?'          2>/dev/null || :
    semanage fcontext -d '%{_localstatedir}/cache/xymon/www/rep(/.*)?'  2>/dev/null || :
    semanage fcontext -d '%{_localstatedir}/cache/xymon/www/snap(/.*)?' 2>/dev/null || :
    semanage fcontext -d '%{xymonhome}/server/bin(/.*)?'           2>/dev/null || :
    semanage fcontext -d '%{xymonhome}/server/bin/cgiwrap'         2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/rrd(/.*)?'      2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/tmp(/.*)?'      2>/dev/null || :
    semanage fcontext -d '/var/run/xymon(/.*)?'                     2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/hist(/.*)?'     2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/histlogs(/.*)?' 2>/dev/null || :
    semanage fcontext -d '%{_sharedstatedir}/xymon/hostdata(/.*)?' 2>/dev/null || :
    semanage fcontext -d '%{_sysconfdir}/xymon/critical\.cfg(\.bak)?' 2>/dev/null || :
    semanage fcontext -d '%{_sysconfdir}/xymon/xymonpasswd'        2>/dev/null || :
    # Shared with the client package, which stays after a demotion and still
    # needs the rule for its client/bin; client.conf says it is there.
    if [ ! -e %{clientconf} ]; then
        semanage fcontext -d '%{xymonhome}/client/bin(/.*)?'       2>/dev/null || :
    fi
    # Before the module goes: semodule will not remove a type in use.
    semanage port -d -t xymon_port_t -p tcp 1984 2>/dev/null || :
fi
%if %{with selinux}
if [ $1 -eq 0 ]; then
    for v in %{selinux_variants}; do
        semodule -s "$v" -r xymon >/dev/null 2>&1 || :
    done
fi
%endif

%files
%license COPYING
%doc README README.CLIENT RELEASENOTES CREDITS Changes
%{_mandir}/man*/*
%exclude %{_mandir}/man1/xymontools.1*
# xymon-client's, with the program they describe.
%exclude %{_mandir}/man8/xymond_client.8*
%exclude %{_mandir}/man5/analysis.cfg.5*
%{_bindir}/xymon
%{_bindir}/xymoncmd
%{_sbindir}/xymonlaunch
# The unit is xymon-client's; this package adds the server role's drop-in.
%dir %{dropindir}
%{serverconf}
%{_presetdir}/50-xymonlaunch.preset
%{_tmpfilesdir}/xymon.conf
%{_sysctldir}/70-xymon.conf
%config(noreplace) %{_sysconfdir}/sysconfig/xymonlaunch
%config(noreplace) %{_sysconfdir}/httpd/conf.d/xymon-apache.conf
%dir %{_sysconfdir}/xymon
%dir %{_sysconfdir}/xymon/tasks.d
%dir %{_sysconfdir}/xymon/web
%config(noreplace) %{_sysconfdir}/xymon/*
# Apache-writable overrides of the glob above (the later entry wins, as
# with logfetch below): the critical-editor CGI writes critical.cfg, and
# httpd reads the auth files the shipped apache config points at.
%config(noreplace) %attr(0644,apache,apache) %{_sysconfdir}/xymon/critical.cfg
%config(noreplace) %attr(0644,apache,apache) %{_sysconfdir}/xymon/critical.cfg.bak
%config(noreplace) %attr(0600,apache,apache) %{_sysconfdir}/xymon/xymonpasswd
%config(noreplace) %attr(0600,apache,apache) %{_sysconfdir}/xymon/xymongroups
%dir %{xymonhome}
%{xymonhome}/server
%exclude %{xymonhome}/server/bin/xymonstackio
%exclude %{xymonhome}/server/bin/xymonlocator
%exclude %{xymonhome}/server/bin/xymonavailability
%exclude %{xymonhome}/server/bin/xymonloadhosts
%exclude %{xymonhome}/server/bin/xymonnetprobe
%{xymonhome}/cgi-bin
%{xymonhome}/cgi-secure
# Static web content -- gifs, help, menu -- in %%{_datadir}/xymon/www,
# reached through symlinks in the www tree (see %%install).
%{_datadir}/xymon
# The client tree the server runs on itself (through tasks.cfg) is
# xymon-client's, which this package requires.
%attr(0755,xymon,xymon) %dir %{_localstatedir}/log/xymon
%attr(-,xymon,xymon) %{_sharedstatedir}/xymon
%attr(0755,xymon,xymon) %dir %{_localstatedir}/cache/xymon
%attr(0755,xymon,xymon) %dir %{_localstatedir}/cache/xymon/www
%attr(0775,xymon,apache) %dir %{_localstatedir}/cache/xymon/www/rep
%attr(0775,xymon,apache) %dir %{_localstatedir}/cache/xymon/www/snap
%if %{with xymonping}
%attr(4750,root,xymon) %{xymonhome}/server/bin/xymonping
%endif
%if %{with selinux}
%{_datadir}/selinux/*/xymon.pp
%endif
# The modules' source, beside the compiled ones %%post loads.
%doc xymon.te
%doc xymon-client.te

%post client
# On install, the client's policy: no preset, so the unit stays disabled
# until the client is configured (see %%files client). When the server is
# installed in the same transaction, its %%post runs after this one and
# applies the server's preset.
%systemd_post xymonlaunch.service
# The old layout shipped xymon-client.service; carry its enablement and
# any running instance over to the shared name, then clear it.
# is-enabled and is-active are separate checks: an enabled-but-stopped
# client must stay enabled. Gated on the old unit file still existing,
# true only during the migrating upgrade -- otherwise this would run on
# every future upgrade and stop an admin's own unit of that name.
if [ $1 -ge 2 ] && [ -e %{_unitdir}/xymon-client.service ]; then
    if systemctl is-enabled --quiet xymon-client.service 2>/dev/null; then
        systemctl --no-reload enable xymonlaunch.service >/dev/null 2>&1 || :
    fi
    if systemctl is-active --quiet xymon-client.service 2>/dev/null; then
        systemctl stop xymon-client.service >/dev/null 2>&1 || :
        systemctl start xymonlaunch.service >/dev/null 2>&1 || :
    fi
    systemctl --no-reload disable xymon-client.service >/dev/null 2>&1 || :
fi
%if %{with selinux}
for v in %{selinux_variants}; do
    semodule -s "$v" -i %{_datadir}/selinux/"$v"/xymon-client.pp >/dev/null 2>&1 || :
done
%endif
exit 0

%posttrans client
# client/bin as bin_t, for the reason given in the server's %%posttrans:
# from a lib_t ExecStart the client would run in init_t. In %%posttrans
# for the same reason too, and with the same best effort.
if command -v semanage >/dev/null 2>&1; then
    semanage fcontext -a -t bin_t '%{xymonhome}/client/bin(/.*)?' 2>/dev/null || :
    restorecon -R %{xymonhome}/client/bin 2>/dev/null || :
fi
# xymon-client-local up to 4.3.31 shipped xymond_client in server/bin without
# owning the directories, so upgrading from it leaves them behind, empty and
# owned by no package. rmdir removes only an empty directory, so a server's
# tree is never touched.
rmdir %{xymonhome}/server/bin %{xymonhome}/server 2>/dev/null || :

%preun client
# The unit is this package's: erasing it disables and stops the service.
# The server requires this package, so on a server it is erased after
# xymon, whose %%preun has already stopped the server role.
%systemd_preun xymonlaunch.service

%postun client
%systemd_postun_with_restart xymonlaunch.service
if [ $1 -eq 0 ] && command -v semanage >/dev/null 2>&1; then
    semanage fcontext -d '%{xymonhome}/client/bin(/.*)?' 2>/dev/null || :
fi
%if %{with selinux}
if [ $1 -eq 0 ]; then
    for v in %{selinux_variants}; do
        semodule -s "$v" -r xymon-client >/dev/null 2>&1 || :
    done
fi
%endif
exit 0

%files client
%license COPYING
%doc README.CLIENT
# The one unit, xymonlaunch.service, on every host -- xymonlaunch-run picks
# the role, and the server package adds its drop-in -- plus the client
# role's drop-in. Deliberately NO preset: a fresh
# client must not start unconfigured against the baked-in 127.0.0.1,
# so enablement stays an explicit admin step.
%{_unitdir}/xymonlaunch.service
%dir %{dropindir}
%{clientconf}
%config(noreplace) %{_sysconfdir}/sysconfig/xymon-client
%dir %{xymonhome}
%client_tree_filelist
# Named explicitly so a glob-behaviour change cannot drop it.
%dir %{_sysconfdir}/xymon-client/clientlaunch.d
%attr(0755,xymon,xymon) %dir %{_localstatedir}/log/xymon
%if %{with selinux}
%{_datadir}/selinux/*/xymon-client.pp
%endif
# xymond_client lets a client evaluate thresholds locally (--local in
# clientlaunch.cfg, localclient.cfg above). It was the xymon-client-local
# subpackage; folded in here so local analysis is a config choice, not a
# separate package. The program itself is in client/bin, with the client
# tree above (see %%install).
%{_mandir}/man8/xymond_client.8*
%{_mandir}/man5/analysis.cfg.5*

%files devel
%license COPYING
%dir %{_includedir}/xymon
%{_includedir}/xymon/include
%{_includedir}/xymon/lib
%dir %{_libdir}/xymon
%{_libdir}/xymon/*.a
%{_libdir}/pkgconfig/xymon.pc

%files tools
%license COPYING
%{xymonhome}/server/bin/xymonstackio
%{xymonhome}/server/bin/xymonlocator
%{xymonhome}/server/bin/xymonavailability
%{xymonhome}/server/bin/xymonloadhosts
%{xymonhome}/server/bin/xymonnetprobe
%{_mandir}/man1/xymontools.1*

%changelog
