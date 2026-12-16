#!/bin/sh
#
# The lifecycle test: what the packages do to systemd's state as a host
# changes role. tests/install.sh structurally cannot reach this -- it
# runs without PID 1, where every systemctl call in a scriptlet is
# swallowed by `|| :` and the scriptlets "pass" by doing nothing.
#
# Everything asserted here is a bug this packaging has actually had:
# enablement lost across a role change, a disabled unit re-enabled by the
# departing package's preset, a fresh client auto-started against an
# unconfigured server address, the wrong role's kill semantics applied.
#
# MUST run with systemd as PID 1 (see the systemd-lifecycle job in
# .github/workflows/build.yml):
#
#     docker run -d --privileged --cgroupns=host \
#         -v /sys/fs/cgroup:/sys/fs/cgroup:rw <image> /sbin/init
#
# Run from the repository root with the packages in ./out.

set -eu

rpmdir=${1:-out}

# Never let this file pass by accident: without a live systemd every
# assertion below would be vacuous, which is exactly the failure mode
# it exists to close.
# /proc, not ps(1): a minimal image has no procps, and a missing tool
# must not be mistaken for a missing init.
if [ "$(cat /proc/1/comm 2>/dev/null)" != "systemd" ]; then
	echo "PID 1 is not systemd -- this test needs a systemd container" >&2
	exit 1
fi
systemctl is-system-running >/dev/null 2>&1 || \
	systemctl is-system-running 2>&1 | grep -qE 'running|degraded' || {
		echo "systemd is not up inside this container" >&2
		exit 1
	}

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

one_rpm() {
	found=$(find "$rpmdir" -name "$1" ! -name '*.src.rpm')
	[ -n "$found" ] || { echo "no rpm matched $1 in $rpmdir" >&2; return 1; }
	[ "$(printf '%s\n' "$found" | wc -l)" -eq 1 ] \
		|| { echo "expected one rpm for $1, got:" >&2; printf '%s\n' "$found" >&2; return 1; }
	printf '%s\n' "$found"
}

server=$(one_rpm 'xymon-[0-9]*.rpm') || exit 1
client=$(one_rpm 'xymon-client-[0-9]*.rpm') || exit 1

unit=xymonlaunch.service

# Which role is running, read from the unit's own main process: the
# dispatcher execs the server tree's launcher for a server and the
# client tree's for a client, so the binary path is the answer.
#
# Deliberately NOT pgrep: a match on "xymonlaunch" or a config name
# anywhere in any process's command line -- a wrapper script, an editor,
# this test's own shell -- would answer for the wrong process. Scoping
# to MainPID keeps the question about the service.
role_of() {
	pid=$(systemctl show -p MainPID --value "$unit" 2>/dev/null || echo 0)
	case "$pid" in ''|0) echo none; return ;; esac
	cmd=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || echo)
	case "$cmd" in
	*/xymonlaunch-run*)        echo waiting ;;
	*/server/bin/xymonlaunch*) echo server ;;
	*/client/bin/xymonlaunch*) echo client ;;
	*)                         echo "unknown:$cmd" ;;
	esac
}

echo "== a fresh client must not start itself =="
dnf -y install "$client" >/dev/null

# The client's baked-in XYMSRV is 127.0.0.1: a client that enables
# itself on install reports into the void and fills logs.
check "installing the client does not enable the unit" \
	"! systemctl is-enabled --quiet $unit"
check "installing the client does not start the unit" \
	"! systemctl is-active --quiet $unit"

echo "== the client waits for its server, then starts anyway =="
# xymonlaunch-run waits, in the client role only, until XYMSRV answers a
# ping, for at most XYMONCLIENT_WAIT seconds. 192.0.2.1 (TEST-NET-1) never
# answers; a short limit keeps the test quick.
echo 'XYMSRV="192.0.2.1"' > /etc/xymon-client/xymonclient.d/test-server.cfg
echo 'XYMONCLIENT_WAIT=10' >> /etc/sysconfig/xymon-client
systemctl enable --now "$unit" >/dev/null 2>&1 || :
sleep 3
check "the client is still waiting for its server" \
	"systemctl is-active --quiet $unit && test \"\$(role_of)\" = waiting"
sleep 15
check "after the limit it starts anyway, in the client role" \
	"systemctl is-active --quiet $unit && test \"\$(role_of)\" = client"
