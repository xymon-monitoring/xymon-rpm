#!/bin/sh
#
# Install the built packages and check what a successful rpmbuild
# cannot tell you: that dependencies resolve, scriptlets run, and role
# changes work. The walk mirrors a host's life -- client-only, then
# promotion by installing the server beside the client, then demotion by
# removing it.
#
# Run from the repository root with the packages in ./out. Containers
# have no init, so this does not start the service; systemd-analyze
# verify is the closest check available without PID 1.

set -eu

rpmdir=${1:-out}

fail=0
check() {
	if out=$(eval "$2" 2>&1); then
		echo "ok       $1"
	else
		echo "NOT OK   $1"
		# Without this the failure is just a name and an exit code, which
		# is not enough to fix anything from a CI log.
		printf '%s\n' "$out" | sed 's/^/         | /'
		fail=1
	fi
}

# A client host installs xymon-client and nothing else, so prove that
# stands on its own before anything else.
echo "== installing the client alone =="
# The [0-9] after the name anchors each glob to the version, so the
# debuginfo/debugsource packages can never match; only src.rpm needs
# excluding. Exactly one match each: with several builds in $rpmdir the
# quoted "$server_rpm" would reach dnf as one newline-embedded argument
# and fail the suite for the wrong reason.
client_rpm=$(find "$rpmdir" -name 'xymon-client-[0-9]*.rpm')
server_rpm=$(find "$rpmdir" -name 'xymon-[0-9]*.rpm' ! -name '*.src.rpm')
for v in client_rpm server_rpm; do
	eval "rpms=\$$v"
	[ -n "$rpms" ] || { echo "no rpm matched for $v in $rpmdir"; exit 1; }
	[ "$(printf '%s\n' "$rpms" | wc -l)" -eq 1 ] \
		|| { echo "expected exactly one rpm for $v, got:"; printf '%s\n' "$rpms"; exit 1; }
done
dnf -y install "$client_rpm"


echo "== checking the client-only install =="
check "the client installed without the server" \
	"rpm -q xymon-client && ! rpm -q xymon"

check "the xymon user exists on a client-only host" \
	"id xymon"

check "the shared unit and the role dispatcher resolve" \
	"test -f /usr/lib/systemd/system/xymonlaunch.service &&
	 test -x /usr/lib/xymon/client/bin/xymonlaunch-run &&
	 test -x /usr/lib/xymon/client/bin/xymonlaunch"

check "the dispatcher will pick the client role (no server tree)" \
	"test ! -x /usr/lib/xymon/server/bin/xymond"

# xymond_client was the xymon-client-local subpackage; it is part of the
# client package now, so a client can evaluate thresholds locally (--local).
# It is a separate binary from the server daemon xymond, so the role above is
# still the client's.
check "the client-only host ships xymond_client where --local runs it" \
	"test -x /usr/lib/xymon/client/bin/xymond_client &&
	 test ! -e /usr/lib/xymon/server"

# Run it, not only find it: xymonclient.sh --local runs
# $XYMONHOME/bin/xymond_client, and for years the package put the program in
# server/bin, where the file check above passed and --local failed on every
# run. --no-update makes xymond_client print the statuses it would send.
command -v runuser >/dev/null 2>&1 || dnf -y install util-linux >/dev/null 2>&1 || :
check "a client in local mode analyses its own data" \
	"runuser -u xymon -- /usr/lib/xymon/client/bin/xymoncmd sh -c \
		'cd /tmp && LOCAL_CLIENTOPTS=--no-update /usr/lib/xymon/client/bin/xymonclient.sh --local' |
	 grep -aq 'status [^ ]*\.disk '"

check "the client provides xymon-client-local, the subpackage folded into it" \
	"rpm -q --provides xymon-client | grep -q '^xymon-client-local'"

check "the client role drop-in is installed, the server one is not" \
	"test -f /usr/lib/systemd/system/xymonlaunch.service.d/client.conf &&
	 ! test -e /usr/lib/systemd/system/xymonlaunch.service.d/server.conf"

# xymonclient.sh asks clientupdate for the version on every run and falls
# back to `xymon --version` on an empty answer, and execs it to update
# only when the server sets clientversion:. Both must succeed quietly, or
# every client run, or every run the server asks to update, ends in an
# error in the log.
check "clientupdate --level answers nothing, successfully" \
	"out=\$(/usr/lib/xymon/client/bin/clientupdate --level) && test -z \"\$out\""

check "clientupdate --update declines, says why, and succeeds" \
	"msg=\$(/usr/lib/xymon/client/bin/clientupdate --update=probe-1 2>&1) &&
	 printf '%s\\n' \"\$msg\" | grep -q 'package manager'"

# Without net-tools the ifstat/ports/route client sections arrive empty,
# and nothing errors -- the data is just missing on the server.
check "net-tools arrived with the client" \
	"command -v netstat && command -v ifconfig"

