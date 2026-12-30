#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT=$(CDPATH=; cd -- "$(dirname -- "$0")/.." && pwd)
SCRIPT_UNDER_TEST="$REPO_ROOT/rofi-systemd"
TEST_SHELL=$(command -v sh)
TMPDIR=$(mktemp -d)
BIN_DIR="$TMPDIR/bin"
LOG_DIR="$TMPDIR/logs"
STATE_DIR="$TMPDIR/state"

mkdir -p "$BIN_DIR" "$LOG_DIR" "$STATE_DIR"

cleanup() {
  rm -rf "$TMPDIR"
}

trap cleanup EXIT

cat >"$BIN_DIR/busctl" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$TEST_LOG_DIR/busctl.log"

scope=$1
shift

maybe_block() {
  if [ -z "${TEST_BUSCTL_BLOCK_SCOPE-}" ] || [ "$scope" != "$TEST_BUSCTL_BLOCK_SCOPE" ]; then
    return
  fi

  if [ -n "${TEST_BUSCTL_BLOCK_STARTED_FILE-}" ]; then
    : >"$TEST_BUSCTL_BLOCK_STARTED_FILE"
  fi

  while [ -n "${TEST_BUSCTL_RELEASE_FILE-}" ] && [ ! -f "$TEST_BUSCTL_RELEASE_FILE" ]; do
    sleep 0.01
  done
}

print_json() {
  value=$1
  fallback=$2

  if [ -n "$value" ]; then
    printf '%s\n' "$value"
  else
    printf '%s\n' "$fallback"
  fi
}

case "$*" in
  *" ListUnitFiles "*)
    maybe_block
    case "$scope" in
      --user)
        print_json "${TEST_BUSCTL_USER_UNIT_FILES_JSON-}" '{"type":"a(ss)","data":[[]]}'
        ;;
      --system)
        print_json "${TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON-}" '{"type":"a(ss)","data":[[]]}'
        ;;
    esac
    ;;
  *" ListUnits "*)
    maybe_block
    case "$scope" in
      --user)
        print_json "${TEST_BUSCTL_USER_UNITS_JSON-}" '{"type":"a(ssssssouso)","data":[[]]}'
        ;;
      --system)
        print_json "${TEST_BUSCTL_SYSTEM_UNITS_JSON-}" '{"type":"a(ssssssouso)","data":[[]]}'
        ;;
    esac
    ;;
  *)
    echo "unexpected busctl invocation: $*" >&2
    exit 1
    ;;
esac
EOF

cat >"$BIN_DIR/rofi" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$TEST_LOG_DIR/rofi.log"
count_file="$TEST_STATE_DIR/rofi-count"
count=0
if [ -f "$count_file" ]; then
  count=$(cat "$count_file")
fi
count=$((count + 1))
printf '%s\n' "$count" >"$count_file"

response_var="TEST_ROFI_RESPONSE_$count"
exit_code_var="TEST_ROFI_EXIT_CODE_$count"

eval "response=\${$response_var-}"
eval "exit_code=\${$exit_code_var-0}"

printf '=== invocation %s ===\n' "$count" >>"$TEST_LOG_DIR/rofi-stdin.log"
tr '\000\037' '|=' >>"$TEST_LOG_DIR/rofi-stdin.log"

printf '%s' "$response"
exit "$exit_code"
EOF

cat >"$BIN_DIR/systemctl" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$TEST_LOG_DIR/systemctl.log"

case " $* " in
  *" show "*)
    [ -n "${TEST_SYSTEMCTL_SHOW-}" ] || exit 1
    printf '%s\n' "$TEST_SYSTEMCTL_SHOW"
    ;;
  *" status "*)
    printf 'status for %s\n' "$*"
    ;;
  *" --state=help "*)
    printf 'Available unit active states:\nactive\ninactive\nfailed\n'
    ;;
  *)
    printf 'ok\n'
    ;;
esac
EOF

cat >"$BIN_DIR/journalctl" <<'EOF'
#!/bin/sh
set -eu
if [ "$*" = "--system --quiet --lines=0" ]; then
  [ -n "${TEST_JOURNAL_READABLE-}" ]
  exit
fi
printf '%s\n' "$*" >>"$TEST_LOG_DIR/journalctl.log"
if [ -n "${TEST_JOURNALCTL_PID_FILE-}" ]; then
  printf '%s\n' "$$" >"$TEST_JOURNALCTL_PID_FILE"
