#include <dirent.h>
#include <fcntl.h>
#include <fts.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <time.h>
#include <unistd.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
int main(int argc,char**argv){
  char *paths[]={argv[1],NULL};
  FTS*f=fts_open(paths,FTS_PHYSICAL|FTS_NOSTAT,NULL); FTSENT*e; int nd=0; char**dirs=malloc(sizeof(char*)*200000);
  while((e=fts_read(f))) if(e->fts_info==FTS_D) dirs[nd++]=strdup(e->fts_path);
  fts_close(f);
  struct attrlist al={0}; al.bitmapcount=ATTR_BIT_MAP_COUNT;
  al.commonattr=ATTR_CMN_RETURNED_ATTRS|ATTR_CMN_NAME|ATTR_CMN_DEVID|ATTR_CMN_OBJTYPE|ATTR_CMN_MODTIME|ATTR_CMN_CHGTIME|ATTR_CMN_ACCTIME|ATTR_CMN_OWNERID|ATTR_CMN_GRPID|ATTR_CMN_ACCESSMASK|ATTR_CMN_FILEID;
  al.fileattr=ATTR_FILE_LINKCOUNT|ATTR_FILE_DATALENGTH|ATTR_FILE_ALLOCSIZE;
  static char buf[256*1024]; long n=0; double t=now();
  for(int i=0;i<nd;i++){int fd=open(dirs[i],O_RDONLY|O_DIRECTORY); for(;;){int c=getattrlistbulk(fd,&al,buf,sizeof buf,0); if(c<=0)break; n+=c;} close(fd);}
  double bulk=now()-t; long m=0; t=now();
  for(int i=0;i<nd;i++){DIR*d=opendir(dirs[i]); struct dirent*de; int dfd=dirfd(d); struct stat st; while((de=readdir(d))){ if(de->d_name[0]=='.'&&(!de->d_name[1]||(de->d_name[1]=='.'&&!de->d_name[2])))continue; fstatat(dfd,de->d_name,&st,AT_SYMLINK_NOFOLLOW); m++;} closedir(d);}
  double rs=now()-t;
  printf("dirs=%d bulk: %ld entries %.2f us/entry | readdir+fstatat: %ld entries %.2f us/entry\n",nd,n,bulk/n*1e6,m,rs/m*1e6);
}
