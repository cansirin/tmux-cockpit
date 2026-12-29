#!/usr/bin/env bats
# Integration tests. Everything runs on an isolated tmux socket (COCKPIT_SOCKET)
# so a developer's real sessions are never touched.

export COCKPIT_SOCKET="cockpit_test_$$"
SCRIPTS="${BATS_TEST_DIRNAME}/../scripts"

setup() {
  # -f /dev/null → start the server with NO user config, so base-index is the
  # default 0 (matches a fresh install / CI). This guards against assuming the
  # developer's own base-index 1.
  tmux -L "$COCKPIT_SOCKET" -f /dev/null new-session -d -s base -x 200 -y 50
}

teardown() {
  tmux -L "$COCKPIT_SOCKET" kill-server 2>/dev/null || true
}

@test "the sessions segment renders every session, styled" {
  tmux -L "$COCKPIT_SOCKET" new-session -d -s alpha
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions}'
  [ "$status" -eq 0 ]
  [[ "$output" == *base* ]] || false
  [[ "$output" == *alpha* ]] || false
  [[ "$output" == *"#["* ]] || false   # rendered with tmux style tags (the [S] accent)
}

@test "the sessions segment honors @cockpit-color-sessions" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-color-sessions colour99
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions}'
  [[ "$output" == *"fg=colour99"* ]] || false   # the configured accent, not the default
}

@test "each session name is its own click target, the [S] chip opens the picker" {
  tmux -L "$COCKPIT_SOCKET" new-session -d -s alpha
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions}'
  [ "$(grep -o 'range=session|\$[0-9]*' <<<"$output" | sort -u | wc -l)" -eq 2 ]   # one per session
  [[ "$output" == "#[range=left]"*" S "* ]] || false   # the chip routes to StatusLeft
}

@test "the -list sessions segment opens a list and never crashes tmux without a client" {
  tmux -L "$COCKPIT_SOCKET" new-session -d -s alpha
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions-list}'
  [ "$status" -eq 0 ]
  [[ "$output" == *"list=left-marker"*"#[nolist]" ]] || false
  [[ "$output" == *base* && "$output" == *alpha* ]] || false
  run tmux -L "$COCKPIT_SOCKET" has-session -t base   # the server survived the expansion
  [ "$status" -eq 0 ]
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions}'
  [[ "$output" != *"list="* ]] || false   # the plain segment never opens a list
}

@test "the -list sessions segment focuses the client's own session" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv @cockpit-segment-sessions-list
  [[ "$output" == *'#{?#{==:#{session_name},#{client_session}},'*"list=focus"* ]] || false
}

@test "default layout builds a 4-pane cockpit" {
  tmux -L "$COCKPIT_SOCKET" new-session -d -s cockpit -c "$HOME"
  bash "$SCRIPTS/layout-default.sh" cockpit "$HOME" ""
  run tmux -L "$COCKPIT_SOCKET" list-panes -t cockpit
  [ "${#lines[@]}" -eq 4 ]
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t cockpit '#{pane-border-status}:#{pane-border-format}'
  [ "$output" = 'top: #{pane_index} #{pane_title} ' ]
}

@test "default layout inherits global pane labels across reloads when opted in" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-inherit-pane-labels on
  tmux -L "$COCKPIT_SOCKET" set -g pane-border-status bottom
  tmux -L "$COCKPIT_SOCKET" set -g pane-border-format '#{?pane_active,>, } #{pane_title}'
  bash "$SCRIPTS/../cockpit.tmux"
  bash "$SCRIPTS/layout-default.sh" base "$HOME" ""
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{pane-border-status}:#{pane-border-format}'
  [ "$output" = 'bottom:#{?pane_active,>, } #{pane_title}' ]

  tmux -L "$COCKPIT_SOCKET" set -g pane-border-status off
  tmux -L "$COCKPIT_SOCKET" set -g pane-border-format '#{pane_id}'
  bash "$SCRIPTS/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{pane-border-status}:#{pane-border-format}'
  [ "$output" = 'off:#{pane_id}' ]
}

