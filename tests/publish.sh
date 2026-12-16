#!/bin/sh
#
# What build/publish.sh does to the published tree. Nothing here touches
# the real repository: it publishes into a temporary directory with a
# throwaway signing key, so the assertions can be about behaviour rather
# than about not breaking anything.
#
# Two of these are regressions that reached users. The stable channel had
# no metadata until its first release, and dnf does not read that as an
# empty repository -- it gets a 404 for repomd.xml and fails the entire
# transaction, including packages from unrelated repositories, so the
# shipped .repo file broke dnf outright on any machine that installed it.
# And retention counts upstream commits rather than files, which is only
# correct if a build's packages are removed together; half a build left
# behind resolves to a missing dependency.
#
# Run from the repository root with the built packages in ./out, or in a
# directory given as the first argument. Needs createrepo_c, rpm-sign and
# gpg, so it runs inside a distro container.

set -eu

fail=0
check() {
	if eval "$2" >/dev/null 2>&1; then
		echo "ok       $1"
	else
		echo "NOT OK   $1"
		fail=1
	fi
}

rpmdir=${1:-out}
rpms=$(find "$rpmdir" -name '*.rpm' 2>/dev/null | wc -l)
if [ "$rpms" -lt 2 ]; then
	echo "NOT OK   need at least two rpms in $rpmdir, found $rpms"
	exit 1
fi
for t in createrepo_c gpg rpmsign; do
	command -v "$t" >/dev/null 2>&1 || { echo "NOT OK   $t is missing"; exit 1; }
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GNUPGHOME="$work/gnupg"
mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"

cat > "$work/keyparams" <<'EOF'
Key-Type: RSA
Key-Length: 2048
Key-Usage: sign
Name-Real: xymon-rpm test key
Expire-Date: 0
%no-protection
%commit
EOF
gpg --batch --generate-key "$work/keyparams" >/dev/null 2>&1
echo "%_gpg_name xymon-rpm test key" > "$work/rpmmacros"
HOME_ORIG=$HOME
export HOME=$work
cp "$work/rpmmacros" "$work/.rpmmacros"

# The build's own xymon-client package, renamed below to synthetic snapshot
# and preview markers, so both channels are exercised whatever kind of build
# produced it -- a snapshot (main), a preview, or a release (rel-* tag). It
# used to require a snapshot or preview here and so could not run on a release
# build. publish.sh files by file name, so the Release field the real package
# carries does not matter; the names it is given do.
built=$(find "$rpmdir" -name 'xymon-client-[0-9]*.rpm' ! -name '*debuginfo*' ! -name '*.src.rpm' | head -1)
[ -n "$built" ] || { echo "NOT OK   no xymon-client rpm in $rpmdir"; exit 1; }
# Absolute, because publish.sh is handed a temporary directory to work in.
built=$(cd "$(dirname "$built")" && pwd)/$(basename "$built")
b=$(basename "$built")

