#!/usr/bin/env python3
"""Usage: weakmac-hostload.py <procs> <iterations>  -- CPU-bound host job: <procs> processes each counting to
<iterations> (0 = until killed); prints the wall time. Start it under taskpolicy -c background for the E-cores."""
import multiprocessing as mp, sys, time


def work(n):
    x = i = 0
    while n == 0 or i < n:
        x += i; i += 1


if __name__ == "__main__":
    procs, n = int(sys.argv[1]), int(sys.argv[2])
    s = time.monotonic()
    ps = [mp.Process(target=work, args=(n,)) for _ in range(procs)]
    for p in ps: p.start()
    for p in ps: p.join()
    print(f"{time.monotonic() - s:.2f}")
