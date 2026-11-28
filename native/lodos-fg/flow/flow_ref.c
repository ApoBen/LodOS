// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#include "flow_ref.h"

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum { BLOCK = 8, COARSE_RADIUS = 8, REFINE_RADIUS = 2 };

typedef struct { int w, h; unsigned char *p; } Image;
typedef struct { float dx, dy, confidence; } Match;

static void image_free(Image *im) { free(im->p); im->p = NULL; }

static int make_luma(const unsigned char *rgba, int w, int h, Image *out) {
    size_t n = (size_t)w * (size_t)h;
    out->p = (unsigned char *)malloc(n);
    if (!out->p) return -1;
    out->w = w; out->h = h;
    for (size_t i = 0; i < n; ++i) {
        const unsigned char *p = rgba + i * 4;
        out->p[i] = (unsigned char)((77u*p[0] + 150u*p[1] + 29u*p[2] + 128u) >> 8);
    }
    return 0;
}

static int downsample(const Image *src, Image *dst) {
    dst->w = src->w / 2; dst->h = src->h / 2;
    if (dst->w < 1 || dst->h < 1) return -1;
    dst->p = (unsigned char *)malloc((size_t)dst->w * dst->h);
    if (!dst->p) return -1;
    for (int y=0; y<dst->h; ++y) for (int x=0; x<dst->w; ++x) {
        const unsigned char *p = src->p + (size_t)(2*y)*src->w + 2*x;
        dst->p[(size_t)y*dst->w+x] = (unsigned char)((p[0]+p[1]+p[src->w]+p[src->w+1]+2)/4);
    }
    return 0;
}

static unsigned sad(const Image *a, const Image *b, int x, int y, int bx, int by) {
    unsigned sum=0;
    for (int j=0; j<BLOCK; ++j) for (int i=0; i<BLOCK; ++i) {
        int av=a->p[(size_t)(y+j)*a->w+x+i];
        int bv=b->p[(size_t)(by+j)*b->w+bx+i];
        sum += (unsigned)(av > bv ? av-bv : bv-av);
    }
    return sum;
}

static Match search(const Image *a, const Image *b, int x, int y, int radius,
                    int predx, int predy) {
    Match m={0,0,0}; unsigned best=UINT32_MAX, second=UINT32_MAX;
    int bestx=x, besty=y;
    int maxx=a->w-BLOCK, maxy=a->h-BLOCK;
    int x0=x+predx, y0=y+predy;
    for (int oy=-radius; oy<=radius; ++oy) for (int ox=-radius; ox<=radius; ++ox) {
        int xx=x0+ox, yy=y0+oy;
        if (xx<0 || yy<0 || xx>maxx || yy>maxy) continue;
        unsigned c=sad(a,b,x,y,xx,yy);
        if (c<best) { second=best; best=c; bestx=xx; besty=yy; }
        else if (c<second) second=c;
    }
    m.dx=(float)(bestx-x); m.dy=(float)(besty-y);
    if (best != UINT32_MAX && second != UINT32_MAX) {
        float margin=(float)(second-best)/(float)(BLOCK*BLOCK*255u);
        /* Absolute fit rejects unrelated frames; margin rejects ambiguous texture. */
        float fit=1.0f-(float)best/(float)(BLOCK*BLOCK*255u);
        m.confidence=fmaxf(0.0f,fminf(1.0f,margin*80.0f))*fmaxf(0.0f,fminf(1.0f,fit*2.5f));
    }
    return m;
}

static float subpixel_axis(const Image *a, const Image *b, int x, int y, int dx, int dy, int axis) {
    int xm=x+dx, ym=y+dy;
    int before=sad(a,b,x,y,xm-(axis==0),ym-(axis==1));
    int center=sad(a,b,x,y,xm,ym);
    int after=sad(a,b,x,y,xm+(axis==0),ym+(axis==1));
    float denom=(float)before-2.0f*center+(float)after;
    if (denom<=0.0f) return 0.0f;
    float delta=0.5f*((float)before-(float)after)/denom;
    return fmaxf(-0.5f,fminf(0.5f,delta));
}

