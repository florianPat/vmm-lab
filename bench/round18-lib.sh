# shellcheck shell=bash
# Sourced by the round18-*.sh scripts (and, through R14_LIB, by the round14-*.sh scripts they run): the round 14
# helpers with results in results/round18 and a third engine, vz: a throw-away profile of the Homebrew Colima
# (vmType vz, virtiofs) in its own COLIMA_HOME, so ~/.colima is not touched.
export R14_RESULTS R14_LIB=round18-lib.sh VZ_COLIMA_HOME=${VZ_COLIMA_HOME:?set to the COLIMA_HOME of the vz profile}
R14_RESULTS=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/results/round18
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/round14-lib.sh"
mkdir -p "$r14/raw"

# Homebrew colima and limactl first: $lab/bin holds the lab colima.
vzc() { COLIMA_HOME=$VZ_COLIMA_HOME PATH=/opt/homebrew/bin:$PATH /opt/homebrew/bin/colima "$@"; }
zdocker() { docker --context colima-vz "$@"; }
vz_pid() { pgrep -f 'com.apple.Virtualization.VirtualMachine' | head -1; }
vz_up() { # [label]: colima start until docker info answers -> start.csv
  local s e
  vz_down
  s=$(mono)
  vzc start vz --activate=false >"$r14/raw/vz-start.log" 2>&1 || { tail -5 "$r14/raw/vz-start.log" >&2; return 1; }
  zdocker info >/dev/null
  e=$(mono)
  echo "vz,vm_start_s,$(python3 -c "print('%.2f' % ($e - $s))"),${1:-},$(power_src)" | tee -a "$r14/start.csv"
  echo "# vz: $(zdocker info --format '{{.NCPU}} CPU {{.MemTotal}} B {{.OperatingSystem}} {{.ServerVersion}}'); vm pid $(vz_pid) ($(pgrep -f com.apple.Virtualization.VirtualMachine | wc -l | tr -d ' ') VZ VMs); mount $(vzc ssh -p vz -- sh -c "mount | grep ' $HOME '" | cut -d' ' -f1,5); context $(docker context show)" | tee -a "$r14/engine.log" >&2
}
vz_down() {
  local _
  for _ in 1 2 3; do
    vzc stop vz >/dev/null 2>&1 || true
    vzc status vz >/dev/null 2>&1 || break
  done
}

ctx_of() { case $1 in krun) echo colima-krun ;; vz) echo colima-vz ;; *) echo desktop-linux ;; esac; }
eng_up() {
  case $1 in
    krun) vmm_down; vz_down; krun_up "${@:2}" ;;
    vmm) krun_down; vz_down; vmm_up "${@:2}" ;;
    vz) krun_down; vmm_down; vz_up "${@:2}" ;;
  esac
}
eng_down() { case $1 in krun) krun_down ;; vmm) vmm_down ;; vz) vz_down ;; esac; }
all_down() { krun_down; vmm_down; vz_down; }
eng_pid() { case $1 in krun) krun_pid ;; vmm) vmm_pid ;; vz) vz_pid ;; esac; }
guest_free() { case $1 in krun) kssh free -m ;; vmm) vdocker run --rm alpine free -m ;; vz) vzc ssh -p vz -- free -m ;; esac; }
vm_pids() {
  case $1 in
    krun) { pgrep -f 'bin/krunkit .*colima-krun'; pgrep -f 'colima-krun'; pgrep -f '\.colima/krun/'; } | sort -u ;;
    vz) pgrep -f "com.apple.Virtualization.VirtualMachine|$VZ_COLIMA_HOME" | sort -u ;;
    *) pgrep -f '/Applications/Docker.app/Contents/' | sort -u ;;
  esac
}
