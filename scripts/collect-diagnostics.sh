#!/bin/bash
# macOS support snapshot. No routes, DNS, launchd, PF or profiles are changed.
set -eu
usage() {
  cat <<'HELP'
Usage: bash scripts/collect-diagnostics.sh [--full] [--network-check]
Default: a private local report with OS, architecture, app version and component
presence. No administrator access, HTTP requests, logs or network identifiers.
  --full           Include local routes, DNS and AutoTurn PF rules; requires sudo.
  --network-check  Send direct HTTPS probes to example.com and www.apple.com.
Flags are independent. Nothing is uploaded. Review the report before sharing.
HELP
}
flag() { if test "$1" = yes; then printf 'yes\n'; else printf 'no\n'; fi; }
present() { if test -f "$1"; then printf 'yes\n'; else printf 'no\n'; fi; }
bundle_value() {
  local value
  value=$(/usr/libexec/PlistBuddy -c "Print :$1" "$2" 2>/dev/null) || value=
  # Do not echo arbitrary free text, even from a broken/replaced bundle.
  case "$value" in ''|*[!0-9.]*) printf 'unknown\n';; *) printf '%s\n' "$value";; esac
}
summary() {
  local app='/Applications/AutoTurn.app/Contents' support='/Library/Application Support/AutoTurn'
  printf 'AutoTurn local diagnostic\n'
  printf 'macOS: %s\n' "$(/usr/bin/sw_vers -productVersion)"
  printf 'Architecture: %s\n' "$(/usr/bin/uname -m)"
  printf 'App version: %s\n' "$(bundle_value CFBundleShortVersionString "$app/Info.plist")"
  printf 'App build: %s\n' "$(bundle_value CFBundleVersion "$app/Info.plist")"
  printf 'Bundled helper present: %s\n' "$(present "$app/Library/LaunchServices/AutoTurnHelper")"
  printf 'Installed helper present: %s\n' "$(present "$support/AutoTurnHelper")"
  printf 'LaunchDaemon plist present: %s\n' "$(present '/Library/LaunchDaemons/ru.hl100.autoturn.helper.plist')"
  printf 'Bundled AWG engine present: %s\n' "$(present "$app/Resources/amneziawg-go")"
  printf 'Bundled routing core present: %s\n' "$(present "$app/Resources/routing-core")"
  printf 'Full local network details requested: %s\n' "$(flag "$1")"
  printf 'External HTTPS probes requested: %s\n' "$(flag "$2")"
}
full_diagnostics() {
  printf '\n=== Local routes ===\n'; /usr/sbin/netstat -rn || printf 'Unavailable\n'
  printf '\n=== DNS ===\n'; /usr/sbin/scutil --dns || printf 'Unavailable\n'
  printf '\n=== PF status ===\n'; /usr/bin/sudo /sbin/pfctl -s info || printf 'Unavailable\n'
  printf '\n=== AutoTurn PF anchor ===\n'; /usr/bin/sudo /sbin/pfctl -a com.apple/autoturn -sr || printf 'Unavailable\n'
}
network_checks() {
  local target
  printf '\n=== External HTTPS probes (system route, bypassing proxy settings) ===\n'
  for target in https://example.com https://www.apple.com/library/test/success.html; do
    printf '%s: ' "$target"
    if ! /usr/bin/curl -q -4 -s -I --noproxy '*' --connect-timeout 3 --max-time 7 \
        --output /dev/null --write-out 'HTTP %{http_code}' "$target"; then printf ' (request failed)'; fi
    printf '\n'
  done
}
main() {
  local full=no network=no opt dir output
  for opt in "$@"; do
    case "$opt" in
      --full) full=yes;; --network-check) network=yes;; --help|-h) usage; return 0;;
      *) printf 'Unknown option: %s\n' "$opt" >&2; usage >&2; return 2;;
    esac
  done
  if test "$(/usr/bin/uname -s)" != Darwin; then printf 'Run this script on macOS.\n' >&2; return 1; fi
  if test "$full" = yes; then
    printf 'Private: --full records local addresses, DNS names and firewall rules. Do not post this report publicly. Administrator access is for reading PF only.\n' >&2
    authorize_pf || return 1
  fi
  if test "$network" = yes; then
    printf 'Network check: HTTPS requests to example.com and www.apple.com expose your current exit IP to those sites.\n' >&2
  fi
  umask 077
  dir=$(/usr/bin/mktemp -d "${HOME:?}/Desktop/AutoTurn-diag.XXXXXXXX") || return 1
  output="$dir/report.txt"
  {
    summary "$full" "$network"
    if test "$full" = yes; then full_diagnostics; fi
    if test "$network" = yes; then network_checks; fi
  } > "$output" 2>&1
  printf 'Saved locally: %s\nReview before sharing. Nothing was uploaded.\n' "$output"
}
authorize_pf() { /usr/bin/sudo -v; }
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
