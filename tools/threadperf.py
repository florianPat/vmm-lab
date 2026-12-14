#!/usr/bin/env python3
"""Usage: threadperf.py <pid> <seconds> [label]
Per thread group of one process over a window: % of a core, share of that time on P- vs E-cores, average clock
(cycles / run time) per core type, and base/current scheduling priority (QoS: 47 user-interactive, 37 user-initiated,
31 default, 20 utility, 4 background). Uses proc_pidinfo PROC_PIDTHREADCOUNTS (34, xnu private, macOS 14+)."""
import ctypes, struct, sys, time

lib = ctypes.CDLL("/usr/lib/libproc.dylib")
LISTTHREADIDS, THREADID64INFO, THREADCOUNTS = 28, 15, 34
TICK_NS = 125 / 3  # mach_absolute_time unit on Apple Silicon


class ThreadInfo(ctypes.Structure):
    _fields_ = [("user", ctypes.c_uint64), ("system", ctypes.c_uint64), ("cpu_usage", ctypes.c_int32),
                ("policy", ctypes.c_int32), ("run_state", ctypes.c_int32), ("flags", ctypes.c_int32),
                ("sleep_time", ctypes.c_int32), ("curpri", ctypes.c_int32), ("priority", ctypes.c_int32),
                ("maxpriority", ctypes.c_int32), ("name", ctypes.c_char * 64)]


def snap(pid):
    ids = (ctypes.c_uint64 * 4096)()
    n = lib.proc_pidinfo(pid, LISTTHREADIDS, 0, ids, ctypes.sizeof(ids)) // 8
    out = {}
    for tid in ids[:n]:
        ti = ThreadInfo()
        buf = ctypes.create_string_buffer(8 + 40 * 2)
        if lib.proc_pidinfo(pid, THREADID64INFO, ctypes.c_uint64(tid), ctypes.byref(ti), ctypes.sizeof(ti)) <= 0:
            continue
        if lib.proc_pidinfo(pid, THREADCOUNTS, ctypes.c_uint64(tid), buf, ctypes.sizeof(buf)) <= 0:
            continue
        v = struct.unpack("HHI" + "Q" * 10, buf.raw)[3:]
        # per perflevel: cycles, run time in ns (user + system)
        out[tid] = (ti.name.decode(errors="replace") or "unnamed", ti.priority, ti.curpri,
                    v[1], (v[2] + v[3]) * TICK_NS, v[6], (v[7] + v[8]) * TICK_NS)
    return out


def group(name):
    for p in ("fc_vcpu", "vcpu", "fs worker"):
        if name.startswith(p):
            return p
    return name


if __name__ == "__main__":
    pid, secs = int(sys.argv[1]), float(sys.argv[2])
    label = sys.argv[3] if len(sys.argv) > 3 else str(pid)
    a = snap(pid)
    time.sleep(secs)
    b = snap(pid)
    g = {}
    for tid, (name, pri, cur, pc, pt, ec, et) in b.items():
        _, _, _, pc0, pt0, ec0, et0 = a.get(tid, (0, 0, 0, 0, 0, 0, 0))
        s = g.setdefault(group(name), [0, 0, 0, 0, set(), set(), 0])
        s[0] += pc - pc0; s[1] += pt - pt0; s[2] += ec - ec0; s[3] += et - et0
        s[4].add(pri); s[5].add(cur); s[6] += 1
    print("label,thread,n,cpu_pct,on_P_pct,P_GHz,E_GHz,base_pri,cur_pri")
    for name, (pc, pt, ec, et, pri, cur, n) in sorted(g.items(), key=lambda x: -(x[1][1] + x[1][3])):
        tot = pt + et
        if tot < 1e6:
            continue
        print(f"{label},{name},{n},{100 * tot / 1e9 / secs:.1f},{100 * pt / tot:.0f},"
              f"{pc / pt if pt else 0:.2f},{ec / et if et else 0:.2f},"
              f"{'/'.join(map(str, sorted(pri)))},{'/'.join(map(str, sorted(cur)))}")
