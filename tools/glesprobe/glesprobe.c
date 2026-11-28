// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define EGL_EGLEXT_PROTOTYPES
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef GL_BGRA_EXT
#define GL_BGRA_EXT 0x80E1
#endif
#ifndef GL_UNPACK_ROW_LENGTH_EXT
#define GL_UNPACK_ROW_LENGTH_EXT 0x0CF2
#endif

static GLuint program;
static GLint sampler_loc, rgbx_loc;

static void die(const char *s) { fprintf(stderr, "glesprobe: %s (egl=0x%x gl=0x%x)\n", s, eglGetError(), glGetError()); exit(1); }

static GLuint shader(GLenum type, const char *src) {
    GLuint sh = glCreateShader(type);
    glShaderSource(sh, 1, &src, NULL);
    glCompileShader(sh);
    GLint ok = 0;
    glGetShaderiv(sh, GL_COMPILE_STATUS, &ok);
    if (!ok) { GLchar log[1024]; glGetShaderInfoLog(sh, sizeof log, NULL, log); fprintf(stderr, "shader: %s\n", log); exit(1); }
    return sh;
}

static void init_program(void) {
    const char *vs = "attribute vec2 pos; attribute vec2 uv; varying vec2 v_uv; void main(){v_uv=uv;gl_Position=vec4(pos,0.0,1.0);}";
    const char *fs = "precision mediump float; uniform sampler2D tex; uniform float rgbx; varying vec2 v_uv; void main(){if(rgbx < -0.5){gl_FragColor=vec4(1.0,0.0,0.0,1.0);return;}vec4 c=texture2D(tex,v_uv);gl_FragColor=rgbx>0.5?vec4(c.rgb,1.0):c;}";
    GLuint v = shader(GL_VERTEX_SHADER, vs), f = shader(GL_FRAGMENT_SHADER, fs);
    program = glCreateProgram(); glAttachShader(program,v); glAttachShader(program,f);
    glBindAttribLocation(program,0,"pos"); glBindAttribLocation(program,1,"uv"); glLinkProgram(program);
    GLint ok=0; glGetProgramiv(program,GL_LINK_STATUS,&ok);
    if (!ok) { GLchar log[1024]; glGetProgramInfoLog(program,sizeof log,NULL,log); fprintf(stderr,"link: %s\n",log); exit(1); }
    sampler_loc=glGetUniformLocation(program,"tex"); rgbx_loc=glGetUniformLocation(program,"rgbx");
}

static void run_case(const char *name, int kind) {
    unsigned char rgba[32*32*4], *wide=NULL;
    for (int i=0;i<32*32;i++) { rgba[i*4]=255; rgba[i*4+1]=0; rgba[i*4+2]=0; rgba[i*4+3]=255; }
    const void *pixels=rgba;
    if (kind >= 2) {
        for (int i=0;i<32*32;i++) { rgba[i*4]=0; rgba[i*4+1]=0; rgba[i*4+2]=255; rgba[i*4+3]=255; }
    }
    if (kind == 3 || kind == 4) {
        wide=calloc(32*48,4); if (!wide) die("calloc");
        for (int y=0;y<32;y++) memcpy(wide+y*48*4,rgba+y*32*4,32*4);
        pixels=wide;
    }
    GLuint tex; glGenTextures(1,&tex); glBindTexture(GL_TEXTURE_2D,tex);
    if (kind != 1) glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
    GLenum internal=kind>=2?GL_BGRA_EXT:GL_RGBA, format=internal;
    if (kind == 3 || kind == 4) glPixelStorei(GL_UNPACK_ROW_LENGTH_EXT,48);
    if (kind == 4) {
        glTexImage2D(GL_TEXTURE_2D,0,internal,32,32,0,format,GL_UNSIGNED_BYTE,NULL);
        glTexSubImage2D(GL_TEXTURE_2D,0,0,0,32,32,format,GL_UNSIGNED_BYTE,pixels);
    } else glTexImage2D(GL_TEXTURE_2D,0,internal,32,32,0,format,GL_UNSIGNED_BYTE,pixels);
    if (kind == 3 || kind == 4) glPixelStorei(GL_UNPACK_ROW_LENGTH_EXT,0);
    free(wide);

    glViewport(0,0,64,64);
    glClearColor(0,0,0,1); glClear(GL_COLOR_BUFFER_BIT);
    glUseProgram(program); glUniform1i(sampler_loc,0); glUniform1f(rgbx_loc,kind==5?1.0f:(kind==6?-1.0f:0.0f));
    glActiveTexture(GL_TEXTURE0); glBindTexture(GL_TEXTURE_2D,tex);
    const GLfloat data[]={-1,-1,0,0, 1,-1,1,0, -1,1,0,1, 1,1,1,1};
    glVertexAttribPointer(0,2,GL_FLOAT,GL_FALSE,4*sizeof(GLfloat),data); glEnableVertexAttribArray(0);
    glVertexAttribPointer(1,2,GL_FLOAT,GL_FALSE,4*sizeof(GLfloat),data+2); glEnableVertexAttribArray(1);
    glDrawArrays(GL_TRIANGLE_STRIP,0,4);
    unsigned char p[4]={0}; glReadPixels(32,32,1,1,GL_RGBA,GL_UNSIGNED_BYTE,p);
    GLenum err=glGetError();
    printf("CASE %s center=%u,%u,%u,%u glerr=0x%04x\n",name,p[0],p[1],p[2],p[3],err);
    glDeleteTextures(1,&tex);
}