fi
printf 'journal for %s\n' "$*"
if [ -n "${TEST_JOURNALCTL_BLOCK_ON_FOLLOW-}" ]; then
  case " $* " in
    *" -f "*)
      exec sleep 60
      ;;
  esac
fi
EOF

cat >"$BIN_DIR/sudo" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$TEST_LOG_DIR/sudo.log"
exec "$@"
EOF

cat >"$BIN_DIR/less" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TEST_LOG_DIR/less.log"
cat >/dev/null
EOF

cat >"$BIN_DIR/fake-viewer" <<'EOF'
#!/bin/sh
{
  printf 'argc: %s\n' "$#"
  for arg in "$@"; do
    printf 'arg: %s\n' "$arg"
  done
  if [ -n "${TEST_VIEWER_EXIT_AFTER_FIRST_LINE-}" ]; then
    IFS= read -r line || true
    printf '%s\n' "$line"
  else
    cat
  fi
} >"$TEST_LOG_DIR/viewer.log"
EOF

cat >"$BIN_DIR/fake-term" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$TEST_LOG_DIR/term.log"
exit 0
EOF

chmod +x "$BIN_DIR"/*

export PATH="$BIN_DIR:$PATH"
export TEST_LOG_DIR="$LOG_DIR"
export TEST_STATE_DIR="$STATE_DIR"

reset_state() {
  : >"$LOG_DIR/busctl.log"
  : >"$LOG_DIR/rofi.log"
  : >"$LOG_DIR/rofi-stdin.log"
  : >"$LOG_DIR/systemctl.log"
  : >"$LOG_DIR/journalctl.log"
  : >"$LOG_DIR/less.log"
  : >"$LOG_DIR/sudo.log"
  : >"$LOG_DIR/term.log"
  : >"$LOG_DIR/viewer.log"
  rm -f "$STATE_DIR/rofi-count"
  rm -f "$STATE_DIR"/busctl-* "$STATE_DIR"/journalctl-* "$STATE_DIR"/release-*
  unset "${!TEST_ROFI_RESPONSE_@}" "${!TEST_ROFI_EXIT_CODE_@}"
  unset TEST_BUSCTL_USER_UNIT_FILES_JSON TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON
  unset TEST_BUSCTL_USER_UNITS_JSON TEST_BUSCTL_SYSTEM_UNITS_JSON
  unset TEST_BUSCTL_BLOCK_SCOPE TEST_BUSCTL_BLOCK_STARTED_FILE TEST_BUSCTL_RELEASE_FILE
  unset TEST_JOURNALCTL_BLOCK_ON_FOLLOW TEST_JOURNALCTL_PID_FILE TEST_VIEWER_EXIT_AFTER_FIRST_LINE
  unset TEST_SYSTEMCTL_SHOW
  unset ROFI_SYSTEMD_DEFAULT_ACTION ROFI_SYSTEMD_FORCE_INLINE ROFI_SYSTEMD_GET_UNITS_STRATEGY
  unset TEST_JOURNAL_READABLE
  unset ROFI_SYSTEMD_LOG_VIEWER ROFI_SYSTEMD_SUDO
  unset ROFI_SYSTEMD_MANAGER_COLUMN_WIDTH ROFI_SYSTEMD_STATUS_COLUMN_WIDTH ROFI_SYSTEMD_TERM
  unset ROFI_SYSTEMD_TRUNCATE_LENGTH ROFI_SYSTEMD_UNIT_COLUMN_WIDTH
}

assert_contains() {
  local file=$1
  local needle=$2
  if ! grep -F -- "$needle" "$file" >/dev/null; then
    echo "expected to find in $file: $needle" >&2
    echo "--- $file ---" >&2
    cat "$file" >&2
    exit 1
  fi
}

assert_not_contains() {
  local file=$1
  local needle=$2
  if grep -F -- "$needle" "$file" >/dev/null; then
    echo "expected not to find in $file: $needle" >&2
    echo "--- $file ---" >&2
    cat "$file" >&2
    exit 1
  fi
}

assert_empty() {
  local file=$1
  if [ -s "$file" ]; then
    echo "expected $file to be empty" >&2
    echo "--- $file ---" >&2
    cat "$file" >&2
    exit 1
  fi
}

menu_entries() {
  sed -n "/^=== invocation $1 ===\$/,/^=== invocation $(($1 + 1)) ===\$/{/^===/d;s/ *|.*//;s/ *\$//;p}" \
    "$LOG_DIR/rofi-stdin.log"
}