static Match match_pyramid(const Image *a4, const Image *b4, int x, int y) {
    Image a8={0},b8={0}; Match result={0,0,0};
    if (downsample(a4,&a8) || downsample(b4,&b8)) { image_free(&a8); image_free(&b8); return result; }
    int cx=x/2, cy=y/2;
    Match coarse=search(&a8,&b8,cx,cy,COARSE_RADIUS,0,0);
    /* Coarse motion in eighth-res pixels predicts twice that at quarter res. */
    result=search(a4,b4,x,y,REFINE_RADIUS*2,(int)lroundf(coarse.dx*2),(int)lroundf(coarse.dy*2));
    int qdx=(int)lroundf(result.dx), qdy=(int)lroundf(result.dy);
    if (x+qdx>0 && x+qdx<a4->w-BLOCK && y+qdy>=0 && y+qdy<a4->h-BLOCK)
        result.dx += subpixel_axis(a4,b4,x,y,qdx,qdy,0);
    if (x+qdx>=0 && x+qdx<a4->w-BLOCK && y+qdy>0 && y+qdy<a4->h-BLOCK)
        result.dy += subpixel_axis(a4,b4,x,y,qdx,qdy,1);
    result.confidence=fminf(result.confidence,coarse.confidence);
    image_free(&a8); image_free(&b8);
    return result;
}

static Match *compute(const Image *a, const Image *b, int cols, int rows) {
    Match *out=(Match *)calloc((size_t)cols*rows,sizeof(*out)); if (!out) return NULL;
    for (int gy=0; gy<rows; ++gy) for (int gx=0; gx<cols; ++gx) {
        int x=gx*BLOCK, y=gy*BLOCK;
        out[(size_t)gy*cols+gx]=match_pyramid(a,b,x,y);
    }
    return out;
}

int flow_ref_estimate(const unsigned char *a, const unsigned char *b, int w, int h, FlowField *out) {
    if (!a || !b || !out || w<64 || h<64 || w%4 || h%4) return -1;
    memset(out,0,sizeof(*out));
    Image ia={0},ib={0},a2={0},b2={0},a4={0},b4={0};
    if (make_luma(a,w,h,&ia) || make_luma(b,w,h,&ib) || downsample(&ia,&a2) || downsample(&ib,&b2) || downsample(&a2,&a4) || downsample(&b2,&b4)) goto fail;
    /* Coarse level must also contain the whole source patch. */
    int cols=(a4.w/2-BLOCK)/4+1, rows=(a4.h/2-BLOCK)/4+1;
    Match *f=compute(&a4,&b4,cols,rows), *back=compute(&b4,&a4,cols,rows);
    if (!f || !back) { free(f); free(back); goto fail; }
    size_t n=(size_t)cols*rows;
    out->dx=(float *)malloc(n*sizeof(float)); out->dy=(float *)malloc(n*sizeof(float)); out->confidence=(float *)malloc(n*sizeof(float));
    if (!out->dx || !out->dy || !out->confidence) { free(f); free(back); flow_ref_free(out); goto fail; }
    out->cols=cols; out->rows=rows; out->block_size=BLOCK;
    for (int gy=0; gy<rows; ++gy) for (int gx=0; gx<cols; ++gx) {
        size_t i=(size_t)gy*cols+gx; Match m=f[i];
        int qx=(int)lroundf((gx*BLOCK+m.dx)/BLOCK), qy=(int)lroundf((gy*BLOCK+m.dy)/BLOCK);
        float consistency=0.0f;
        if (qx>=0 && qy>=0 && qx<cols && qy<rows) {
            Match r=back[(size_t)qy*cols+qx];
            float e=hypotf(m.dx+r.dx,m.dy+r.dy);
            consistency=fmaxf(0.0f,1.0f-e/2.0f);
        }
        out->dx[i]=m.dx*4.0f; out->dy[i]=m.dy*4.0f;
        out->confidence[i]=m.confidence*consistency;
    }
    free(f); free(back);
    image_free(&ia); image_free(&ib); image_free(&a2); image_free(&b2); image_free(&a4); image_free(&b4);
    return 0;
fail:
    image_free(&ia); image_free(&ib); image_free(&a2); image_free(&b2); image_free(&a4); image_free(&b4);
    return -1;
}

void flow_ref_free(FlowField *f) {
    if (!f) return;
    free(f->dx); free(f->dy); free(f->confidence); memset(f,0,sizeof(*f));
}
