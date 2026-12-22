#!/usr/bin/env bats
# Theme-aware default colour tests. The DEFAULTS must stay NAMED ansi slots, which
# the terminal resolves from its active theme, so cockpit's accents follow a
# light/dark flip. A fixed colour<N> default cannot — on a light theme the pastel
# 256-palette accents cockpit used to ship became unreadable as foreground text.
# These lock the defaults in place so nobody silently re-pins a fixed value.
# Isolated tmux socket (COCKPIT_SOCKET) + -f /dev/null → no user config, so the
# scripts really do fall through to their built-in defaults.

export COCKPIT_SOCKET="cockpit_colors_test_$$"
SCRIPTS="${BATS_TEST_DIRNAME}/../scripts"

setup() {
  tmux -L "$COCKPIT_SOCKET" -f /dev/null new-session -d -s base -x 200 -y 50
}

teardown() {
  tmux -L "$COCKPIT_SOCKET" kill-server 2>/dev/null || true
}

# a committed repo on branch <name> at <dir>
_mkrepo() {
  git -C "$1" init -q -b "$2"
  git -C "$1" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
}

@test "the sessions segment defaults to the named 'blue' slot, not a fixed colour<N>" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions}'
  [ "$status" -eq 0 ]
  [[ "$output" == *"fg=blue"* ]] || false
  [[ ! "$output" =~ colour[0-9] ]] || false
}

@test "git-context defaults to the named 'magenta' slot, not a fixed colour<N>" {
  r="$BATS_TEST_TMPDIR/repo"; mkdir -p "$r"
  _mkrepo "$r" trunk
  run bash "$SCRIPTS/git-context.sh" "$r"
  [ "$status" -eq 0 ]
  [[ "$output" == *"fg=magenta"* ]] || false
  [[ ! "$output" =~ colour[0-9] ]] || false
}

@test "topbar defaults to the named 'green' slot, not a fixed colour<N>" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-reminders "ship the PR"
  run bash "$SCRIPTS/topbar.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"fg=green"* ]] || false
  [[ ! "$output" =~ colour[0-9] ]] || false
}

@test "the [S] and [R] tag chips use reverse video, with no fixed ink colour" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv @cockpit-segment-sessions
  [[ "$output" == *"fg=blue,reverse,bold"* ]] || false
  [[ ! "$output" =~ colour[0-9] ]] || false

  run tmux -L "$COCKPIT_SOCKET" show-option -gv @cockpit-segment-reminders
  [[ "$output" == *"fg=green,reverse,bold"* ]] || false
  [[ ! "$output" =~ colour[0-9] ]] || false
}

@test "the git chip uses reverse video, with no fixed ink colour" {
  r="$BATS_TEST_TMPDIR/chip"; mkdir -p "$r"
  _mkrepo "$r" trunk
  run bash "$SCRIPTS/git-context.sh" "$r"
  [[ "$output" == *"fg=magenta,reverse,bold"* ]] || false
}

@test "the prompt bar inherits the terminal's own fg/bg, not tmux's yellow default" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv message-style
  [[ "$output" == *"bg=default"* ]] || false
  [[ "$output" == *"fg=default"* ]] || false
  [[ "$output" == *"reverse"* ]] || false
  [[ ! "$output" =~ yellow ]] || false

  run tmux -L "$COCKPIT_SOCKET" show-option -gv message-command-style
  [[ "$output" == *"bg=default"* ]] || false
  [[ "$output" == *"fg=default"* ]] || false
  [[ ! "$output" =~ yellow ]] || false
}

@test "copy-mode and the menu keep their hue but drop the pinned black ink" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  for opt in mode-style copy-mode-match-style copy-mode-current-match-style \
             copy-mode-mark-style menu-selected-style; do
    run tmux -L "$COCKPIT_SOCKET" show-option -gv "$opt"
    [[ "$output" == *"reverse"* ]] || false
    [[ ! "$output" =~ fg=black ]] || false
    [[ ! "$output" =~ colour[0-9] ]] || false
  done
}

@test "the menu selection follows the [S] accent, pin included" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-color-sessions colour111
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv menu-selected-style
  [[ "$output" == *"fg=colour111"* ]] || false
}

