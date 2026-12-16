#!/bin/sh
#
# Assertions read straight from the rpms -- nothing installed, no
# systemd. The cheap half of the safety net: the two roles' packages
# share a unit and a whole file tree, and a divergence between them is
# invisible to rpmbuild. The expensive half is tests/systemd.sh.
#
# Run from the repository root with the packages in ./out. Needs rpm and
# rpm2cpio, so it runs inside a distro container.
#
# Every comparison asserts its inputs are non-empty first: two empty
# file lists diff clean and the sha256 of nothing equals the sha256 of
# nothing, so a missing tool would otherwise read as a pass.

set -eu

rpmdir=${1:-out}

# Absolute from here on: the unpack below runs from inside a temp
# directory, where a relative path (CI passes "out") would no longer
# resolve.
rpmdir=$(cd "$rpmdir" 2>/dev/null && pwd) || {
	echo "no such directory: ${1:-out}" >&2
	exit 1
}

# cmp and diff come from diffutils, which a minimal image does not
# have. Checked up front so a missing tool is one clear error rather
# than a scatter of confusing failures.
for t in rpm rpm2cpio cpio cmp diff; do
	command -v "$t" >/dev/null 2>&1 || {
		echo "missing $t -- needs rpm, cpio and diffutils, inside a distro container" >&2
		exit 1
	}
done

fail=0
check() {
	if out=$(eval "$2" 2>&1); then
		echo "ok       $1"
	else
		echo "NOT OK   $1"
		printf '%s\n' "$out" | sed 's/^/         | /'
		fail=1
	fi
}

# One rpm per pattern: several builds in ./out would make every
# assertion below read whichever the filesystem returned first.
one_rpm() {
	found=$(find "$rpmdir" -name "$1" ! -name '*.src.rpm')
	[ -n "$found" ] || { echo "no rpm matched $1 in $rpmdir" >&2; return 1; }
	[ "$(printf '%s\n' "$found" | wc -l)" -eq 1 ] \
		|| { echo "expected one rpm for $1, got:" >&2; printf '%s\n' "$found" >&2; return 1; }
	printf '%s\n' "$found"
}

server=$(one_rpm 'xymon-[0-9]*.rpm') || exit 1
client=$(one_rpm 'xymon-client-[0-9]*.rpm') || exit 1

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Unpack both payloads once, so the content assertions below read real
# files: a path that moved becomes a missing file (a failure), not an
# empty pipe that greps as absent.
for role in server client; do
	eval "rpmfile=\$$role"
	mkdir -p "$work/$role"
	(cd "$work/$role" && rpm2cpio "$rpmfile" | cpio -idm --quiet)
done

unit=usr/lib/systemd/system/xymonlaunch.service
serverconf=usr/lib/systemd/system/xymonlaunch.service.d/server.conf
clientconf=usr/lib/systemd/system/xymonlaunch.service.d/client.conf
dispatcher=usr/lib/xymon/client/bin/xymonlaunch-run

echo "== the exclusion is stated in metadata =="

# The design's core promise. Without this tag the packages silently
# co-install and both roles' launchers fight over the same host.
check "xymon declares Conflicts: xymon-client" \
	"rpm -qp --conflicts $server | grep -qx 'xymon-client'"

check "xymon does not require xymon-client (the client is embedded)" \
	"! rpm -qp --requires $server | grep -q '^xymon-client'"

echo "== one unit name, one dispatcher, both packages =="

# Both roles must present the same service name, and the unit and
# dispatcher must be identical in both packages -- they are the same
# files from one build, and a divergence would mean a host behaves
# differently depending on which package delivered it.
for role in server client; do
	check "the $role package ships xymonlaunch.service" \
		"test -s $work/$role/$unit"
	check "the $role package ships the role dispatcher" \
		"test -s $work/$role/$dispatcher && test -x $work/$role/$dispatcher"
	check "the $role package ships no xymon-client.service" \
		"! test -e $work/$role/usr/lib/systemd/system/xymon-client.service"
done

check "the unit is byte-identical in both packages" \
	"cmp $work/server/$unit $work/client/$unit"

check "the dispatcher is byte-identical in both packages" \
	"cmp $work/server/$dispatcher $work/client/$dispatcher"

echo "== the per-role drop-ins =="

# Each role's package owns exactly its own drop-in. These files are also
# the markers the %preun swap guards test, so a package shipping the
# wrong one would make a guard permanently true or permanently false.
check "the server package owns only server.conf" \
	"test -s $work/server/$serverconf && ! test -e $work/server/$clientconf"

