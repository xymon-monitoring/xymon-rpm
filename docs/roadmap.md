# Roadmap

Open work that the live trackers do not cover. Upstream fixes that let the
spec drop a workaround are tracked in
[xymon-rpm#109](https://github.com/xymon-monitoring/xymon-rpm/issues/109)
(checked nightly by `docs.sh`); how 4.3.31 differs on a host is in README
*Differences in 4.3.31*. Move anything actionable to a GitHub issue.

## Decisions

- **Review policy.** `main` is unprotected, and none of the merged pull
  requests carried a review. Options: require review as upstream does; keep
  it open; or require it only for `rpm/` and `build/`. CONTRIBUTING *Pull
  requests* asks an author to say when they merged their own; required
  review would retire that rule, so rewrite it after this decision.
- **Fedora, and through it EPEL.** EPEL is built from Fedora, so the route is
  a Fedora package review first. Xymon is in neither today; it would be a new
  submission. It removes the third-party repository and key for users, at
  the cost of a distribution's slower regime against this packaging's
  publish-per-commit model. The spec is close (SPDX licence, no patches,
  sysusers, `%{optflags}`, `Provides: xymon-static`). Open:
  - `%changelog` is empty because the version is derived at build. Fedora
    wants entries; `%autochangelog` does not fit here (the spec shares its
    repository with CI, tests and docs, and the version is injected at
    build), so a release build could write one entry from the titles of the
    pull requests merged since the previous release.
  - `%pretrans` refuses an upgrade from the self-contained server layout,
    then migrates older layouts. A refused server never reaches the
    migrations, but a reinstall does: after `dnf remove xymon`, a directory
    still holding the admin's files stays where the new package wants a
    symlink, and the migration moves it. Each piece goes once no supported
    upgrade or reinstall starts from the layout it handles.
- **Moving upstream.** [upstream.md](upstream.md) *Where the packaging should
  eventually live* intends to move the spec and workflow into
  `xymon-monitoring/xymon`, leaving this repository as the publish target.
  That includes deciding the fate of upstream's unmaintained `rpm/` and
  `debian/` packagings.
- **The client's drop-in directories.** Done, from xymon#522
  ([xymon-rpm#66](https://github.com/xymon-monitoring/xymon-rpm/pull/66));
  what is left is the spec's `install -d` for `clientlaunch.d` and
  `xymonclient.d`, which goes once the stable channel builds 4.3.32, where
  the build makes them itself (xymon#411).

## Packaging work

- **SELinux.** Delete the modules' unused `httpd_cache_t` rules for
  `/var/cache/xymon` (`rep` and `snap` are labeled `httpd_sys_rw_content_t`
  in `%posttrans`), after an enforcing check ([selinux.md](selinux.md)).
  CI compiles the policy but runs nothing enforcing; validation is manual on
  AlmaLinux 8, 9, 10 and Fedora 44. `mls` is unsupported.
- **Genuine RHEL and Oracle Linux.** CI builds on AlmaLinux, which cannot
  show a symbol RHEL lacks. Recruit downstream testers.
- **The server's name is fixed at build time.** On upstream `main`,
  `xymonserver.cfg.DIST` bakes `XYMONSERVERHOSTNAME` from configure and sets
  `MACHINEDOTS` from it, which pre-empts the runtime fallback in
  `common/xymoncmd.c`. The spec bakes `localhost` and `%post` writes
  `uname -n`, so an image built with `%post` in a `Dockerfile` carries the
  builder's name; installing in a running container is fine. `devel`'s
  `xymonserver.cfg.DIST` already derives the name at runtime
  (`XYMONSERVERHOSTNAME="$MACHINEDOTS"`). Worth an upstream issue for `main`;
  the decision is the maintainers', since history is keyed on that name.
- **Test gaps.** `tests/upgrade.sh` runs its snapshot leg on a release build
  too, where the snapshot channel holds a newer version (it skips only
  previews). Two upstream commits in the same minute get snapshot releases
  ordered by sha (the `rpm` job in `.github/workflows/build.yml`).
  `tests/publish.sh` publishes copies of a single package, so it
  cannot see half a build pruned.
- **Previews of a milestone closed without a release stay.** `build/publish.sh`
  drops a milestone's previews only once its release is in the stable
  channel; any other must be removed by hand.
- **Watch the signing key expiry** (2029-07-30; [signing.md](signing.md)
  *Renewing before expiry*).
