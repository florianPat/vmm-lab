// spin <threads> <seconds> <i|d>: busy threads at user-interactive (i) or default (d) QoS
#include <pthread.h>
#include <pthread/qos.h>
#include <stdlib.h>
#include <unistd.h>
static qos_class_t q;
static void *f(void *a){pthread_set_qos_class_self_np(q,0);for(volatile unsigned long i=0;;i++);}
int main(int c,char**v){q=v[3][0]=='i'?QOS_CLASS_USER_INTERACTIVE:QOS_CLASS_DEFAULT;for(int i=atoi(v[1]);i--;){pthread_t t;pthread_create(&t,0,f,0);}sleep(atoi(v[2]));}
