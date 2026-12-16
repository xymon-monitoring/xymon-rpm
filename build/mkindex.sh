#!/bin/bash
#
#   mkindex.sh <repo-dir>
#
# Generate browsable index pages for the published tree.
#
# dnf never needs these -- it fetches repodata/repomd.xml by exact path and
# never asks for a listing. They exist because GitHub Pages has no
# autoindex, so without them a person opening any directory in a browser
# gets a bare 404 and reasonably concludes the repository is broken.

set -euo pipefail

repodir=${1:?usage: mkindex.sh <repo-dir>}
base=${XYMON_REPO_BASEURL:-https://xymon-monitoring.github.io/xymon-rpm}
fpr=$(sed -n 's/^ *FINGERPRINT=//p' "$(dirname "$0")/../rpm/fingerprint" 2>/dev/null || true)

html_head() {
	cat <<-EOF
	<!doctype html>
	<meta charset="utf-8">
	<meta name="viewport" content="width=device-width, initial-scale=1">
	<title>$1</title>
	<style>
	  body { font-family: system-ui, sans-serif; line-height: 1.5;
	         max-width: 52rem; margin: 2rem auto; padding: 0 1rem; }
	  code, pre { font-family: ui-monospace, monospace; }
	  pre { background: #f6f8fa; padding: .75rem 1rem; overflow-x: auto; }
	  table { border-collapse: collapse; width: 100%; }
	  td { padding: .2rem .6rem .2rem 0; white-space: nowrap; }
	  td.size { text-align: right; color: #666; }
	  a.up { color: #666; }
	  @media (prefers-color-scheme: dark) {
	    body { background: #0d1117; color: #e6edf3; }
	    pre { background: #161b22; }
	    a { color: #6cb6ff; } td.size, a.up { color: #9aa4ae; }
	  }
	</style>
	<h1>$1</h1>
	EOF
}

# --- per-directory listings -------------------------------------------
find "$repodir" -type d ! -path '*/.git*' ! -name repodata | while read -r dir; do
	rel=${dir#"$repodir"}
	rel=${rel#/}
	{
		html_head "${rel:-Xymon RPM repository}/"
		[ -n "$rel" ] && echo '<p><a class="up" href="../">&#8592; parent directory</a></p>'
		echo '<table>'
		for entry in "$dir"/*/; do
			[ -d "$entry" ] || continue
			name=$(basename "$entry")
			printf '<tr><td><a href="%s/">%s/</a></td><td class="size"></td></tr>\n' \
				"$name" "$name"
		done
		for entry in "$dir"/*; do
			[ -f "$entry" ] || continue
			name=$(basename "$entry")
			case "$name" in index.html|.nojekyll) continue ;; esac
			size=$(( ($(wc -c < "$entry") + 1023) / 1024 ))
			printf '<tr><td><a href="%s">%s</a></td><td class="size">%s KB</td></tr>\n' \
				"$name" "$name" "$size"
		done
		echo '</table>'
	} > "$dir/index.html"
done

# --- root landing page ------------------------------------------------

# Name the bootstrap package that is actually in the tree, newest if the
# version was ever bumped -- a hardcoded filename 404s the moment it is.
relrpm=$(cd "$repodir" && ls xymon-release-*.noarch.rpm 2>/dev/null | sort -V | tail -1)
relrpm=${relrpm:-xymon-release-1-1.noarch.rpm}

{
	html_head "Xymon RPM packages"
	cat <<-EOF
	<p>Official RPM packages for
	<a href="https://github.com/xymon-monitoring/xymon">Xymon</a>, built from
	source with no downstream patches. Packaging lives in
	<a href="https://github.com/xymon-monitoring/xymon-rpm">xymon-rpm</a>.</p>

	<p><strong>&#9888;&#65039; Highly experimental.</strong> This packaging is
	new and has seen no production use; layout, versioning and repository
	structure may still change without notice. Do not point production
	machines at it yet.</p>

	<p><strong>Servers installed before this layout</strong> (the stable 4.3.31
	packages, and snapshots and previews built before 16 December 2026, where
	<code>xymon</code> shipped the client itself) cannot be upgraded in place: <code>dnf upgrade</code> refuses and
	changes nothing. Keep your configuration, then
	<code>dnf remove xymon &amp;&amp; dnf install xymon</code>; see
	<a href="https://github.com/xymon-monitoring/xymon-rpm/blob/main/docs/admin-guide.md#upgrading-from-the-previous-layout">the
	admin guide</a>. Client-only hosts upgrade as usual.</p>

	<h2>Install</h2>
	<pre>dnf install $base/$relrpm
	dnf install xymon          # server
	dnf install xymon-client   # client only</pre>
	<p>The first command adds the repository and installs the signing key
	in one step. If you would rather not install a package to do that,
	fetch <a href="xymon.repo">xymon.repo</a> into
	<code>/etc/yum.repos.d/</code> instead.</p>

	<p>On EL, enable EPEL first (<code>dnf install epel-release</code>): the
	server needs <code>fping</code>, which only EPEL carries there. Fedora has
	everything in its own repositories.</p>

	<p>Supported: EL8, EL9, EL10 and Fedora 43, 44 on x86_64.</p>

	<h2 id="channels">Channels</h2>
	<table>
	  <tr><td><a href="xymon/">xymon/</a></td>
	      <td>tagged releases &mdash; enabled by default</td></tr>
	  <tr><td><a href="xymon-snapshot/">xymon-snapshot/</a></td>
	      <td>builds of upstream <code>main</code> &mdash; disabled by default</td></tr>
	  <tr><td><a href="xymon-preview/">xymon-preview/</a></td>
	      <td>previews of each unreleased milestone, from
	      <a href="https://github.com/xymon-monitoring/xymon-experimental/releases">xymon-experimental</a>
	      &mdash; the 2 newest of every unreleased milestone, disabled by default;
	      <code>dnf install xymon-4.3.32</code> picks a milestone</td></tr>
	  <tr><td><a href="xymon-preview-next/">xymon-preview-next/</a></td>
	      <td>the previews of the next release alone &mdash; disabled by
	      default; <code>dnf upgrade</code> follows the release that is
	      coming &mdash; the usual choice for testing a preview</td></tr>
	</table>

	<p>Snapshots are pre-releases of the next version and have had no release
	testing. Enable them deliberately, per host. <code>config-manager</code>
	is a plugin rather than part of dnf, and a minimal install of either
	family lacks it:</p>
	<pre>dnf install dnf-plugins-core                          # EL
	dnf install 'dnf5-command(config-manager)'           # Fedora

	dnf config-manager --set-enabled xymon-snapshot      # dnf4: EL
	dnf config-manager setopt xymon-snapshot.enabled=1   # dnf5: Fedora</pre>

	<p>Previews are test builds of an upcoming release: <code>main</code> plus
	the pull requests of a milestone and the unreleased ones before it, most of
	them not reviewed yet.
	For testing, not production. Enable <em>one</em> preview channel, and not
	together with <code>xymon-snapshot</code>: a snapshot of the same version
	sorts above a preview, so dnf would install the snapshot.</p>
	<pre>dnf config-manager --set-enabled xymon-preview-next      # dnf4: EL
	dnf config-manager setopt xymon-preview-next.enabled=1   # dnf5: Fedora</pre>
	<p>For a given milestone, use <code>xymon-preview</code> the same way
	instead.</p>

	<h2>Signing</h2>
	<p>Packages and repository metadata are both signed. Verify the
	<a href="RPM-GPG-KEY-xymon">public key</a> against this fingerprint,
	which is also published in the
	<a href="https://github.com/xymon-monitoring/xymon-rpm#installing">repository README</a>
	&mdash; a fingerprint served only from here would prove nothing.</p>
	<pre>${fpr:-see the repository README}</pre>
	EOF
} > "$repodir/index.html"

echo "index pages written"