check "the client package owns only client.conf" \
	"test -s $work/client/$clientconf && ! test -e $work/client/$serverconf"

# What the composed unit must do, whichever way it was built. On the Source1
# path the base is the client's default and server.conf carries the server's
# kill; on the generated path (xymon#415) the base carries the server's kill
# and the client drop-in reverts it. These assert the effective behaviour,
# keyed on which base was shipped, so neither the server's checkpoint
# protection nor the client's cgroup kill is silently dropped.
check "the server's effective kill protects xymond's children on stop" \
	"if grep -qE '^KillMode=' $work/server/$unit; then
	   grep -q '^KillMode=process' $work/server/$unit &&
	   ! grep -qE '^KillMode=' $work/server/$serverconf
	 else
	   grep -q '^KillMode=process' $work/server/$serverconf &&
	   grep -q '^SendSIGKILL=no' $work/server/$serverconf
	 fi"

check "client.conf waits for the network" \
	"grep -q '^Wants=network-online.target' $work/client/$clientconf &&
	 grep -q '^After=network-online.target' $work/client/$clientconf"

# The server is a listening daemon whose tasks retry; making it wait for
# wait-online delays monitoring by up to minutes on every boot.
check "the base unit does not wait for the network" \
	"! grep -q 'network-online' $work/server/$unit"

# A wedged client must not run beside its replacement, so the client's
# effective kill is control-group. On the Source1 path the base's default
# gives it (no override); on the generated path the base is process and
# client.conf resets it to control-group.
check "the client's effective kill is control-group" \
	"if grep -qE '^KillMode=' $work/client/$unit; then
	   grep -q '^KillMode=control-group' $work/client/$clientconf
	 else
	   ! grep -qE '^(KillMode|SendSIGKILL)=' $work/client/$unit &&
	   ! grep -qE '^KillMode=' $work/client/$clientconf
	 fi"

echo "== enablement policy =="

# A fresh client must not start unconfigured: its baked-in XYMSRV is
# 127.0.0.1, so an auto-enabled client reports into the void and fills
# logs. Only the server carries the enable preset.
check "only the server package ships the enable preset" \
	"ls $work/server/usr/lib/systemd/system-preset/*xymonlaunch* >/dev/null 2>&1 &&
	 ! ls $work/client/usr/lib/systemd/system-preset/ >/dev/null 2>&1"

echo "== static web content is package data, not state =="

# gifs, help and menu never change on a running host, so the FHS puts
# them in /usr/share; only what the daemons write stays in /var/lib.
# The symlinks are what keep every /xymon/ URL and on-disk path working
# after the move.
for d in gifs help menu; do
	check "$d ships in /usr/share/xymon/www" \
		"test -d $work/server/usr/share/xymon/www/$d &&
		 test -n \"\$(ls -A $work/server/usr/share/xymon/www/$d)\""
	check "www/$d is a symlink to it" \
		"test -L $work/server/var/lib/xymon/www/$d &&
		 readlink $work/server/var/lib/xymon/www/$d | grep -qx /usr/share/xymon/www/$d"
done

# xymongen writes the generated pages into www itself, and these
# subdirectories are written by the daemons, so they must stay real
# directories in /var/lib -- moving them would break a running server.
for d in html notes; do
	check "www/$d stays a real directory in /var/lib" \
		"test -d $work/server/var/lib/xymon/www/$d &&
		 ! test -L $work/server/var/lib/xymon/www/$d"
done

# rep and snap are regenerable, so they ship in /var/cache, and the
# symlinks keep the /xymon/rep and /xymon/snap URLs and any older
# xymonserver.cfg pointing at www/rep and www/snap working.
for d in rep snap; do
	check "$d ships in /var/cache/xymon/www" \
		"test -d $work/server/var/cache/xymon/www/$d &&
		 ! test -L $work/server/var/cache/xymon/www/$d"
	check "www/$d is a symlink to it" \
		"test -L $work/server/var/lib/xymon/www/$d &&
		 readlink $work/server/var/lib/xymon/www/$d | grep -qx /var/cache/xymon/www/$d"
done