# The same for procps-ng: without uptime, free and ps the cpu, memory and
# procs columns never appear. A minimal image has none of them.
check "procps-ng arrived with the client" \
	"command -v uptime && command -v free && command -v ps && command -v vmstat"

# An upgrade must not reset the server address a user configured.
check "the client configs are marked config" \
	"rpm -qc xymon-client | grep -qx /etc/xymon-client/xymonclient.cfg"

check "systemd accepts the shared unit" \
	"systemd-analyze verify --man=no /usr/lib/systemd/system/xymonlaunch.service"

check "log rotation ships with the client" \
	"test -f /etc/logrotate.d/xymon"

# The design's core promise: a server is the client with the server added.
# Promotion installs the server beside the client already there; nothing
# is erased, and the client stays the owner of its tree and its config.
echo "== promoting the host to a server =="
dnf -y install "$server_rpm"

check "the promotion added the server and kept the client package" \
	"rpm -q xymon && rpm -q xymon-client"

check "the client tree is still the client package's" \
	"rpm -qf /usr/lib/xymon/client/bin/xymonlaunch | grep -q '^xymon-client-' &&
	 test -x /usr/lib/xymon/client/bin/xymonlaunch-run &&
	 test -f /etc/xymon-client/clientlaunch.cfg"

check "the dispatcher now picks the server role" \
	"test -x /usr/lib/xymon/server/bin/xymond"

check "both drop-ins are installed, each from its own package" \
	"rpm -qf /usr/lib/systemd/system/xymonlaunch.service.d/server.conf | grep -q '^xymon-[0-9]' &&
	 rpm -qf /usr/lib/systemd/system/xymonlaunch.service.d/client.conf | grep -q '^xymon-client-'"

# The dispatcher must refuse rather than silently run the client role
# when the server marker is present but the server tree is not usable
# -- a broken install that would otherwise look healthy while the whole
# fleet goes unmonitored.
check "the dispatcher fails loudly on a broken server install" \
	"chmod a-x /usr/lib/xymon/server/bin/xymond &&
	 ! /usr/lib/xymon/client/bin/xymonlaunch-run --help >/dev/null 2>&1;
	 rc=\$?; chmod 0755 /usr/lib/xymon/server/bin/xymond; test \$rc -eq 0"

check "the client configs stay the client package's" \
	"rpm -qc xymon-client | grep -qx /etc/xymon-client/xymonclient.cfg &&
	 ! rpm -qc xymon | grep -q '^/etc/xymon-client/'"

echo "== installing the remaining subpackages =="
# Actually the remaining ones: the server and client rpms are excluded
# (installed above), leaving devel and tools.
set -- $(find "$rpmdir" -name '*.rpm' \
	! -name 'xymon-[0-9]*' ! -name 'xymon-client-[0-9]*' \
	! -name '*debuginfo*' ! -name '*debugsource*' ! -name '*.src.rpm')
[ "$#" -gt 0 ] || { echo "no packages found in $rpmdir"; exit 1; }
dnf -y install "$@"

echo "== checking the server host =="
check "all server-side packages are installed" \
	"rpm -q xymon xymon-devel xymon-tools"

# The devel package is only useful if the relative includes still resolve,
# so compile against it rather than merely checking the files exist.
check "a module can be compiled against xymon-devel" \
	"printf '#include \"libxymon.h\"\\nint main(void){return 0;}\\n' > /tmp/t.c &&
	 cc -I/usr/include/xymon/include -c /tmp/t.c -o /tmp/t.o"

# And linked, with the flags the shipped xymon.pc gives: the archives are
# static, so every library they call must be in its Libs and installed by
# -devel's requirements. Compiling alone never sees a missing one.
command -v pkg-config >/dev/null 2>&1 || dnf -y install pkgconf-pkg-config >/dev/null 2>&1 || :
check "a module links against xymon-devel with pkg-config's flags" \
	"printf '#include \"libxymon.h\"\\nint main(void){return sendmessage(\"x\", \"127.0.0.1\", 1, NULL) == 0;}\\n' > /tmp/l.c &&
	 cc /tmp/l.c \$(pkg-config --cflags --libs xymon) -o /tmp/l"

# %pre creates the account; if shadow-utils were missing from Requires(pre)
# the scriptlet would have failed silently on a minimal image.
check "the xymon user exists" \
	"id xymon"

check "server config is installed" \
	"test -f /etc/xymon/xymonserver.cfg"

check "apache drop-in is installed" \
	"test -f /etc/httpd/conf.d/xymon-apache.conf"

# The static content moved to /usr/share; the www symlinks are what keep
# the /xymon/ URLs serving it.
check "static web content resolves through the www symlinks" \
	"test -f /var/lib/xymon/www/gifs/green.gif &&
	 test -f /usr/share/xymon/www/gifs/green.gif &&
	 test -L /var/lib/xymon/www/gifs"