# From here on no wait, so the role changes below start at once.
sed -i 's/^XYMONCLIENT_WAIT=.*/XYMONCLIENT_WAIT=0/' /etc/sysconfig/xymon-client

echo "== the client role runs =="
systemctl restart "$unit" >/dev/null 2>&1 || :
sleep 3

check "the unit is active in the client role" \
	"systemctl is-active --quiet $unit && test \"\$(role_of)\" = client"

# Proves the drop-in mechanism is live, not just installed: the base
# unit's cgroup kill must be in effect for a client.
check "the client role uses the default cgroup kill" \
	"systemctl show -p KillMode --value $unit | grep -qx 'control-group'"

client_pid=$(systemctl show -p MainPID --value "$unit")

echo "== promotion: dnf install xymon =="
dnf -y install "$server" >/dev/null
sleep 3

# The client package and its unit stay; the server's %posttrans restarts
# the running unit into the server role, after the server's files are
# labeled. No manual restart.
check "the promotion stopped the old client process" \
	"! kill -0 $client_pid 2>/dev/null"
check "the unit stayed enabled across the promotion" \
	"systemctl is-enabled --quiet $unit"
check "the unit is active in the server role without a manual restart" \
	"systemctl is-active --quiet $unit && test \"\$(role_of)\" = server"

# Both drop-ins are installed now, client.conf then server.conf; the
# server's must win: it keeps xymond's children alive through a stop so
# they can finish checkpoints.
check "the server role protects xymond's children on stop" \
	"systemctl show -p KillMode --value $unit | grep -qx 'process' &&
	 systemctl show -p SendSIGKILL --value $unit | grep -qx 'no'"

echo "== the server's pidfiles and control sockets go to /run/xymon =="
# From 4.3.32 (xymon#219) they follow XYMONRUNDIR, which the spec sets to
# /run/xymon, labelled for the CGIs; left at its default, the log directory,
# showgraph cannot reach xymond_rrd's sockets under SELinux. A 4.3.31 build
# has no XYMONRUNDIR line, and keeps them in the log directory and tmp/.
rundir=$(sed -n 's/^XYMONRUNDIR="\([^"]*\)".*/\1/p' /etc/xymon/xymonserver.cfg)
if [ -n "$rundir" ]; then
	check "xymonserver.cfg sets XYMONRUNDIR to /run/xymon (got $rundir)" \
		"test '$rundir' = /run/xymon"
	# xymond_channel starts its worker only when a first message arrives on
	# its channel, so xymond_rrd may not run yet on a quiet host. A status
	# for the server's own host feeds the status channel, xymond_rrd's: under
	# the name hosts.cfg gives 127.0.0.1, as xymond drops one for a host it
	# does not know. Sent again every 5 s while waiting, as one sent before
	# xymond is ready to take it is lost.
	i=0
	while [ $i -lt 30 ] && ! [ -s /run/xymon/xymond.pid ]; do sleep 1; i=$((i + 1)); done
	self=$(awk '$1 == "127.0.0.1" { print $2; exit }' /etc/xymon/hosts.cfg)
	self=${self:-$(uname -n)}
	i=0
	while [ $i -lt 60 ] && ! ls /run/xymon/rrdctl.* >/dev/null 2>&1; do
		[ $((i % 5)) -eq 0 ] && /usr/lib/xymon/server/bin/xymon 127.0.0.1 \
			"status $self.rundir green the runtime directory test" >/dev/null 2>&1
		sleep 1; i=$((i + 1))
	done
	check "xymond writes its pidfile there" "test -s /run/xymon/xymond.pid"
	# On failure, show what is there and whether xymond_rrd runs at all.
	check "and xymond_rrd its control sockets" \
		"ls /run/xymon/rrdctl.* >/dev/null 2>&1 || {
		 echo \"status sent for host $self\"; ls -la /run/xymon;
		 systemctl status $unit --no-pager -l | tail -n 15;
		 tail -n 8 /var/log/xymon/xymond.log /var/log/xymon/rrd-status.log; false; }"
else
	echo "skip     a 4.3.31 build: its pidfiles and sockets stay in /var/log/xymon and tmp/ (no XYMONRUNDIR)"
fi

echo "== a reinstall of the pair leaves monitoring running =="
# A reinstall runs the scriptlets as an upgrade does ($1 = 1 in %preun):
# the role-change paths must not fire, and the unit must be running again
# afterwards. This checks the end state, not that the service never
# stopped: %systemd_postun_with_restart restarts it once.
dnf -y reinstall "$server" "$client" >/dev/null
sleep 3
check "the unit is still active in the server role after the reinstall" \
	"systemctl is-active --quiet $unit && test \"\$(role_of)\" = server"
