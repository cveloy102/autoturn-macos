#!/bin/bash
# Offline fixture: the optional privileged/network paths are replaced by sentinels.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/scripts/collect-diagnostics.sh"
scratch=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/autoturn-diag-test.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch/home"
mkdir -p "$HOME/Desktop"
authorize_pf() { printf 'authorize\n' >> "$scratch/calls"; }
full_diagnostics() { printf 'full\n' >> "$scratch/calls"; printf 'PRIVATE_FIXTURE\n'; }
network_checks() { printf 'network\n' >> "$scratch/calls"; printf 'PROBE_FIXTURE\n'; }
run_case() {
  local name=$1 expected=$2 report
  shift 2
  : > "$scratch/calls"
  main "$@" > "$scratch/out" 2>"$scratch/warnings"
  report=$(sed -n 's/^Saved locally: //p' "$scratch/out")
  test -f "$report" && test "$(/usr/bin/stat -f '%Lp' "$report")" = 600
  test "$(/usr/bin/stat -f '%Lp' "$(dirname "$report")")" = 700
  test "$(paste -sd, "$scratch/calls")" = "$expected"
  if [[ "$expected" == *full* ]]; then grep -q '^PRIVATE_FIXTURE$' "$report"; grep -q 'Do not post' "$scratch/warnings"; fi
  if [[ "$expected" == *network* ]]; then grep -q '^PROBE_FIXTURE$' "$report"; grep -q 'expose your current exit IP' "$scratch/warnings"; fi
  if [[ -z "$expected" ]]; then
    # Positive field allowlist, not a blacklist of known IPs/hostnames.
    awk 'NR==1 && $0=="AutoTurn local diagnostic"{next}
      /^(macOS|App version|App build): ([0-9.]+|unknown)$/{next}
      /^Architecture: (x86_64|arm64)$/{next}
      /^(Bundled helper present|Installed helper present|LaunchDaemon plist present|Bundled AWG engine present|Bundled routing core present): (yes|no)$/{next}
      /^(Full local network details requested|External HTTPS probes requested): no$/{next}
      {exit 1} END{if(NR!=12) exit 1}' "$report"
    test ! -s "$scratch/warnings"
  fi
  printf 'PASS diagnostics: %s\n' "$name"
}
run_case minimal ''
run_case full-only 'authorize,full' --full
run_case network-only 'network' --network-check
run_case both 'authorize,full,network' --network-check --full
: > "$scratch/calls"
count=$(find "$HOME/Desktop" -type f | wc -l)
main --help > /dev/null
if main --unknown-option >/dev/null 2>&1; then exit 1; fi
test "$count" = "$(find "$HOME/Desktop" -type f | wc -l)" && test ! -s "$scratch/calls"
printf 'PASS diagnostics: help and invalid flags collect nothing\n'
