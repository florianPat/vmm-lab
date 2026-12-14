#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <time.h>
#include <unistd.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e6+t.tv_nsec/1e3;}
#define T(name,op) do{double t0=now();for(int i=0;i<n;i++){op;}printf("%-22s %6.2f us\n",name,(now()-t0)/n);}while(0)
int main(int argc,char**argv){
  int n=50000; const char*f=argv[1]; struct stat st; stat(f,&st);
  char vol[256]; snprintf(vol,sizeof vol,"/.vol/%d/%llu",st.st_dev,(unsigned long long)st.st_ino);
  struct statfs sfs; char buf[4096]; int fd0=open(f,O_RDONLY);
  T("lstat path", lstat(f,&st));
  T("lstat volfs", lstat(vol,&st));
  T("fstat fd", fstat(fd0,&st));
  T("open+close path", close(open(f,O_RDONLY)));
  T("open+close volfs", close(open(vol,O_RDONLY)));
  T("dup+close", close(dup(fd0)));
  T("pread 4k", pread(fd0,buf,sizeof buf,0));
  T("fstatfs", fstatfs(fd0,&sfs));
  int p[2]; pipe(p); T("pipe write+read", {char c=1; write(p[1],&c,1); read(p[0],&c,1);});
  return 0;
}