assert_entries() {
  local entries
  entries=$(menu_entries "$1")
  if [ "$entries" != "$2" ]; then
    printf 'expected in menu %s:\n%s\ngot:\n%s\n' "$1" "$2" "$entries" >&2
    exit 1
  fi
}

wait_for_file() {
  local file=$1
  local attempts=0
  while [ "$attempts" -lt 200 ]; do
    if [ -f "$file" ]; then
      return 0
    fi
    attempts=$((attempts + 1))
    sleep 0.01
  done

  echo "timed out waiting for $file" >&2
  exit 1
}

wait_for_nonempty_file() {
  local file=$1
  local attempts=0
  while [ "$attempts" -lt 200 ]; do
    if [ -s "$file" ]; then
      return 0
    fi
    attempts=$((attempts + 1))
    sleep 0.01
  done

  echo "timed out waiting for content in $file" >&2
  exit 1
}

run_inline() {
  ROFI_SYSTEMD_FORCE_INLINE=1 "$TEST_SHELL" "$SCRIPT_UNDER_TEST" "$@" >/dev/null
}

test_selection_uses_full_unit_name() {
  reset_state
  export ROFI_SYSTEMD_GET_UNITS_STRATEGY=files
  export TEST_BUSCTL_USER_UNIT_FILES_JSON='{"type":"a(ss)","data":[[]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["very-long-unit-name-that-would-have-been-truncated-by-the-old-script.service","enabled"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_EXIT_CODE_1=0
  export TEST_ROFI_RESPONSE_2=status
  export TEST_ROFI_EXIT_CODE_2=0

  run_inline

  assert_contains "$LOG_DIR/systemctl.log" "--system status --no-pager -- very-long-unit-name-that-would-have-been-truncated-by-the-old-script.service"
}

test_selection_preserves_escaped_unit_names() {
  reset_state
  export ROFI_SYSTEMD_DEFAULT_ACTION=status
  export TEST_BUSCTL_SYSTEM_UNITS_JSON='{"type":"a(ssssssouso)","data":[[["demo@a\\x2db.service","","loaded","active"]]]}'
  export TEST_ROFI_RESPONSE_1=0

  run_inline

  assert_contains "$LOG_DIR/systemctl.log" '-- demo@a\x2db.service'
}

test_unit_file_display_uses_basename_only() {
  reset_state
  export ROFI_SYSTEMD_GET_UNITS_STRATEGY=files
  export TEST_BUSCTL_USER_UNIT_FILES_JSON='{"type":"a(ss)","data":[[]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["/etc/systemd/system/demo.service","enabled"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_EXIT_CODE_1=13

  run_inline

  assert_contains "$LOG_DIR/rofi-stdin.log" "demo.service"
  assert_not_contains "$LOG_DIR/rofi-stdin.log" "[system] /etc/systemd/system/demo.service (enabled)"
  assert_contains "$LOG_DIR/systemctl.log" "--system restart -- demo.service"
}

test_menu_uses_fixed_width_columns() {
  reset_state
  export ROFI_SYSTEMD_GET_UNITS_STRATEGY=files
  export ROFI_SYSTEMD_MANAGER_COLUMN_WIDTH=8
  export ROFI_SYSTEMD_UNIT_COLUMN_WIDTH=16
  export ROFI_SYSTEMD_STATUS_COLUMN_WIDTH=12
  export TEST_BUSCTL_USER_UNIT_FILES_JSON='{"type":"a(ss)","data":[[]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["/etc/systemd/system/demo.service","enabled"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_EXIT_CODE_1=13

  run_inline

  assert_contains "$LOG_DIR/rofi-stdin.log" "[system] demo.service     (enabled)"
}

test_default_status_column_does_not_truncate_known_statuses() {
  reset_state
  export ROFI_SYSTEMD_GET_UNITS_STRATEGY=files
  export ROFI_SYSTEMD_UNIT_COLUMN_WIDTH=16
  export TEST_BUSCTL_USER_UNIT_FILES_JSON='{"type":"a(ss)","data":[[]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["/etc/systemd/system/demo.service","enabled-runtime"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_EXIT_CODE_1=13

  run_inline

  assert_contains "$LOG_DIR/rofi-stdin.log" "(enabled-runtime)"
  assert_not_contains "$LOG_DIR/rofi-stdin.log" "(enabled-runt...)"
}

