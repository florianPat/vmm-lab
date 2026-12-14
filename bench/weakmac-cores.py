#!/usr/bin/env python3
"""Usage: weakmac-cores.py [seconds]  -- busy % per host core over a window (host_processor_info).
Prints one line: cpu0..cpuN busy %, then the E-core (perflevel1) and P-core (perflevel0) sums."""
import ctypes, subprocess, sys, time

lib = ctypes.CDLL("/usr/lib/libSystem.dylib")
lib.mach_host_self.restype = ctypes.c_uint


def ticks():
    n, info, cnt = ctypes.c_uint(), ctypes.POINTER(ctypes.c_int)(), ctypes.c_uint()
    assert lib.host_processor_info(lib.mach_host_self(), 2, ctypes.byref(n), ctypes.byref(info), ctypes.byref(cnt)) == 0
    # PROCESSOR_CPU_LOAD_INFO: user, system, idle, nice per cpu
    return [[info[i * 4 + j] for j in range(4)] for i in range(n.value)]


secs = float(sys.argv[1]) if len(sys.argv) > 1 else 5
a = ticks(); time.sleep(secs); b = ticks()
busy = []
for x, y in zip(a, b):
    d = [y[j] - x[j] for j in range(4)]
    busy.append(100 * (d[0] + d[1] + d[3]) / max(1, sum(d)))
ne = int(subprocess.check_output(["sysctl", "-n", "hw.perflevel1.logicalcpu"]))
print(" ".join(f"{v:.0f}" for v in busy), f"| E(cpu0-{ne - 1}) {sum(busy[:ne]):.0f} P {sum(busy[ne:]):.0f}")
