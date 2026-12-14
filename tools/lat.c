// Per-operation latency on a FUSE/virtio-fs mount. Usage: lat <dir> [iterations] [test]
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <time.h>
#include <unistd.h>

static long n = 20000;
static double *samples;

static double now_us(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

static int cmp(const void *a, const void *b) {
  double x = *(const double *)a, y = *(const double *)b;
  return x < y ? -1 : x > y;
}

static void report(const char *name, long count) {
  double sum = 0;
  for (long i = 0; i < count; i++) sum += samples[i];
  qsort(samples, count, sizeof(double), cmp);
  printf("%-16s n=%-6ld mean=%7.1f p50=%7.1f p90=%7.1f p99=%7.1f us\n", name, count, sum / count,
         samples[count / 2], samples[count * 9 / 10], samples[count * 99 / 100]);
}

static const char *only;

#define MEASURE(name, count, setup, op)                                                            \
  do {                                                                                             \
    if (only && strcmp(only, name)) break;                                                         \
    for (long i = 0; i < (count); i++) {                                                           \
      setup;                                                                                       \
      double t0 = now_us();                                                                        \
      op;                                                                                          \
      samples[i] = now_us() - t0;                                                                  \
    }                                                                                              \
    report(name, count);                                                                           \
  } while (0)

int main(int argc, char **argv) {
  if (argc < 2) return 2;
  if (argc > 2) n = atol(argv[2]);
  if (argc > 3) only = argv[3];
  const char *dir = argv[1];
  samples = calloc(n, sizeof(double));
  char file[4096], missing[4096], fresh[4096], buf[4096];
  snprintf(file, sizeof file, "%s/file-0", dir);
  snprintf(missing, sizeof missing, "%s/does-not-exist", dir);
  struct stat st;
  struct statx stx;
  struct statfs sfs;

  MEASURE("getpid", n, , getpid());
  MEASURE("stat_cached", n, , stat(file, &st));
  MEASURE("getattr", n, , statx(AT_FDCWD, file, AT_STATX_FORCE_SYNC, STATX_BASIC_STATS, &stx));
  MEASURE("lookup_missing", n, , stat(missing, &st));
  MEASURE("statfs", n, , statfs(dir, &sfs));
  MEASURE("open_close", n, , close(open(file, O_RDONLY)));
  MEASURE("open_read_close", n, , {
    int fd = open(file, O_RDONLY);
    if (read(fd, buf, sizeof buf) < 0) perror("read");
    close(fd);
  });
  // Files created on the host beforehand: file-0 .. file-(n-1); first stat is a LOOKUP.
  MEASURE("lookup_fresh", n, snprintf(fresh, sizeof fresh, "%s/file-%ld", dir, i + 1),
          stat(fresh, &st));
  return 0;
}
