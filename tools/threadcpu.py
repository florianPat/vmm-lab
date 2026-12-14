#!/usr/bin/env python3
"""Usage: threadcpu.py <pid> > snap.json ; threadcpu.py diff <a.json> <b.json> <seconds> <label>
CPU time per thread (by name, via proc_pidinfo) of one process; diff prints label,host_thread,<name>,<% of a core>."""
import ctypes, json, sys

PROC_PIDLISTTHREADS, PROC_PIDTHREADINFO = 6, 5


class ThreadInfo(ctypes.Structure):
    _fields_ = [("user", ctypes.c_uint64), ("system", ctypes.c_uint64), ("cpu_usage", ctypes.c_int32),
                ("policy", ctypes.c_int32), ("run_state", ctypes.c_int32), ("flags", ctypes.c_int32),
                ("sleep_time", ctypes.c_int32), ("curpri", ctypes.c_int32), ("priority", ctypes.c_int32),
                ("maxpriority", ctypes.c_int32), ("name", ctypes.c_char * 64)]


def snap(pid):
    lib = ctypes.CDLL("/usr/lib/libproc.dylib")
    ids = (ctypes.c_uint64 * 4096)()
    n = lib.proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, ids, ctypes.sizeof(ids)) // 8
    out = {}
    for tid in ids[:n]:
        ti = ThreadInfo()
        if lib.proc_pidinfo(pid, PROC_PIDTHREADINFO, ctypes.c_uint64(tid), ctypes.byref(ti), ctypes.sizeof(ti)) > 0:
            out[str(tid)] = [ti.name.decode(errors="replace") or "unnamed", ti.user + ti.system]
    return out


if sys.argv[1] == "diff":
    a, b = (json.load(open(f)) for f in sys.argv[2:4])
    secs, label = float(sys.argv[4]), sys.argv[5]
    by_name = {}
    for tid, (name, t) in b.items():
        key = "vcpu" if name.startswith("fc_vcpu") or name.startswith("vcpu") else name
        by_name[key] = by_name.get(key, 0) + t - a.get(tid, [name, 0])[1]
    for name, ns in sorted(by_name.items(), key=lambda x: -x[1]):
        print(f"{label},host_thread,{name},{100 * ns / 1e9 / secs:.2f}")
    print(f"{label},host_threads_total,all,{100 * sum(by_name.values()) / 1e9 / secs:.2f}")
else:
    json.dump(snap(int(sys.argv[1])), sys.stdout)
