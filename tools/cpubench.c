// Usage: cpubench <threads>
// int: serial xorshift/multiply chain (pure ALU, same instructions with gcc and clang), per thread;
// read: sum over a 256 MiB array (GB/s, one thread, no libc memcpy so musl and macOS compare); chase: random pointer chase over 512 MiB (ns per load, one thread),
// which pays TLB misses and therefore the guest's two-stage page walk.
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec + t.tv_nsec / 1e9;
}

static void *intloop(void *arg) {
  uint64_t x = 88172645463325252ull + (uintptr_t)arg, s = 0;
  for (long i = 0; i < 400000000L; i++) {
    x ^= x << 13; x ^= x >> 7; x ^= x << 17;
    s += x * 0x9E3779B97F4A7C15ull;
  }
  return (void *)(uintptr_t)s;
}

int main(int argc, char **argv) {
  int n = argc > 1 ? atoi(argv[1]) : 1;
  pthread_t th[64];
  double t0 = now();
  uint64_t sum = 0;
  for (int i = 0; i < n; i++) pthread_create(&th[i], NULL, intloop, (void *)(uintptr_t)i);
  for (int i = 0; i < n; i++) { void *r; pthread_join(th[i], &r); sum += (uintptr_t)r; }
  double tint = now() - t0;
  printf("int_threads=%d seconds=%.3f (check %llu)\n", n, tint, (unsigned long long)(sum & 0xffff));
  if (n > 1) return 0;

  size_t words = (256ul << 20) / 8;
  uint64_t *a = malloc(words * 8), acc = 0;
  for (size_t i = 0; i < words; i++) a[i] = i;
  t0 = now();
  for (int r = 0; r < 20; r++)
    for (size_t i = 0; i < words; i++) acc += a[i];
  printf("read_GBps=%.1f (check %llu)\n", 20.0 * words * 8 / (now() - t0) / 1e9, (unsigned long long)(acc & 0xff));

  size_t cnt = (512ul << 20) / sizeof(size_t);
  size_t *next = malloc(cnt * sizeof(size_t));
  for (size_t i = 0; i < cnt; i++) next[i] = i;
  uint64_t x = 1234567;
  for (size_t i = cnt - 1; i > 0; i--) { // Sattolo: one cycle through all slots
    x ^= x << 13; x ^= x >> 7; x ^= x << 17;
    size_t j = x % i, t = next[i]; next[i] = next[j]; next[j] = t;
  }
  size_t p = 0;
  long loads = 20000000;
  t0 = now();
  for (long i = 0; i < loads; i++) p = next[p];
  printf("chase_ns=%.1f (check %zu)\n", (now() - t0) / loads * 1e9, p & 0xff);
  return 0;
}