test_all_strategy_joins_units_with_unit_files() {
  reset_state
  export ROFI_SYSTEMD_UNIT_COLUMN_WIDTH=16
  export TEST_BUSCTL_SYSTEM_UNITS_JSON='{"type":"a(ssssssouso)","data":[[["demo.service","","loaded","active"],["getty@tty1.service","","loaded","active"],["missing.service","","not-found","inactive"],["dev-sda.device","","loaded","active"]]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["/etc/systemd/system/demo.service","enabled"],["/etc/systemd/system/getty@.service","enabled"],["/etc/systemd/system/idle.service","disabled"]]]}'
  export TEST_ROFI_RESPONSE_1=2
  export TEST_ROFI_RESPONSE_2=status

  run_inline

  assert_entries 1 "[system] demo.service     (active/enabled)
[system] getty@.service   (enabled)
[system] getty@tty1.se... (active)
[system] idle.service     (disabled)"
  assert_contains "$LOG_DIR/systemctl.log" "--system status --no-pager -- getty@tty1.service"
}

test_system_status_avoids_sudo() {
  reset_state
  run_inline --run-action status demo.service system

  assert_contains "$LOG_DIR/systemctl.log" "--system status --no-pager -- demo.service"
  assert_empty "$LOG_DIR/sudo.log"
}

test_restart_uses_sudo_then_status() {
  reset_state
  run_inline --run-action restart demo.service system

  assert_contains "$LOG_DIR/sudo.log" "systemctl --system restart -- demo.service"
  assert_contains "$LOG_DIR/systemctl.log" "--system status --no-pager -- demo.service"
}

test_start_uses_sudo_then_status() {
  reset_state
  run_inline --run-action start demo.service system

  assert_contains "$LOG_DIR/sudo.log" "systemctl --system start -- demo.service"
  assert_contains "$LOG_DIR/systemctl.log" "--system status --no-pager -- demo.service"
}

