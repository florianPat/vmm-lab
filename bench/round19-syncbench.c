// syncbench PATH MODE ROUNDS SPAN_MB [LABEL]: 4 KiB pwrite + MODE (fsync | fdatasync | none) at random 4 KiB slots
// of the first SPAN_MB of PATH, as the virtio-blk worker does for a write followed by a guest FLUSH (round 19).
// PATH should be written and cached beforehand for the "preallocated, cached" case.
// CSV: label,mode,rounds,total_p50_us,total_p99_us,sync_p50_us,sync_p99_us,sync_mean_us
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// Exported by libSystem but not declared in the macOS SDK headers.
int fdatasync(int);

static double now_us(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e3; }
static int cmp(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return (x > y) - (x < y); }
static double pct(double *v, int n, double p) { return v[(int)(p * (n - 1))]; }

int main(int argc, char **argv) {
    if (argc < 5) { fprintf(stderr, "usage: %s PATH fsync|fdatasync|none ROUNDS SPAN_MB [LABEL]\n", argv[0]); return 2; }
    const char *mode = argv[2];
    int rounds = atoi(argv[3]);
    long slots = atol(argv[4]) * 256;
    int fd = open(argv[1], O_RDWR);
    if (fd < 0) { perror("open"); return 1; }
    char buf[4096];
    double *tot = malloc(rounds * sizeof(double)), *syn = malloc(rounds * sizeof(double)), sum = 0;
    srandom(getpid());
    for (int i = 0; i < rounds; i++) {
        memset(buf, i, sizeof buf);
        double t0 = now_us();
        if (pwrite(fd, buf, sizeof buf, (random() % slots) * 4096) != sizeof buf) { perror("pwrite"); return 1; }
        double t1 = now_us();
        int r = 0;
        if (!strcmp(mode, "fsync")) r = fsync(fd);
        else if (!strcmp(mode, "fdatasync")) r = fdatasync(fd);
        if (r) { perror(mode); return 1; }
        double t2 = now_us();
        tot[i] = t2 - t0; syn[i] = t2 - t1; sum += syn[i];
    }
    qsort(tot, rounds, sizeof(double), cmp);
    qsort(syn, rounds, sizeof(double), cmp);
    printf("%s,%s,%d,%.1f,%.1f,%.1f,%.1f,%.1f\n", argc > 5 ? argv[5] : "", mode, rounds, pct(tot, rounds, .5),
           pct(tot, rounds, .99), pct(syn, rounds, .5), pct(syn, rounds, .99), sum / rounds);
    return 0;
}
