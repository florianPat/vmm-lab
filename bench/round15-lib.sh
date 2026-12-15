# shellcheck shell=bash
# Sourced by round15-*.sh: fair krun start timing (stop/status outside the window) with a call-timing shim,
# and a timed stop that reports whether krunkit exited on its own or was killed. Results in results/round15.
export R14_RESULTS=${R14_RESULTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/results/round15}
. "$(dirname "${BASH_SOURCE[0]}")/round14-lib.sh"
r15=$r14
mkdir -p "$r15/raw"
inst=~/.colima/_lima/colima-krun

# Shim that logs start, end and argv of every limactl/lima/docker call colima makes (to $r15/raw/calls-<label>.log).
shim=$r15/raw/shim
mk_shim() {
  local c real
  mkdir -p "$shim"
  for c in limactl lima docker; do
    real=$(PATH=$lab/bin:$lab/lima/_output/bin:$PATH command -v $c)
    cat >"$shim/$c" <<EOF
#!/bin/bash
t0=\$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
"$real" "\$@"; rc=\$?
echo "\$t0 \$(perl -MTime::HiRes=time -e 'printf "%.3f", time') $c \$*" | cut -c1-200 >>"\${SHIM_LOG:-/dev/null}"
exit \$rc
EOF
    chmod +x "$shim/$c"
  done
}

# Fair start: the timed window is `colima start krun` until `docker info` answers; krun_down, context restore
# and checks are outside. SHIM=1 adds the call-timing shim (costs ~10 ms per call, so not for the medians).
krun_up15() { # label
  local s e p=$lab/notify-bin:$lab/bin:$lab/lima/_output/bin:$PATH
  colima status krun >/dev/null 2>&1 && krun_stop15 "$1"
  krun_down
  [[ ${SHIM:-} == 1 ]] && { mk_shim; p=$shim:$p; export SHIM_LOG=$r15/raw/calls-$1.log; : >"$SHIM_LOG"; }
  export DYLD_LIBRARY_PATH=$lab/lib KRUN_LAB_LIB=$lab/lib KRUN_HALT_POLL_US=0 KRUN_FS_NOTIFY=1 \
    KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 KRUN_BALLOON_REPLACE=1
  s=$(mono)
  PATH=$p colima start krun 2>&1 |
    python3 -u -c 'import sys,time;[print("%.3f %s"%(time.time(),l),end="") for l in sys.stdin]' >"$r15/raw/colima-$1.log"
  until docker --context colima-krun info >/dev/null 2>&1; do sleep 0.05; done
  e=$(mono)
  echo "$1,$(python3 "$lab/bench/round15-phases.py" "$inst" "$r15/raw/colima-$1.log")" >>"$r15/phases.csv"
  unset SHIM_LOG
  docker context use desktop-linux >/dev/null
  echo "krun,start_s,$(python3 -c "print('%.2f' % ($e - $s))"),$1,$(power_src)" | tee -a "$r15/start.csv"
}

# Timed stop: seconds, and "clean" when krunkit exited on its own, "killed" when the driver killed it.
krun_stop15() { # label
  local s e n0 res
  n0=$(grep -c 'signal: killed' "$inst/driver.stderr.log")
  s=$(mono)
  PATH=$lab/bin:$lab/lima/_output/bin:$PATH colima stop krun >"$r15/raw/stop-$1.log" 2>&1
  e=$(mono)
  res=clean; (( $(grep -c 'signal: killed' "$inst/driver.stderr.log") > n0 )) && res=killed
  echo "krun,stop_s,$(python3 -c "print('%.2f' % ($e - $s))"),$1,$res" | tee -a "$r15/stop.csv"
}
