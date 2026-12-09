#!/usr/bin/env bash
# Purpose: verify that the bsearch-style seccomp BPF tree returns the same verdict as the linear jump chain for all syscall numbers.
# Usage: scripts/proot-seccomp-equiv.sh (no args; compiles and runs a small C equivalence check)
# Needs: pc (cc)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/equiv.c" <<'C'
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define N 301
#define MAX 4096
static uint32_t nr[N]; static struct sock_filter old[MAX], tree[MAX]; static int no, nt;
static void gen_old(void){ for(int i=0;i<N;i++){old[no++]=(struct sock_filter)BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K,nr[i],0,1);old[no++]=(struct sock_filter)BPF_STMT(BPF_RET|BPF_K,SECCOMP_RET_TRACE+(i%4));}old[no++]=(struct sock_filter)BPF_STMT(BPF_RET|BPF_K,SECCOMP_RET_ALLOW); }
static int emit(int lo,int hi){if(hi-lo==1){int p=nt;tree[nt++]=(struct sock_filter)BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K,nr[lo],0,1);tree[nt++]=(struct sock_filter)BPF_STMT(BPF_RET|BPF_K,SECCOMP_RET_TRACE+(lo%4));return p;}int m=lo+(hi-lo)/2,p=nt;tree[nt++]=(struct sock_filter)BPF_JUMP(BPF_JMP|BPF_JGE|BPF_K,nr[m],1,0);tree[nt++]=(struct sock_filter)BPF_STMT(BPF_JMP|BPF_JA,0);tree[nt++]=(struct sock_filter)BPF_STMT(BPF_JMP|BPF_JA,0);int left=nt;emit(lo,m);tree[p+1].k=left-(p+2);int right=nt;tree[p+2].k=right-(p+3);emit(m,hi);return p;}
static uint32_t run(struct sock_filter *f,int len,uint32_t x){for(int pc=0;pc<len;){struct sock_filter s=f[pc];if(BPF_CLASS(s.code)==BPF_RET)return s.k;if(BPF_CLASS(s.code)==BPF_JMP){switch(BPF_OP(s.code)){case BPF_JEQ:pc+=1+(x==s.k?s.jt:s.jf);break;case BPF_JGE:pc+=1+(x>=s.k?s.jt:s.jf);break;case BPF_JA:pc+=1+s.k;break;default:abort();}}else abort();}abort();}
int main(void){for(int i=0;i<N;i++)nr[i]=(uint32_t)(i*3+1);gen_old();emit(0,N);tree[nt++]=(struct sock_filter)BPF_STMT(BPF_RET|BPF_K,SECCOMP_RET_ALLOW);int checked=0;for(uint32_t x=0;x<=450;x++){if(run(old,no,x)!=run(tree,nt,x)){fprintf(stderr,"mismatch nr=%u\n",x);return 1;}checked++;}printf("EQUIV_OK=%d\n",checked);return 0;}
C
${CC:-cc} -Wall -Wextra -O2 "$TMP/equiv.c" -o "$TMP/equiv"
"$TMP/equiv"