test_unit_list_shows_bindings() {
  reset_state
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["demo.service","enabled"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_RESPONSE_2=status

  run_inline

  assert_contains "$LOG_DIR/rofi.log" $'Alt+e\302\240enable   Alt+d\302\240disable   Alt+k\302\240stop   Alt+r\302\240restart   Alt+t\302\240tail   Alt+l\302\240boot_logs'
}

# Select demo.service, pick "status", and check which actions were offered.
assert_actions_offered() {
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["demo.service","enabled"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_RESPONSE_2=status

  run_inline

  local offered
  offered=$(sed '1,/^=== invocation 2 ===$/d' "$LOG_DIR/rofi-stdin.log" | xargs)
  if [ "$offered" != "$1" ]; then
    echo "expected actions: $1" >&2
    echo "offered actions:  $offered" >&2
    exit 1
  fi
}

test_running_unit_menu() {
  reset_state
  export TEST_SYSTEMCTL_SHOW='LoadState=loaded
ActiveState=active
SubState=running
UnitFileState=enabled
Description=Demo <a=b> & co=
CanStart=yes
CanStop=yes
Result=success
ActiveEnterTimestamp=Tue 2026-12-22 12:07:02 GMT
InactiveEnterTimestamp=Mon 2026-12-21 09:00:00 GMT'
  assert_actions_offered "status disable disable_now stop restart tail boot_logs cat show edit mask"

  assert_contains "$LOG_DIR/rofi.log" "[system] demo.service: Demo &lt;a=b&gt; &amp; co="
  assert_contains "$LOG_DIR/rofi.log" "active (running) since Tue 2026-12-22 12:07:02 GMT"
  assert_not_contains "$LOG_DIR/rofi.log" "Mon 2026-12-21 09:00:00 GMT"
  assert_contains "$LOG_DIR/rofi.log" "enabled"
  assert_empty "$LOG_DIR/sudo.log"
}

test_failed_unit_menu() {
  reset_state
  export TEST_SYSTEMCTL_SHOW='LoadState=loaded
ActiveState=failed
SubState=failed
UnitFileState=disabled
CanStart=yes
CanStop=yes
Result=exit-code
InactiveEnterTimestamp=Tue 2026-12-22 13:00:00 GMT'
  assert_actions_offered "status enable enable_now start tail boot_logs cat show edit mask"

  assert_not_contains "$LOG_DIR/rofi.log" "[system] demo.service:"
  assert_contains "$LOG_DIR/rofi.log" "failed (failed, exit-code) since Tue 2026-12-22 13:00:00 GMT"
}

test_masked_unit_menu() {
  reset_state
  export TEST_SYSTEMCTL_SHOW='LoadState=masked
ActiveState=inactive
SubState=dead
UnitFileState=masked
Description=demo.service
CanStart=no
CanStop=yes'
  assert_actions_offered "status tail boot_logs cat show unmask"

  assert_not_contains "$LOG_DIR/rofi.log" "[system] demo.service:"
  assert_contains "$LOG_DIR/rofi.log" "masked"
}

test_unit_state_edge_cases() {
  reset_state
  export TEST_SYSTEMCTL_SHOW='LoadState=loaded
ActiveState=active
SubState=running
UnitFileState=transient
Description=Transient scope
CanStart=no
CanStop=yes
Result=success'
  assert_actions_offered "status stop tail boot_logs cat show edit mask"

  reset_state
  export TEST_SYSTEMCTL_SHOW='LoadState=bad-setting
ActiveState=inactive
SubState=dead
UnitFileState=enabled-runtime
CanStart=yes
CanStop=yes'
  assert_actions_offered "status enable enable_now disable start tail boot_logs cat show edit mask"
  assert_contains "$LOG_DIR/rofi.log" "enabled-runtime (bad-setting)"

  reset_state
  export TEST_BUSCTL_USER_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["user-demo.service","static"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_RESPONSE_2=status
  export TEST_SYSTEMCTL_SHOW='LoadState=loaded
ActiveState=active
SubState=exited
UnitFileState=static
Description=One-shot task
CanStart=yes
CanStop=no'
  run_inline

  assert_contains "$LOG_DIR/systemctl.log" "--user show "
  assert_contains "$LOG_DIR/rofi.log" "[user] user-demo.service: One-shot task"
  local offered
  offered=$(sed '1,/^=== invocation 2 ===$/d' "$LOG_DIR/rofi-stdin.log" | xargs)
  if [ "$offered" != "status tail boot_logs cat show edit mask" ]; then
    echo "expected actions: status tail boot_logs cat show edit mask" >&2
    echo "offered actions:  $offered" >&2
    exit 1
  fi
}

test_unknown_state_offers_everything() {
  reset_state
  assert_actions_offered "status enable enable_now disable disable_now start stop restart reload tail boot_logs cat show edit mask unmask"

  assert_contains "$LOG_DIR/rofi.log" "state unavailable"
}

test_user_tail_uses_user_unit_flag() {
  reset_state
  run_inline --run-action tail demo.service user

  assert_contains "$LOG_DIR/journalctl.log" "--user-unit=demo.service -f"
}

test_log_viewer_gets_logs_only() {
  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="fake-viewer -q"
  run_inline --run-action tail demo.service user
  assert_contains "$LOG_DIR/viewer.log" "arg: -q"
  assert_contains "$LOG_DIR/viewer.log" "journal for --user-unit=demo.service -f"
  assert_empty "$LOG_DIR/less.log"

  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="fake-viewer -q"
  run_inline --run-action boot_logs demo.service user
  assert_contains "$LOG_DIR/viewer.log" "arg: -q"
  assert_contains "$LOG_DIR/viewer.log" "journal for --user-unit=demo.service --boot"
  assert_empty "$LOG_DIR/less.log"

  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="fake-viewer -q"
  run_inline --run-action boot_logs demo.service system
  assert_contains "$LOG_DIR/sudo.log" "journalctl --unit=demo.service --boot"
  assert_contains "$LOG_DIR/viewer.log" "journal for --unit=demo.service --boot"
  assert_empty "$LOG_DIR/less.log"

  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER=fake-viewer
  run_inline --run-action status demo.service user
  assert_empty "$LOG_DIR/viewer.log"
  assert_contains "$LOG_DIR/less.log" "-R"
}

test_log_viewer_supports_shell_quoting_and_pipelines() {
  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="fake-viewer -q -m 'hello world'"
  run_inline --run-action boot_logs demo.service user
  assert_contains "$LOG_DIR/viewer.log" "argc: 3"
  assert_contains "$LOG_DIR/viewer.log" "arg: -q"
  assert_contains "$LOG_DIR/viewer.log" "arg: -m"
  assert_contains "$LOG_DIR/viewer.log" "arg: hello world"
  assert_contains "$LOG_DIR/viewer.log" "journal for --user-unit=demo.service --boot"

  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="sed 's/journal/piped/' | fake-viewer"
  run_inline --run-action boot_logs demo.service user
  assert_contains "$LOG_DIR/viewer.log" "piped for --user-unit=demo.service --boot"
}

test_log_viewer_whitespace_falls_back_to_default() {
  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="   "
  run_inline --run-action boot_logs demo.service user
  assert_contains "$LOG_DIR/less.log" "-R"
  assert_empty "$LOG_DIR/viewer.log"

  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="   "
  run_inline --run-action tail demo.service user
  assert_contains "$LOG_DIR/journalctl.log" "--user-unit=demo.service -f"
  assert_empty "$LOG_DIR/less.log"
  assert_empty "$LOG_DIR/viewer.log"
}

test_log_viewer_tail_exits_when_viewer_quits() {
  local pid_file="$STATE_DIR/journalctl-pid"

  reset_state
  export TEST_JOURNALCTL_BLOCK_ON_FOLLOW=1
  export TEST_JOURNALCTL_PID_FILE="$pid_file"
  export TEST_VIEWER_EXIT_AFTER_FIRST_LINE=1
  export ROFI_SYSTEMD_LOG_VIEWER=fake-viewer

  run_inline --run-action tail demo.service user

  assert_contains "$LOG_DIR/viewer.log" "journal for --user-unit=demo.service -f"
  wait_for_nonempty_file "$pid_file"
  local journalctl_pid
  journalctl_pid=$(cat "$pid_file")
  if kill -0 "$journalctl_pid" 2>/dev/null; then
    echo "expected journalctl tail producer $journalctl_pid to be terminated" >&2
    kill "$journalctl_pid" 2>/dev/null || true
    exit 1
  fi
}

test_log_viewer_propagates_exit_status() {
  reset_state
  export ROFI_SYSTEMD_LOG_VIEWER="exit 7"

  local status=0
  run_inline --run-action boot_logs demo.service user || status=$?
  if [ "$status" -ne 7 ]; then
    echo "expected exit status 7 from log viewer, got $status" >&2
    exit 1
  fi
}

test_sudo_command_can_be_replaced_or_disabled() {
  reset_state
  export ROFI_SYSTEMD_SUDO="env DEMO=1"
  run_inline --run-action restart demo.service system
  assert_contains "$LOG_DIR/systemctl.log" "--system restart -- demo.service"
  assert_empty "$LOG_DIR/sudo.log"

  reset_state
  export ROFI_SYSTEMD_SUDO=
  run_inline --run-action restart demo.service system
  assert_contains "$LOG_DIR/systemctl.log" "--system restart -- demo.service"
  assert_empty "$LOG_DIR/sudo.log"
}

test_system_logs_use_sudo_only_when_unreadable() {
  reset_state
  run_inline --run-action boot_logs demo.service system
  assert_contains "$LOG_DIR/sudo.log" "journalctl --unit=demo.service --boot"

  reset_state
  export TEST_JOURNAL_READABLE=1
  run_inline --run-action boot_logs demo.service system
  assert_contains "$LOG_DIR/journalctl.log" "--unit=demo.service --boot"
  assert_empty "$LOG_DIR/sudo.log"
}

test_non_tty_relaunches_through_terminal_command() {
  reset_state
  export ROFI_SYSTEMD_TERM=fake-term
  "$TEST_SHELL" "$SCRIPT_UNDER_TEST" --run-action status demo.service system >/dev/null

  assert_contains "$LOG_DIR/term.log" "$SCRIPT_UNDER_TEST --run-action status demo.service system"
}

test_terminal_relaunch_leaves_no_temp_files() {
  local temp_dir="$STATE_DIR/temp"

  reset_state
  mkdir "$temp_dir"
  export ROFI_SYSTEMD_TERM=fake-term
  export ROFI_SYSTEMD_DEFAULT_ACTION=status
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["demo.service","enabled"]]]}'
  export TEST_ROFI_RESPONSE_1=0
  TMPDIR="$temp_dir" "$TEST_SHELL" "$SCRIPT_UNDER_TEST" >/dev/null

  assert_contains "$LOG_DIR/term.log" "--run-action status demo.service system"
  if ! rmdir "$temp_dir"; then
    ls -A "$temp_dir" >&2
    exit 1
  fi
}

