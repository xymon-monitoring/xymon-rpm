#!/bin/sh
#
# Install the currently PUBLISHED build. On the current layout, seed it
# with the state an administrator creates, upgrade to the freshly built
# packages, and prove the transaction succeeds with nothing lost. On the
# previous layout, prove the upgrade is refused with nothing changed, and
# that removing and reinstalling works.
#
# The only test that exercises %pretrans. It exists because every layout
# move here has had to clear a directory out of the way for a symlink,
# which rpm refuses to do and which fails the whole transaction. Testing
# that by hand found two defects no other suite could see: a failed
# upgrade, and a migration that deleted the admin's files while moving
# them.
#
# A published build with the previous layout -- the server shipping the
# client tree and conflicting with xymon-client -- cannot be upgraded in
# place: the new packages refuse it. Then this checks the refusal and the
# documented way through, removing the server and installing the new pair.
#
# The fixture is a published channel, so this is exactly the step a user
# of it takes: the snapshot channel by default, the line main builds, or
# the stable one with UPGRADE_FROM=stable, the step every user takes at a
# release. Only the stable one can still hold files a later build dropped.
# Run from the repository root with the packages in ./out. Needs network
# access to the published repository.

set -eu

rpmdir=${1:-out}
from=${UPGRADE_FROM:-snapshot}
case $from in
snapshot) opts="--disablerepo=xymon --enablerepo=xymon-snapshot --nogpgcheck" ;;
stable)   opts="--nogpgcheck" ;;
*) echo "UPGRADE_FROM is snapshot or stable, not $from" >&2; exit 1 ;;
esac
rpmdir=$(cd "$rpmdir" 2>/dev/null && pwd) || {
	echo "no such directory: ${1:-out}" >&2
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

new_server=$(find "$rpmdir" -name 'xymon-[0-9]*.rpm' ! -name '*.src.rpm')
[ "$(printf '%s\n' "$new_server" | wc -l)" -eq 1 ] || {
	echo "expected exactly one xymon rpm in $rpmdir, got:" >&2
	printf '%s\n' "$new_server" >&2
	exit 1
}

# From the snapshot channel, the line main builds, a preview is skipped: it is
# another line -- a milestone's pull requests, not main's tip -- and sorts
# below a same-version snapshot, so dnf would see a downgrade and the check
# would fail on the comparison rather than on the migration it is for. The
# packaging a preview carries is main's, which the snapshot builds test.
case "$from:$(rpm -qp --qf '%{release}' "$new_server" 2>/dev/null)" in
snapshot:0.preview*)
	echo "SKIP     a preview build: its line is not the snapshot channel this upgrades from"
	exit 0
	;;
esac

echo "== fetching the published $from build =="
curl -fsS -o /etc/yum.repos.d/xymon.repo \
	https://xymon-monitoring.github.io/xymon-rpm/xymon.repo

# A target with nothing published yet (a newly added release) has no
# fixture to upgrade from. Say so loudly rather than passing quietly.
if ! dnf -y $opts install xymon >/dev/null 2>&1; then
	echo "SKIP     nothing published for this release yet -- no fixture to upgrade from"
	exit 0
fi
published=$(rpm -q --qf '%{version}-%{release}' xymon)
building=$(rpm -qp --qf '%{version}-%{release}' "$new_server" 2>/dev/null)
echo "         published: $published"
echo "         building:  $building"

# A rebuild with nothing new -- upstream and the packaging unchanged since the
# last publish -- has the published package's version. dnf takes that as a
# successful no-op: no scriptlet and no migration runs, and the checks below
# would report what the fixture already had, or fail on what only a scriptlet
# restores (XYMONRUNDIR), with nothing to do with this build.
if [ "$published" = "$building" ]; then
	echo "SKIP     this build is the one already published -- no upgrade to exercise"
	exit 0
fi

new_client=$(find "$rpmdir" -name 'xymon-client-[0-9]*.rpm')

