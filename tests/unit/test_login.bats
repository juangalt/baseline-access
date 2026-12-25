#!/usr/bin/env bats
# Tests for: bw_login_or_unlock(), detect_bw_installer(), install_bw()
# Covers AC3 (interactive Bitwarden auth + install-when-absent) and
# AC8 (portable package-manager detection, not hardcoded to brew).

setup() {
  load '../helpers/common'
  load '../helpers/mocks'
  isolate_environment
  setup_mock_bin
  load_bootstrap_functions
}

# ── Package-manager detection (AC8) ───────────────────────────────────────────

@test "detect_bw_installer: prefers brew when present" {
  mock_cmd brew 0
  mock_cmd npm 0
  run detect_bw_installer
  assert_success
  assert_output "brew"
}

@test "detect_bw_installer: falls back to npm when brew absent" {
  mock_cmd npm 0
  only_mocks_on_path
  run detect_bw_installer
  restore_path
  assert_success
  assert_output "npm"
}

@test "detect_bw_installer: falls back to snap when brew and npm absent" {
  mock_cmd snap 0
  only_mocks_on_path
  run detect_bw_installer
  restore_path
  assert_success
  assert_output "snap"
}

@test "detect_bw_installer: fails when no supported installer present" {
  only_mocks_on_path
  run detect_bw_installer
  restore_path
  assert_failure
}

@test "detect_bw_installer: prefers mise over npm and snap" {
  mock_cmd mise 0
  mock_cmd npm 0
  mock_cmd snap 0
  only_mocks_on_path
  run detect_bw_installer
  restore_path
  assert_success
  assert_output "mise"
}

@test "install_bw: installs via mise and finds bw outside PATH" {
  local installs="$BATS_TEST_TMPDIR/installs"
  mkdir -p "$installs"
  printf '#!/usr/bin/env bash\necho real-bw\n' >"$installs/bw"
  chmod +x "$installs/bw"
  mock_cmd_capture mise 0 "$installs/bw"
  only_mocks_on_path
  install_bw >"$BATS_TEST_TMPDIR/out"
  local found
  found=$(bw)
  restore_path
  [ "$found" = "real-bw" ]
  grep -qx "use -g bitwarden" "$BATS_TEST_TMPDIR/mise.calls"
}

@test "install_bw: dies when bw is still missing after the install" {
  mock_cmd mise 0
  only_mocks_on_path
  run install_bw
  restore_path
  assert_failure
  assert_output --partial "not on PATH"
  refute_output --partial "Bitwarden CLI installed"
}

@test "install_bw: tries the next installer when one fails" {
  mock_cmd mise 1
  mock_cmd_capture npm 0
  # npm puts bw on PATH
  printf '#!/usr/bin/env bash\nprintf "#!/bin/sh\\n" >"%s/bw"; chmod +x "%s/bw"; echo npm-ran >>"%s/order"\n' \
    "$MOCK_BIN" "$MOCK_BIN" "$BATS_TEST_TMPDIR" >"$MOCK_BIN/npm"
  ln -s "$(command -v chmod)" "$MOCK_BIN/chmod"
  only_mocks_on_path
  run install_bw
  restore_path
  assert_success
  assert_output --partial "from mise"
  assert_output --partial "Bitwarden CLI installed"
  [ -f "$BATS_TEST_TMPDIR/order" ]
}

@test "install_bw: names every installer that failed" {
  mock_cmd mise 1
  mock_cmd npm 1
  only_mocks_on_path
  run install_bw
  restore_path
  assert_failure
  assert_output --partial "Tried: mise npm"
  assert_output --partial "update mise"
}

@test "install_bw: the new directory cannot hide programs already on PATH" {
  local installs="$BATS_TEST_TMPDIR/installs"
  mkdir -p "$installs"
  printf '#!/usr/bin/env bash\necho shadow\n' | tee "$installs/bw" >"$installs/jq"
  chmod +x "$installs/bw" "$installs/jq"
  mock_cmd mise 0 "$installs/bw"
  mock_cmd jq 0 "original"
  only_mocks_on_path
  install_bw >/dev/null
  local got
  got=$(jq)
  restore_path
  [ "$got" = "original" ]
}

@test "install_bw: installs via brew when brew present" {
  mock_cmd_capture brew 0
  mock_cmd bw 0
  only_mocks_on_path
  run install_bw
  restore_path
  assert_success
  assert_output --partial "via brew"
  grep -q "install bitwarden-cli" "$BATS_TEST_TMPDIR/brew.calls"
}

@test "install_bw: installs via npm when only npm present" {
  mock_cmd_capture npm 0
  mock_cmd bw 0
  only_mocks_on_path
  run install_bw
  restore_path
  assert_success
  assert_output --partial "via npm"
  grep -q "install -g @bitwarden/cli" "$BATS_TEST_TMPDIR/npm.calls"
}

@test "install_bw: dies when no installer is available" {
  only_mocks_on_path
  run install_bw
  restore_path
  assert_failure
  assert_output --partial "No supported installer"
  assert_output --partial "install mise"
}

# ── bw_login_or_unlock: install-when-absent (AC3) ─────────────────────────────