# Split xymon-client-<version>-<release>.<dist>.<arch>.rpm. The <release> is
# discarded and replaced below, so a release build ("-1") starts this off as
# readily as a snapshot or preview.
nevra=$(printf '%s\n' "$b" | sed -E 's/^xymon-client-([0-9][0-9.]*)-.+\.((el|fc)[0-9]+)\.([^.]+)\.rpm$/\1|\2|\4/')
case "$nevra" in
*\|*\|*) ;;
*) echo "NOT OK   cannot read version, dist and arch from $b"; exit 1 ;;
esac
ver=${nevra%%\|*}; arch=${nevra##*\|}; dist=${nevra#*\|}; dist=${dist%%\|*}

repo=$work/repo
art=$work/artifacts/target
mkdir -p "$repo" "$art"
snapname="xymon-client-$ver-0.209912312359git0000000.202612312359pfffffff.$dist.$arch.rpm"
prevname="xymon-client-$ver-0.preview1.202612312359pfffffff.$dist.$arch.rpm"
cp "$built" "$art/$snapname"
cp "$built" "$art/$prevname"
snap=$art/$snapname

./build/publish.sh "$art/.." "$repo" > "$work/publish.log" 2>&1 ||
	{ echo "NOT OK   publish.sh failed"; sed 's/^/    /' "$work/publish.log"; exit 1; }

echo "== a snapshot-only tree still gives the stable channel a usable repository =="

check "the snapshot package was filed under xymon-snapshot" \
	"find $repo/xymon-snapshot -name '$snapname' | grep -q ."
check "the preview package was filed under xymon-preview" \
	"find $repo/xymon-preview -name '$prevname' | grep -q ."
check "and neither channel took the other's" \
	"test -z \"\$(find $repo/xymon-snapshot -name '*.preview*')\" &&
	 test -z \"\$(find $repo/xymon-preview -name '*git*')\""

# The regression: with no release ever published, the stable channel used
# to be absent rather than empty.
check "the stable channel exists even with no release" \
	"test -d $repo/xymon"
check "every published directory has repodata/repomd.xml" \
	"test \$(find $repo -mindepth 3 -maxdepth 3 -type d | wc -l) -eq \$(find $repo -name repomd.xml | wc -l)"
check "the stable channel's metadata is present" \
	"find $repo/xymon -name repomd.xml | grep -q ."
# repo_gpgcheck=1 is set in the shipped .repo file, so unsigned metadata
# would trade a 404 for a signature error.
check "the stable channel's metadata is signed" \
	"test \$(find $repo/xymon -name repomd.xml | wc -l) -eq \$(find $repo/xymon -name repomd.xml.asc | wc -l)"
check "the stable channel really is empty, not accidentally populated" \
	"test -z \"\$(find $repo/xymon -name '*.rpm')\""
check "the stable layout mirrors the snapshot layout" \
	"test \"\$(cd $repo/xymon && find . -type d -not -path '*/repodata*' | sort)\" = \"\$(cd $repo/xymon-snapshot && find . -type d -not -path '*/repodata*' | sort)\""

echo "== the tree root is not itself a repository =="
# createrepo_c on the root would recursively merge every channel, distro
# and arch into one signed repository.
check "no repodata at the tree root" \
	"test ! -d $repo/repodata"

echo "== a published NEVRA is immutable =="
before=$(md5sum "$repo"/xymon-snapshot/*/*/"$(basename "$snap")" | cut -d' ' -f1)
./build/publish.sh "$art/.." "$repo" >> "$work/publish.log" 2>&1
after=$(md5sum "$repo"/xymon-snapshot/*/*/"$(basename "$snap")" | cut -d' ' -f1)
check "republishing the same build leaves the package alone" \
	"test '$before' = '$after'"
check "and says so rather than silently overwriting" \
	"grep -q 'already published' $work/publish.log"

echo "== retention keeps upstream builds, one packaging rebuild each =="
# Two dimensions, because the rule has two. Several packaging rebuilds of
# one upstream commit are what a busy day in this repository produces;
# several upstream commits are what a user rolls back across. Counting
# builds let the first evict the second entirely -- five packaging merges
# in one morning left the published tree holding one upstream commit.
dir=$(find "$repo/xymon-snapshot" -name '*.rpm' -printf '%h\n' | head -1)
base=$(basename "$snap")
upstream_ids() {
	find "$dir" -name '*.rpm' -printf '%f\n' |
		sed -nE 's/.*-(0\.([0-9]{8}|[0-9]{12})git[0-9a-f]+)\..*/\1/p' | sort -u
}
# three more packaging rebuilds of the commit just published
i=1
while [ $i -le 3 ]; do
	cp "$dir/$base" "$dir/$(echo "$base" | sed "s/p[0-9a-f]*\./p00000$i./")" 2>/dev/null || :
	i=$((i + 1))
done
# and four older upstream commits, one packaging rebuild each
i=1
while [ $i -le 4 ]; do
	cp "$dir/$base" \
		"$dir/$(echo "$base" | sed "s/0\.[0-9]\{12\}git[0-9a-f]*\./0.2026010${i}0000git000000${i}./")" \
		2>/dev/null || :
	i=$((i + 1))
done
published=$(printf '%s\n' "$base" | sed -nE 's/.*-(0\.([0-9]{8}|[0-9]{12})git[0-9a-f]+)\..*/\1/p')
total_before=$(find "$dir" -name '*.rpm' | wc -l)
XYMON_SNAPSHOT_KEEP=3 ./build/publish.sh "$art/.." "$repo" > "$work/prune.log" 2>&1
kept=$(find "$dir" -name '*.rpm' | wc -l)
check "pruning happened at all (had $total_before)" \
	"test $kept -lt $total_before"
check "it kept three upstream commits, not three files" \
	"test \$(upstream_ids | grep -c .) -eq 3"
check "the newest upstream commit survived the packaging churn" \
	"upstream_ids | grep -qxF '$published'"
check "and it kept one packaging rebuild of it, not four" \
	"test \$(find $dir -name \"*$published*\" -printf '%f\\n' |
		 sed -nE 's/.*-(0\\.([0-9]{8}|[0-9]{12})git[0-9a-f]+\\.[0-9]{12}p[0-9a-f]+)\\..*/\\1/p' |
		 sort -u | grep -c .) -eq 1"