@test "layout runs the main-pane command when one is given" {
  tmux -L "$COCKPIT_SOCKET" new-session -d -s withcmd -c "$HOME"
  bash "$SCRIPTS/layout-default.sh" withcmd "$HOME" "echo hello-cockpit"
  sleep 0.5
  # capture the main pane by id (index-agnostic)
  main="$(tmux -L "$COCKPIT_SOCKET" list-panes -t withcmd -F '#{pane_id}' | head -1)"
  run tmux -L "$COCKPIT_SOCKET" capture-pane -t "$main" -p
  [[ "$output" == *hello-cockpit* ]] || false
}

@test "menu has the full default entries and honors @cockpit-menu-extra" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-menu-extra '"hello extra" H "display hi"'
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" list-keys -T prefix
  [[ "$output" == *'"equal columns" c "select-layout even-horizontal"'* ]] || false
  [[ "$output" == *"rename window"* ]] || false   # a restored default entry
  [[ "$output" == *"reload config"* ]] || false   # another restored default entry
  [[ "$output" == *"JUMP to project"* ]] || false # the built-in project picker entry
  [[ "$output" == *"edit reminders"* ]] || false  # the reminders editor entry
  [[ "$output" == *"add reminder"* ]] || false    # the quick-capture entry
  [[ "$output" == *"hello extra"* ]] || false     # the user-supplied extra entry
}

@test "status-left wires in the [G] git context" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-left
  [[ "$output" == *"#{E:@cockpit-segment-git}"* ]] || false
  run tmux -L "$COCKPIT_SOCKET" show-option -gv @cockpit-segment-git
  [[ "$output" == *"git-context.sh"* ]] || false
}

@test "sessionizer creates a session from a path argument" {
  proj="$BATS_TEST_TMPDIR/myproj"
  mkdir -p "$proj"
  # TMUX set (to a dummy) forces the non-blocking switch-client branch, not attach
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$proj" 2>/dev/null || true
  run tmux -L "$COCKPIT_SOCKET" has-session -t myproj
  [ "$status" -eq 0 ]
}

@test "sessionizer re-focuses the same repo path instead of duplicating it" {
  proj="$BATS_TEST_TMPDIR/reuse/app"
  mkdir -p "$proj"
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$proj" 2>/dev/null || true
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$proj" 2>/dev/null || true
  names="$(tmux -L "$COCKPIT_SOCKET" list-sessions -F '#{session_name}')"
  [ "$(printf '%s\n' "$names" | grep -c '^app$')" -eq 1 ]
  # the repo path is recorded so a same-basename repo elsewhere can tell them apart
  run tmux -L "$COCKPIT_SOCKET" show-option -t app -qv @cockpit-path
  [ "$output" = "$proj" ]
}

@test "two same-basename repos in different paths get distinct sessions" {
  a="$BATS_TEST_TMPDIR/one/app"
  b="$BATS_TEST_TMPDIR/two/app"
  mkdir -p "$a" "$b"
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$a" 2>/dev/null || true
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$b" 2>/dev/null || true
  names="$(tmux -L "$COCKPIT_SOCKET" list-sessions -F '#{session_name}')"
  # first keeps the pretty base; second is disambiguated with a -<hash> tag
  [ "$(printf '%s\n' "$names" | grep -c '^app$')" -eq 1 ]
  [ "$(printf '%s\n' "$names" | grep -cE '^app-[0-9a-f]{6}$')" -eq 1 ]
}

