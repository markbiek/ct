# ct

Pairs a git worktree and a [Rex](https://www.superlogical.com/rex) session
under one slug, so you can run several coding-agent sessions side by side
without losing track of which is which.

Built for Rex and Claude Code.

## Requirements

- bash 4+ (macOS ships 3.2: `brew install bash`)
- git, jq, fzf
- Rex, with its `rex` command on PATH
- tmux, only for `tms`
- bats, to run the tests

## Install

Clone it anywhere — substitute this repository's own clone URL for `REPO_URL`:

    git clone REPO_URL ~/dev/ct
    ~/dev/ct/install.sh

Symlinks `ct`, `ct-linear`, `tms`, and `hms` into `~/.local/bin`, symlinks the shipped
tmux profiles into `~/.config/tmux-start/profiles`, and seeds
`~/.config/tmux-start/config.sh` from the example if you do not already have
one. Your config is never overwritten.

## Usage

    ct new    [--repo <path>] [--name <text>] [--no-focus]
    ct switch [<slug>]
    ct finish [<slug>] [--force]
    ct list   [--json]

`ct new` with no flags prompts for a repo (fzf, most-recently-used first) and a
name (your assigned Linear issues, if configured, or free text).

## Alfred (optional)

`install.sh` also installs an Alfred 5 workflow when Alfred is present.

    ct    switch to a task; cmd-enter finishes it
    ctn   create a task: pick a repo, type `>`, then type a name
    ctl   start from an assigned Linear issue

The name you type is normalized to a slug as you type it, and the row shows
the slug you will get. `ctl` does not create anything; it fills in `ctn`.

The workflow calls `ct-alfred`, which is installed alongside `ct`. Alfred runs
scripts with a bare PATH and with bash 3.2, so `ct-alfred` extends PATH and
re-execs itself under a newer bash before it does anything else.

## Conventions

A task name slugifies to `[a-z0-9-]`. That slug names everything:

| Artifact | Location |
| --- | --- |
| Worktree | `<repo-parent>/<repo>-wt/<slug>` |
| Branch | `<slug>` |
| Rex session | `<repo>/<slug>` |

The Rex session label includes the repo name. Rex lets several sessions
share a label, and a Rex session has no working directory, so the repo name is
what keeps `myrepo/fix-login` apart from `other/fix-login`. If two sessions do
share a task's label, `ct` refuses to pick one and lists their IDs.

A new session has one window: the agent on the left and a shell on the right,
both in the worktree. `ct` types the agent command into the left pane's shell,
so you can start the agent again there after it exits.

New branches are cut from `origin/HEAD`. An existing branch of the same name is
reused, fetched from origin first if it is remote-only. `ct finish` never
deletes a branch.

## State

There is no database. Tasks are derived on every invocation from
`git worktree list` and `rex ls --json`. The only
persisted file is `~/.local/state/ct/recent`, which orders the repo picker;
deleting it degrades nothing.

## Configuration

Search roots, in `~/.config/ct/config.sh`:

    CT_ROOTS=("$HOME/dev" "$HOME/work")

`CT_ROOTS` is a bash array, so it cannot be overridden from the environment —
`CT_ROOTS=... ct list` will not work. Edit the config file.

Discovery finds a repository whose `.git` sits one or two levels below a root —
so with `$HOME/dev` as a root, both `~/dev/myrepo` and `~/dev/org/myrepo` are
found, but `~/dev/a/b/myrepo` is not. Add a deeper root if you need it.
Worktrees are skipped automatically, because a worktree's `.git` is a file
rather than a directory.

Per-directory tmux layouts, in `~/.config/tmux-start/config.sh` — map a
directory prefix to a profile and an optional project script:

    declare -A DIR_MAPPINGS=(
      ["$HOME/dev/myproject"]="dev:myproject"
    )

Project scripts live in `~/.config/tmux-start/projects/`; see `example.sh` for
the contract. They run for main checkouts only, never for task worktrees.

## Showing the session

`ct new` and `ct switch` ask the Rex app to show the task's session. The app
accepts this only with Remote Control on (Settings, General). With it off, `ct`
prints a warning and the session is still there in the app's session list.
`ct new --no-focus` does not ask.

## Linear (optional)

`ct-linear` resolves an API key from `$LINEAR_API_KEY`, then `$CT_LINEAR_KEY_CMD`
(any command printing the key — `pass`, `op read`, and so on), then macOS
Keychain:

    security add-generic-password -s linear-api -a "$USER" -w

With no key configured, the name prompt is plain free text.

## Tests

    bats tests/

Unit tests cover the pure functions in `bin/ct-lib.sh`. The end-to-end tests
use a stub `rex` that keeps its sessions in a file, so they never touch your
live Rex sessions. The `tms` tests run against an isolated tmux server via
`TMUX_TMPDIR`.

## Rolling back

The `pre-rex` tag is the last version that used tmux and cmux. Its
[release notes](../../releases/tag/pre-rex) list the
steps to return to it.

## License

MIT
