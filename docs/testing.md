# The regression tests

README *Testing* says what each package suite asserts; each script's header
says why. This file says where each runs and how to run one. A break should
fail at the cheapest suite that can see it.

## Where each suite runs

| Suite | Reads / needs | Runs in |
| --- | --- | --- |
| `vercmp.sh` | the `Release` strings, and upstream's `version.h` and release tags | every `rpm` build |
| `packages.sh` | the rpms, uninstalled | every `rpm` build |
| `publish.sh` | a throwaway tree and key | every `rpm` build |
| `install.sh` | installs into the build container | every `rpm` build |
| `systemd.sh` | a real PID 1 | `systemd-lifecycle` job |
| `upgrade.sh` | the **published** build, then this one | `upgrade` job |
| `monitoring.sh` | a running server and its own client | `monitoring` job |
| `compensations.sh` | the specs, the tracking issue, README *Differences in 4.3.31*, every document | `docs-drift.yml` |
| `docs.sh` | `upstream.md` and the tracking issue, against the source | `docs-drift.yml` |
| `attribution.sh` | a commit message, or a pull request's title and body | `attribution.yml` |

The first four run in the container matrix. The next three are separate jobs
on `el10` and `fc44`, because they need PID 1, a non-empty root, or daemons
that would disturb the install test; `publish` waits on them. The last three
read no rpm and run in workflows of their own, so they never gate a release.
`docs-drift.yml` runs nightly, on dispatch, and on pushes to `main` that touch
a document, a spec, a checker or the workflow.

## `upgrade.sh`

The only suite that starts from an installed Xymon, so the only one where
`%pretrans` has something to do: the layout moves, or, from a published build
with the previous layout, the refusal. CI runs it from the snapshot channel and, with
`UPGRADE_FROM=stable`, from the stable one, the only channel that can still
hold files a later build dropped. It skips, and passes, for a preview build
upgrading from the snapshot channel (another line, which would read as a
downgrade), when nothing is published yet for the target, and when this build
has the published version.

## Running one locally

Build first (README *Building locally*), then run a suite from the repository
root, giving the directory that holds the rpms (`out/` by default):

```sh
tests/packages.sh path/to/rpms/
```

- `systemd.sh` needs systemd as PID 1 and refuses to run otherwise. The
  `systemd-lifecycle` job's recipe works outside CI: an image with `systemd`
  as its `CMD`, run `--privileged --cgroupns=host` with `/sys/fs/cgroup`
  mounted.
- `upgrade.sh` and `monitoring.sh` need no init, only a throwaway container.
  `upgrade.sh` needs `curl` and the published repository; `monitoring.sh`
  needs `procps-ng`.
- `docs.sh` and `compensations.sh` need `gh` authenticated against GitHub;
  `docs.sh` also needs a xymon clone at `src/` (or its first argument).
- **EL9:** `systemd.sh` installs `curl`, which conflicts with the image's
  `curl-minimal`. Run `dnf -y swap curl-minimal curl` first. CI runs it on
  el10 and fc44 only.
- **Comparing against a build from before a change:** the published snapshot
  will not do, since every push to `main` touching `rpm/`, `build/` or
  `.github/` publishes a new one. Build the
  earlier commit instead.
