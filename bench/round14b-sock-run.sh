#!/usr/bin/env bash
# Usage: round14b-sock-run.sh  -- S1 on krun: portForwarder ssh (as configured) vs grpc in colima.yaml. Per variant:
# round14b-sock.sh with Lando started, then round7-http.sh (HTTP through the forwarded ports). colima.yaml comes back
# from results/round14b/backup at the end (cmp checked). Results: sock.csv, http.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
yaml=~/.colima/krun/colima.yaml
restore_yaml() { cp -p "$r14/backup/colima.yaml" "$yaml"; cmp -s "$r14/backup/colima.yaml" "$yaml" && echo "# colima.yaml restored, identical" | tee -a "$r14/engine.log"; }
trap restore_yaml EXIT
for fw in ssh grpc; do
  sed -i '' "s/^portForwarder: .*/portForwarder: $fw/" "$yaml"
  krun_up "sock-$fw"
  echo "# forwarder $fw: hostagent env $(ps eww -p "$(pgrep -f 'limactl hostagent .*colima-krun' | head -1)" | tr ' ' '\n' | grep -c '^LIMA_SSH_PORT_FORWARDER=true') x LIMA_SSH_PORT_FORWARDER=true, ssh -L processes $(pgrep -f 'ssh .*-L' | wc -l | tr -d ' ')" | tee -a "$r14/engine.log"
  lando_e krun start >"$r14/raw/lando-start-sock-$fw.log" 2>&1; lando_check "lando start sock-$fw"
  LANDO=1 "$here/round14b-sock.sh" krun "sock-$fw"
  lando_e krun stop >>"$r14/raw/lando-start-sock-$fw.log" 2>&1; lando_check "lando stop sock-$fw"
  "$here/round7-http.sh" colima-krun "sock-$fw" 2>/dev/null | grep ',host,' | tee -a "$r14/http.csv"
  # long-lived connections: 1 GiB through the forwarded port, 2 GiB container to Mac
  "$here/round14b-net.sh" krun "sock-$fw" local 2>/dev/null | grep -E "mac_to_ctr|ctr_to_mac"
done
restore_yaml
krun_down