# These are NATIVE tmux options, so the restyle must be a repair of tmux's own
# default and never a land-grab over a value the user chose.
@test "a style the user set themselves is left untouched" {
  tmux -L "$COCKPIT_SOCKET" set -g message-style "bg=colour53,fg=colour231"
  tmux -L "$COCKPIT_SOCKET" set -g mode-style "bg=colour24,fg=white"
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"

  run tmux -L "$COCKPIT_SOCKET" show-option -gv message-style
  [ "$output" = "bg=colour53,fg=colour231" ]
  run tmux -L "$COCKPIT_SOCKET" show-option -gv mode-style
  [ "$output" = "bg=colour24,fg=white" ]
}

@test "@cockpit-fix-tmux-defaults off leaves every tmux default in place" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-fix-tmux-defaults off
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  # compared against what THIS tmux ships (read from a config-less server), so the
  # check survives tmux renaming its colours, as 3.8 did (yellow → themeyellow)
  for opt in message-style message-command-style mode-style menu-selected-style \
             copy-mode-match-style copy-mode-current-match-style copy-mode-mark-style \
             status-style tree-mode-border-style tree-mode-preview-style; do
    shipped="$(tmux -L "${COCKPIT_SOCKET}_fresh" -f /dev/null start-server \; show-option -gqv "$opt" \; kill-server 2>/dev/null)"
    run tmux -L "$COCKPIT_SOCKET" show-option -gqv "$opt"
    [ "$output" = "$shipped" ]
  done
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-justify
  [ "$output" = left ]
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-right
  [[ "$output" == *"pane_title"* ]] || false     # still tmux's title-and-clock
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-right-length
  [ "$output" = 40 ]
}

# The chips are drawn ON the status bar, so they can only resolve to the terminal's
# theme if the bar underneath them is the terminal's own colours, not tmux's green.
@test "the status bar cockpit draws on is the terminal's own, and the list is centred" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-style
  [ "$output" = "bg=default,fg=default" ]
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-justify
  [ "$output" = centre ]
  run tmux -L "$COCKPIT_SOCKET" show-option -gv window-status-current-style
  [[ "$output" == *"fg=blue,reverse,bold"* ]] || false
}

# `white` is ansi slot 7, which a light theme may resolve to a mid GREY (GitHub
# Light: #6e7781) — so bg=red,fg=white renders as grey-on-red mud. The chip has to
# take its ink from the terminal via reverse, like every other chip in the plugin.
@test "the PREFIX chip takes its ink from the terminal, not a hardcoded white" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-right
  [[ "$output" == *"PREFIX"* ]] || false
  [[ "$output" == *"fg=red"* ]] || false
  [[ "$output" == *"reverse"* ]] || false
  [[ ! "$output" =~ fg=white ]] || false
  [[ ! "$output" =~ bg=red ]] || false
  [[ "$output" == *"Space = menu"* ]] || false   # the menu stays advertised
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-right-length
  [ "$output" = 80 ]
}

# The chip lives inside a #{?client_prefix,…} conditional, so its commas must be
# escaped or tmux reads them as the conditional's own argument separator and the
# style leaks into the bar as literal text.
@test "the status-right hint renders, and follows a rebound prefix" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display -p '#{T:status-right}'
  [[ "$output" == *"C-b Space = menu"* ]] || false
  [[ ! "$output" =~ PREFIX ]] || false           # only while the prefix is actually held

  tmux -L "$COCKPIT_SOCKET" set -g prefix C-a
  run tmux -L "$COCKPIT_SOCKET" display -p '#{T:status-right}'
  [[ "$output" == *"C-a Space = menu"* ]] || false
}

@test "a status-right the user wrote themselves is left untouched" {
  tmux -L "$COCKPIT_SOCKET" set -g status-right "%H:%M mine"
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-right
  [ "$output" = "%H:%M mine" ]
}

@test "a status bar the user styled themselves is left untouched" {
  tmux -L "$COCKPIT_SOCKET" set -g status-style "bg=colour235,fg=colour250"
  tmux -L "$COCKPIT_SOCKET" set -g status-justify right
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"

  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-style
  [ "$output" = "bg=colour235,fg=colour250" ]
  run tmux -L "$COCKPIT_SOCKET" show-option -gv status-justify
  [ "$output" = right ]
}

@test "a re-pinned accent still lands on a style cockpit already restyled" {
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-color-sessions colour111
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv menu-selected-style
  [[ "$output" == *"fg=colour111"* ]] || false
}