# FollowSymLinks on the www directory is what lets httpd cross into
# /usr/share; without it the same request is a 403. tests/install.sh
# proves the serving end to end, this keeps the directive from being
# dropped by an edit to the generated config.
check "the apache config keeps FollowSymLinks on the www directory" \
	"grep -A2 '<Directory \"/var/lib/xymon/www\">' $work/server/etc/httpd/conf.d/xymon-apache.conf |
	 grep -q '^ *Options .*FollowSymLinks'"

echo "== the shared client tree is identical in both packages =="

# The two packages ship the same client tree from the same build. If the
# %files entries drift -- a config that is %config(noreplace) in one
# role and not the other, or different permissions -- an upgrade would
# silently reset an admin's edits on one kind of host only. rpmbuild
# cannot see this; comparing the two manifests can.
check "both packages list the same client tree files" \
	"rpm -qlp $server | grep '^/usr/lib/xymon/client/' | sort > $work/s.files &&
	 rpm -qlp $client | grep '^/usr/lib/xymon/client/' | sort > $work/c.files &&
	 test -s $work/s.files && diff $work/s.files $work/c.files"

check "both packages mark the same client configs %config(noreplace)" \
	"rpm -qcp $server | grep '^/etc/xymon-client/' | sort > $work/s.conf &&
	 rpm -qcp $client | grep '^/etc/xymon-client/' | sort > $work/c.conf &&
	 test -s $work/s.conf && diff $work/s.conf $work/c.conf"

# The FHS wants /usr shareable and read-only, so the client's editable
# files must not live there. Upstream symlinks the server's etc to
# /etc/xymon; this packaging adds the matching client link, and every
# upstream-shaped $XYMONCLIENTHOME/etc/... path resolves through it.
for role in server client; do
	check "the $role package keeps client config out of /usr" \
		"! rpm -qcp \$$role | grep -q '^/usr/'"
	check "the $role package links client/etc to /etc/xymon-client" \
		"test -L $work/$role/usr/lib/xymon/client/etc &&
		 readlink $work/$role/usr/lib/xymon/client/etc | grep -qx /etc/xymon-client"
	# The same for what the client writes. From 4.3.32 the build makes all
	# three links and the spec's own moves are skipped when the etc one is
	# there, so a build that made only that one would ship the other two as
	# directories under /usr.
	check "the $role package links client/tmp to /var/tmp" \
		"readlink $work/$role/usr/lib/xymon/client/tmp | grep -qx /var/tmp"
	check "the $role package links client/logs to /var/log/xymon" \
		"readlink $work/$role/usr/lib/xymon/client/logs | grep -qx /var/log/xymon"
done

# The one place the two halves of /etc/xymon-client differ on purpose.
# The server never reads clientlaunch.cfg -- it launches its embedded
# client from tasks.cfg -- so a clientlaunch.d it owned would take
# drop-ins and silently never load them. xymonclient.d is read by both
# roles and ships in both. Ownership is a manifest question, so this
# reads rpm -qlp rather than the unpacked payload, where cpio would
# create a parent directory whether or not anything listed it.
check "only the client package owns clientlaunch.d" \
	"rpm -qlp $client | grep -qx /etc/xymon-client/clientlaunch.d &&
	 ! rpm -qlp $server | grep -qx /etc/xymon-client/clientlaunch.d"

check "both packages own xymonclient.d" \
	"rpm -qlp $server | grep -qx /etc/xymon-client/xymonclient.d &&
	 rpm -qlp $client | grep -qx /etc/xymon-client/xymonclient.d"

# Upstream's clientupdate tries to unpack a tarball the server pushes over
# a tree rpm owns. Both packages ship this packaging's stand-in instead
# (rpm/sources/clientupdate), the same file in each. Read from the
# payload rather than compared with rpm/sources, so the suite still runs
# on the rpms alone.
check "both packages ship the packaged clientupdate, not upstream's" \
	"for r in server client; do
	   grep -q 'update it with the package manager' $work/\$r/usr/lib/xymon/client/bin/clientupdate || exit 1
	 done &&
	 cmp $work/server/usr/lib/xymon/client/bin/clientupdate $work/client/usr/lib/xymon/client/bin/clientupdate"

check "the client tree has identical modes and ownership in both" \
	"rpm -qp --qf '[%{FILENAMES} %{FILEMODES:octal} %{FILEUSERNAME} %{FILEGROUPNAME}\n]' $server |
	   grep '^/usr/lib/xymon/client/' | sort > $work/s.attr &&
	 rpm -qp --qf '[%{FILENAMES} %{FILEMODES:octal} %{FILEUSERNAME} %{FILEGROUPNAME}\n]' $client |
	   grep '^/usr/lib/xymon/client/' | sort > $work/c.attr &&
	 test -s $work/s.attr && diff $work/s.attr $work/c.attr"

