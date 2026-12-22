#!/usr/bin/env bats
# Tests for the cross-window ergonomics helper: tmsg.
# Runs on an isolated socket so a developer's real sessions are never touched.

export COCKPIT_SOCKET="cockpit_ergo_$$"
SCRIPTS="${BATS_TEST_DIRNAME}/../scripts"

teardown() {
  tmux -L "$COCKPIT_SOCKET" kill-server 2>/dev/null || true
}

@test "tmsg delivers a line to another pane in one call" {
  tmux -L "$COCKPIT_SOCKET" new-session -d -s msgtest -x 200 -y 50
  pane="$(tmux -L "$COCKPIT_SOCKET" list-panes -t msgtest -F '#{pane_id}' | head -1)"
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "$SCRIPTS/tmsg.sh" "$pane" echo cockpit-tmsg-ok
  sleep 0.4
  run tmux -L "$COCKPIT_SOCKET" capture-pane -t "$pane" -p
  [[ "$output" == *cockpit-tmsg-ok* ]] || false
}

@test "tmsg errors out without a message" {
  run bash "$SCRIPTS/tmsg.sh" %0
  [ "$status" -eq 2 ]
  [[ "$output" == *usage* ]] || false
}

@test "tmsg works invoked through a symlink (PATH install)" {
  ln -s "$SCRIPTS/tmsg.sh" "$BATS_TEST_TMPDIR/tmsg"
  tmux -L "$COCKPIT_SOCKET" new-session -d -s linktest -x 200 -y 50
  pane="$(tmux -L "$COCKPIT_SOCKET" list-panes -t linktest -F '#{pane_id}' | head -1)"
  COCKPIT_SOCKET="$COCKPIT_SOCKET" "$BATS_TEST_TMPDIR/tmsg" "$pane" echo via-symlink-ok
  sleep 0.4
  run tmux -L "$COCKPIT_SOCKET" capture-pane -t "$pane" -p
  [[ "$output" == *via-symlink-ok* ]] || false
}
