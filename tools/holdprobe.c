// Usage: holdprobe <interval_ms> <seconds> <file>...
// Opens and mmaps (8 KiB, MAP_SHARED) each file once, then logs with CLOCK_REALTIME every change of what the
// open fd shows: fstat size/mtime, pread at offset 0, and the mapping's first bytes of page 0 and page 1.
#include <errno.h>
#include <fcntl.h>
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define MAXF 16
static sigjmp_buf jb;
static void onbus(int s) { (void)s; siglongjmp(jb, 1); }

static void head(const char *p, char *out) {
  int i;
  for (i = 0; i < 8; i++) out[i] = (p[i] >= 32 && p[i] < 127) ? p[i] : '.';
  out[8] = 0;
}

static void map_head(volatile const char *m, char *out) {
  char buf[8];
  if (sigsetjmp(jb, 1)) { strcpy(out, "SIGBUS"); return; }
  for (int i = 0; i < 8; i++) buf[i] = m[i];
  head(buf, out);
}

int main(int argc, char **argv) {
  if (argc < 4) return 2;
  int ms = atoi(argv[1]), secs = atoi(argv[2]), n = argc - 3;
  int fd[MAXF];
  char *map[MAXF], last[MAXF][160];
  struct sigaction sa = {0};
  sa.sa_handler = onbus;
  sigaction(SIGBUS, &sa, NULL);
  setvbuf(stdout, NULL, _IOLBF, 0);
  for (int i = 0; i < n; i++) {
    fd[i] = open(argv[3 + i], O_RDONLY);
    if (fd[i] < 0) { perror(argv[3 + i]); return 1; }
    map[i] = mmap(NULL, 8192, PROT_READ, MAP_SHARED, fd[i], 0);
    if (map[i] == MAP_FAILED) { perror("mmap"); return 1; }
    last[i][0] = 0;
  }
  struct timespec t0, t;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  for (;;) {
    for (int i = 0; i < n; i++) {
      struct stat st = {0};
      char rbuf[8] = {0}, r[9], m0[9], m1[9], line[160], fs[24] = "", rs[24] = "";
      if (fstat(fd[i], &st)) snprintf(fs, sizeof fs, "fstat:%s ", strerror(errno));
      ssize_t got = pread(fd[i], rbuf, 8, 0);
      if (got < 0) snprintf(rs, sizeof rs, "%s", strerror(errno));
      head(rbuf, r);
      map_head(map[i], m0);
      map_head(map[i] + 4096, m1);
      snprintf(line, sizeof line, "%ssize=%lld mtime=%lld.%03ld read=%s(%zd%s) map0=%s map1=%s", fs, (long long)st.st_size,
               (long long)st.st_mtim.tv_sec, st.st_mtim.tv_nsec / 1000000, r, got, rs, m0, m1);
      if (strcmp(line, last[i])) {
        struct timespec rt;
        clock_gettime(CLOCK_REALTIME, &rt);
        printf("%.3f %s %s\n", rt.tv_sec + rt.tv_nsec / 1e9, argv[3 + i], line);
        strcpy(last[i], line);
      }
    }
    clock_gettime(CLOCK_MONOTONIC, &t);
    if (t.tv_sec - t0.tv_sec >= secs) break;
    usleep(ms * 1000);
  }
  return 0;
}
