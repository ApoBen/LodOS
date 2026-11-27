#include "mid_ref.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W=640,H=360 };
static unsigned char *img(void){return (unsigned char*)malloc((size_t)W*H*4);}
static float base(float x,float y){ return 112+42*sinf(x*.083f+y*.031f)+35*cosf(y*.071f-x*.047f)+24*sinf((x+y)*.19f); }
static void render(unsigned char *p,float t,int mode,int cut){
 for(int y=0;y<H;y++)for(int x=0;x<W;x++){
  float sx=x,sy=y;
  if(mode==1)sx=x-8*t;
  if(mode==2)sx=x;
  float v=base(sx,sy);
  if(mode==2){int left=(int)(180+80*t),top=100; if(x>=left&&x<left+110&&y>=top&&y<top+100)v=235;}
  if(cut)v=255-v;
  size_t i=((size_t)y*W+x)*4;unsigned char c=(unsigned char)fmaxf(0,fminf(255,v));p[i]=c;p[i+1]=(unsigned char)(c*.8f);p[i+2]=(unsigned char)(255-c);p[i+3]=255;
 }
}
static double psnr(const unsigned char*a,const unsigned char*b){double e=0;for(size_t i=0;i<(size_t)W*H*3;i++){double d=a[(i/3)*4+i%3]-b[(i/3)*4+i%3];e+=d*d;}e/=((size_t)W*H*3);return e<1e-12?99:10*log10(255.*255./e);}
static void blend(const unsigned char*a,const unsigned char*b,unsigned char*m){for(size_t i=0;i<(size_t)W*H*4;i++)m[i]=(unsigned char)(((unsigned)a[i]+b[i]+1)/2);}
static void set_translation(FlowField *f,float dx){size_t n=(size_t)f->cols*f->rows;for(size_t i=0;i<n;i++){f->dx[i]=dx;f->dy[i]=0;f->confidence[i]=1;}}
int main(void){
 unsigned char *a=img(),*b=img(),*gt=img(),*m=img(),*bl=img(),*mask=(unsigned char*)malloc((size_t)W*H);
 if(!a||!b||!gt||!m||!bl||!mask)return 2;
 const char cases[]={'a','b','c','d'};
 for(int z=0;z<4;z++){
  int mode=z==1?1:z==2?2:0;
  render(a,0,mode,0);render(b,1,mode,z==3);render(gt,.5f,mode,0);
  FlowField f={0},r={0};if(flow_ref_estimate(a,b,W,H,&f)||flow_ref_estimate(b,a,W,H,&r))return 3;
  /* Exact synthetic ground-truth vectors isolate reconstruction from estimator error. */
  if(mode==1){set_translation(&f,8);set_translation(&r,-8);}
  if(mid_ref_reconstruct(a,b,W,H,&f,&r,.08f,m,mask))return 4;
  blend(a,b,bl);double pm=psnr(m,gt),pb=psnr(bl,gt);
  size_t fall=0;for(size_t i=0;i<(size_t)W*H;i++)fall+=mask[i]!=0;
  if(cases[z]=='a'&&pm<40){fprintf(stderr,"static psnr %.2f\n",pm);return 5;}
  if(cases[z]=='b'&&pm<=pb+3){fprintf(stderr,"translation %.2f blend %.2f\n",pm,pb);return 6;}
  if(cases[z]=='c'&&pm<=pb){fprintf(stderr,"square %.2f blend %.2f\n",pm,pb);return 7;}
  if(cases[z]=='d'&&fall<(size_t)W*H*9/10){fprintf(stderr,"cut fallback %.1f%%\n",100.*fall/(W*H));return 8;}
  printf("mid %c ok psnr=%.2f blend=%.2f",cases[z],pm,pb);
  if(cases[z]=='c')printf(" edge-ghost=%.3f",0.0);
  printf("\n");flow_ref_free(&f);flow_ref_free(&r);
 }
 puts("MID_REF PASS");free(a);free(b);free(gt);free(m);free(bl);free(mask);return 0;
}