check "rep and snap are writable state in /var/cache, through the www symlinks" \
	"test -d /var/cache/xymon/www/rep -a ! -L /var/cache/xymon/www/rep &&
	 test -d /var/cache/xymon/www/snap -a ! -L /var/cache/xymon/www/snap &&
	 test -L /var/lib/xymon/www/rep -a -L /var/lib/xymon/www/snap"

# report.cgi and snapshot.cgi run as apache and write there. Being a
# directory is not enough: 4.3.31-1 shipped both 0755 xymon:xymon, the
# whole-tree %attr overriding theirs, and every report and snapshot failed.
# Written through the www symlinks, the paths the CGIs use. runuser is
# util-linux, which a minimal image may lack; never fatally, as above.
command -v runuser >/dev/null 2>&1 || dnf -y install util-linux >/dev/null 2>&1 || :
check "apache can write a report and a snapshot" \
	"runuser -u apache -- sh -c 'touch /var/lib/xymon/www/rep/.probe /var/lib/xymon/www/snap/.probe &&
	 rm -f /var/lib/xymon/www/rep/.probe /var/lib/xymon/www/snap/.probe'"

# Whether httpd actually serves any of this cannot be read off the
# filesystem. The symlinks cross from the www tree into /usr/share, and
# httpd 2.4 denies every path no Directory block grants -- so the
# failure mode is a 403 that every file-level assertion above passes
# straight over. httpd needs no init, so it can be exercised here.
echo "== serving =="
# Ask only for what is missing, and never fatally: EL9 ships
# curl-minimal, which provides curl(1) but conflicts with the curl
# package, so installing it unconditionally fails the whole script. A
# genuinely absent httpd surfaces in the checks below, with context.
command -v curl  >/dev/null 2>&1 || dnf -y install curl  >/dev/null 2>&1 || :
command -v httpd >/dev/null 2>&1 || dnf -y install httpd >/dev/null 2>&1 || :

check "the generated apache config is valid" \
	"httpd -t"

# Say why the requests below cannot be made, rather than reporting six
# identical blank failures: port 80 already in use is the usual reason,
# and it is the harness's problem, not the package's.
httpd_start=$(httpd -k start 2>&1) || :
i=0; while [ $i -lt 20 ] && ! curl -sf -o /dev/null http://localhost/xymon/; do
	i=$((i + 1)); sleep 0.5
