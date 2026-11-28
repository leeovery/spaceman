# Usage: frameat.py <log> <film: native|shown> <uptime>... : prints the index of the last frame shown at or before each time.
import sys, bisect
log, film, times = sys.argv[1], sys.argv[2], [float(t) for t in sys.argv[3:]]
stamps = [float(l.split()[0]) for l in open(log) if f" {film} frame " in l and l.split()[-1].isdigit() and len(l.split()) == 4]
for t in times:
    i = bisect.bisect_right(stamps, t) - 1
    print(t, i, f"{stamps[i]:.4f}" if i >= 0 else "-")