# The previous layout: the server package shipped the client tree, so the
# dispatcher is there, but not client.conf, which only xymon-client ships.
if [ -e /usr/lib/xymon/client/bin/xymonlaunch-run ] &&
   [ ! -e /usr/lib/systemd/system/xymonlaunch.service.d/client.conf ]; then
	echo "== the published build has the previous layout: the upgrade is refused =="
	before=$(rpm -qa 'xymon*' | sort)
	if refuse_out=$(dnf -y $opts install "$new_server" "$new_client" 2>&1); then rc=0; else rc=$?; fi
	check "the in-place upgrade fails" "test $rc -ne 0"
	check "and says how to reinstall" \
		"printf '%s' \"\$refuse_out\" | grep -q 'cannot upgrade in place from the previous package layout' &&
		 printf '%s' \"\$refuse_out\" | grep -q 'dnf remove xymon && dnf install xymon'"
	# A failed %pretrans skips only its own package; the client carries the
	# same check, so neither may have been installed beside the old server.
	check "nothing was installed or upgraded" \
		"test \"\$(rpm -qa 'xymon*' | sort)\" = \"\$before\""
	check "the old server is still in place" \
		"test -x /usr/lib/xymon/server/bin/xymond"

	echo "== the documented way through: remove the server, install the new pair =="
	sed -i 's/^XYMSRV=.*/XYMSRV="192.0.2.50"/' /etc/xymon-client/xymonclient.cfg
	cp -a /etc/xymon /etc/xymon-client /root/
	dnf -y remove xymon >/dev/null 2>&1
	dnf -y install "$new_server" "$new_client" >/dev/null 2>&1
	check "the new server and client are installed" \
		"rpm -q xymon xymon-client >/dev/null &&
		 test \"\$(rpm -q --qf '%{version}-%{release}' xymon)\" = '$building' &&
		 test \"\$(rpm -q --qf '%{version}-%{release}' xymon-client)\" = '$building'"
	check "the backed-up client configuration can be put back" \
		"cp /root/xymon-client/xymonclient.cfg /etc/xymon-client/xymonclient.cfg &&
		 grep -q '^XYMSRV=\"192.0.2.50\"' /etc/xymon-client/xymonclient.cfg"
	exit "$fail"
fi

echo "== seeding the state an admin would have =="

# Paths written the upstream way, so this works whichever layout the
# published build has: in the old one they are real directories, in the
# new one symlinks to the same content.
sed -i 's/^XYMSRV=.*/XYMSRV="192.0.2.50"/' \
	/usr/lib/xymon/client/etc/xymonclient.cfg
printf '\n[mycheck]\n\tCMD /bin/true\n' >> /usr/lib/xymon/client/etc/clientlaunch.cfg
touch /var/lib/xymon/www/gifs/mine.gif
mkdir -p /var/lib/xymon/www/help/mydocs
echo 'local note' > /var/lib/xymon/www/help/mydocs/note.txt
mkdir -p /var/lib/xymon/www/rep/r1 /var/lib/xymon/www/snap
echo 'old report' > /var/lib/xymon/www/rep/r1/index.html
echo 'old snapshot' > /var/lib/xymon/www/snap/s1.html
# A xymonserver.cfg from before 4.3.32, which is what a stable host upgrades
# with: rpm keeps the installed copy, and that copy has no XYMONRUNDIR.
sed -i '/^XYMONRUNDIR=/d' /etc/xymon/xymonserver.cfg
echo "         XYMSRV edited, a task added, a gif, a help subdir, a report and a snapshot dropped in,"
echo "         and XYMONRUNDIR taken out of xymonserver.cfg"

echo "== upgrading to the build under test =="
set -- $(find "$rpmdir" -name '*.rpm' \
	! -name '*debuginfo*' ! -name '*debugsource*' ! -name '*.src.rpm')

# Transact only what the fixture has installed -- the set a real
# `dnf upgrade` would touch.
set -- $(for f in "$@"; do
	rpm -q "$(rpm -qp --qf '%{name}' "$f")" >/dev/null 2>&1 && printf '%s ' "$f"
done)

want=$(rpm -qp --qf '%{version}-%{release}' "$new_server")

# The built version carries the git sha of the ref under test. For an
# unmerged PR that sha can sort *below* the published snapshot, and
# `dnf upgrade` silently declines to move backwards -- a false negative
# with nothing to do with this build. This suite tests the upgrade
# *mechanics* (scriptlets, %pretrans, state survival); the version
# *ordering* is vercmp.sh's job. So do the normal upgrade, and if the sha
# sorted low enough that dnf did nothing, force the same transition with a
# downgrade -- either path runs the full scriptlet set.
if ! upgrade_out=$(dnf -y $opts upgrade "$@" 2>&1); then
	echo "NOT OK   the upgrade transaction failed"
	printf '%s\n' "$upgrade_out" | grep -iE 'error|conflict' | sed 's/^/         | /'
	exit 1