check "the unit is still enabled after the reinstall" \
	"systemctl is-enabled --quiet $unit"

echo "== demotion of a running server: dnf remove --noautoremove xymon =="
server_pid=$(systemctl show -p MainPID --value "$unit")
dnf -y remove --noautoremove xymon >/dev/null
sleep 3

check "the demotion stopped the old server process" \
	"! kill -0 $server_pid 2>/dev/null"
check "the unit stayed enabled across the demotion" \
	"systemctl is-enabled --quiet $unit"
check "the unit is active in the client role without a manual restart" \
	"systemctl is-active --quiet $unit && test \"\$(role_of)\" = client"
check "the client's kill semantics are back" \
	"systemctl show -p KillMode --value $unit | grep -qx 'control-group'"

echo "== a deliberately disabled unit stays down across a demotion =="
dnf -y install "$server" >/dev/null
systemctl disable --now "$unit" >/dev/null 2>&1 || :
dnf -y remove --noautoremove xymon >/dev/null
check "the demotion did not re-enable the disabled unit" \
	"! systemctl is-enabled --quiet $unit"
check "the demotion did not start the disabled unit" \
	"! systemctl is-active --quiet $unit"

echo "== removing the client on a server removes both and tears down =="
# The server requires the client, so dnf removes both. The unit is the
# client's: its %preun disables and stops it, or the host boots into a
# failed unit forever.
dnf -y install "$server" >/dev/null
systemctl enable --now "$unit" >/dev/null 2>&1 || :
sleep 3
since=$(date '+%Y-%m-%d %H:%M:%S')
sleep 1
dnf -y remove xymon-client >/dev/null
check "both packages are gone" \
	"! rpm -q xymon && ! rpm -q xymon-client"
check "removing the packages stopped the unit" \
	"! systemctl is-active --quiet $unit"
check "removing the packages left no enablement behind" \
	"! systemctl is-enabled $unit 2>/dev/null | grep -q enabled"
# The server's %preun stops the server role; nothing may start the client
# role before the client's own %preun, a start the removal stops at once.
check "removing both packages started nothing on the way" \
	"! journalctl -u $unit --since '$since' --no-pager -o cat | grep -q '^Started '"
sleep 2
check "and no Xymon process outlives them" \
	"! pgrep -f /usr/lib/xymon/ >/dev/null"

echo "== a running httpd follows the web config on install and removal =="
# The %post reload is guarded on /run/systemd/system, so install.sh
# cannot reach it: without PID 1 the guard is false and the scriptlet
# passes by doing nothing -- the vacuous pass this file's header exists
# to refuse. This suite is the only place it executes, which is why the
# assertion is here rather than beside the other apache checks in
# packages.sh and install.sh.
#
# 404 both sides would mean the Alias never arrived; a served page means
# httpd re-read conf.d. Asserted as "not 404" rather than 200 because
# xymongen has not run, so the docroot is empty and httpd answers 403.
dnf -y install httpd curl >/dev/null
systemctl start httpd

code() { curl -s -o /dev/null -w '%{http_code}' http://localhost/xymon/ 2>/dev/null || echo 000; }

before=$(code)
check "/xymon is unserved before the server package is installed (got $before)" \
	"test '$before' = 404"

dnf -y install "$server" "$client" >/dev/null
after=$(code)
# A fresh server, client pulled in with it: the server's preset enables
# the unit, which the client's policy alone would leave disabled.
check "a fresh server install enables the unit" \
	"systemctl is-enabled --quiet $unit"
check "installing the server reloaded httpd, so /xymon is served (got $after)" \
	"test '$after' != 404"
check "httpd is still up -- reloaded, not restarted into failure" \
	"systemctl is-active --quiet httpd"

# And the reverse: the %postun reload is what makes httpd forget the
# Alias. Without it /xymon keeps answering, from the config httpd read at
# install, pointing at trees that are gone.
dnf -y remove --noautoremove xymon >/dev/null
gone=$(code)
check "removing the server reloaded httpd, so /xymon is unserved again (got $gone)" \
	"test '$gone' = 404"
check "httpd is still up after the removal reload" \
	"systemctl is-active --quiet httpd"

exit "$fail"
