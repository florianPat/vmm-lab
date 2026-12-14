// Usage: fsevcount <dir> <seconds> <label>
// Counts FSEvents file events under <dir> with the flags libkrun's notifier uses, split into
// ~/Library and everything else, and prints label,bucket,events,events_per_s,max_per_s.
#include <CoreServices/CoreServices.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static char lib[1024];
static long n_lib, n_other, cur, max_s;
static time_t cur_s;

static void cb(ConstFSEventStreamRef s, void *info, size_t n, void *paths, const FSEventStreamEventFlags f[],
               const FSEventStreamEventId ids[]) {
  char **p = paths;
  time_t now = time(NULL);
  if (now != cur_s) { if (cur > max_s) max_s = cur; cur = 0; cur_s = now; }
  for (size_t i = 0; i < n; i++) {
    if (strncmp(p[i], lib, strlen(lib)) == 0) n_lib++; else n_other++;
    cur++;
  }
}

int main(int argc, char **argv) {
  if (argc < 4) return 2;
  snprintf(lib, sizeof lib, "%s/Library/", argv[1]);
  CFStringRef dir = CFStringCreateWithCString(NULL, argv[1], kCFStringEncodingUTF8);
  CFArrayRef paths = CFArrayCreate(NULL, (const void **)&dir, 1, &kCFTypeArrayCallBacks);
  FSEventStreamRef s = FSEventStreamCreate(NULL, cb, NULL, paths, kFSEventStreamEventIdSinceNow, 0.02,
      kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagIgnoreSelf);
  dispatch_queue_t q = dispatch_queue_create("count", NULL);
  FSEventStreamSetDispatchQueue(s, q);
  FSEventStreamStart(s);
  double secs = atof(argv[2]);
  sleep((unsigned)secs);
  dispatch_sync(q, ^{
    if (cur > max_s) max_s = cur;
    printf("%s,library,%ld,%.1f\n%s,other,%ld,%.1f\n%s,max_per_s,%ld,\n", argv[3], n_lib, n_lib / secs, argv[3],
           n_other, n_other / secs, argv[3], max_s);
  });
  return 0;
}