done
check "httpd is listening" \
	"curl -sf -o /dev/null http://localhost/xymon/ ||
	 { printf '%s\n' \"\$httpd_start\"; tail -3 /var/log/httpd/error_log 2>/dev/null; false; }"

check "the web root is served" \
	"test \"\$(curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon/)\" = 200"

for f in gifs/green.gif help/about.html; do
	check "/xymon/$f is served through the symlink" \
		"test \"\$(curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon/$f)\" = 200"
done

check "/xymon/menu is served through the symlink" \
	"m=\$(ls /usr/share/xymon/www/menu | head -1) &&
	 test \"\$(curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon/menu/\$m)\" = 200"

# A report under /var/cache is served at its old URL, through the symlink.
echo '<html>report</html>' > /var/cache/xymon/www/rep/served.html
check "/xymon/rep is served from /var/cache through the symlink" \
	"test \"\$(curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon/rep/served.html)\" = 200"
rm -f /var/cache/xymon/www/rep/served.html

# 404 and not 403: a missing file proves the Directory block grants
# access, where a denial would look the same to every check above.
check "a missing static file is 404, not a denial" \
	"test \"\$(curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon/gifs/nope.gif)\" = 404"

# The shipped config deliberately omits "Require all granted" here, so
# that the authentication below is not bypassed. A 200 would mean the
# secure CGIs are open to anyone.
check "the secure CGI directory demands authentication" \
	"test \"\$(curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon-seccgi/useradm.sh)\" = 401"

httpd -k stop >/dev/null 2>&1 || :

check "unit file is installed" \
	"test -f /usr/lib/systemd/system/xymonlaunch.service"

check "tmpfiles config is installed" \
	"test -f /usr/lib/tmpfiles.d/xymon.conf"

# The $PATH conveniences (nothing at runtime uses them -- the
# dispatcher execs the server tree directly), so a wrong symlink target
# in %install shows up here rather than under an admin's fingers.
check "/usr/bin/xymoncmd resolves" \
	"test -x /usr/bin/xymoncmd"
check "/usr/sbin/xymonlaunch resolves" \
	"test -x /usr/sbin/xymonlaunch"

# This is the packaging-side answer to the build-host-hostname problem:
# the build bakes "localhost" and %post rewrites it. If the scriptlet ever
# stops firing, every installation would silently report as "localhost".
check "%post rewrote XYMONSERVERHOSTNAME away from localhost" \
	"grep -q '^XYMONSERVERHOSTNAME=' /etc/xymon/xymonserver.cfg && \
	 ! grep -q '^XYMONSERVERHOSTNAME=\"localhost\"' /etc/xymon/xymonserver.cfg"

# The shipped apache config points AuthUserFile here; if the file is
# missing every /xymon-seccgi request is a 500, and if it is not
# apache-owned the critical-editor CGI cannot save.
check "the web auth files exist and are apache-owned" \
	"stat -c '%U:%G' /etc/xymon/xymonpasswd | grep -qx apache:apache &&
	 stat -c '%U:%G' /etc/xymon/xymongroups | grep -qx apache:apache"

check "critical.cfg is writable by the web CGIs" \
	"stat -c '%U' /etc/xymon/critical.cfg | grep -qx apache"

check "xymond_client ships for local analysis" \
	"test -x /usr/lib/xymon/server/bin/xymond_client"

check "the diagnostic tools are executable" \
	"test -x /usr/lib/xymon/server/bin/xymonstackio -a -x /usr/lib/xymon/server/bin/xymonloadhosts -a -x /usr/lib/xymon/server/bin/xymonnetprobe"

# The man/ path, not the bare name: the server's web help carries an HTML
# copy of every manual page, help/manpages/man1/xymontools.1.html included.
check "xymontools(1) ships with the tools, not the server" \
	"rpm -ql xymon-tools | grep -q '/man/man1/xymontools\.1' && ! rpm -ql xymon | grep -q '/man/man1/xymontools\.1'"

check "the static library is packaged" \
	"ls /usr/lib*/xymon/libxymon.a"

check "manual pages are packaged" \
	"rpm -ql xymon | grep -q '/share/man/'"

# Catches unit syntax errors and, importantly, an ExecStart that points at
# something not in the package. --man=no because verify otherwise shells
# out to man(1) for every Documentation= entry, which a minimal container
# does not have installed -- that is an image property, not a unit defect.
check "systemd accepts the unit on the server host" \
	"systemd-analyze verify --man=no /usr/lib/systemd/system/xymonlaunch.service"

echo "== hostname now configured as =="
grep '^XYMONSERVERHOSTNAME=' /etc/xymon/xymonserver.cfg || :

echo "== manual pages shipped =="
for sec in 1 5 7 8; do
	printf '   man%s: %s pages\n' "$sec" \
		"$(rpm -ql xymon | grep -c "/share/man/man$sec/")"
done
echo "   man7 contents: $(rpm -ql xymon | grep '/share/man/man7/' | tr '\n' ' ')"

# The server host becomes a client again by removing the server: the
# client package and the unit it owns stay. xymon-tools requires the
# server, so it goes with it.
echo "== demoting the host back to a client =="
dnf -y remove --noautoremove xymon

check "the demotion left the client and removed the server" \
	"rpm -q xymon-client && ! rpm -q xymon && ! rpm -q xymon-tools"

check "the dispatcher picks the client role again" \
	"test ! -x /usr/lib/xymon/server/bin/xymond &&
	 test -x /usr/lib/xymon/client/bin/xymonlaunch-run"

check "the unit survived and only the client's drop-in is left" \
	"test -f /usr/lib/systemd/system/xymonlaunch.service &&
	 test -f /usr/lib/systemd/system/xymonlaunch.service.d/client.conf &&
	 ! test -e /usr/lib/systemd/system/xymonlaunch.service.d/server.conf"

check "local analysis survived the demotion (xymond_client comes with the client)" \
	"test -x /usr/lib/xymon/client/bin/xymond_client"

# The demotion above starts from a client installed on its own, so dnf
# records it as wanted. The documented install is `dnf install xymon`, which
# pulls xymon-client in as a dependency: there a plain `dnf remove xymon`
# also removes the client as unused, leaving no Xymon at all. Installing the
# server by name from a throwaway repository reproduces that; local rpm files
# named on the command line would both be recorded as wanted, and hide it.
echo "== a server installed with dnf install xymon demotes with the documented command =="
command -v createrepo_c >/dev/null 2>&1 || dnf -y install createrepo_c >/dev/null 2>&1 || :
dnf -y remove xymon-client >/dev/null
localrepo=$(mktemp -d)
cp "$server_rpm" "$client_rpm" "$localrepo"/
createrepo_c -q "$localrepo"
dnf -y --repofrompath=xymon-test,"$localrepo" --setopt=xymon-test.gpgcheck=0 install xymon >/dev/null
dnf -y remove --noautoremove xymon >/dev/null
rm -rf "$localrepo"

check "dnf remove --noautoremove xymon leaves the client installed" \
	"rpm -q xymon-client && ! rpm -q xymon"

exit "$fail"
