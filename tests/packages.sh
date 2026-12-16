#!/bin/sh
#
# Assertions read straight from the rpms -- nothing installed, no
# systemd. The cheap half of the safety net: which package owns what, the
# server's dependency on the client, and how the unit and both role
# drop-ins compose -- all invisible to rpmbuild. The expensive half is
# tests/systemd.sh.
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

echo "== the server is the client plus the server =="

# The design's core promise: a server installs xymon-client and adds to
# it, so the two are always the same build. Without the version, a pinned
# or partial upgrade could pair a server with another build's client.
check "xymon requires xymon-client at the same version" \
	"rpm -qp --requires $server | grep -qx \"xymon-client = $(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$server")\""

check "xymon no longer conflicts with xymon-client" \
	"! rpm -qp --conflicts $server | grep -q 'xymon-client'"

# Each file has one owner. Directories may be shared (both packages need
# /usr/lib/xymon and the drop-in directory); a file in both would be
# installed twice on every server and could differ between the two.
check "no file is shipped by both packages" \
	"for r in server client; do
	   eval \"rpm -qp --qf '[%{FILEMODES:perms} %{FILENAMES}\\n]' \\\$\$r\" |
	     grep -v '^d' | grep -v ' /usr/lib/.build-id/' | sed 's/^[^ ]* //' | sort > $work/\$r.own
	 done &&
	 test -s $work/server.own && test -s $work/client.own &&
	 test -z \"\$(comm -12 $work/server.own $work/client.own)\""

echo "== one unit, one dispatcher, from the client =="

# One service name on every host, xymonlaunch.service, shipped once: by
# xymon-client, which every host has. The server adds only its drop-in.
check "the client package ships xymonlaunch.service" \
	"test -s $work/client/$unit"
check "the client package ships the role dispatcher" \
	"test -s $work/client/$dispatcher && test -x $work/client/$dispatcher"
check "the server package ships neither" \
	"! test -e $work/server/$unit && ! test -e $work/server/$dispatcher"
for role in server client; do
	check "the $role package ships no xymon-client.service" \
		"! test -e $work/$role/usr/lib/systemd/system/xymon-client.service"
done

echo "== the per-role drop-ins =="

# Each package owns exactly its own drop-in. server.conf is also the
# marker xymonlaunch-run picks the server role by.
check "the server package owns only server.conf" \
	"test -s $work/server/$serverconf && ! test -e $work/server/$clientconf"

check "the client package owns only client.conf" \
	"test -s $work/client/$clientconf && ! test -e $work/client/$serverconf"

# What the composed unit does. A client host has the unit and client.conf;
# a server has both drop-ins, read in name order, client.conf first, so
# the last setting wins. eff prints the value systemd ends up with.
eff() { key=$1; shift; cat "$@" | sed -n "s/^$key=//p" | tail -1; }

check "on a server, the effective kill protects xymond's children on stop" \
	"test \"\$(eff KillMode $work/client/$unit $work/client/$clientconf $work/server/$serverconf)\" = process &&
	 test \"\$(eff SendSIGKILL $work/client/$unit $work/client/$clientconf $work/server/$serverconf)\" = no"

# A wedged client must not run beside its replacement: control-group,
# set explicitly or by systemd's default.
check "on a client, the effective kill is control-group" \
	"case \"\$(eff KillMode $work/client/$unit $work/client/$clientconf)\" in control-group|'') ;; *) false ;; esac &&
	 test \"\$(eff SendSIGKILL $work/client/$unit $work/client/$clientconf)\" != no"

# No host waits for network-online.target. client.conf is on every server
# too, and systemd cannot remove a dependency in a later drop-in, so a wait
# there would stall every server's boot behind wait-online. A client that
# starts before the network loses one report; the server's own client
# reports over 127.0.0.1.
check "neither the unit nor a drop-in waits for the network" \
	"! grep -qE '^(Wants|Requires|After)=.*network-online' $work/client/$unit $work/client/$clientconf $work/server/$serverconf"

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

echo "== the client tree is the client package's =="

# The server runs the client tree on itself but does not ship it: a copy
# in both packages would be two owners for every file of it.
check "the server package ships no client tree and no client config" \
	"! rpm -qlp $server | grep -qE '^/usr/lib/xymon/client/|^/etc/xymon-client/'"