check "a superseded packaging rebuild says why it went" \
	"grep -q 'superseded packaging of' $work/prune.log"
check "an upstream commit past the window says why it went" \
	"grep -q 'upstream build past the newest' $work/prune.log"

echo "== retention orders the date-only upstream form by its date, not as text =="
# The upstream half was 0.<date>git until Nov 2026 and is 0.<datetime>git
# now. As text, "0.20991231g" sorts above "0.209912312359", so an old build
# would outrank every new one of the same day and push them out.
olddate=$(echo "$base" | sed "s/0\.[0-9]\{12\}git[0-9a-f]*\./0.20991231gitaaaaaaa./")
noon=$(echo "$base" | sed "s/0\.[0-9]\{12\}git[0-9a-f]*\./0.209912311200gitbbbbbbb./")
cp "$dir/$base" "$dir/$olddate"
cp "$dir/$base" "$dir/$noon"
XYMON_SNAPSHOT_KEEP=2 ./build/publish.sh "$art/.." "$repo" > "$work/oprune.log" 2>&1
check "it kept the newest build" "test -e '$dir/$base'"
check "and the same day's noon build, of the new form" "test -e '$dir/$noon'"
check "and let the date-only build of that day go, as its midnight" "test ! -e '$dir/$olddate'"

echo "== preview retention keeps the newest two previews of a milestone =="
pdir=$(find "$repo/xymon-preview" -name '*.rpm' -printf '%h\n' | head -1)
# previews 2 and 3 of the same milestone, and an older packaging of 3
for n in 2 3; do
	cp "$pdir/$prevname" "$pdir/$(printf '%s\n' "$prevname" | sed "s/\.preview1\./.preview$n./")"
done
cp "$pdir/$prevname" "$pdir/$(printf '%s\n' "$prevname" | sed -E 's/\.preview1\.[0-9]{12}p[0-9a-f]+\./.preview3.200001010000p0000000./')"
./build/publish.sh "$art/.." "$repo" > "$work/pprune.log" 2>&1
previews() {
	find "$pdir" -name '*.rpm' -printf '%f\n' | sed -nE 's/.*-0\.(preview[0-9]+)\..*/\1/p' | sort | uniq -c | awk '{ print $2 "=" $1 }' | paste -sd' ' -
}
check "previews 2 and 3 stayed, one packaging each, and preview 1 went (got: $(previews))" \
	"test \"\$(previews)\" = 'preview2=1 preview3=1'"
check "the snapshot channel was not touched by preview retention" \
	"find $repo/xymon-snapshot -name '$snapname' | grep -q ."

echo "== the next release's channel holds the lowest unreleased milestone =="
# Two milestones below any real one, so the build's own preview is never the
# lowest: 0.0.1 is the next release until a 0.0.1-1 lands in the stable
# channel, then 0.0.2 is.
n1=$(printf '%s\n' "$prevname" | sed -E 's/-[0-9.]+-0\.preview1\./-0.0.1-0.preview1./')
n2=$(printf '%s\n' "$prevname" | sed -E 's/-[0-9.]+-0\.preview1\./-0.0.2-0.preview1./')
cp "$built" "$art/$n1"
cp "$built" "$art/$n2"
./build/publish.sh "$art/.." "$repo" > "$work/next.log" 2>&1
check "xymon-preview-next holds 0.0.1, the lowest unreleased milestone" \
	"find $repo/xymon-preview-next -name '$n1' | grep -q ."