check "logrotate ships with both roles, editable in both" \
	"rpm -qcp $server | grep -qx '/etc/logrotate.d/xymon' &&
	 rpm -qcp $client | grep -qx '/etc/logrotate.d/xymon'"

echo "== the swap guards reference files that exist =="

# The %preun guards decide whether a swap is in progress by probing the
# other role's drop-in. If a rename ever left a guard pointing at a path
# no package ships, the guard would be silently always-true and the swap
# would disable the shared unit on the promoted host.
check "the server's scriptlets probe a path the client package ships" \
	"rpm -qp --scripts $server | grep -q '$clientconf' && test -s $work/client/$clientconf"

check "the client's scriptlets probe a path the server package ships" \
	"rpm -qp --scripts $client | grep -q '$serverconf' && test -s $work/server/$serverconf"

check "the dispatcher keys off the same marker as the scriptlets" \
	"grep -q '$serverconf' $work/server/$dispatcher"

echo "== both roles can stand up the account alone =="

# With no dependency between the packages, whichever is installed must
# bring the xymon account with it. Two mechanisms are legitimate and
# which one applies is the distro's choice, not ours: EL expands the
# sysusers macro into a %pre scriptlet (and EL8, which predates the
# macro, uses the spec's own useradd fallback), while Fedora expands it
# to nothing and creates the account from the shipped sysusers.d
# snippet through systemd's file trigger. Accept either; require one.
for role in server client; do
	eval "rpmfile=\$$role"
	check "the $role package can create the xymon account on its own" \
		"rpm -qp --scripts $rpmfile | grep -qE 'sysusers|useradd' ||
		 test -s $work/$role/usr/lib/sysusers.d/xymon.conf"
done

echo "== the static archives are findable under the conventional name =="
# Convention puts static libraries in a -static subpackage. There is no
# shared library to split them from, so they stay in -devel and the
# Provides records that -- see the comment in the spec. It is metadata,
# so nothing else would notice it disappearing.
devel=$(one_rpm 'xymon-devel-[0-9]*.rpm') || exit 1
check "xymon-devel provides xymon-static" \
	"rpm -qp --provides $devel | grep -q '^xymon-static'"
check "and it is the one carrying the archives" \
	"rpm -qlp $devel | grep -q '\.a$'"

echo "== the collectors' commands come with the client =="
# xymonclient-linux.sh runs uptime, free, ps, top and vmstat (procps-ng)
# and ifconfig, netstat and route (net-tools). A minimal image has none of
# them, and their sections then arrive empty: no cpu, memory or procs
# column, and no error. Both packages ship the client tree, so both need
# them.
for role in server client; do
	eval "rpmfile=\$$role"
	for dep in net-tools procps-ng; do
		check "the $role package requires $dep" \
			"rpm -qp --requires $rpmfile | grep -qx '$dep'"
	done
done

echo "== the server diagnostics come with the server =="
# Without it, xymon-tools installs on a client-only host and gives it a
# server/ directory holding five programs with nothing to inspect.
tools=$(one_rpm 'xymon-tools-[0-9]*.rpm') || exit 1
check "xymon-tools requires the server at the same version" \
	"rpm -qp --requires $tools | grep -qE '^xymon = '"

echo "== every build-id link points into its own package =="
# xymon %excludes the binaries xymon-tools ships, yet rpm still gave it
# their /usr/lib/.build-id links, dangling unless xymon-tools is
# installed (xymon-rpm#150).
for rpmfile in $(find "$rpmdir" -name '*.rpm' ! -name '*.src.rpm' ! -name '*-debug*'); do
	check "$(rpm -qp --qf '%{name}' "$rpmfile") has no build-id link to a file it lacks" \
		"rpm -qp --qf '[%{FILENAMES} %{FILELINKTOS}\n]' $rpmfile |
		 awk '\$1 ~ /^\/usr\/lib\/.build-id\// && \$2 != \"\"' |
		 while read -r l t; do
			f=\$(realpath -m \"\$(dirname \"\$l\")/\$t\")
			rpm -qlp $rpmfile | grep -qxF \"\$f\" || echo \"\$l -> \$f\"
		 done | { ! grep .; }"
done

exit "$fail"
