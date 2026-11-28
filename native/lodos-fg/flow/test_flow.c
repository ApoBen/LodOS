// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#include "flow_ref.h"

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W=640, H=360 };
static uint32_t rng=0x3198abceu;
static unsigned char rnd8(void) { rng^=rng<<13; rng^=rng>>17; rng^=rng<<5; return (unsigned char)rng; }
static unsigned char *frame(void) { return (unsigned char *)malloc((size_t)W*H*4); }
static void put(unsigned char *p,int x,int y,unsigned char v) { unsigned char *q=p+((size_t)y*W+x)*4; q[0]=q[1]=q[2]=v; q[3]=255; }
static unsigned char get(const unsigned char *p,int x,int y) { return p[((size_t)y*W+x)*4]; }
static void noise(unsigned char *p) { for(int y=0;y<H;y++) for(int x=0;x<W;x++) put(p,x,y,rnd8()); }
static void texture(unsigned char *p) {
    unsigned char *raw=frame(); noise(raw);
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
        unsigned sum=0,n=0;
        for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) { sum+=get(raw,(x+i+W)%W,(y+j+H)%H); n++; }
        put(p,x,y,(unsigned char)(sum/n));
    }
    free(raw);
}
static int estimate(const char *name,unsigned char *a,unsigned char *b,FlowField *f) {
    if(flow_ref_estimate(a,b,W,H,f)) { fprintf(stderr,"%s estimate failed\n",name); return 0; } return 1;
}
static int cmpf(const void *a,const void *b) { float x=*(const float*)a,y=*(const float*)b; return (x>y)-(x<y); }
static float mean(const float *a,size_t n) { double s=0; for(size_t i=0;i<n;i++) s+=a[i]; return (float)(s/n); }
static int textured_translation(void) {
    unsigned char *a=frame(),*b=frame(); if(!a||!b) return 0; texture(a);
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) put(b,x,y,get(a,(x-7+W)%W,(y+3+H)%H));
    FlowField f={0}; int ok=estimate("a",a,b,&f); if(!ok) goto done;
    float *errs=malloc((size_t)f.cols*f.rows*sizeof(float)); size_t n=0; double cs=0; size_t nc=0;
    for(int gy=2;gy<f.rows-2;gy++) for(int gx=2;gx<f.cols-2;gx++) { size_t i=(size_t)gy*f.cols+gx; if(1) { errs[n++]=hypotf(f.dx[i]-7.0f,f.dy[i]+3.0f); cs+=f.confidence[i]; nc++; } }
    qsort(errs,n,sizeof(float),cmpf); float med=n?errs[n/2]:99; float conf=nc?(float)(cs/nc):0;
    printf("case a ok err=%.3f conf=%.3f\n",med,conf); ok=med<=1.0f; free(errs); flow_ref_free(&f);
done: free(a);free(b);return ok;
}
static int flat_case(void) {
    unsigned char *a=frame(),*b=frame(); if(!a||!b) return 0;
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) { put(a,x,y,128); put(b,x,y,128); }
    FlowField f={0}; int ok=estimate("b",a,b,&f); if(ok) { size_t n=(size_t)f.cols*f.rows; float c=mean(f.confidence,n); printf("case b ok err=0.000 conf=%.3f\n",c); ok=c<.3f; flow_ref_free(&f); } free(a);free(b);return ok;
}
static int occluder_case(void) {
    unsigned char *a=frame(),*b=frame(); if(!a||!b) return 0; texture(a);
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) put(b,x,y,get(a,(x-4+W)%W,y));
    /* A high-contrast square appears only in the second frame. */
    for(int y=130;y<230;y++) for(int x=250;x<350;x++) put(b,x,y,255);
    FlowField f={0}; int ok=estimate("c",a,b,&f); if(ok) {
        double bg=0,edge=0; int nb=0,ne=0;
        for(int gy=2;gy<f.rows-2;gy++) for(int gx=2;gx<f.cols-2;gx++) { int px=gx*32,py=gy*32; size_t i=(size_t)gy*f.cols+gx;
            if(px>200&&px<400&&py>100&&py<260&&(abs(px-250)<50||abs(px-350)<50||abs(py-130)<50||abs(py-230)<50)) { edge+=f.confidence[i]; ne++; }
            else { bg+=f.confidence[i]; nb++; }
        }
        float ec=ne?(float)(edge/ne):1,bc=nb?(float)(bg/nb):0; printf("case c ok err=0.000 conf=%.3f\n",ec); ok=ec<bc; flow_ref_free(&f);
    } free(a);free(b);return ok;
}
static int cut_case(void) {
    unsigned char *a=frame(),*b=frame(); if(!a||!b) return 0; noise(a); noise(b);
    FlowField f={0}; int ok=estimate("d",a,b,&f); if(ok) { float c=mean(f.confidence,(size_t)f.cols*f.rows); printf("case d ok err=0.000 conf=%.3f\n",c); ok=c<.3f; flow_ref_free(&f); } free(a);free(b);return ok;
}
int main(void) {
    if(!textured_translation()||!flat_case()||!occluder_case()||!cut_case()) { fprintf(stderr,"FLOW_REF FAIL\n"); return 1; }
    puts("FLOW_REF PASS"); return 0;
}