@test "a prefix sibling (foo-sandbox) does not steal the plain foo session name" {
  # regression: tmux prefix-matches a bare target, so has-session for "foo" used
  # to answer true when only "foo-sandbox" existed — wrongly disambiguating "foo".
  # The resolver anchors with "=foo", so a plain foo still gets its plain name.
  proj="$BATS_TEST_TMPDIR/plain/foo"
  mkdir -p "$proj"
  tmux -L "$COCKPIT_SOCKET" new-session -ds foo-sandbox
  tmux -L "$COCKPIT_SOCKET" set -t foo-sandbox @cockpit-path "/somewhere/else/foo"
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$proj" 2>/dev/null || true
  run tmux -L "$COCKPIT_SOCKET" has-session -t "=foo"
  [ "$status" -eq 0 ]   # a session named exactly "foo" was created, not "foo-<hash>"
}

@test "a legacy unstamped session is claimed on touch, not left a hijack magnet" {
  # a session made before this fix (or by hand) has no @cockpit-path; opening its
  # repo must stamp it, so a later same-basename repo disambiguates instead of
  # silently reusing it.
  proj="$BATS_TEST_TMPDIR/legacy/bar"
  mkdir -p "$proj"
  tmux -L "$COCKPIT_SOCKET" new-session -ds bar   # no @cockpit-path set
  TMUX="fake" bash "$SCRIPTS/sessionizer.sh" "$proj" 2>/dev/null || true
  run tmux -L "$COCKPIT_SOCKET" show-option -t bar -qv @cockpit-path
  [ "$output" = "$proj" ]
}

@test "picker unions the depth-1 scan, @cockpit-extra, and zoxide's frecency list" {
  # The picker is normally interactive, so stub fzf (echo the candidate list to a
  # file, pick nothing) and zoxide (a fixed frecency list) onto PATH.
  root="$BATS_TEST_TMPDIR/roots"; mkdir -p "$root/inroot"
  loose="$BATS_TEST_TMPDIR/elsewhere/loose"; mkdir -p "$loose"
  visited="$BATS_TEST_TMPDIR/desktop/visited by hand"; mkdir -p "$visited"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s" "/gone/stale"\n' "$visited" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-extra "$loose"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$root/inroot"* ]] || false   # 1. a child of a configured root
  [[ "$output" == *"$loose"* ]] || false         # 2. a literal @cockpit-extra dir
  [[ "$output" == *"$visited"* ]] || false       # 3. a zoxide-visited dir, in no root
  [[ "$output" != *"/gone/stale"* ]] || false    # zoxide's stale entries are filtered out
}

@test "@cockpit-zoxide off drops the frecency source, keeping the configured roots" {
  root="$BATS_TEST_TMPDIR/roots"; mkdir -p "$root/inroot"
  visited="$BATS_TEST_TMPDIR/desktop/visited"; mkdir -p "$visited"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$visited" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-zoxide off
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$root/inroot"* ]] || false
  [[ "$output" != *"$visited"* ]] || false
}

@test "a non-numeric @cockpit-zoxide-limit falls back, never leaking head's error into the picker" {
  root="$BATS_TEST_TMPDIR/roots"; mkdir -p "$root/inroot"
  visited="$BATS_TEST_TMPDIR/desktop/visited"; mkdir -p "$visited"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$visited" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-zoxide-limit 'not-a-number'
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$visited"* ]] || false     # zoxide source survives the bad value
  [[ "$output" != *"illegal"* ]] || false      # and head's usage error never lands in the list
  [[ "$output" != *"usage"* ]] || false
}