/* --bench: 1280x720 RGBA8 FBO, each frame draws 8 fullscreen textured blended quads
   (256x256 RGBA texture, linear filter). glFinish every 60 frames and at the end. */
static void run_bench(int frames) {
    enum { W = 1280, H = 720, TW = 256, TH = 256, QUADS = 8, SYNC = 60 };
    static unsigned char pix[TW*TH*4];
    for (int y=0;y<TH;y++) for (int x=0;x<TW;x++) {
        unsigned char *p=pix+(y*TW+x)*4;
        p[0]=(unsigned char)x; p[1]=(unsigned char)y; p[2]=(unsigned char)(x^y); p[3]=128;
    }
    GLuint tex, target, fbo;
    glGenTextures(1,&tex); glBindTexture(GL_TEXTURE_2D,tex);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,TW,TH,0,GL_RGBA,GL_UNSIGNED_BYTE,pix);

    glGenTextures(1,&target); glBindTexture(GL_TEXTURE_2D,target);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,W,H,0,GL_RGBA,GL_UNSIGNED_BYTE,NULL);
    glGenFramebuffers(1,&fbo); glBindFramebuffer(GL_FRAMEBUFFER,fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,target,0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER)!=GL_FRAMEBUFFER_COMPLETE) die("bench FBO incomplete");

    glViewport(0,0,W,H);
    glEnable(GL_BLEND); glBlendFunc(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA);
    glUseProgram(program); glUniform1i(sampler_loc,0); glUniform1f(rgbx_loc,0.0f);
    glActiveTexture(GL_TEXTURE0); glBindTexture(GL_TEXTURE_2D,tex);
    const GLfloat data[]={-1,-1,0,0, 1,-1,1,0, -1,1,0,1, 1,1,1,1};
    glVertexAttribPointer(0,2,GL_FLOAT,GL_FALSE,4*sizeof(GLfloat),data); glEnableVertexAttribArray(0);
    glVertexAttribPointer(1,2,GL_FLOAT,GL_FALSE,4*sizeof(GLfloat),data+2); glEnableVertexAttribArray(1);
    glClearColor(0,0,0,1); glClear(GL_COLOR_BUFFER_BIT);
    glFinish();

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC,&t0);
    for (int f=0; f<frames; f++) {
        for (int q=0; q<QUADS; q++) glDrawArrays(GL_TRIANGLE_STRIP,0,4);
        if ((f+1)%SYNC==0 || f+1==frames) glFinish();
    }
    clock_gettime(CLOCK_MONOTONIC,&t1);
    GLenum err=glGetError();
    if (err) fprintf(stderr,"glesprobe: bench gl error 0x%04x\n",err);

    double ms=(double)(t1.tv_sec-t0.tv_sec)*1000.0+(double)(t1.tv_nsec-t0.tv_nsec)/1e6;
    if (ms<=0.0) die("bench timer");
    double sec=ms/1000.0;
    printf("BENCH frames=%d ms=%.1f fps=%.1f mpix_s=%.0f\n", frames, ms, frames/sec,
           (double)frames*QUADS*W*H/sec/1e6);
}

int main(int argc, char **argv) {
    int bench=0, bench_frames=600;
    if (argc>1 && strcmp(argv[1],"--bench")==0) {
        bench=1;
        if (argc>2) bench_frames=atoi(argv[2]);
        if (bench_frames<1) { fprintf(stderr,"glesprobe: bad frame count\n"); return 1; }
    }
    EGLDisplay d=eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA,EGL_DEFAULT_DISPLAY,NULL);
    if (d==EGL_NO_DISPLAY || !eglInitialize(d,NULL,NULL)) die("eglInitialize");
    if (!eglBindAPI(EGL_OPENGL_ES_API)) die("eglBindAPI");
    EGLint attrs[]={EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    EGLConfig cfg; EGLint n=0; if (!eglChooseConfig(d,attrs,&cfg,1,&n)||n<1) die("eglChooseConfig");
    EGLint ca[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE}; EGLContext ctx=eglCreateContext(d,cfg,EGL_NO_CONTEXT,ca);
    if (ctx==EGL_NO_CONTEXT || !eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,ctx)) die("eglMakeCurrent");
    EGLint pa[]={EGL_WIDTH,64,EGL_HEIGHT,64,EGL_NONE}; EGLSurface surf=eglCreatePbufferSurface(d,cfg,pa);
    if (surf==EGL_NO_SURFACE || !eglMakeCurrent(d,surf,surf,ctx)) die("pbuffer");
    const char *ext=(const char*)glGetString(GL_EXTENSIONS);
    printf("RENDERER %s\n",glGetString(GL_RENDERER));
    printf("EXT %d %d\n",strstr(ext,"GL_EXT_texture_format_BGRA8888")!=NULL,strstr(ext,"GL_EXT_unpack_subimage")!=NULL);
    GLuint target,fbo; glGenTextures(1,&target); glBindTexture(GL_TEXTURE_2D,target);
    glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,64,64,0,GL_RGBA,GL_UNSIGNED_BYTE,NULL);
    glGenFramebuffers(1,&fbo); glBindFramebuffer(GL_FRAMEBUFFER,fbo); glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,target,0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER)!=GL_FRAMEBUFFER_COMPLETE) die("incomplete FBO");
    init_program();
    if (bench) { run_bench(bench_frames); return 0; }
    run_case("rgba_linear",0); run_case("rgba_mipdefault",1); run_case("bgra_linear",2);
    run_case("bgra_rowlength",3); run_case("bgra_subimage",4); run_case("rgbx_shader",5);
    run_case("solid_shader",6);
    return 0;
}