test_rofi_starts_before_unit_enumeration_finishes() {
  local blocked_file="$STATE_DIR/busctl-blocked"
  local release_file="$STATE_DIR/release-busctl"

  reset_state
  export ROFI_SYSTEMD_DEFAULT_ACTION=status
  export ROFI_SYSTEMD_FORCE_INLINE=1
  export ROFI_SYSTEMD_GET_UNITS_STRATEGY=files
  export TEST_BUSCTL_USER_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["user-demo.service","enabled"]]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["system-demo.service","enabled"]]]}'
  export TEST_BUSCTL_BLOCK_SCOPE=--system
  export TEST_BUSCTL_BLOCK_STARTED_FILE="$blocked_file"
  export TEST_BUSCTL_RELEASE_FILE="$release_file"
  export TEST_ROFI_RESPONSE_1=0
  export TEST_ROFI_EXIT_CODE_1=0

  "$TEST_SHELL" "$SCRIPT_UNDER_TEST" >/dev/null 2>&1 &
  local script_pid=$!

  wait_for_file "$blocked_file"
  wait_for_nonempty_file "$LOG_DIR/rofi.log"
  assert_contains "$LOG_DIR/rofi.log" "-dmenu -i -p systemd unit:"

  : >"$release_file"
  wait "$script_pid"
}

