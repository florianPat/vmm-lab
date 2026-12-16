// pwbench PATH OP [args]: host micro benchmark for the virtio-blk worker's pwritev (round 17).
//   pwbench PATH prealloc BYTES          F_PREALLOCATE (F_ALLOCATEALL) BYTES at the file's start, no data written
//   pwbench PATH evict                    msync(MS_SYNC|MS_INVALIDATE) over the whole file: writes back dirty pages, then
//                                        drops the file's pages from the host page cache (cold-cache runs, no sudo)
//   pwbench PATH punch OFF BYTES          F_PUNCHHOLE (as the worker does for a guest DISCARD)
//   pwbench PATH run LABEL BLOCKS ORDER FSYNC IOVCNT [START_BLOCK]
//     one pass of BLOCKS 4 KiB pwritev, block order seq|rand (random permutation, each block once), FSYNC 0|1|2
//     (none, fsync, F_FULLFSYNC after each write), the 4 KiB split into IOVCNT iovecs. Prints CSV:
//     Env: PW_SIZE bytes per write (default 4096), PW_STRIDE bytes between slots (default PW_SIZE), PW_NOCACHE=1 sets
//     F_NOCACHE on the fd, PW_ADVISE=BYTES issues F_RDADVISE for the BYTES after each write
//     (async readahead), PW_GAP_US sleeps between writes. Slot i is written at (START_BLOCK * 4096 + i * PW_STRIDE).
//   pwbench PATH fill BYTES               writes BYTES of random data with F_NOCACHE (allocated, not in the page cache)
//     label,blocks,order,fsync,iovcnt,pw_p50_us,pw_p90_us,pw_p99_us,pw_mean_us,fs_p50_us,fs_p99_us
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

static uint64_t now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
static int cmp(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return x < y ? -1 : x > y;
}
static double pct(uint64_t *v, long n, double p) {
    long i = (long)(n * p);
    return v[i < n ? i : n - 1] / 1000.0;
}

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    int fd = open(argv[1], O_RDWR | O_CREAT, 0600);
    if (fd < 0) { perror("open"); return 1; }
    if (!strcmp(argv[2], "prealloc")) {
        fstore_t st = {F_ALLOCATECONTIG | F_ALLOCATEALL, F_PEOFPOSMODE, 0, atoll(argv[3]), 0};
        if (fcntl(fd, F_PREALLOCATE, &st) < 0) {
            st.fst_flags = F_ALLOCATEALL;
            if (fcntl(fd, F_PREALLOCATE, &st) < 0) { perror("F_PREALLOCATE"); return 1; }
        }
        printf("preallocated %lld\n", (long long)st.fst_bytesalloc);
        return 0;
    }
    long wsize = getenv("PW_SIZE") ? atol(getenv("PW_SIZE")) : 4096;
    long stride = getenv("PW_STRIDE") ? atol(getenv("PW_STRIDE")) : wsize;
    long advise = getenv("PW_ADVISE") ? atol(getenv("PW_ADVISE")) : 0;
    long gap = getenv("PW_GAP_US") ? atol(getenv("PW_GAP_US")) : 0;
    if (getenv("PW_NOCACHE") && atoi(getenv("PW_NOCACHE"))) fcntl(fd, F_NOCACHE, 1);
    if (!strcmp(argv[2], "fill")) {
        long n = atol(argv[3]);
        char *b;
        if (posix_memalign((void **)&b, 16384, 1 << 20)) return 1;
        arc4random_buf(b, 1 << 20);
        fcntl(fd, F_NOCACHE, 1);
        for (long o = 0; o < n; o += 1 << 20)
            if (pwrite(fd, b, 1 << 20, o) != 1 << 20) { perror("fill"); return 1; }
        fcntl(fd, F_FULLFSYNC);
        return 0;
    }
    if (!strcmp(argv[2], "evict")) {
        off_t len = lseek(fd, 0, SEEK_END);
        for (off_t o = 0; o < len; o += 1L << 30) {
            size_t n = len - o < (1L << 30) ? len - o : 1L << 30;
            void *m = mmap(NULL, n, PROT_READ, MAP_SHARED, fd, o);
            if (m == MAP_FAILED) { perror("mmap"); return 1; }
            if (msync(m, n, MS_SYNC | MS_INVALIDATE)) { perror("msync"); return 1; }
            munmap(m, n);
        }
        return 0;
    }
    if (!strcmp(argv[2], "punch")) {
        fpunchhole_t ph = {0, 0, atoll(argv[3]), atoll(argv[4])};
        if (fcntl(fd, F_PUNCHHOLE, &ph) < 0) { perror("F_PUNCHHOLE"); return 1; }
        return 0;
    }
    if (argc < 8) return 2;
    const char *label = argv[3], *order = argv[5];
    long blocks = atol(argv[4]), start = argc > 8 ? atol(argv[8]) : 0;
    int dosync = atoi(argv[6]), iovcnt = atoi(argv[7]);
    long *idx = malloc(blocks * sizeof *idx);
    uint64_t *pw = malloc(blocks * sizeof *pw), *fs = malloc(blocks * sizeof *fs);
    char *buf;
    if (posix_memalign((void **)&buf, 16384, wsize)) return 1;
    arc4random_buf(buf, wsize);
    for (long i = 0; i < blocks; i++) idx[i] = i;
    if (!strcmp(order, "rand"))
        for (long i = blocks - 1; i > 0; i--) {
            long j = arc4random_uniform((uint32_t)i + 1), t = idx[i];
            idx[i] = idx[j], idx[j] = t;
        }
    struct iovec iov[64];
    for (int k = 0; k < iovcnt; k++) iov[k] = (struct iovec){buf + k * (wsize / iovcnt), wsize / iovcnt};
    for (long i = 0; i < blocks; i++) {
        off_t off = (off_t)start * 4096 + (off_t)idx[i] * stride;
        uint64_t t0 = now();
        if (pwritev(fd, iov, iovcnt, off) != wsize) { perror("pwritev"); return 1; }
        uint64_t t1 = now();
        if (dosync && (dosync == 2 ? fcntl(fd, F_FULLFSYNC) : fsync(fd))) { perror("fsync"); return 1; }
        pw[i] = t1 - t0, fs[i] = now() - t1;
        if (advise) {
            struct radvisory ra = {off + wsize, (int)advise};
            fcntl(fd, F_RDADVISE, &ra);
        }
        if (gap) usleep(gap);
    }
    double mean = 0;
    for (long i = 0; i < blocks; i++) mean += pw[i];
    mean /= blocks * 1000.0;
    qsort(pw, blocks, sizeof *pw, cmp);
    qsort(fs, blocks, sizeof *fs, cmp);
    printf("%s,%ld,%s,%d,%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f\n", label, blocks, order, dosync, iovcnt, pct(pw, blocks, .5),
           pct(pw, blocks, .9), pct(pw, blocks, .99), mean, dosync ? pct(fs, blocks, .5) : 0, dosync ? pct(fs, blocks, .99) : 0);
    close(fd);
    return 0;
}