# The FHS wants /usr shareable and read-only, so the client's editable
# files must not live there. Upstream symlinks the server's etc to
# /etc/xymon; this packaging adds the matching client link, and every
# upstream-shaped $XYMONCLIENTHOME/etc/... path resolves through it.
check "the client package keeps its config out of /usr" \
	"! rpm -qcp $client | grep -q '^/usr/'"
check "the client package links client/etc to /etc/xymon-client" \
	"test -L $work/client/usr/lib/xymon/client/etc &&
	 readlink $work/client/usr/lib/xymon/client/etc | grep -qx /etc/xymon-client"
# The same for what the client writes. From 4.3.32 the build makes all
# three links and the spec's own moves are skipped when the etc one is
# there, so a build that made only that one would ship the other two as
# directories under /usr.
check "the client package links client/tmp to /var/tmp" \
	"readlink $work/client/usr/lib/xymon/client/tmp | grep -qx /var/tmp"
check "the client package links client/logs to /var/log/xymon" \
	"readlink $work/client/usr/lib/xymon/client/logs | grep -qx /var/log/xymon"

# Ownership is a manifest question, so these read rpm -qlp rather than
# the unpacked payload, where cpio would create a parent directory
# whether or not anything listed it.
check "the client package owns clientlaunch.d and xymonclient.d" \
	"rpm -qlp $client | grep -qx /etc/xymon-client/clientlaunch.d &&
	 rpm -qlp $client | grep -qx /etc/xymon-client/xymonclient.d"

# Upstream's clientupdate tries to unpack a tarball the server pushes over
# a tree rpm owns. The client ships this packaging's stand-in instead
# (rpm/sources/clientupdate). Read from the payload rather than compared
# with rpm/sources, so the suite still runs on the rpms alone.
check "the client package ships the packaged clientupdate, not upstream's" \
	"grep -q 'update it with the package manager' $work/client/usr/lib/xymon/client/bin/clientupdate"

check "logrotate ships with the client, editable" \
	"rpm -qcp $client | grep -qx '/etc/logrotate.d/xymon'"

echo "== the role marker =="

# xymonlaunch-run starts the server role when server.conf is there. If a
# rename left it probing a path no package ships, every server would
# silently run as a client.
check "the dispatcher keys off the drop-in the server package ships" \
	"grep -q '$serverconf' $work/client/$dispatcher && test -s $work/server/$serverconf"

echo "== the account =="

# The client package creates the xymon account; the server, installed with
# it, keeps its own %pre too. Two mechanisms are legitimate and which one
# applies is the distro's choice, not ours: EL expands the sysusers macro
# into a %pre scriptlet (and EL8, which predates the macro, uses the
# spec's own useradd fallback), while Fedora expands it to nothing and
# creates the account from the shipped sysusers.d snippet through
# systemd's file trigger. Accept either; require one.
check "the client package can create the xymon account" \
	"rpm -qp --scripts $client | grep -qE 'sysusers|useradd' ||
	 test -s $work/client/usr/lib/sysusers.d/xymon.conf"

echo "== no in-place upgrade from the previous layout =="

# The packages a server upgrade would bring refuse it when the old layout
# is installed (see refuse_old_layout in the spec). A failed %pretrans
# skips only its own package, so all three must carry the check, or the
# others would install beside the old server.
tools=$(one_rpm 'xymon-tools-[0-9]*.rpm') || exit 1
for rpmfile in $server $client $tools; do
	check "$(rpm -qp --qf '%{name}' "$rpmfile") refuses an upgrade from the old layout" \
		"rpm -qp --scripts $rpmfile | grep -q 'cannot upgrade in place from the previous package layout'"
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
# column, and no error. The client package carries the client tree, and
# with it these; the server gets them through the client it requires.
for dep in net-tools procps-ng; do
	check "the client package requires $dep" \
		"rpm -qp --requires $client | grep -qx '$dep'"
done

echo "== the server diagnostics come with the server =="
# Without it, xymon-tools installs on a client-only host and gives it a
# server/ directory holding five programs with nothing to inspect.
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
