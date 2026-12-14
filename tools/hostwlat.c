// Host cost of the syscalls libkrun's macOS passthrough issues on the write path, through volfs paths.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e6+t.tv_nsec/1e3;}
#define T(name,op) do{double t0=now();for(int i=0;i<n;i++){op;}printf("%-34s %6.2f us\n",name,(now()-t0)/n);}while(0)
int main(int argc,char**argv){
  int n=5000; const char*dir=argv[1]; struct stat st; stat(dir,&st);
  char vd[256], p[512], v[512]; snprintf(vd,sizeof vd,"/.vol/%d/%llu",st.st_dev,(unsigned long long)st.st_ino);
  int dfd=open(vd,O_RDONLY); char buf[64]; memset(buf,'x',sizeof buf);
  struct timespec ts[2]={{0,UTIME_NOW},{0,UTIME_NOW}};
  #define VP(i) (snprintf(p,sizeof p,"%s/f%d",vd,i),p)
  #define VI(i) (snprintf(p,sizeof p,"%s/f%d",vd,i),lstat(p,&st),snprintf(v,sizeof v,"/.vol/%d/%llu",st.st_dev,(unsigned long long)st.st_ino),v)
  T("create volfs+close", close(open(VP(i),O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC|O_NOFOLLOW,0644)));
  T("lstat volfs dir/name", lstat(VP(i),&st));
  int fds[5000]; T("open volfs ino O_WRONLY", fds[i]=open(VI(i),O_WRONLY));
  T("pwrite 64", pwrite(fds[i],buf,sizeof buf,0));
  T("close written fd", close(fds[i]));
  T("lstat volfs ino (+name lstat)", VI(i));
  T("chmod volfs ino (+name lstat)", chmod(VI(i),0640));
  T("utimensat volfs ino (+name lstat)", utimensat(AT_FDCWD,VI(i),ts,AT_SYMLINK_NOFOLLOW));
  T("open O_SYMLINK+futimens+close (+lstat)", {int f=open(VI(i),O_SYMLINK|O_CLOEXEC); futimens(f,ts); close(f);});
  T("getxattr volfs ino (+name lstat)", getxattr(VI(i),"security.capability",buf,sizeof buf,0,0));
  T("removexattr volfs ino (+name lstat)", removexattr(VI(i),"security.capability",0));
  T("dir open+openat+close+close (unlink grab)", {int d=open(vd,O_NOFOLLOW|O_CLOEXEC); int f=openat(d,(snprintf(buf,sizeof buf,"f%d",i),buf),O_NOFOLLOW|O_CLOEXEC); close(f); close(d);});
  T("fstatat dirfd name", fstatat(dfd,(snprintf(buf,sizeof buf,"f%d",i),buf),&st,AT_SYMLINK_NOFOLLOW));
  T("rename volfs", {char q[512]; snprintf(q,sizeof q,"%s/g%d",vd,i); rename(VP(i),q);});
  T("unlinkat dirfd", unlinkat(dfd,(snprintf(buf,sizeof buf,"g%d",i),buf),0));
  return 0;
}
