// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! T178: on-device self-test for the AHardwareBuffer -> GL texture import (`ahb_import.rs`).
//!
//! Flow: allocate 64x64 RGBA8 AHB (CPU_WRITE_OFTEN | GPU_SAMPLED_IMAGE | GPU_COLOR_OUTPUT)
//! -> CPU fill opaque red -> unlock -> EGL default display, GLES3 1x1 pbuffer, current ->
//! `import_ahb` -> draw the external texture into a 2D FBO -> glReadPixels the center pixel.
//! Output: `AHB_IMPORT_OK px=R,G,B,A` (exit 0) or `AHB_IMPORT_FAIL <err>` (exit 1).
//! Build: see scripts/tablet-ahb-selftest.sh (`--features ahb-import --bin ahb-selftest`).

#[cfg(target_os = "android")]
mod android {
    use std::ffi::{c_char, c_void};
    use std::ptr;

    use lodos_wl::ahb_import::{destroy_texture, import_ahb, GL_TEXTURE_EXTERNAL_OES};

    const SIZE: i32 = 64;
    const AHB_FORMAT_R8G8B8A8_UNORM: u32 = 1;
    const AHB_USAGE_CPU_WRITE_OFTEN: u64 = 0x30;
    const AHB_USAGE_GPU_SAMPLED_IMAGE: u64 = 0x100;
    const AHB_USAGE_GPU_COLOR_OUTPUT: u64 = 0x200;

    const EGL_TRUE: u32 = 1;
    const EGL_OPENGL_ES_API: u32 = 0x30A0;
    const EGL_SURFACE_TYPE: i32 = 0x3033;
    const EGL_PBUFFER_BIT: i32 = 0x0001;
    const EGL_RENDERABLE_TYPE: i32 = 0x3040;
    const EGL_OPENGL_ES3_BIT: i32 = 0x0040;
    const EGL_RED_SIZE: i32 = 0x3024;
    const EGL_GREEN_SIZE: i32 = 0x3023;
    const EGL_BLUE_SIZE: i32 = 0x3022;
    const EGL_ALPHA_SIZE: i32 = 0x3021;
    const EGL_WIDTH: i32 = 0x3057;
    const EGL_HEIGHT: i32 = 0x3056;
    const EGL_CONTEXT_CLIENT_VERSION: i32 = 0x3098;
    const EGL_NONE: i32 = 0x3038;

    const GL_NO_ERROR: u32 = 0;
    const GL_TEXTURE0: u32 = 0x84C0;
    const GL_TEXTURE_2D: u32 = 0x0DE1;
    const GL_RGBA: u32 = 0x1908;
    const GL_UNSIGNED_BYTE: u32 = 0x1401;
    const GL_TEXTURE_MIN_FILTER: u32 = 0x2801;
    const GL_NEAREST: i32 = 0x2600;
    const GL_FRAMEBUFFER: u32 = 0x8D40;
    const GL_COLOR_ATTACHMENT0: u32 = 0x8CE0;
    const GL_FRAMEBUFFER_COMPLETE: u32 = 0x8CD5;
    const GL_VERTEX_SHADER: u32 = 0x8B31;
    const GL_FRAGMENT_SHADER: u32 = 0x8B30;
    const GL_COMPILE_STATUS: u32 = 0x8B81;
    const GL_LINK_STATUS: u32 = 0x8B82;
    const GL_COLOR_BUFFER_BIT: u32 = 0x4000;
    const GL_TRIANGLES: u32 = 0x0004;

    /// Mirror of `AHardwareBuffer_Desc` (android/hardware_buffer.h).
    #[repr(C)]
    #[derive(Default)]
    struct AhbDesc {
        width: u32,
        height: u32,
        layers: u32,
        format: u32,
        usage: u64,
        stride: u32,
        rfu0: u32,
        rfu1: u64,
    }

    #[link(name = "android")]
    extern "C" {
        fn AHardwareBuffer_allocate(desc: *const AhbDesc, out: *mut *mut c_void) -> i32;
        fn AHardwareBuffer_describe(buf: *const c_void, out: *mut AhbDesc);
        fn AHardwareBuffer_lock(
            buf: *mut c_void,
            usage: u64,
            fence: i32,
            rect: *const c_void,
            out_addr: *mut *mut c_void,
        ) -> i32;
        fn AHardwareBuffer_unlock(buf: *mut c_void, fence: *mut i32) -> i32;
        fn AHardwareBuffer_release(buf: *mut c_void);
    }

