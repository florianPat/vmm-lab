// cc -O2 round37-fsevents.c -framework CoreServices -o <out>; <out> <dir> <seconds> <stat every path 0|1> <latency>
// Counts file events and how often FSEvents dropped some.
#include <CoreServices/CoreServices.h>
#include <sys/stat.h>
#include <libgen.h>
static int work; static long n, batches, scan, user, kern; static size_t big;
static void cb(ConstFSEventStreamRef s, void *i, size_t c, void *p, const FSEventStreamEventFlags *f, const FSEventStreamEventId *id) {
  char **paths = p; batches++; n += c; if (c > big) big = c;
  for (size_t k = 0; k < c; k++) {
    if (f[k] & 7) { if (f[k] & 1) scan++; if (f[k] & 2) user++; if (f[k] & 4) kern++; if (scan < 15) printf("flags %x id %llu path %s\n", f[k] & 7, id[k], paths[k]); }
    if (work) { struct stat st; lstat(paths[k], &st); char *d = strdup(paths[k]); lstat(dirname(d), &st); free(d); }
  }
}
int main(int ac, char **av) {
  work = atoi(av[3]); setvbuf(stdout, 0, _IOLBF, 0);
  CFStringRef p = CFStringCreateWithCString(0, av[1], kCFStringEncodingUTF8);
  FSEventStreamRef s = FSEventStreamCreate(0, cb, 0, CFArrayCreate(0, (void *)&p, 1, &kCFTypeArrayCallBacks), -1, atof(av[4]), 0x10 | 0x2 | 0x8);
  FSEventStreamSetDispatchQueue(s, dispatch_queue_create("q", 0)); FSEventStreamStart(s);
  sleep(atoi(av[2])); printf("work=%d lat=%s events %ld batches %ld biggest %zu scan %ld user %ld kernel %ld\n", work, av[4], n, batches, big, scan, user, kern);
}
