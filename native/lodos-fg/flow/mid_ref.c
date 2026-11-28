// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#include "mid_ref.h"

#include <math.h>
#include <stddef.h>

static float clampf(float x, float lo, float hi) { return fmaxf(lo, fminf(hi, x)); }

static void field_at(const FlowField *f, float x, float y, float *dx, float *dy, float *c) {
    /* Flow grid spacing is four quarter-resolution pixels: 16 image pixels. */
    float gx=x/16.0f, gy=y/16.0f;
    int x0=(int)floorf(gx), y0=(int)floorf(gy);
    float tx=gx-x0, ty=gy-y0;
    if (x0<0) { x0=0; tx=0; } if (y0<0) { y0=0; ty=0; }
    int x1=x0+1, y1=y0+1;
    if (x1>=f->cols) { x1=f->cols-1; tx=0; }
    if (y1>=f->rows) { y1=f->rows-1; ty=0; }
    if (x0>=f->cols) x0=f->cols-1;
    if (y0>=f->rows) y0=f->rows-1;
    size_t ids[4]={(size_t)y0*f->cols+x0,(size_t)y0*f->cols+x1,
                   (size_t)y1*f->cols+x0,(size_t)y1*f->cols+x1};
    float w[4]={(1-tx)*(1-ty),tx*(1-ty),(1-tx)*ty,tx*ty};
    *dx=*dy=*c=0;
    for (int k=0;k<4;k++) { *dx+=f->dx[ids[k]]*w[k]; *dy+=f->dy[ids[k]]*w[k]; *c+=f->confidence[ids[k]]*w[k]; }
}

static void sample(const unsigned char *im, int w, int h, float x, float y, float out[4]) {
    x=clampf(x,0,(float)(w-1)); y=clampf(y,0,(float)(h-1));
    int x0=(int)floorf(x), y0=(int)floorf(y), x1=x0+1<w?x0+1:x0, y1=y0+1<h?y0+1:y0;
    float tx=x-x0,ty=y-y0;
    for(int k=0;k<4;k++) {
        float p00=im[((size_t)y0*w+x0)*4+k],p10=im[((size_t)y0*w+x1)*4+k];
        float p01=im[((size_t)y1*w+x0)*4+k],p11=im[((size_t)y1*w+x1)*4+k];
        out[k]=(1-ty)*((1-tx)*p00+tx*p10)+ty*((1-tx)*p01+tx*p11);
    }
}

int mid_ref_reconstruct(const unsigned char *a,const unsigned char *b,int w,int h,
                        const FlowField *fw,const FlowField *bw,float threshold,
                        unsigned char *mid,unsigned char *fallback) {
    if(!a||!b||!fw||!bw||!mid||!fallback||w<1||h<1||fw->cols<1||fw->rows<1||bw->cols<1||bw->rows<1||
       !fw->dx||!fw->dy||!fw->confidence||!bw->dx||!bw->dy||!bw->confidence) return -1;
    threshold=clampf(threshold,0,1);
    for(int y=0;y<h;y++) for(int x=0;x<w;x++) {
        float fx,fy,fc,bx,by,bc,sa[4],sb[4];
        field_at(fw,(float)x,(float)y,&fx,&fy,&fc); field_at(bw,(float)x,(float)y,&bx,&by,&bc);
        int valid=fc>=threshold&&bc>=threshold&&hypotf(fx+bx,fy+by)<=2.5f;
        size_t i=((size_t)y*w+x)*4;
        if(valid) {
            sample(a,w,h,x-fx*.5f,y-fy*.5f,sa);
            /* backward is B->A, so reverse its sign to sample B at the midpoint. */
            sample(b,w,h,x-bx*.5f,y-by*.5f,sb);
            /* Confidence weights both directions, with equal contribution at equal confidence. */
            float wa=fc/(fc+bc+1e-8f),wb=1-wa;
            for(int k=0;k<3;k++) mid[i+k]=(unsigned char)lrintf(clampf(sa[k]*wa+sb[k]*wb,0,255));
            mid[i+3]=255; fallback[(size_t)y*w+x]=0;
        } else {
            for(int k=0;k<4;k++) mid[i+k]=(unsigned char)(((unsigned)a[i+k]+b[i+k]+1)/2);
            fallback[(size_t)y*w+x]=1;
        }
    }
    return 0;
}
