#!/usr/bin/env bats

load helpers/fixtures

setup() { ct_load_lib; }

@test "parse_worktrees emits path and branch" {
  run bash -c "source '$CT_REPO/bin/ct-lib.sh'; ct_parse_worktrees <<'EOF'
worktree /home/u/dev/myrepo
HEAD 5db1ba08573
branch refs/heads/main

worktree /home/u/dev/myrepo-wt/task-a
HEAD 53ab671bf32
branch refs/heads/task-a

EOF"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -1)" = "$(printf '/home/u/dev/myrepo\tmain')" ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = "2" ]
}

@test "parse_worktrees marks detached heads" {
  run bash -c "source '$CT_REPO/bin/ct-lib.sh'; ct_parse_worktrees <<'EOF'
worktree /tmp/thing
HEAD abc123
detached

EOF"
  [ "$output" = "$(printf '/tmp/thing\t(detached)')" ]
}

@test "parse_worktrees keeps a final record with no trailing newline" {
  run bash -c "printf 'worktree /x\nHEAD abc\nbranch refs/heads/main' | { source '$CT_REPO/bin/ct-lib.sh'; ct_parse_worktrees; }"
  [ "$output" = "$(printf '/x\tmain')" ]
}

@test "parse_rex emits session ID and label" {
  run bash -c "source '$CT_REPO/bin/ct-lib.sh'; ct_parse_rex <<'EOF'
{\"sessions\":[{\"session_id\":\"session:1\",\"label\":\"myrepo/task-a\"},{\"session_id\":\"session:2\",\"label\":\"notes\"}]}
EOF"
  [ "$(printf '%s\n' "$output" | head -1)" = "$(printf 'session:1\tmyrepo/task-a')" ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = "2" ]
}

@test "session_label puts the repo name in front of the slug" {
  run bash -c "source '$CT_REPO/bin/ct-lib.sh'; ct_session_label /home/u/dev/myrepo/ task-a"
  [ "$output" = "myrepo/task-a" ]
}

@test "session_create_json starts both panes in the worktree" {
  run bash -c "source '$CT_REPO/bin/ct-lib.sh'; ct_session_create_json myrepo/task-a /w/task-a \
    | jq -r '.label, (.initial_windows[0].layout.split | .before.block.label, .before.block.options.cwd, .after.block.options.cwd)'"
  [ "$output" = "$(printf 'myrepo/task-a\nagent\n/w/task-a\n/w/task-a')" ]
}
