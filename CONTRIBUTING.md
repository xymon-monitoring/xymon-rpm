# Contributing to the Xymon RPM packaging

Patches are welcome. This file covers what is easy to get wrong because it is
not visible from the tree.

Fork, remotes and the pull-request flow are the same across the organisation
and documented once, in the wiki: start with
[first-contribution.md](https://github.com/xymon-monitoring/xymon-wiki/blob/main/docs/contributing/git/first-contribution.md);
[git-setup.md](https://github.com/xymon-monitoring/xymon-wiki/blob/main/docs/contributing/git/git-setup.md)
has the remote configuration.

## Which repository

This is the first question and the one most often answered wrong, because
three trees can look like the right place for the same fix.

**The rule: upstream provides mechanism and location, downstream provides
activation and policy.**

| what you are changing | where it goes |
|---|---|
| Xymon's behaviour, its build, what `make install` produces | `xymon-monitoring/xymon` |
| what an RPM installs, requires, starts, migrates or labels | here |
| something that belongs upstream, which upstream has not landed yet | here, as an interim override that names the upstream pull request |
| the old `rpm/` directory inside `xymon-monitoring/xymon` | nowhere — it is unmaintained and builds nothing anyone ships |

That last row is about today. [docs/upstream.md](docs/upstream.md) *Where the
packaging should eventually live* plans to move this packaging into that
repository once the spec is stable, and to decide then what becomes of its
stale `rpm/` and `debian/`. Until then, a packaging change sent there is
reviewed by nobody and shipped to nobody.

A directory that Xymon's own configuration declares but its `Makefile` never
creates is an upstream gap, even though you meet it as a missing directory in
an RPM. Reloading a web server after dropping a configuration file into its
`conf.d` is policy: the service name, the init system and the decision are all
distribution business, and upstream cannot make it for every packager.

The middle case is the expensive one. A change to what `make install` produces
lands on Debian and FreeBSD at the same time as here, so those packagers need
telling before it merges, not at release time. Say so in the pull request.

### When upstream is right but not yet available

The rule says where a fix belongs, not when you can have it. A gap that belongs
upstream may be compensated here in the meantime; that is a good part of what
this packaging is for. One condition: **the compensation names the upstream
pull request that will delete it**, in the spec comment beside it and in a row
of the tracking issue that [docs/upstream.md](docs/upstream.md) *Gaps sent back
upstream* links to. That comment lets someone who was not there remove the
workaround later. Without it, the override is not interim but a permanent
divergence nobody will recognise as removable.

### The boundary moves

Which side a thing belongs to is dated, not settled. A compensation is
downstream because upstream does not offer the mechanism *today*; the day its
pull request merges, the same code becomes divergence. So the table does not
classify once and for all — it records where the line runs now.

Two checks watch that nightly, from opposite ends:

- `tests/docs.sh` reads the tracking issue's table and checks each pull
  request's real state. When one merges, the drift check goes red: nothing
  broke, but a compensation just stopped being one. Its row is then marked
  `merged`, and goes with the change that consumes it.
- `tests/compensations.sh` checks the condition above the other way: every
  `xymon#NNN` the spec cites is still held by a tracker. A citation the merged
  proposal left behind is named, rather than waiting for someone to read the
  spec.

## Where to file an issue

Report where you met the problem, not where the fix belongs — telling those
apart is often the work the issue exists to do.

- It went wrong installing, upgrading, starting, or in what a package put on
  disk → **here**.
- It went wrong in Xymon itself, however you installed it →
  **`xymon-monitoring/xymon`**.

Triage is where the rule above applies. Understanding a report is the only
moment anyone knows enough to place the fix. Write the fix where it belongs,
not where the issue happened to land. The repository that iterates fastest is
the tempting one, and taking it is how a downstream accumulates divergence
nobody decided on. The issue can stay with its reporter; say in it which
repository took the work, and why.

## Where a change gets written down

A fact belongs where its reader is, and every other place points at it rather
than repeating it. Copy a fact only when the second reader cannot reach the
first copy — a test asserting a string is a legitimate copy, because it fails
when the string changes.

Reaching is not the whole test, and alone it forbids too much: inside one tree
every reader can reach everything. The question underneath is a maintenance
one: **the day this changes, does someone have to edit both places?** A
premise restated so that a comment stands on its own fails that test, so it is
not a second copy. *A published NEVRA is immutable* opens comments in the
spec, the workflow and `build/publish.sh`. Each justifies a different local
decision, and nothing this project does can make it false. The rule is about a
fact this project maintains: a number, a path, a behaviour we chose, a rule we
wrote. Those go in one place.

| surface | who reads it | what it carries |
|---|---|---|
| pull request title | everyone scanning the list, and `git log --oneline` after a squash | the component, then what the change makes true |
| pull request description | the reviewer deciding | the defect, the mechanism, what a reviewer cannot infer, the evidence |
| pull request comments | the reviewer, in sequence | answers to findings, and what a revision changed |
| commit message | whoever runs `git blame` years later, offline | what changed and why, in terms that stand alone |
| spec comment | whoever edits that scriptlet, without the pull request | why this and not the obvious alternative, and which upstream PR would delete it |
| `docs/` | a packager or a maintainer, with the tree open | how the pieces fit: the spec map, the pipeline, the tests, the upstream ledger |
| `README.md` | someone deciding whether to install these packages | what the packages are, how to add the repository, how versions are formed |
| test header and assertion text | whoever the test fails on | what it pins, and what was expected against what happened |
| `%description` in the spec | someone running `dnf info` | what the package is for, in two or three lines |
| issue body | whoever decides | the problem with its evidence, the proposal, what is out of scope |

A decision splits across the surfaces, and asking which one it belongs to is
the wrong question:

- **its observable consequence** — what a host or a user sees, in `README.md`,
  `docs/` or `%description`, with no trace of the deliberation;
- **why, in terms that stand alone** — the commit message, for whoever runs
  `git blame` offline;
- **why not the obvious alternative** — the spec or workflow comment at the
  line someone would otherwise change back;
- **what was weighed and rejected** — only the issue or pull request that
  decided it, the one surface nobody needs in order to use the packages.

The test for the last one: would the sentence still be true if the
alternative had never been considered? If not, it is deliberation, not
documentation.

A pointer says which side is authoritative, in its wording rather than by
implication: *for X, see Y* where Y holds the fact, *this is the only copy*
where nothing else does. Two files that split one subject point at each other,
because a reader landing on either needs to know it is a half. A file cited
from many places does the opposite and states its own scope instead of listing
its citers: ten back-links are ten things to keep current.

Put a pointer where it applies — in the section whose subject is divided, or in
the opening line when it qualifies the whole file. Not in a footer: a "see
also" at the bottom is detached from the fact it qualifies, which makes it both
the least read part of a page and the first to go stale.

A pointer missing its other half is not a reason to open a change by itself.
Add it while you are already editing that document for something else, or fix
them together in one deliberate pass. Scattered across unrelated pull requests,
each puts a reviewer in front of a diff whose subject is not the change's.

One kind of pointer is not a link and must stay one-way: the `@file` imports
that pull a file's text into another. `CLAUDE.md` imports `AGENTS.md`, which
imports this file, so a tool reading the first reads all three. A back-pointer
is written as a reference, never as an import, or the chain closes into a
cycle.

The cost of ignoring this is not length, it is drift: when one fact sits in two
places, one copy goes stale and nothing says which.

### Facts that age

A number copied out of the tree into prose is a promise to keep it current, and
nobody keeps it. *~740 lines* was 779 before anyone read it. *64 further
headers* was 62, and had been since 2015 — wrong the day it was written. A
`.rpmnew` was said to arrive with *every snapshot*; it arrives when the shipped
file changes, which is rare. No check caught any of them, because no check
reads prose.

**Prefer the command to its output.** *What `dnf list --showduplicates xymon`
shows* does not age; the version it printed this morning aged by lunchtime. A
rounded figure ages slower than an exact one, and a range slower still. Where
the number is the point — it is the evidence, or the reason a decision went one
way — it belongs in the pull request and the commit message, which are dated by
construction and read as history rather than as instructions.

A version, a NEVRA, a build id, a file count, a package size: none of these is
a fact about this tree. Each is a fact about one day.

Keep a number exact only where it is the rule holding rather than a census of
it. *The spec has zero `Patch:` lines* is a sentence that should break the day
someone adds one.

## Shortening

The rules above say where a fact belongs; this says what may come out when the
text holding it has grown. It applies to any prose the project carries — a
pull request description, a review comment, a commit message, a spec comment, a
document, an issue.

**Shorten losslessly or not at all.** Before each cut, name what a reader could
no longer do:

| the answer | verdict |
|---|---|
| "read it a second time" | cut it |
| "check the claim" | keep it — that is a citation |
| "understand why" | keep it — that is what stops someone undoing the change |
| "know whether it affects them" | keep it — that is the specifics |

Lossless, because the information survives:

- **Deduplicate** — the same fact stated twice in one document.
- **Relocate** — move a block to where its reader is rather than delete it.
- **Merge overlapping sections** — two sections making one argument become one.
- **Delete superseded text** — prose arguing for a design that was replaced.
- **Cut the audience-less** — notes to self, questions already answered,
  expired status.
- **State the rule instead of the enumeration** — unless the examples differ in
  kind rather than in detail.
- **Compress prose, not facts** — drop connectives and hedges, and turn a
  paragraph into a table when the table carries the same facts.
- **Let each fact live at its natural level** — a fact about what a scriptlet
  does belongs in the spec comment beside it, with the prose pointing at it.
- **Reference instead of restate** — only when the reader can reach the target.
  Pointing someone running `dnf info` at a document the package does not ship
  removes the information.

Lossy, and each one looks like editing:

- **A citation or a `file:line`** — without it a claim becomes an assertion,
  and the next reader has to rediscover the evidence.
- **The reason behind a decision** — it is what stops someone undoing it.
- **The failure mode or the severity** — it is what justifies the priority, the
  label or the block.
- **One of two proofs that look alike** — check what each proves before calling
  either redundant.
- **The specifics** — "older releases" loses who is affected; "EL8, whose rpm
  predates the sysusers macros" lets a reader decide whether it is about them.
- **An answer pulled out of the thread that asked the question** — the same
  measurement is context in a description and a rebuttal in the reply that
  raised the concern.

**Shorten last.** While a change is still moving, editing its text for length
desynchronises it rather than compressing it: what survives the cut describes
the previous revision. Shorten when a re-read turns up nothing new — that, not
a length target, is the signal.

## Pull requests

Every change goes through a pull request. `main` here is **not** protected:
there is no ruleset and no required review, so nothing stops a direct push.
That is a gap, not a policy. Until it is closed the rule is the social one:
open a pull request, and say in it if you merged your own.

A second reader is always the better outcome. Packaging fails in ways that are
invisible in a diff and expensive on a running host — a scriptlet that runs in
the wrong order, an upgrade path that works only from the version you happened
to have installed — so the bar for "obvious enough to self-merge" is lower here
than the size of the diff suggests.

How a change was written does not enter into it. Whoever opens the pull request
is its author, whatever helped them write it: they read every line, can say
what each part does and how it was checked, and answer for it. Responsibility
does not move to a tool.

- One change per pull request. A fix and the cleanup you noticed next to it are
  two pull requests.
- A pull request whose change has more than one part — a spec change and the
  document it makes stale, a refactoring the fix cannot be made without and
  the fix — keeps each in a commit of its own. Each commit builds, and its
  message says what it does and why in terms that stand alone, whatever the
  merge method. A correction found in review is folded into the commit it
  corrects rather than added after it.
- Say what you verified, and how. "Built and installed on el9" is useful;
  "should work" is not. A change to prose verifies with a grep showing nothing
  else in the tree still states the old rule. You already ran it for the
  stale-documents element under *Descriptions*, so naming it costs a sentence.
  If you could not test something, say that too. It is not held against you,
  and it tells a reviewer where to look.
- **Name the distribution you actually tested on.** CI builds in AlmaLinux and
  Fedora containers, plus CentOS Stream canaries. That is not RHEL, not SUSE,
  and not a machine with SELinux in enforcing mode, so a report from any of
  those is worth more than another green matrix.
- If your change fixes something a suite could have caught, adding the
  assertion is worth more than the fix. [docs/testing.md](docs/testing.md) says
  which suite it belongs in. Show that it fails without the fix — run it
  against a build of the commit before, or with the fix reverted — and say
  which; an assertion never seen failing may be passing by doing nothing.
- Keep the description accurate as it evolves. A reviewer reading it after
  three force-pushes should not be reading the original plan.

### Titles

The title is the one line a reader gets in the pull request list and, after a
squash merge, in `git log --oneline`. After a merge commit that line is each
commit's own subject instead, which is why a commit message stands alone too.
Write the title so its line is enough.

- Start with the component that changes, then a colon: a name the tree already
  uses — `spec:`, `publish:`, `tests:`, `docs:`, `ci:`, `build:`, `README:`, or
  a package or file this tree names (`xymon-release:`, `xymon.repo:`,
  `logrotate:`, `selinux:`). A change that introduces the component names it
  too — the tree uses the name once the change lands. One plain name,
  unscoped. Not a topic, a branch name, or a status such as `DRAFT:` or
  `follow-up:` — GitHub has a draft flag.
- After the colon, a complete sentence with a verb, in lower case. `reload a
  running httpd after installing the Apache config` says what happens; `httpd
  reload support` does not.
- Say what the change makes true, not only what it removes. When one behaviour
  replaces another, name both: `default to fping instead of the setuid
  xymonping`. The verb names the behaviour, not the kind of change — which is
  why `fix` and `add` so rarely fit: the diff already shows the kind.
- Keep the reason in the title when it fits in a clause.
- Anything that belongs in the description stays out of the title: the plan,
  the review history. A single parenthesis at the end may carry a reference,
  and only what a later reader cannot reconstruct — where the change came
  from, what it supersedes. `Fixes #N` goes in the description, which is where
  GitHub acts on it.
- Keep the sentence — everything before the trailing reference — to 80
  characters or fewer, so it reads whole in the list and in `git log
  --oneline`. The reference may take the line past that: its length is set by
  what is cited, so capping the whole title would shorten the wrong half.

### Descriptions

A description carries what the diff does not. That is the measure, and it is
why the list below is not a form to fill in: each element answers something a
reviewer cannot read off the change itself, so one the diff already answers
needs no writing out. A corrected sentence in a document wants the defect and
no more; a scriptlet that reorders an upgrade wants all of it. A description
several times the length of its change is usually the form being filled in.

- Say what is wrong before what changes: the defect in a sentence, then the
  mechanism that fixes it. A reader who stops after two sentences should still
  know why the pull request exists. This one is never optional — a change
  with no stated defect is a change nobody can review.
- **Say which side of the boundary the change is on, and why** — whenever the
  change touches what a package installs, requires, starts, migrates or labels,
  or what upstream provides. It is the question most often answered wrong (see
  *Which repository*), and answering it in writing stops a fix landing here
  because here is convenient. If it is an interim override, name the upstream
  pull request that will delete it. A change to this repository's own prose
  has no side to be on, and saying so is noise.
- **Name the documents the change makes stale, or say that none does.** A rule
  lives in a document and is proved in a pull request: the pull request is read
  once, by a reviewer deciding, and the document is read by everyone
  afterwards. A change that rewrites a rule and explains itself only in the
  pull request leaves the document stating the old one, and nothing catches
  that. `tests/docs.sh` checks only `docs/upstream.md` and its tracking issue,
  `tests/compensations.sh` only upstream citations; no check reads other prose
  against behaviour. Grepping the tree for the behaviour you changed is the
  whole cost, and *none* is a complete answer.
- Carry what a reviewer cannot infer from the diff — a distribution floor, an
  ordering against an upstream pull request, a scriptlet deliberately left
  alone, something you could not test.
- Show the evidence, compactly, for what a reader would otherwise take on
  trust: a before-and-after `rpm -q` line, a package listing, a measurement. A
  table of three rows says what three paragraphs say. A diff a reviewer can
  read whole is its own evidence.
- Cite what can be checked. A claim about a particular place in the tree
  carries `file:line`. A sentence whose subject is a whole file needs none, and
  a line number on prose that is about to be edited is worse than none. A
  claim about another change carries its number, and upstream ones are written
  `xymon#411` so a reader knows which repository to open.
- A comment is not a second copy of the description. It answers a finding,
  records what a revision changed, or states a decision taken since. When the
  same fact sits in both, the description goes stale, because that is the copy
  nobody re-reads.
- Shortening a description follows the same rule as shortening anything else,
  and it comes last: see [Shortening](#shortening).

### The last pass

When a change has stopped moving (before a review is asked for, or before it
merges without one), read the prose it adds or changes once more. Read it again
whenever that prose changes, through a review's findings or the pass's own
edits. Only its own lines, and any existing line the change makes false: an
older problem found on the way is a note, or another pull request.

1. **True.** Each sentence against what it describes: each spec or workflow
   comment against the code under it, each test header and assertion message
   against what the test checks, the commit message and the description
   against the final diff, and any other sentence against the tree.
2. **Current.** Commit ids, suite counts and `file:line` citations against the
   pull request's final head; a citation of the old code names its revision. A
   commit message, read later in a plain clone, cites only commits already on
   `main`.
3. **In its place.** Each fact once, on the surface whose reader needs it — see
   [Where a change gets written down](#where-a-change-gets-written-down).
4. **Said.** What stays untested is in the description, and so is the
   distribution it was tested on — see [Pull requests](#pull-requests).
5. **Readable.** One idea per sentence, no aside inside an aside, and table
   cells short enough to scan. A sentence the reader has to take apart is
   split, not trimmed.
6. **Short.** Last, once a re-read turns up nothing new, and losslessly — see
   [Shortening](#shortening).

If the pass edits the spec, a script or a workflow, it ends like any edit: run
again the suites that cover what it touched, and say in one comment what it
changed. If it edits only the description or the commit message, the comment is
enough.

A review of that prose reports facts: a sentence that is false, misleading (a
reader would act or decide differently on it), or in conflict with another
rule. A preference is not a finding, and neither is step 5, which is the
author's own check, unless the sentence also misleads. When rounds keep
reopening one choice, it is a principle, not wording: the author decides it,
records it with the rejected alternative in the pull request, and later rounds
of that pull request take it as given.

## Versioning

README *Versioning* has the scheme and the reason for it, including why a
published NEVRA is never rewritten. What it means for you, in three
prohibitions:

- Do not edit `Version` or `Release` in `rpm/xymon.spec`. Both are computed at
  build time from the two git trees. `rpm/xymon-release.spec` is the
  exception: its `Version` is bumped by hand when its repo file or key changes
  ([docs/signing.md](docs/signing.md)).
- Do not write a `%changelog` entry. It stays empty because there is no
  hand-written version for it to describe.
- Do not republish a NEVRA. Two builds producing the same one is a versioning
  bug to fix, not something to paper over. `build/publish.sh:85` will not
  overwrite a published file. It logs that it left the first copy in place and
  carries on without failing, so the second build's package silently never
  reaches users.

## Style

Match the file you are editing. The spec is one long file written in one voice;
a block that reads differently from the ones around it costs a reviewer more
than it saves you.

One thing the spec does deliberately, which looks like noise until you need it:
**it is commented for *why*, not *what*.** `docs/spec-structure.md` is the map
of where things are, so a comment that restates the map goes stale in two
places at once. The other rule about spec comments, that a workaround names the
upstream pull request that will delete it, is in *Which repository* above: it
is a condition on the override, not a matter of style.

Shell in `build/` and `tests/` is POSIX-ish and runs under `set -eu`; the two
bash scripts in `build/` add `pipefail`. Shell also lives in `rpm/sources/`:
`xymonlaunch-run` and `clientupdate` are scripts the packages ship, so a change
there reaches users rather than CI. All of it is shellchecked by the `lint`
job, described in [docs/build-pipeline.md](docs/build-pipeline.md).

Test scripts run in Fedora and EL containers, so GNU tools are available. A
test that depends on one is pinning the container, not the packaging, and
should say so.
