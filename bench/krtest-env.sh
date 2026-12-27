# Source me: environment for the throw-away hang-repro profile (own COLIMA_HOME, never ~/.colima).
lab=$HOME/projects/vmm-lab
export COLIMA_HOME=$HOME/.krtest-home P=krtest
export KRUN_FS_NOTIFY=1 PATH=$lab/notify-bin:$lab/bin:$lab/lima/_output/bin:$PATH DYLD_LIBRARY_PATH=$lab/lib KRUN_LAB_LIB=$lab/lib KRUN_HALT_POLL_US=0
export DOCKER_HOST=unix://$COLIMA_HOME/$P/docker.sock
export INST=$COLIMA_HOME/_lima/colima-$P NET=$COLIMA_HOME/_lima/_networks/user-v2
export OUT=$lab/results/hang-repro
mkdir -p "$COLIMA_HOME" "$OUT"
# Only processes of the test home; never the daily profile's.
tpids() { pgrep -f "$COLIMA_HOME" | while read -r p; do echo "$p $(ps -o comm= -p "$p")"; done; }
