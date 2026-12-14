# Sourced by the round12-*.sh scripts: round 11's krun start/stop (recommended config, --activate=false, colima.yaml
# restored) with results in results/round12.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/round11-lib.sh"
r8=$lab/results/round12
r11=$r8
r12=$r8
mkdir -p "$r12/backup"
krun_pid() { pgrep -f 'bin/krunkit .*colima-krun' | head -1; }