export_mixed_units() {
  export ROFI_SYSTEMD_UNIT_COLUMN_WIDTH=16
  export TEST_BUSCTL_USER_UNITS_JSON='{"type":"a(ssssssouso)","data":[[["a.socket","","loaded","active","listening"],["b.timer","","loaded","active","waiting"],["c.service","","loaded","failed","failed"]]]}'
  export TEST_BUSCTL_SYSTEM_UNITS_JSON='{"type":"a(ssssssouso)","data":[[["d.service","","loaded","active","running"],["work@one.service","","loaded","active","running"]]]}'
  export TEST_BUSCTL_SYSTEM_UNIT_FILES_JSON='{"type":"a(ss)","data":[[["/etc/systemd/system/work@.service","enabled"]]]}'
}

test_units_are_ordered_by_type_and_flagged() {
  reset_state
  export_mixed_units
  export TEST_ROFI_EXIT_CODE_1=1
  run_inline || true

  assert_entries 1 "[user]   c.service        (failed)
[user]   b.timer          (active)
[user]   a.socket         (active)
[system] d.service        (active)
[system] work@.service    (enabled)
[system] work@one.service (active)"
  assert_contains "$LOG_DIR/rofi-stdin.log" "|urgent=true"
}

test_scope_and_state_options() {
  reset_state
  export_mixed_units
  export TEST_ROFI_RESPONSE_1=0
  run_inline --user --state failed restart -theme demo -- --no-block

  assert_entries 1 "[user]   c.service        (failed)"
  assert_not_contains "$LOG_DIR/busctl.log" "--system"
  assert_contains "$LOG_DIR/rofi.log" "-theme demo -dmenu"
  assert_contains "$LOG_DIR/systemctl.log" "--user restart --no-block -- c.service"

  local status=0
  run_inline --state=nonsense 2>/dev/null || status=$?
  [ "$status" -eq 1 ]
  status=0
  run_inline nonsense 2>/dev/null || status=$?
  [ "$status" -eq 1 ]
}

test_filtering_by_state_from_the_menu() {
  reset_state
  export_mixed_units
  export TEST_ROFI_RESPONSE_1=0 TEST_ROFI_EXIT_CODE_1=17
  export TEST_ROFI_RESPONSE_2='failed (1)
listening (1)'
  export TEST_ROFI_RESPONSE_3=1 TEST_ROFI_EXIT_CODE_3=12
  run_inline

  assert_entries 2 "all
active (4)
failed (1)
listening (1)
running (2)
waiting (1)
enabled (1)
loaded (5)"
  assert_entries 3 "[user]   c.service        (failed)
[user]   a.socket         (active)"
  assert_contains "$LOG_DIR/rofi.log" "systemd unit (failed listening):"
  assert_contains "$LOG_DIR/systemctl.log" "--user stop -- a.socket"
  if [ "$(grep -c ListUnits "$LOG_DIR/busctl.log")" -ne 2 ]; then
    echo "expected filtering to reuse the listed units" >&2
    exit 1
  fi
}

test_daemon_reload_lists_units_again() {
  reset_state
  export_mixed_units
  export TEST_ROFI_RESPONSE_1=0 TEST_ROFI_EXIT_CODE_1=18
  export TEST_ROFI_RESPONSE_2='user
system'
  export TEST_ROFI_EXIT_CODE_3=1
  run_inline || true

  assert_contains "$LOG_DIR/systemctl.log" "--user daemon-reload"
  assert_contains "$LOG_DIR/sudo.log" "systemctl --system daemon-reload"
  [ "$(grep -c ListUnits "$LOG_DIR/busctl.log")" -eq 4 ]
}