@test "picker offers the project, not the folder it sits in nor its subfolders" {
  # end-to-end shape of the sofia case: the container and the subfolders are all
  # in zoxide, and only the project itself should reach the picker.
  root="$BATS_TEST_TMPDIR/roots"; mkdir -p "$root/inroot"
  proj="$BATS_TEST_TMPDIR/desk/sofia - master"
  mkdir -p "$proj/machine-learning/assignments" "$proj/security"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  # zoxide's own order: the project outranks the container it lives in
  printf '#!/bin/sh\nprintf "%%s\\n" "%s" "%s" "%s" "%s"\n' \
    "$proj" "$proj/machine-learning/assignments" "$proj/security" \
    "$BATS_TEST_TMPDIR/desk" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$proj"* ]] || false                      # the project is offered
  [[ "$output" != *"$proj/machine-learning"* ]] || false     # its subfolders are not
  [[ "$output" != *"$proj/security"* ]] || false
  [[ "$output" == *"$root/inroot"* ]] || false               # configured roots unaffected
  # the project outranks the container it sits in, so it comes first — the
  # container is kept but ranked below, which is fzf's problem and not ours
  first_zoxide="$(printf '%s\n' "$output" | grep "^$BATS_TEST_TMPDIR/desk" | head -1)"
  [ "$first_zoxide" = "$proj" ]
}

@test "picker drops hidden dirs and anything at or above \$HOME" {
  # HOME is redirected into the test tmpdir: cockpit_zoxide_keep is defined
  # relative to $HOME, and nothing here may touch the developer's real home.
  export HOME="$BATS_TEST_TMPDIR/home"
  root="$BATS_TEST_TMPDIR/roots"; mkdir -p "$root/inroot"
  mkdir -p "$HOME/.cockpit-test-hidden"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s" "%s" "/"\n' \
    "$HOME/.cockpit-test-hidden" "$HOME" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" != *".cockpit-test-hidden"* ]] || false
  [ "$(printf '%s\n' "$output" | grep -cx "$HOME")" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -cx "/")" -eq 0 ]
  [[ "$output" == *"$root/inroot"* ]] || false
}

@test "picker sorts the configured block instead of leaving it in dirent order" {
  # `find` returns raw filesystem order; the section you curated must not arrive
  # as an arbitrary shuffle. The zoxide block below it stays in frecency order.
  root="$BATS_TEST_TMPDIR/sortroot"
  mkdir -p "$root"/zebra "$root"/apple "$root"/mango "$root"/banana

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nexit 0\n' > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  names="$(printf '%s\n' "$output" | sed 's|.*/||')"
  [ "$names" = "$(printf 'apple\nbanana\nmango\nzebra')" ]
}

@test "the zoxide cap applies to filtered entries, not raw history" {
  # a history whose head is all hidden dirs must not spend the whole budget
  # before reaching a real project
  root="$BATS_TEST_TMPDIR/caproot"; mkdir -p "$root/inroot"
  real="$BATS_TEST_TMPDIR/caphome/realproject"
  export HOME="$BATS_TEST_TMPDIR/caphome"
  mkdir -p "$real" "$HOME/.junk1" "$HOME/.junk2" "$HOME/.junk3"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s" "%s" "%s" "%s"\n' \
    "$HOME/.junk1" "$HOME/.junk2" "$HOME/.junk3" "$real" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-zoxide-limit 1
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$real"* ]] || false   # the only survivor of the filter, so it fits in 1
}

@test "an ancestor of a configured root is never offered — it is furniture" {
  # ~/Documents holding only ~/Documents/development is the shape: naming the
  # child as a root declares your work lives strictly below, so a row for the
  # folder it sits in is a row you would never pick
  parent="$BATS_TEST_TMPDIR/parent"
  root="$parent/devroot"; mkdir -p "$root/realproj"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s" "%s"\n' "$parent" "$root/realproj" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [ "$(printf '%s\n' "$output" | grep -cx "$parent")" -eq 0 ]
  [[ "$output" == *"$root/realproj"* ]] || false
}

@test "a root reached by a second name (symlink) is still not offered" {
  # the case-insensitive-filesystem shape, made portable: one directory, two
  # names. String comparison sees two paths; the filesystem sees one inode.
  root="$BATS_TEST_TMPDIR/realroot"; mkdir -p "$root/proj"
  ln -s "$root" "$BATS_TEST_TMPDIR/aliasroot"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$BATS_TEST_TMPDIR/aliasroot" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [ "$(printf '%s\n' "$output" | grep -cx "$BATS_TEST_TMPDIR/aliasroot")" -eq 0 ]
  [[ "$output" == *"$root/proj"* ]] || false
}