fi
if [ "$(rpm -q --qf '%{version}-%{release}' xymon)" != "$want" ]; then
	if ! down_out=$(dnf -y $opts downgrade "$@" 2>&1); then
		echo "NOT OK   the transition to the build under test failed"
		printf '%s\n' "$down_out" | grep -iE 'error|conflict' | sed 's/^/         | /'
		exit 1
	fi
	upgrade_out="$upgrade_out
$down_out"
fi
echo "ok       the upgrade transaction succeeded"

# rpm reports a file conflict as an error, but a scriptlet that failed
# is only a warning -- and a %pretrans that did not run is exactly how
# a migration silently does nothing.
check "no scriptlet failed during the upgrade" \
	"! printf '%s' \"\$upgrade_out\" | grep -qiE 'scriptlet failed|warning:.*scriptlet'"

check "the new build is what is installed now" \
	"test \"\$(rpm -q --qf '%{version}-%{release}' xymon)\" = \
	      \"\$(rpm -qp --qf '%{version}-%{release}' $new_server)\""

echo "== what the admin left behind must still be there =="

check "the edited XYMSRV survived" \
	"grep -q '^XYMSRV=\"192.0.2.50\"' /etc/xymon-client/xymonclient.cfg"

check "the added task survived" \
	"grep -q '^\[mycheck\]' /etc/xymon-client/clientlaunch.cfg"

check "the custom gif survived" \
	"test -f /usr/share/xymon/www/gifs/mine.gif"

check "the nested help directory survived" \
	"grep -qx 'local note' /usr/share/xymon/www/help/mydocs/note.txt"

check "the report moved to /var/cache" \
	"grep -qx 'old report' /var/cache/xymon/www/rep/r1/index.html"

check "the snapshot moved to /var/cache" \
	"grep -qx 'old snapshot' /var/cache/xymon/www/snap/s1.html"

# %pretrans moves the old package's files along with the admin's, so one the
# new build no longer ships lands where erasing the old package does not
# look, owned by nothing (xymon-rpm#150). Every file in the moved trees is
# the new build's or one of the admin's seeded above.
unowned=$(find /usr/share/xymon -type f \
		! -path '*/gifs/mine.gif' ! -path '*/help/mydocs/note.txt' |
	while read -r f; do rpm -qf "$f" >/dev/null 2>&1 || echo "$f"; done)
check "every file in the static tree is a package's or the admin's" \
	"test -z \"\$unowned\" || { echo 'owned by no package:'; echo \"\$unowned\"; false; }"

# Without it 4.3.32 keeps its pidfiles and the graphs' control sockets in the
# log directory, which the CGIs may not reach on an enforcing host.
check "the kept xymonserver.cfg has XYMONRUNDIR again, once" \
	"test \"\$(grep -c '^XYMONRUNDIR=\"/run/xymon\"\$' /etc/xymon/xymonserver.cfg)\" = 1"

# The migration keeps anything it could not move rather than deleting
# it. Nothing here should have been unmovable, so a leftover means the
# move went wrong even though the transaction succeeded.
check "nothing had to be set aside as .rpmorig" \
	"! ls -d /usr/lib/xymon/client/etc.rpmorig /var/lib/xymon/www/*.rpmorig 2>/dev/null | grep -q ."

echo "== and the layout is the one this build ships =="

check "client config is in /etc, reachable the upstream way" \
	"test -f /etc/xymon-client/xymonclient.cfg &&
	 readlink /usr/lib/xymon/client/etc | grep -qx /etc/xymon-client"

for d in gifs help menu; do
	check "www/$d points at the static tree" \
		"readlink /var/lib/xymon/www/$d | grep -qx /usr/share/xymon/www/$d"
done

for d in rep snap; do
	check "www/$d points at /var/cache" \
		"readlink /var/lib/xymon/www/$d | grep -qx /var/cache/xymon/www/$d"
done

check "the generated pages are still a real directory" \
	"test -d /var/lib/xymon/www/html -a ! -L /var/lib/xymon/www/html"

check "the shipped content is reachable through the symlinks" \
	"test -f /var/lib/xymon/www/gifs/green.gif"

exit "$fail"