test_several_units_and_actions() {
  reset_state
  export_mixed_units
  export TEST_ROFI_RESPONSE_1='0
1
3'
  export TEST_ROFI_RESPONSE_2='enable_now
restart'
  run_inline

  assert_contains "$LOG_DIR/rofi.log" "3 units:"
  assert_contains "$LOG_DIR/systemctl.log" "--user enable --now -- c.service b.timer"
  assert_contains "$LOG_DIR/systemctl.log" "--user restart -- c.service b.timer"
  assert_contains "$LOG_DIR/sudo.log" "systemctl --system restart -- d.service"
  [ "$(wc -l <"$LOG_DIR/less.log")" -eq 1 ]
}

test_terminal_relaunch_keeps_selection_and_arguments() {
  reset_state
  export_mixed_units
  export ROFI_SYSTEMD_TERM=fake-term
  export TEST_ROFI_RESPONSE_1='0
3'
  export TEST_ROFI_RESPONSE_2='status
restart'
  "$TEST_SHELL" "$SCRIPT_UNDER_TEST" --verbose -- --full >/dev/null
  assert_contains "$LOG_DIR/term.log" \
    "--verbose --run-action status,restart c.service user d.service system -- --full"

  run_inline --run-action status,restart c.service user d.service system -- --full
  assert_contains "$LOG_DIR/systemctl.log" "--user status --no-pager --full -- c.service"
  assert_contains "$LOG_DIR/systemctl.log" "--system restart --full -- d.service"
}

test_template_asks_for_an_instance() {
  reset_state
  export_mixed_units
  export TEST_ROFI_RESPONSE_1=4 TEST_ROFI_EXIT_CODE_1=13
  export TEST_ROFI_RESPONSE_2=two
  run_inline
  assert_entries 2 "@
one"
  assert_contains "$LOG_DIR/systemctl.log" "--system restart -- work@two.service"

  reset_state
  export_mixed_units
  export TEST_ROFI_RESPONSE_1=4
  export TEST_ROFI_RESPONSE_2=@
  export TEST_ROFI_RESPONSE_3=cat
  run_inline
  assert_entries 3 "cat
enable
disable
edit
mask
unmask"
  assert_contains "$LOG_DIR/systemctl.log" "--system cat --no-pager -- work@.service"
}

test_logs_of_user_and_system_units() {
  reset_state
  export TEST_JOURNAL_READABLE=1
  run_inline --run-action tail a.service user b.service system
  assert_contains "$LOG_DIR/journalctl.log" "--unit=b.service --user-unit=a.service -f"

  reset_state
  run_inline --run-action tail a.service user b.service system 2>/dev/null || true
  assert_empty "$LOG_DIR/journalctl.log"
  assert_empty "$LOG_DIR/sudo.log"
}

test_edit_runs_without_a_pager() {
  reset_state
  run_inline --run-action edit demo.service system </dev/null
  assert_contains "$LOG_DIR/sudo.log" "systemctl --system edit -- demo.service"
  assert_empty "$LOG_DIR/less.log"
}

test_selection_uses_full_unit_name
test_selection_preserves_escaped_unit_names
test_unit_file_display_uses_basename_only
test_menu_uses_fixed_width_columns
test_default_status_column_does_not_truncate_known_statuses
test_all_strategy_joins_units_with_unit_files
test_system_status_avoids_sudo
test_restart_uses_sudo_then_status
test_start_uses_sudo_then_status
test_unit_list_shows_bindings
test_running_unit_menu
test_failed_unit_menu
test_masked_unit_menu
test_unit_state_edge_cases
test_unknown_state_offers_everything
test_user_tail_uses_user_unit_flag
test_log_viewer_gets_logs_only
test_log_viewer_supports_shell_quoting_and_pipelines
test_log_viewer_whitespace_falls_back_to_default
test_log_viewer_tail_exits_when_viewer_quits
test_log_viewer_propagates_exit_status
test_sudo_command_can_be_replaced_or_disabled
test_system_logs_use_sudo_only_when_unreadable
test_non_tty_relaunches_through_terminal_command
test_terminal_relaunch_leaves_no_temp_files
test_rofi_starts_before_unit_enumeration_finishes
test_units_are_ordered_by_type_and_flagged
test_scope_and_state_options
test_filtering_by_state_from_the_menu
test_daemon_reload_lists_units_again
test_several_units_and_actions
test_terminal_relaunch_keeps_selection_and_arguments
test_template_asks_for_an_instance
test_logs_of_user_and_system_units
test_edit_runs_without_a_pager

echo "ok"