@test "a configured root is never offered as a project, however often it is visited" {
  # you named it as the place projects live IN, so it is a container by your own
  # declaration — its children are the projects, it is not one
  root="$BATS_TEST_TMPDIR/devroot"; mkdir -p "$root/realproj"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s" "%s"\n' "$root" "$root/realproj" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [ "$(printf '%s\n' "$output" | grep -cx "$root")" -eq 0 ]
  [[ "$output" == *"$root/realproj"* ]] || false
}

@test "the root scan skips dot-dirs — .claude under a root is not a project" {
  root="$BATS_TEST_TMPDIR/dotroot"
  mkdir -p "$root/realproj" "$root/.claude" "$root/.github"

  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nexit 0\n' > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"

  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$root"
  PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$root/realproj"* ]] || false
  [[ "$output" != *".claude"* ]] || false
  [[ "$output" != *".github"* ]] || false
}

# ── no server yet: the picker run from a plain shell ──────────────────────────

# A home whose tmux config names a glob root, the layout the default roots miss:
# ~/code is a default root, so only its child github.com would be scanned.
no_server_home() {
  tmux -L "$COCKPIT_SOCKET" kill-server
  home="$BATS_TEST_TMPDIR/home"
  repo="$home/code/github.com/owner/repo"; mkdir -p "$repo"
  loose="$home/elsewhere/loose"; mkdir -p "$loose"
  visited="$home/visited"; mkdir -p "$visited"
  cat > "$home/.tmux.conf" <<CONF
set -g @cockpit-paths "\$HOME/code/github.com/*"
set -g @cockpit-extra "$loose"
set -g @cockpit-zoxide off
CONF
  stub="$BATS_TEST_TMPDIR/stub"; mkdir -p "$stub"
  printf '#!/bin/sh\ncat > "%s/candidates"\n' "$BATS_TEST_TMPDIR" > "$stub/fzf"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$visited" > "$stub/zoxide"
  chmod +x "$stub/fzf" "$stub/zoxide"
  # sockets of our own, so what the picker leaves behind can be counted
  sockets="$(mktemp -d /tmp/cockpit.XXXXXX)"
}

run_picker_without_server() {
  env -u TMUX -u XDG_CONFIG_HOME HOME="$home" TMUX_TMPDIR="$sockets" PATH="$stub:$PATH" \
    bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true
}

@test "with no server running, the picker still honors the options in tmux.conf" {
  no_server_home
  run_picker_without_server
  rm -rf "$sockets"

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$repo"* ]] || false      # @cockpit-paths
  [[ "$output" == *"$loose"* ]] || false     # @cockpit-extra
  [[ "$output" != *"$visited"* ]] || false   # @cockpit-zoxide off
}

@test "with no server running, a cancelled picker leaves no server or socket behind" {
  no_server_home
  run_picker_without_server
  left="$(find "$sockets" -type s)"
  rm -rf "$sockets"

  [ -s "$BATS_TEST_TMPDIR/candidates" ]   # the picker did run
  [ -z "$left" ]
}

@test "a running server's options win over tmux.conf" {
  no_server_home
  rm -rf "$sockets"
  live="$BATS_TEST_TMPDIR/live"; mkdir -p "$live/project"
  tmux -L "$COCKPIT_SOCKET" -f /dev/null new-session -d -s base
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-paths "$live"
  HOME="$home" PATH="$stub:$PATH" TMUX="fake" bash "$SCRIPTS/sessionizer.sh" 2>/dev/null || true

  run cat "$BATS_TEST_TMPDIR/candidates"
  [[ "$output" == *"$live/project"* ]] || false
  [[ "$output" != *"$repo"* ]] || false
}