@test "the accents are still pinnable to a fixed colour" {
  tmux -L "$COCKPIT_SOCKET" set -g @cockpit-color-sessions colour111
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" display-message -p -t base '#{E:@cockpit-segment-sessions}'
  [[ "$output" == *"fg=colour111"* ]] || false
}

# tmux 3.8 fills each preview label with themedarkgrey and inks it themeblue: on a
# light theme that is steelblue on gray45, unreadable. The labels must not sit on a
# pinned grey fill, and must take their ink from the terminal (reverse).
@test "choose-tree preview labels read on the terminal's own background" {
  tmux -L "$COCKPIT_SOCKET" show-option -gv tree-mode-border-style >/dev/null 2>&1 \
    || skip "this tmux has no tree-mode styles"
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  run tmux -L "$COCKPIT_SOCKET" show-option -gv tree-mode-border-style
  [[ "$output" == *"bg=default"* ]] || false
  [[ ! "$output" =~ themedarkgrey ]] || false
  run tmux -L "$COCKPIT_SOCKET" show-option -gv tree-mode-preview-style
  [[ "$output" == *"reverse"* ]] || false
  [[ "$output" == *"window_active"* ]] || false   # active window still picks its own hue
}

# _contrast HEX HEX → the WCAG 2 contrast ratio, two decimals
_contrast() {
  awk -v a="$1" -v b="$2" '
    function hex(s,  i, n) { n = 0; s = tolower(s)
      for (i = 1; i <= length(s); i++) n = n * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1
      return n }
    function ch(v) { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4 }
    function lum(h) { sub(/^#/, "", h)
      return 0.2126 * ch(hex(substr(h, 1, 2))) + 0.7152 * ch(hex(substr(h, 3, 2))) + 0.0722 * ch(hex(substr(h, 5, 2))) }
    BEGIN { x = lum(a); y = lum(b); if (x < y) { t = x; x = y; y = t }
            printf "%.2f", (x + 0.05) / (y + 0.05) }'
}

# _slot THEME NAME → the 256-colour hex cockpit wrote for that palette slot
_slot() {
  local v; v="$(tmux -L "$COCKPIT_SOCKET" show-option -sv "$1-theme-$2")"
  [[ "$v" =~ ,(#[0-9a-fA-F]{6}),[a-z]+\}$ ]] || { echo "not hex: $1-theme-$2 = $v" >&2; return 1; }
  echo "${BASH_REMATCH[1]}"
}

# _aa FG BG → passes when FG on BG reaches 4.5:1, says which pair failed when not
_aa() {
  local r; r="$(_contrast "$1" "$2")"
  awk -v r="$r" 'BEGIN { exit !(r >= 4.5) }' || { echo "$1 on $2 is $r:1" >&2; return 1; }
}

@test "the contrast helper agrees with WCAG's own reference pairs" {
  [ "$(_contrast '#000000' '#ffffff')" = "21.00" ]
  [ "$(_contrast '#767676' '#ffffff')" = "4.54" ]   # the classic lightest AA grey on white
  _aa '#767676' '#ffffff'
  ! _aa '#777777' '#ffffff' 2>/dev/null
}

# tmux hardcodes fg=themelightgrey into choose-tree, borders and its info panes, so
# a palette slot below AA is unreadable text everywhere tmux draws it.
@test "every theme colour used as text reaches WCAG AA on light and dark backgrounds" {
  tmux -L "$COCKPIT_SOCKET" show-option -sv light-theme-blue >/dev/null 2>&1 \
    || skip "this tmux has no theme palette"
  COCKPIT_SOCKET="$COCKPIT_SOCKET" bash "${BATS_TEST_DIRNAME}/../cockpit.tmux"
  local slot bg
  for slot in black light-grey green yellow red blue cyan magenta; do
    for bg in '#ffffff' '#e8e9ec'; do _aa "$(_slot light "$slot")" "$bg"; done
  done
  for slot in white light-grey green yellow red blue cyan magenta; do
    for bg in '#0d1117' '#161821'; do _aa "$(_slot dark "$slot")" "$bg"; done
  done
  # menus and popups: themewhite text on a themedarkgrey fill
  _aa "$(_slot light white)" "$(_slot light dark-grey)"
  _aa "$(_slot dark white)" "$(_slot dark dark-grey)"
}