    #[link(name = "EGL")]
    extern "C" {
        fn eglGetDisplay(native: *mut c_void) -> *mut c_void;
        fn eglInitialize(dpy: *mut c_void, major: *mut i32, minor: *mut i32) -> u32;
        fn eglBindAPI(api: u32) -> u32;
        fn eglChooseConfig(
            dpy: *mut c_void,
            attribs: *const i32,
            configs: *mut *mut c_void,
            count: i32,
            num: *mut i32,
        ) -> u32;
        fn eglCreatePbufferSurface(
            dpy: *mut c_void,
            cfg: *mut c_void,
            attribs: *const i32,
        ) -> *mut c_void;
        fn eglCreateContext(
            dpy: *mut c_void,
            cfg: *mut c_void,
            share: *mut c_void,
            attribs: *const i32,
        ) -> *mut c_void;
        fn eglMakeCurrent(
            dpy: *mut c_void,
            draw: *mut c_void,
            read: *mut c_void,
            ctx: *mut c_void,
        ) -> u32;
        fn eglGetError() -> i32;
        fn eglDestroyContext(dpy: *mut c_void, ctx: *mut c_void) -> u32;
        fn eglDestroySurface(dpy: *mut c_void, surf: *mut c_void) -> u32;
        fn eglTerminate(dpy: *mut c_void) -> u32;
    }

    #[link(name = "GLESv2")]
    extern "C" {
        fn glGetError() -> u32;
        fn glGenTextures(n: i32, tex: *mut u32);
        fn glDeleteTextures(n: i32, tex: *const u32);
        fn glBindTexture(target: u32, tex: u32);
        fn glTexImage2D(
            target: u32,
            level: i32,
            internal: i32,
            w: i32,
            h: i32,
            border: i32,
            format: u32,
            ty: u32,
            data: *const c_void,
        );
        fn glTexParameteri(target: u32, pname: u32, param: i32);
        fn glGenFramebuffers(n: i32, fb: *mut u32);
        fn glBindFramebuffer(target: u32, fb: u32);
        fn glFramebufferTexture2D(target: u32, attach: u32, textarget: u32, tex: u32, level: i32);
        fn glCheckFramebufferStatus(target: u32) -> u32;
        fn glCreateShader(ty: u32) -> u32;
        fn glShaderSource(shader: u32, count: i32, src: *const *const c_char, len: *const i32);
        fn glCompileShader(shader: u32);
        fn glGetShaderiv(shader: u32, pname: u32, out: *mut i32);
        fn glGetShaderInfoLog(shader: u32, max: i32, len: *mut i32, log: *mut c_char);
        fn glCreateProgram() -> u32;
        fn glAttachShader(prog: u32, shader: u32);
        fn glLinkProgram(prog: u32);
        fn glGetProgramiv(prog: u32, pname: u32, out: *mut i32);
        fn glGetProgramInfoLog(prog: u32, max: i32, len: *mut i32, log: *mut c_char);
        fn glUseProgram(prog: u32);
        fn glViewport(x: i32, y: i32, w: i32, h: i32);
        fn glClearColor(r: f32, g: f32, b: f32, a: f32);
        fn glClear(mask: u32);
        fn glActiveTexture(unit: u32);
        fn glDrawArrays(mode: u32, first: i32, count: i32);
        fn glReadPixels(x: i32, y: i32, w: i32, h: i32, format: u32, ty: u32, data: *mut c_void);
    }

    // GLES 3.0 VAO entry points live in libGLESv3 (NDK stub), not libGLESv2.
    #[link(name = "GLESv3")]
    extern "C" {
        fn glGenVertexArrays(n: i32, vao: *mut u32);
        fn glBindVertexArray(vao: u32);
    }

    const VS_SRC: &[u8] = b"#version 300 es\n\
        void main() {\n\
          vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));\n\
          gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n\
        }\n\0";

    const FS_SRC: &[u8] = b"#version 300 es\n\
        #extension GL_OES_EGL_image_external_essl3 : require\n\
        precision mediump float;\n\
        uniform samplerExternalOES tex;\n\
        out vec4 frag;\n\
        void main() {\n\
          frag = texture(tex, vec2(0.5));\n\
        }\n\0";

    /// Name of the last EGL error (or the code if unknown).
    fn egl_err(what: &str) -> String {
        // SAFETY: eglGetError has no preconditions.
        let e = unsafe { eglGetError() };
        format!("{what}: EGL error 0x{e:X}")
    }

