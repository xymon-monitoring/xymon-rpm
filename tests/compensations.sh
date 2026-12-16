#!/bin/sh
# Asserts that every upstream reference the spec cites is tracked, and that
# every upstream reference in the spec or the documents is written xymon#NNN.
#
# The spec compensates for what upstream does not offer yet, and each
# compensation names the pull request that will delete it -- CONTRIBUTING.md
# *When upstream is right but not yet available* makes that the condition on
# the override. This checks the half of that a machine can check: that the
# name leads somewhere.
#
# The two trackers are the tracking issue docs/upstream.md *Gaps sent back
# upstream* links to (each upstream pull request and where it stands) and
# README *Differences in 4.3.31* (what differs on a host until stable builds
# 4.3.32). A citation in neither is a workaround nobody will ever remove.
#
# A merged pull request's row stays, marked merged, until the change that
# consumes it -- for a build feature, once the stable channel builds a
# release that has it -- and goes with that change. A citation whose row is
# gone while the spec still cites it is a workaround left behind: this goes
# red then.
#
# Needs gh authenticated against GitHub, to read the issue.
#
# It does not check the converse, and cannot. The trackers legitimately list
# proposals the spec has not consumed yet, so "tracked but not cited" is a
# normal state, not a finding.
#
# What it cannot see at all is a compensation added with no citation: nothing
# here can define "compensation" by pattern. That case is caught in review, by
# the element CONTRIBUTING.md *Descriptions* requires.

set -eu

specs="rpm/xymon.spec rpm/xymon-release.spec"
trackers="docs/upstream.md README.md"
packaging=xymon-monitoring/xymon-rpm
# Globbed rather than listed, so a document added later is covered without
# anyone remembering to add it here.
trackerdocs="README.md AGENTS.md CONTRIBUTING.md docs/*.md"

fail=0
check() {
	if eval "$2" >/dev/null 2>&1; then
		echo "ok       $1"
	else
		echo "NOT OK   $1"
		fail=1
	fi
}

for f in $specs $trackers; do
	[ -f "$f" ] || { echo "NOT OK   $f not found -- run from the repository root"; exit 1; }
done

# Only the specs this repository writes. rpm/terabithia/ is archived reference
# material carrying Red Hat Bugzilla numbers (BZ #447156, BZ#732799), and
# build/mkindex.sh carries CSS colours (#161b22) and HTML entities -- all of
# which a bare #NNN pattern reads as pull requests.
# shellcheck disable=SC2086  # $specs is a list of paths; the split is the point
cited=$(grep -ohE 'xymon#[0-9]+' $specs | grep -oE '[0-9]+' | sort -u)

# The issue is found through the link in docs/upstream.md, the one place its
# number is written; tests/docs.sh finds it the same way.
issue=$(sed -n '/^## Gaps sent back upstream/,/^## Where the packaging should eventually live/p' docs/upstream.md |
	grep -oE 'xymon-rpm/issues/[0-9]+' | head -1 | grep -oE '[0-9]+$' || :)
[ -n "$issue" ] || { echo "NOT OK   docs/upstream.md *Gaps sent back upstream* links to no xymon-rpm issue"; exit 1; }
command -v gh >/dev/null 2>&1 || { echo "NOT OK   gh not found -- cannot read the tracking issue"; exit 1; }

# Tracked means linked, not merely mentioned: a row cites the pull request or
# issue by URL, which is also what tests/docs.sh parses. Only upstream links
# count -- the issue's own links into this repository are not trackers.
# Written to a file rather than a variable, so each assertion is a plain grep
# of one number.
tracked=/tmp/compensations-tracked-$$
body=/tmp/compensations-body-$$
trap 'rm -f "$tracked" "$body"' EXIT INT TERM
gh issue view "$issue" --repo "$packaging" --json body --jq .body > "$body" 2>/dev/null ||
	{ echo "NOT OK   cannot read xymon-rpm#$issue"; exit 1; }
{
	cat "$body"
	sed -n '/^## Differences in 4.3.31/,/^## Testing/p' README.md
} | grep -oE 'xymon-monitoring/xymon/(pull|issues)/[0-9]+' | grep -oE '[0-9]+$' | sort -u > "$tracked"

echo "== every upstream reference the spec cites is tracked =="

[ -n "$cited" ] || { echo "NOT OK   no xymon#NNN citation found in the spec -- has the form changed?"; exit 1; }
[ -s "$tracked" ] || { echo "NOT OK   no tracked pull request parsed out of the two trackers"; exit 1; }

for n in $cited; do
	check "xymon#$n is in a tracker" "grep -qx $n $tracked"
done

# Without this the check above is optional: a citation written bare would
# simply not be seen. CONTRIBUTING.md *Descriptions* asks for the qualified
# form anyway, so a reader knows which repository to open.
# shellcheck disable=SC2086  # as above
bare=$(grep -nE '(^|[^a-z0-9])#[0-9]{3}([^0-9]|$)' $specs || :)
check "every upstream citation in the spec is written xymon#NNN, not #NNN" \
	"test -z \"$bare\""
[ -z "$bare" ] || printf '%s\n' "$bare" | sed 's/^/           /'

# The same form, in the documents. A bare #414 in a document is worse than in
# the spec: GitHub renders it as a link to *this* repository's issue 414. That
# is dead today and will be wrong the day the numbering reaches it, and a
# reader has no way to tell which repository was meant. Written xymon#414, or
# as a full markdown link, it leads where it says.
#
# Code spans and link targets are blanked first: `#219 -> #172` inside
# backticks links to nothing, and ](...#414) is part of a URL. Three digits
# because this repository's own numbers are two and are written as full links
# anyway -- when they reach three, this check needs the qualified form there
# too, which is the better rule rather than a regression.
baredoc=
for f in $trackerdocs; do
	hit=$(sed -e 's/`[^`]*`//g' -e 's/]([^)]*)//g' "$f" |
		grep -nE '(^|[^a-z0-9])#[0-9]{3}([^0-9]|$)' || :)
	[ -z "$hit" ] || baredoc="$baredoc$f:$hit
"
done
check "every upstream citation in the documents is written xymon#NNN" \
	"test -z \"$baredoc\""
[ -z "$baredoc" ] || printf '%s' "$baredoc" | sed 's/^/           /'

echo
if [ "$fail" -eq 0 ]; then
	echo "compensations.sh: all assertions passed"
else
	echo "compensations.sh: the spec cites something no tracker holds, or the"
	echo "  spec or a document cites it in a form this cannot follow."
	echo "  A merged pull request whose row was dropped: delete the workaround it"
	echo "  justified, or keep the row, marked merged, until the stable channel"
	echo "  builds a release that has it."
	echo "  A compensation that is new: add a row for it to xymon-rpm#$issue."
	echo "  A bare #NNN: write it xymon#NNN, so a reader knows which repository"
	echo "  -- in a document a bare one renders as a link to this repository's"
	echo "  own issue of that number, which is not what was meant."
fi
exit "$fail"
