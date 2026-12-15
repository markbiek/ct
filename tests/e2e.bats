#!/usr/bin/env bats
#
# End-to-end smoke test for bin/ct: new -> list -> switch -> finish against a
# real scratch repo. Everything ct touches outside the repo is redirected:
# rex and claude to stubs, and $HOME to a throwaway tree. Nothing here can
# reach a live Rex session or config file.

load helpers/fixtures

setup() {
  CT_TMP="$(mktemp -d)"

  # Keep every git call in this file away from the real global config: a
  # core.hooksPath there would run the user's hooks against fixture commits.
  export GIT_CONFIG_GLOBAL=/dev/null

  # Stubs ahead of everything on PATH.
  #
  # rex is a stub, not a scratch Rex server. If REX_SERVER names a server that
  # does not answer, rex falls back to the live local server without an error,
  # so an isolation mistake would create and kill the user's real sessions.
  # The stub keeps its sessions in a file, one `<id>\t<label>` row each, and
  # logs every call. CT_STUB_REX_REFUSE=1 makes `rex do` refuse, as the app
  # does with Remote Control off.
  CT_STUBS="$CT_TMP/stubs"
  CT_REX_STATE="$CT_TMP/rex-sessions"
  CT_REX_LOG="$CT_TMP/rex.log"
  : > "$CT_REX_STATE"
  mkdir -p "$CT_STUBS"
  cat > "$CT_STUBS/rex" <<EOF
#!/usr/bin/env bash
state="$CT_REX_STATE"
printf '%s\n' "\$*" >> "$CT_REX_LOG"
case "\$1" in
  ls)
    jq -R -s '{sessions: (split("\n") | map(select(length > 0) | split("\t")
      | {session_id: .[0], label: .[1]}))}' < "\$state"
    ;;
  api)
    label="\$(jq -r .label)"
    id="session:\$((\$(wc -l < "\$state") + 1))-\$RANDOM"
    printf '%s\t%s\n' "\$id" "\$label" >> "\$state"
    printf '{"session_id":"%s","initial_windows":[{"window_id":"window:1","block_ids":["%s-agent","%s-shell"],"revision":1}]}\n' "\$id" "\$id" "\$id"
    ;;
  kill)
    grep -Fv -- "\$2"\$'\t' "\$state" > "\$state.tmp" || true
    mv "\$state.tmp" "\$state"
    ;;
  do)
    if [[ "\${CT_STUB_REX_REFUSE:-0}" == 1 ]]; then
      echo "Error: Rex.app is not accepting actions." >&2
      exit 1
    fi
    ;;
esac
exit 0
EOF
  cat > "$CT_STUBS/claude" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$CT_TMP/claude.log"
exit 0
EOF
  chmod +x "$CT_STUBS/rex" "$CT_STUBS/claude"
  PATH="$CT_STUBS:$CT_REPO/bin:$PATH"
  export PATH

  # -b trunk is required on the bare repo: a bare repo's HEAD never migrates to
  # the first pushed branch, so without it the clone sets no
  # refs/remotes/origin/HEAD and ct_trunk_ref has nothing to derive from.
  git init -q -b trunk --bare "$CT_TMP/remote.git"
  git init -q -b trunk "$CT_TMP/seed"
  git -C "$CT_TMP/seed" config user.email t@example.com
  git -C "$CT_TMP/seed" config user.name Test
  echo hello > "$CT_TMP/seed/file.txt"
  git -C "$CT_TMP/seed" add -A
  git -C "$CT_TMP/seed" commit -q -m init
  git -C "$CT_TMP/seed" remote add origin "$CT_TMP/remote.git"
  git -C "$CT_TMP/seed" push -q origin trunk

  mkdir -p "$CT_TMP/roots"
  git clone -q "$CT_TMP/remote.git" "$CT_TMP/roots/myrepo"
  git -C "$CT_TMP/roots/myrepo" config user.email t@example.com
  git -C "$CT_TMP/roots/myrepo" config user.name Test
  CT_R="$CT_TMP/roots/myrepo"
  CT_WTROOT="$CT_TMP/roots/myrepo-wt"

  # CT_ROOTS is a bash array declared inside bin/ct, so it cannot be set from
  # the environment (the README says so). The only way to aim ct at a scratch
  # tree is its config file, which it reads from $HOME -- hence the throwaway
  # HOME. The two paths that have their own overrides get them as well, so a
  # missed default cannot fall through to the real MRU file or Claude history.
  export HOME="$CT_TMP/home"
  mkdir -p "$HOME/.config/ct"
  cat > "$HOME/.config/ct/config.sh" <<EOF