    /// Compile one shader stage; returns the GL shader name or the driver's info log.
    unsafe fn compile(ty: u32, src: &[u8]) -> Result<u32, String> {
        let s = glCreateShader(ty);
        let p = src.as_ptr() as *const c_char;
        glShaderSource(s, 1, &p, ptr::null());
        glCompileShader(s);
        let mut ok = 0i32;
        glGetShaderiv(s, GL_COMPILE_STATUS, &mut ok);
        if ok == 0 {
            let mut buf = [0u8; 512];
            let mut len = 0i32;
            glGetShaderInfoLog(
                s,
                buf.len() as i32,
                &mut len,
                buf.as_mut_ptr() as *mut c_char,
            );
            return Err(format!(
                "shader compile failed: {}",
                String::from_utf8_lossy(&buf[..len.max(0) as usize])
            ));
        }
        Ok(s)
    }

    /// Fullscreen-triangle program sampling a samplerExternalOES into the bound FBO.
    unsafe fn build_program() -> Result<u32, String> {
        let vs = compile(GL_VERTEX_SHADER, VS_SRC)?;
        let fs = compile(GL_FRAGMENT_SHADER, FS_SRC)?;
        let prog = glCreateProgram();
        glAttachShader(prog, vs);
        glAttachShader(prog, fs);
        glLinkProgram(prog);
        let mut ok = 0i32;
        glGetProgramiv(prog, GL_LINK_STATUS, &mut ok);
        if ok == 0 {
            let mut buf = [0u8; 512];
            let mut len = 0i32;
            glGetProgramInfoLog(
                prog,
                buf.len() as i32,
                &mut len,
                buf.as_mut_ptr() as *mut c_char,
            );
            return Err(format!(
                "program link failed: {}",
                String::from_utf8_lossy(&buf[..len.max(0) as usize])
            ));
        }
        Ok(prog)
    }

