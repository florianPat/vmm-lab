// Usage: round32-ops <dir> [n]   mean and p50 us per file operation in <dir> (one thread), the calls npm and rm -rf make
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
static double *t;
static int cmp(const void *a, const void *b) { double d = *(double *)a - *(double *)b; return d < 0 ? -1 : d > 0; }
static double now(void) { struct timespec s; clock_gettime(CLOCK_MONOTONIC, &s); return s.tv_sec * 1e6 + s.tv_nsec / 1e3; }
#define OP(name, call) do { for (int i = 0; i < n; i++) { snprintf(p, sizeof p, "%s/d%d/f%d", argv[1], i / 50, i); double s = now(); \
  if ((call) < 0) { fprintf(stderr, "%s %s: %s\n", name, p, strerror(errno)); return 1; } t[i] = now() - s; } \
  double m = 0; for (int i = 0; i < n; i++) m += t[i] / n; qsort(t, n, sizeof *t, cmp); printf("%s,%.2f,%.2f\n", name, m, t[n / 2]); } while (0)
int main(int argc, char **argv) {
  int n = argc > 2 ? atoi(argv[2]) : 5000; char p[4096], buf[4096] = {1}; struct stat st;
  t = malloc(n * sizeof *t);
  for (int i = 0; i <= (n - 1) / 50; i++) { snprintf(p, sizeof p, "%s/d%d", argv[1], i); if (mkdir(p, 0755)) { perror(p); return 1; } }
  OP("stat_missing", stat(p, &st) < 0 && errno == ENOENT ? 0 : -1);
  double c = 0, w = 0, cl = 0;
  for (int i = 0; i < n; i++) {
    snprintf(p, sizeof p, "%s/d%d/f%d", argv[1], i / 50, i); double a = now();
    int f = open(p, O_CREAT | O_EXCL | O_WRONLY, 0644); double b = now(); if (f < 0) { perror(p); return 1; }
    if (write(f, buf, sizeof buf) != sizeof buf) { perror("write"); return 1; } double d = now(); if (close(f)) { perror("close"); return 1; }
    c += b - a; w += d - b; cl += now() - d;
  }
  printf("create,%.2f,\nwrite4k,%.2f,\nclose,%.2f,\n", c / n, w / n, cl / n);
  OP("stat", stat(p, &st));
  OP("chmod", chmod(p, 0755));
  OP("unlink", unlink(p));
  double s = now();
  for (int i = 0; i <= (n - 1) / 50; i++) { snprintf(p, sizeof p, "%s/d%d", argv[1], i); if (rmdir(p)) { perror(p); return 1; } }
  printf("rmdir,%.2f,\n", (now() - s) / ((n - 1) / 50 + 1));
}