check "and not 0.0.2, nor any other milestone's preview" \
	"test \$(find $repo/xymon-preview-next -name '*.rpm' | wc -l) -eq \$(find $repo/xymon-preview-next -name '$n1' | wc -l)"
check "it has its own signed metadata" \
	"find $repo/xymon-preview-next -name repomd.xml.asc | grep -q ."
rel=$(printf '%s\n' "$n1" | sed -E 's/-0\.0\.1-0\.preview1\.[0-9]{12}p[0-9a-f]+\./-0.0.1-1./')
cp "$built" "$art/$rel"
./build/publish.sh "$art/.." "$repo" > "$work/next2.log" 2>&1
check "a 0.0.1 release in the stable channel moves it on to 0.0.2" \
	"find $repo/xymon-preview-next -name '$n2' | grep -q . &&
	 test -z \"\$(find $repo/xymon-preview-next -name '$n1')\""
check "the stable channel filed the release" \
	"find $repo/xymon -name '$rel' | grep -q ."
check "and the released 0.0.1's preview left xymon-preview" \
	"test -z \"\$(find $repo/xymon-preview -name '$n1')\""
check "while the unreleased 0.0.2's stayed" \
	"find $repo/xymon-preview -name '$n2' | grep -q ."
check "the drop says why" \
	"grep -q 'its milestone is released' $work/next2.log"
XYMON_ABANDONED_MILESTONES=0.0.2 ./build/publish.sh "$art/.." "$repo" > "$work/next3.log" 2>&1
check "a milestone closed without a release loses its previews" \
	"test -z \"\$(find $repo/xymon-preview -name '$n2')\""
check "and is not the next release" \
	"test -z \"\$(find $repo/xymon-preview-next -name '$n2')\""
check "and the drop says why" \
	"grep -q 'closed without a release' $work/next3.log"
rm -f "$art/$n1" "$art/$n2" "$art/$rel"

echo "== reset republishes from this run alone =="
XYMON_SNAPSHOT_RESET=1 ./build/publish.sh "$art/.." "$repo" > "$work/reset.log" 2>&1
check "the snapshot channel holds only this run's package" \
	"test \$(find $repo/xymon-snapshot -name '*.rpm' | wc -l) -eq 1"
check "the reset is announced" \
	"grep -q 'resetting the snapshot channel' $work/reset.log"
check "the stable channel survived the reset" \
	"find $repo/xymon -name repomd.xml | grep -q ."

echo "== the enable instruction users receive works on dnf5, not only dnf4 =="

# dnf4 and dnf5 take different config-manager arguments and neither accepts
# the other's: dnf5 answers `--set-enabled` with "Unknown argument", dnf4
# answers `setopt` with "one of the following arguments is required". EL 8,
# 9 and 10 are all dnf4; Fedora 43 and 44 are dnf5. So one form alone is
# wrong for half the matrix wherever it is published, and these are the
# three places a user reads it -- the repo file they install, the package
# description, and the landing page. The README is prose and drifted from
# them once already, which is how this check came to exist.
for f in build/mkrepofile.sh build/mkindex.sh rpm/xymon-release.spec; do
	check "$f gives the dnf5 form beside the dnf4 one" \
		"! grep -q -- '--set-enabled' $f ||
		 grep -q 'setopt xymon-snapshot.enabled=1' $f"
done

./build/mkrepofile.sh remote > "$work/xymon.repo"
check "the shipped repo file names both forms" \
	"grep -q -- '--set-enabled xymon-snapshot' $work/xymon.repo &&
	 grep -q 'setopt xymon-snapshot.enabled=1' $work/xymon.repo"

export HOME=$HOME_ORIG
[ "$fail" = 0 ] && echo "publish tests passed" || echo "publish tests FAILED"
exit "$fail"