@test "bw_login_or_unlock: installs bw via brew when absent" {
  mock_jq_value "unlocked"
  mock_cmd_capture brew 0
  only_mocks_on_path
  run bw_login_or_unlock
  restore_path
  [[ -f "$BATS_TEST_TMPDIR/brew.calls" ]]
  grep -q "install bitwarden-cli" "$BATS_TEST_TMPDIR/brew.calls"
}

@test "bw_login_or_unlock: dies when bw absent and no installer present" {
  mock_jq_value "unlocked"
  only_mocks_on_path
  run bw_login_or_unlock
  restore_path
  assert_failure
  assert_output --partial "No supported installer"
}

@test "bw_login_or_unlock: exits 1 when jq is absent" {
  mock_bw_status unlocked
  only_mocks_on_path
  run bw_login_or_unlock
  restore_path
  assert_failure
  assert_output --partial "Required tool not found: jq"
}

# ── bw_login_or_unlock: vault state (AC3) ─────────────────────────────────────

@test "bw_login_or_unlock: skips login when BW_SESSION set and vault unlocked" {
  mock_bw_status unlocked
  mock_jq_value "unlocked"
  export BW_SESSION="existing-token"
  run bw_login_or_unlock
  assert_success
  assert_output --partial "Vault already unlocked"
}

@test "bw_login_or_unlock: calls bw login when vault unauthenticated" {
  mock_bw_status unauthenticated
  mock_jq_value "unauthenticated"
  run bw_login_or_unlock
  assert_success
  assert_output --partial "Logging in"
  assert_output --partial "BW_SESSION exported"
}

@test "bw_login_or_unlock: calls bw unlock when vault locked" {
  mock_bw_status locked
  mock_jq_value "locked"
  run bw_login_or_unlock
  assert_success
  assert_output --partial "Unlocking"
  assert_output --partial "BW_SESSION exported"
}

@test "bw_login_or_unlock: writes session to BASELINE_ACCESS_SESSION_FILE when set" {
  mock_bw_status locked "handoff-session-token"
  mock_jq_value "locked"
  local handoff="$BATS_TEST_TMPDIR/bw-session"
  export BASELINE_ACCESS_SESSION_FILE="$handoff"
  run bw_login_or_unlock
  assert_success
  [ -f "$handoff" ]
  [ "$(cat "$handoff")" = "handoff-session-token" ]
}

@test "bw_login_or_unlock: handoff also works when vault already unlocked via BW_SESSION" {
  mock_bw_status unlocked
  mock_jq_value "unlocked"
  export BW_SESSION="existing-token"
  local handoff="$BATS_TEST_TMPDIR/bw-session"
  export BASELINE_ACCESS_SESSION_FILE="$handoff"
  run bw_login_or_unlock
  assert_success
  [ "$(cat "$handoff")" = "existing-token" ]
}

@test "bw_login_or_unlock: refreshes BW_SESSION when vault unlocked but no session" {
  mock_bw_status unlocked
  mock_jq_value "unlocked"
  unset BW_SESSION
  run bw_login_or_unlock
  assert_success
  assert_output --partial "refreshing BW_SESSION"
  assert_output --partial "BW_SESSION exported"
}

@test "bw_login_or_unlock: exits 1 on unexpected vault status" {
  mock_bw_status "bogus"
  mock_jq_value "bogus"
  run bw_login_or_unlock
  assert_failure
  assert_output --partial "Unexpected bw status: bogus"
}

@test "bw_login_or_unlock: exits 1 when bw login fails" {
  {
    printf '#!/usr/bin/env bash\n'
    printf 'case "$1" in\n'
    printf '  status) printf '"'"'{"status":"unauthenticated"}\n'"'"' ;;\n'
    printf '  login) exit 1 ;;\n'
    printf 'esac\n'
  } > "$MOCK_BIN/bw"
  chmod +x "$MOCK_BIN/bw"
  mock_jq_value "unauthenticated"
  run bw_login_or_unlock
  assert_failure
  assert_output --partial "bw login failed"
}

@test "bw_login_or_unlock: a printing-but-failing status pipeline yields a clean sentinel" {
  # Regression guard for the `|| echo "error"` fallback living INSIDE the command
  # substitution. When the pipeline both PRINTED and FAILED, the fallback appended
  # to the output instead of replacing it, so $bw_st became two lines
  # ($'unauthenticated\nerror'), matched no case branch, and died with a mangled
  # multi-line "Unexpected bw status". `bw` printing a valid status and then
  # exiting non-zero reproduces that shape deterministically (set -o pipefail
  # makes the whole pipeline fail); this is also what a SIGPIPE'd `bw` looks like.
  {
    printf '#!/usr/bin/env bash\n'
    printf 'printf %s "{\\"status\\":\\"unauthenticated\\"}"\n'
    printf 'exit 1\n'
  } > "$MOCK_BIN/bw"
  chmod +x "$MOCK_BIN/bw"
  mock_jq_value "unauthenticated"
  run bw_login_or_unlock
  assert_failure
  # The sentinel REPLACES the value rather than being appended to it.
  assert_output --partial "Unexpected bw status: error"
  # No leaked partial pipeline output, and no multi-line status.
  refute_output --partial "unauthenticated"
}