    /// Full self-test. Returns the center pixel read back from the imported texture.
    unsafe fn run() -> Result<[u8; 4], String> {
        // 1. Allocate and CPU-fill an opaque red 64x64 RGBA8 buffer.
        let desc = AhbDesc {
            width: SIZE as u32,
            height: SIZE as u32,
            layers: 1,
            format: AHB_FORMAT_R8G8B8A8_UNORM,
            usage: AHB_USAGE_CPU_WRITE_OFTEN
                | AHB_USAGE_GPU_SAMPLED_IMAGE
                | AHB_USAGE_GPU_COLOR_OUTPUT,
            ..Default::default()
        };
        let mut ahb: *mut c_void = ptr::null_mut();
        let rc = AHardwareBuffer_allocate(&desc, &mut ahb);
        if rc != 0 || ahb.is_null() {
            return Err(format!("AHardwareBuffer_allocate rc={rc}"));
        }
        let mut info = AhbDesc::default();
        AHardwareBuffer_describe(ahb, &mut info);
        let mut addr: *mut c_void = ptr::null_mut();
        let rc = AHardwareBuffer_lock(ahb, AHB_USAGE_CPU_WRITE_OFTEN, -1, ptr::null(), &mut addr);
        if rc != 0 || addr.is_null() {
            return Err(format!("AHardwareBuffer_lock rc={rc}"));
        }
        let stride = info.stride as usize;
        let px = addr as *mut u8;
        for y in 0..SIZE as usize {
            for x in 0..SIZE as usize {
                let o = (y * stride + x) * 4;
                *px.add(o) = 255;
                *px.add(o + 1) = 0;
                *px.add(o + 2) = 0;
                *px.add(o + 3) = 255;
            }
        }
        let mut fence = -1i32;
        AHardwareBuffer_unlock(ahb, &mut fence);

        // 2. EGL: default display, GLES3 1x1 pbuffer, make current.
        let dpy = eglGetDisplay(ptr::null_mut());
        if dpy.is_null() {
            return Err(egl_err("eglGetDisplay returned NULL"));
        }
        let (mut maj, mut min) = (0i32, 0i32);
        if eglInitialize(dpy, &mut maj, &mut min) != EGL_TRUE {
            return Err(egl_err("eglInitialize"));
        }
        eglBindAPI(EGL_OPENGL_ES_API);
        let cfg_attribs = [
            EGL_SURFACE_TYPE,
            EGL_PBUFFER_BIT,
            EGL_RENDERABLE_TYPE,
            EGL_OPENGL_ES3_BIT,
            EGL_RED_SIZE,
            8,
            EGL_GREEN_SIZE,
            8,
            EGL_BLUE_SIZE,
            8,
            EGL_ALPHA_SIZE,
            8,
            EGL_NONE,
        ];
        let mut cfg: *mut c_void = ptr::null_mut();
        let mut n = 0i32;
        if eglChooseConfig(dpy, cfg_attribs.as_ptr(), &mut cfg, 1, &mut n) != EGL_TRUE || n < 1 {
            return Err(egl_err("eglChooseConfig (no pbuffer ES3 config)"));
        }
        let pb_attribs = [EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE];
        let surf = eglCreatePbufferSurface(dpy, cfg, pb_attribs.as_ptr());
        if surf.is_null() {
            return Err(egl_err("eglCreatePbufferSurface"));
        }
        let ctx_attribs = [EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE];
        let ctx = eglCreateContext(dpy, cfg, ptr::null_mut(), ctx_attribs.as_ptr());
        if ctx.is_null() {
            return Err(egl_err("eglCreateContext"));
        }
        if eglMakeCurrent(dpy, surf, surf, ctx) != EGL_TRUE {
            return Err(egl_err("eglMakeCurrent"));
        }

        // 3. Import the AHB under test.
        let tex = import_ahb(dpy as *const c_void, ahb, SIZE, SIZE)
            .map_err(|e| format!("import_ahb: {e}"))?;

        // 4. Draw the external texture into a 2D FBO and read back the center pixel.
        let mut fbo_tex = 0u32;
        glGenTextures(1, &mut fbo_tex);
        glBindTexture(GL_TEXTURE_2D, fbo_tex);
        glTexImage2D(
            GL_TEXTURE_2D,
            0,
            GL_RGBA as i32,
            SIZE,
            SIZE,
            0,
            GL_RGBA,
            GL_UNSIGNED_BYTE,
            ptr::null(),
        );
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        let mut fbo = 0u32;
        glGenFramebuffers(1, &mut fbo);
        glBindFramebuffer(GL_FRAMEBUFFER, fbo);
        glFramebufferTexture2D(
            GL_FRAMEBUFFER,
            GL_COLOR_ATTACHMENT0,
            GL_TEXTURE_2D,
            fbo_tex,
            0,
        );
        let status = glCheckFramebufferStatus(GL_FRAMEBUFFER);
        if status != GL_FRAMEBUFFER_COMPLETE {
            return Err(format!("FBO incomplete: 0x{status:X}"));
        }
        let mut vao = 0u32;
        glGenVertexArrays(1, &mut vao);
        glBindVertexArray(vao);
        let prog = build_program()?;
        glUseProgram(prog);
        glViewport(0, 0, SIZE, SIZE);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_EXTERNAL_OES, tex.id);
        glClearColor(0.0, 0.0, 0.0, 0.0);
        glClear(GL_COLOR_BUFFER_BIT);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        let mut out = [0u8; 4];
        glReadPixels(
            SIZE / 2,
            SIZE / 2,
            1,
            1,
            GL_RGBA,
            GL_UNSIGNED_BYTE,
            out.as_mut_ptr() as *mut c_void,
        );
        let gl_err = glGetError();
        if gl_err != GL_NO_ERROR {
            return Err(format!("GL error 0x{gl_err:X} after draw/readback"));
        }

        // 5. Cleanup.
        glBindTexture(GL_TEXTURE_EXTERNAL_OES, 0);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glDeleteTextures(1, &fbo_tex);
        destroy_texture(tex).map_err(|e| format!("destroy_texture: {e}"))?;
        eglMakeCurrent(dpy, ptr::null_mut(), ptr::null_mut(), ptr::null_mut());
        eglDestroyContext(dpy, ctx);
        eglDestroySurface(dpy, surf);
        eglTerminate(dpy);
        AHardwareBuffer_release(ahb);
        Ok(out)
    }

    pub fn main() -> i32 {
        // SAFETY: all FFI calls are guarded by the checks in `run`; process-local GL/EGL state.
        match unsafe { run() } {
            Ok([r, g, b, a]) => {
                println!("AHB_IMPORT_OK px={r},{g},{b},{a}");
                0
            }
            Err(e) => {
                println!("AHB_IMPORT_FAIL {e}");
                1
            }
        }
    }
}

#[cfg(target_os = "android")]
fn main() {
    std::process::exit(android::main());
}

#[cfg(not(target_os = "android"))]
fn main() {
    println!("AHB_IMPORT_FAIL ahb-selftest is Android-only");
    std::process::exit(1);
}