CT_ROOTS=("$CT_TMP/roots")
EOF
  export CT_STATE_DIR="$CT_TMP/state"
  export CT_CLAUDE_HOME="$CT_TMP/claude-home"
}

teardown() {
  rm -rf "$CT_TMP"
}

# Labels of the stub's live sessions, one per line.
ct_rex_labels() {
  cut -f2 "$CT_REX_STATE"
}

@test "new, list, switch, and finish drive one task through its whole life" {
  run ct new --repo "$CT_R" --name "First Task"
  [ "$status" -eq 0 ]
  [ -d "$CT_WTROOT/first-task" ]
  [[ "$output" == *"Created Rex session myrepo/first-task"* ]]

  run git -C "$CT_WTROOT/first-task" rev-parse --abbrev-ref HEAD
  [ "$output" = "first-task" ]

  [ "$(ct_rex_labels)" = "myrepo/first-task" ]

  # The agent is typed into the left pane's shell, then entered.
  grep -Fq -- "-agent claude" "$CT_REX_LOG"
  grep -Fq -- "-agent enter" "$CT_REX_LOG"

  run ct list
  [ "$status" -eq 0 ]
  [[ "$output" == *"first-task"* ]]
  [[ "$output" == *"worktree/rex"* ]]

  run ct switch first-task
  [ "$status" -eq 0 ]
  [[ "$output" == *"Reusing Rex session myrepo/first-task"* ]]
  [ "$(ct_rex_labels | wc -l | tr -d ' ')" = "1" ]

  run ct finish first-task
  [ "$status" -eq 0 ]
  [ ! -d "$CT_WTROOT/first-task" ]
  [ -z "$(ct_rex_labels)" ]

  # The one promise a user cannot recover from if broken.
  run git -C "$CT_R" show-ref --verify --quiet refs/heads/first-task
  [ "$status" -eq 0 ]
}

@test "a session for the same slug in another repo is not reused" {
  printf 'session:other\tother/fix-login\n' > "$CT_REX_STATE"

  run ct new --repo "$CT_R" --name "fix login"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Created Rex session myrepo/fix-login"* ]]

  run ct finish fix-login
  [ "$status" -eq 0 ]
  [ "$(ct_rex_labels)" = "other/fix-login" ]
}

@test "finish removes nothing when two sessions share the task's label" {
  ct new --repo "$CT_R" --name "dup" > /dev/null
  printf 'session:extra\tmyrepo/dup\n' >> "$CT_REX_STATE"

  run ct finish dup
  [ "$status" -ne 0 ]
  [[ "$output" == *"2 Rex sessions are labelled 'myrepo/dup'"* ]]
  [ -d "$CT_WTROOT/dup" ]
  [ "$(ct_rex_labels | wc -l | tr -d ' ')" = "2" ]
}

@test "new still succeeds when the Rex app refuses to show the session" {
  CT_STUB_REX_REFUSE=1 run ct new --repo "$CT_R" --name "no remote"
  [ "$status" -eq 0 ]
  [[ "$output" == *"could not show Rex session myrepo/no-remote"* ]]
  [ "$(ct_rex_labels)" = "myrepo/no-remote" ]
}

@test "new --no-focus does not ask the app to show the session" {
  run ct new --repo "$CT_R" --name "quiet" --no-focus
  [ "$status" -eq 0 ]
  ! grep -q '^do ' "$CT_REX_LOG"
}

@test "a new task branch has no upstream, so the first push cannot land on trunk" {
  ct new --repo "$CT_R" --name "push test" > /dev/null

  run git -C "$CT_WTROOT/push-test" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}'
  [ "$status" -ne 0 ]
}
