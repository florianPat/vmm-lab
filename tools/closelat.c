// close() latency after a small write, to see whether close waits for FUSE RELEASE.
// Usage: closelat <dir> <n>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e6+t.tv_nsec/1e3;}
static int cmp(const void*a,const void*b){double x=*(double*)a,y=*(double*)b;return x<y?-1:x>y;}
int main(int argc,char**argv){
  int n=atoi(argv[2]); double *c=malloc(n*sizeof *c), *t=malloc(n*sizeof *t); char p[512], buf[100]={0};
  for(int i=0;i<n;i++){
    snprintf(p,sizeof p,"%s/w-%d",argv[1],i);
    double t0=now(); int fd=open(p,O_CREAT|O_WRONLY|O_TRUNC,0644); if(fd<0){perror(p);return 1;}
    if(write(fd,buf,sizeof buf)<0) perror("write");
    double t1=now(); close(fd); double t2=now();
    c[i]=t2-t1; t[i]=t2-t0;
  }
  qsort(c,n,sizeof *c,cmp); qsort(t,n,sizeof *t,cmp);
  printf("close p50=%.1f p90=%.1f us; create+write+close p50=%.1f p90=%.1f us\n",c[n/2],c[n*9/10],t[n/2],t[n*9/10]);
  for(int i=0;i<n;i++){snprintf(p,sizeof p,"%s/w-%d",argv[1],i); unlink(p);}
  return 0;
}
