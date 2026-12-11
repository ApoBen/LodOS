// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! AHardwareBuffer -> GLES texture import (zero-copy display step 1, T173).
//!
//! Port of tawc `compositor/src/gl_import.rs`
//! (https://github.com/wmww/tawc, commit a49a4075228f4801dadc1eee584aed33fe8ea4ce).
//! tawc code outside `deps/` is MIT (LICENSE.MIT, Copyright (c) 2026 Sophie Winter);
//! MIT is compatible with LodOS GPL-3.0-or-later. See THIRD_PARTY.md.
//!
//! LodOS changes vs. upstream:
//! - EGL/GL entry points are resolved with dlopen/dlsym (libEGL.so, libGLESv2.so) and
//!   eglGetProcAddress; no smithay renderer types, no libloading, no new crate deps.
//! - Returns a plain `GlTexture` handle (GL name + size); the caller wraps it as needed.
//! - Explicit error enum; argument validation and format/error mapping are host-testable.
//!
//! Contract: the EGL context for `display` must be current on the calling thread.
//! The EGL display must support EGL_ANDROID_image_native_buffer and
//! GL_OES_EGL_image_external (gated by the `ahb-import` cargo feature; default off).

use std::ffi::c_void;
#[cfg(target_os = "android")]
use std::ffi::{c_char, CString};
#[cfg(target_os = "android")]
use std::sync::OnceLock;

// ---- EGL / GL constants (not all present in libc / smithay bindings) ----
pub const EGL_NATIVE_BUFFER_ANDROID: u32 = 0x3140;
pub const EGL_IMAGE_PRESERVED_KHR: i32 = 0x30D2;
pub const EGL_NONE: i32 = 0x3038;
pub const EGL_TRUE: i32 = 1;
pub const GL_TEXTURE_EXTERNAL_OES: u32 = 0x8D65;
pub const GL_TEXTURE_MIN_FILTER: u32 = 0x2801;
pub const GL_TEXTURE_MAG_FILTER: u32 = 0x2800;
pub const GL_LINEAR: i32 = 0x2601;
pub const GL_NO_ERROR: u32 = 0;

// GL sized internal formats used for AHB mapping.
pub const GL_RGBA8: u32 = 0x8058;
pub const GL_RGB8: u32 = 0x8051;
pub const GL_RGB565: u32 = 0x8D62;
pub const GL_RGBA16F: u32 = 0x881A;
pub const GL_RGB10_A2: u32 = 0x8059;

// AHardwareBuffer_Format values (android/hardware_buffer.h).
pub const AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM: u32 = 1;
pub const AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM: u32 = 2;
pub const AHARDWAREBUFFER_FORMAT_R8G8B8_UNORM: u32 = 3;
pub const AHARDWAREBUFFER_FORMAT_R5G6B5_UNORM: u32 = 4;
pub const AHARDWAREBUFFER_FORMAT_R16G16B16A16_FLOAT: u32 = 0x16;
pub const AHARDWAREBUFFER_FORMAT_R10G10B10A2_UNORM: u32 = 0x2B;

/// Errors from AHB import. `Copy` so the cached loader result can be returned by value.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AhbImportError {
    /// Not built for Android (host builds only run the pure-logic parts).
    NotAndroid,
    /// Null EGLDisplay passed in.
    NullDisplay,
    /// Null AHardwareBuffer passed in.
    NullBuffer,
    /// Width or height <= 0.
    InvalidSize { width: i32, height: i32 },
    /// A required EGL/GL entry point could not be resolved (name).
    MissingSymbol(&'static str),
    /// libEGL / libGLESv2 could not be opened.
    LibraryUnavailable(&'static str),
    /// eglGetNativeClientBufferANDROID returned NULL.
    NullClientBuffer,
    /// eglCreateImageKHR failed; carries the EGL error code.
    EglImage(u32),
    /// glGenTextures returned 0.
    GlGenFailed,
    /// glEGLImageTargetTexture2DOES (or surrounding GL call) raised a GL error.
    GlError(u32),
    /// AHB format has no GL mapping in `gl_internal_format_for_ahb`.
    UnsupportedFormat(u32),
}

impl std::fmt::Display for AhbImportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match *self {
            Self::NotAndroid => write!(f, "AHB import requires an Android build"),
            Self::NullDisplay => write!(f, "null EGLDisplay"),
            Self::NullBuffer => write!(f, "null AHardwareBuffer"),
            Self::InvalidSize { width, height } => write!(f, "invalid size {width}x{height}"),
            Self::MissingSymbol(s) => write!(f, "missing EGL/GL symbol {s}"),
            Self::LibraryUnavailable(l) => write!(f, "cannot open {l}"),
            Self::NullClientBuffer => write!(f, "eglGetNativeClientBufferANDROID returned NULL"),
            Self::EglImage(e) => write!(f, "eglCreateImageKHR failed: {}", egl_error_name(e)),
            Self::GlGenFailed => write!(f, "glGenTextures returned 0"),
            Self::GlError(e) => write!(f, "GL error 0x{e:X} after EGLImage import"),
            Self::UnsupportedFormat(fmt) => write!(f, "no GL mapping for AHB format 0x{fmt:X}"),
        }
    }
}

impl std::error::Error for AhbImportError {}

/// A GL texture backed by an imported AHardwareBuffer (EGLImage source).
/// Owns the GL name; release with [`destroy_texture`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct GlTexture {
    pub id: u32,
    pub target: u32,
    pub width: i32,
    pub height: i32,
}

/// Map an AHardwareBuffer format to the GL sized internal format used for the import.
pub fn gl_internal_format_for_ahb(format: u32) -> Result<u32, AhbImportError> {
    match format {
        AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM => Ok(GL_RGBA8),
        AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM | AHARDWAREBUFFER_FORMAT_R8G8B8_UNORM => Ok(GL_RGB8),
        AHARDWAREBUFFER_FORMAT_R5G6B5_UNORM => Ok(GL_RGB565),
        AHARDWAREBUFFER_FORMAT_R16G16B16A16_FLOAT => Ok(GL_RGBA16F),
        AHARDWAREBUFFER_FORMAT_R10G10B10A2_UNORM => Ok(GL_RGB10_A2),
        other => Err(AhbImportError::UnsupportedFormat(other)),
    }
}

/// Reverse mapping: GL sized internal format -> preferred AHB format.
/// `GL_RGB8` maps to `R8G8B8_UNORM` (the X8 variant is only reachable forward).
pub fn ahb_format_for_gl_internal(internal: u32) -> Option<u32> {
    match internal {
        GL_RGBA8 => Some(AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM),
        GL_RGB8 => Some(AHARDWAREBUFFER_FORMAT_R8G8B8_UNORM),
        GL_RGB565 => Some(AHARDWAREBUFFER_FORMAT_R5G6B5_UNORM),
        GL_RGBA16F => Some(AHARDWAREBUFFER_FORMAT_R16G16B16A16_FLOAT),
        GL_RGB10_A2 => Some(AHARDWAREBUFFER_FORMAT_R10G10B10A2_UNORM),
        _ => None,
    }
}

/// Human-readable EGL error name (EGL 1.5 error codes 0x3000..=0x300E).
pub fn egl_error_name(code: u32) -> &'static str {
    match code {
        0x3000 => "EGL_SUCCESS",
        0x3001 => "EGL_NOT_INITIALIZED",
        0x3002 => "EGL_BAD_ACCESS",
        0x3003 => "EGL_BAD_ALLOC",
        0x3004 => "EGL_BAD_ATTRIBUTE",
        0x3005 => "EGL_BAD_CONFIG",
        0x3006 => "EGL_BAD_CONTEXT",
        0x3007 => "EGL_BAD_CURRENT_SURFACE",
        0x3008 => "EGL_BAD_DISPLAY",
        0x3009 => "EGL_BAD_MATCH",
        0x300A => "EGL_BAD_NATIVE_PIXMAP",
        0x300B => "EGL_BAD_NATIVE_WINDOW",
        0x300C => "EGL_BAD_PARAMETER",
        0x300D => "EGL_BAD_SURFACE",
        0x300E => "EGL_CONTEXT_LOST",
        _ => "EGL_UNKNOWN_ERROR",
    }
}

/// Import an AHardwareBuffer as a GL_TEXTURE_EXTERNAL_OES texture.
///
/// `display` is the raw EGLDisplay; `ahb` is an `AHardwareBuffer*`.
/// The EGLImage is destroyed before returning (the GL texture keeps its own reference).
///
/// # Safety-relevant contract
/// `ahb` must be a valid AHardwareBuffer that stays alive for the call, and the EGL
/// context must be current. Argument checks run before any FFI.
pub fn import_ahb(
    display: *const c_void,
    ahb: *mut c_void,
    width: i32,
    height: i32,
) -> Result<GlTexture, AhbImportError> {
    if display.is_null() {
        return Err(AhbImportError::NullDisplay);
    }
    if ahb.is_null() {
        return Err(AhbImportError::NullBuffer);
    }
    if width <= 0 || height <= 0 {
        return Err(AhbImportError::InvalidSize { width, height });
    }
    import_impl(display, ahb, width, height)
}

/// Delete the GL texture created by [`import_ahb`]. Must be called with the same context current.
pub fn destroy_texture(tex: GlTexture) -> Result<(), AhbImportError> {
    destroy_impl(tex)
}

#[cfg(not(target_os = "android"))]
fn import_impl(
    _display: *const c_void,
    _ahb: *mut c_void,
    _width: i32,
    _height: i32,
) -> Result<GlTexture, AhbImportError> {
    Err(AhbImportError::NotAndroid)
}

#[cfg(not(target_os = "android"))]
fn destroy_impl(_tex: GlTexture) -> Result<(), AhbImportError> {
    Err(AhbImportError::NotAndroid)
}

// ---- Android: EGL/GL entry points, resolved once ----

#[cfg(target_os = "android")]
type FnGetProcAddress = unsafe extern "C" fn(*const c_char) -> *const c_void;
#[cfg(target_os = "android")]
type FnEglGetError = unsafe extern "C" fn() -> i32;
#[cfg(target_os = "android")]
type FnEglGetNativeClientBuffer = unsafe extern "C" fn(*const c_void) -> *mut c_void;
#[cfg(target_os = "android")]
type FnEglCreateImage =
    unsafe extern "C" fn(*const c_void, *const c_void, u32, *mut c_void, *const i32) -> *mut c_void;
#[cfg(target_os = "android")]
type FnEglDestroyImage = unsafe extern "C" fn(*const c_void, *mut c_void) -> u32;
#[cfg(target_os = "android")]
type FnGlGenTextures = unsafe extern "C" fn(i32, *mut u32);
#[cfg(target_os = "android")]
type FnGlDeleteTextures = unsafe extern "C" fn(i32, *const u32);
#[cfg(target_os = "android")]
type FnGlBindTexture = unsafe extern "C" fn(u32, u32);
#[cfg(target_os = "android")]
type FnGlTexParameteri = unsafe extern "C" fn(u32, u32, i32);
#[cfg(target_os = "android")]
type FnGlEglImageTargetTexture2DOes = unsafe extern "C" fn(u32, *mut c_void);
#[cfg(target_os = "android")]
type FnGlGetError = unsafe extern "C" fn() -> u32;

#[cfg(target_os = "android")]
struct Procs {
    egl_get_error: FnEglGetError,
    egl_get_native_client_buffer: FnEglGetNativeClientBuffer,
    egl_create_image: FnEglCreateImage,
    egl_destroy_image: FnEglDestroyImage,
    gl_gen_textures: FnGlGenTextures,
    gl_delete_textures: FnGlDeleteTextures,
    gl_bind_texture: FnGlBindTexture,
    gl_tex_parameteri: FnGlTexParameteri,
    gl_egl_image_target_texture_2d: FnGlEglImageTargetTexture2DOes,
    gl_get_error: FnGlGetError,
}

#[cfg(target_os = "android")]
static PROCS: OnceLock<Result<Procs, AhbImportError>> = OnceLock::new();

#[cfg(target_os = "android")]
fn procs() -> Result<&'static Procs, AhbImportError> {
    PROCS.get_or_init(load_procs).as_ref().map_err(|e| *e)
}

#[cfg(target_os = "android")]
fn open_lib(name: &'static [u8], label: &'static str) -> Result<*mut c_void, AhbImportError> {
    // SAFETY: name is NUL-terminated static bytes; dlopen with RTLD_NOW has no preconditions.
    let h = unsafe { libc::dlopen(name.as_ptr() as *const c_char, libc::RTLD_NOW) };
    if h.is_null() {
        Err(AhbImportError::LibraryUnavailable(label))
    } else {
        Ok(h)
    }
}

#[cfg(target_os = "android")]
fn dl_sym(handle: *mut c_void, name: &'static str) -> Result<*const c_void, AhbImportError> {
    let c = CString::new(name).map_err(|_| AhbImportError::MissingSymbol(name))?;
    // SAFETY: handle came from a successful dlopen; c is NUL-terminated.
    let p = unsafe { libc::dlsym(handle, c.as_ptr()) };
    if p.is_null() {
        Err(AhbImportError::MissingSymbol(name))
    } else {
        Ok(p as *const c_void)
    }
}

#[cfg(target_os = "android")]
fn load_procs() -> Result<Procs, AhbImportError> {
    let egl = open_lib(b"libEGL.so\0", "libEGL.so")?;
    let gles = open_lib(b"libGLESv2.so\0", "libGLESv2.so")?;

    // SAFETY: eglGetProcAddress has the standard EGL signature.
    let get_proc: FnGetProcAddress =
        unsafe { std::mem::transmute(dl_sym(egl, "eglGetProcAddress")?) };
    let egl_ext = |name: &'static str| -> Result<*const c_void, AhbImportError> {
        let c = CString::new(name).map_err(|_| AhbImportError::MissingSymbol(name))?;
        // SAFETY: c is NUL-terminated; the driver returns a valid function pointer or NULL.
        let p = unsafe { get_proc(c.as_ptr()) };
        if p.is_null() {
            Err(AhbImportError::MissingSymbol(name))
        } else {
            Ok(p)
        }
    };

    // SAFETY (all transmutes below): each pointer was resolved for the named symbol,
    // whose C signature matches the Fn* alias declared above.
    unsafe {
        Ok(Procs {
            egl_get_error: std::mem::transmute(dl_sym(egl, "eglGetError")?),
            egl_get_native_client_buffer: std::mem::transmute(egl_ext(
                "eglGetNativeClientBufferANDROID",
            )?),
            egl_create_image: std::mem::transmute(egl_ext("eglCreateImageKHR")?),
            egl_destroy_image: std::mem::transmute(egl_ext("eglDestroyImageKHR")?),
            gl_gen_textures: std::mem::transmute(dl_sym(gles, "glGenTextures")?),
            gl_delete_textures: std::mem::transmute(dl_sym(gles, "glDeleteTextures")?),
            gl_bind_texture: std::mem::transmute(dl_sym(gles, "glBindTexture")?),
            gl_tex_parameteri: std::mem::transmute(dl_sym(gles, "glTexParameteri")?),
            gl_egl_image_target_texture_2d: std::mem::transmute(egl_ext(
                "glEGLImageTargetTexture2DOES",
            )?),
            gl_get_error: std::mem::transmute(dl_sym(gles, "glGetError")?),
        })
    }
}

#[cfg(target_os = "android")]
fn import_impl(
    display: *const c_void,
    ahb: *mut c_void,
    width: i32,
    height: i32,
) -> Result<GlTexture, AhbImportError> {
    let p = procs()?;
    // SAFETY: caller guarantees a current EGL context and a live AHardwareBuffer (see import_ahb).
    unsafe {
        // Clear stale GL errors so the post-import check reflects this call only.
        while (p.gl_get_error)() != GL_NO_ERROR {}

        let client_buffer = (p.egl_get_native_client_buffer)(ahb as *const c_void);
        if client_buffer.is_null() {
            return Err(AhbImportError::NullClientBuffer);
        }

        let attribs: [i32; 3] = [EGL_IMAGE_PRESERVED_KHR, EGL_TRUE, EGL_NONE];
        let image = (p.egl_create_image)(
            display,
            std::ptr::null(),
            EGL_NATIVE_BUFFER_ANDROID,
            client_buffer,
            attribs.as_ptr(),
        );
        if image.is_null() {
            return Err(AhbImportError::EglImage((p.egl_get_error)() as u32));
        }

        let mut tex: u32 = 0;
        (p.gl_gen_textures)(1, &mut tex);
        if tex == 0 {
            (p.egl_destroy_image)(display, image);
            return Err(AhbImportError::GlGenFailed);
        }

        (p.gl_bind_texture)(GL_TEXTURE_EXTERNAL_OES, tex);
        (p.gl_egl_image_target_texture_2d)(GL_TEXTURE_EXTERNAL_OES, image);
        let gl_err = (p.gl_get_error)();
        if gl_err != GL_NO_ERROR {
            (p.gl_bind_texture)(GL_TEXTURE_EXTERNAL_OES, 0);
            (p.gl_delete_textures)(1, &tex);
            (p.egl_destroy_image)(display, image);
            return Err(AhbImportError::GlError(gl_err));
        }

        // The GL texture holds its own reference to the buffer; the EGLImage is no longer needed.
        (p.egl_destroy_image)(display, image);

        (p.gl_tex_parameteri)(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        (p.gl_tex_parameteri)(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        (p.gl_bind_texture)(GL_TEXTURE_EXTERNAL_OES, 0);

        Ok(GlTexture {
            id: tex,
            target: GL_TEXTURE_EXTERNAL_OES,
            width,
            height,
        })
    }
}

#[cfg(target_os = "android")]
fn destroy_impl(tex: GlTexture) -> Result<(), AhbImportError> {
    let p = procs()?;
    // SAFETY: tex.id was created by import_ahb; caller guarantees the context is current.
    unsafe {
        (p.gl_delete_textures)(1, &tex.id);
        if (p.gl_get_error)() != GL_NO_ERROR {
            return Err(AhbImportError::GlError((p.gl_get_error)()));
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ahb_format_forward_mapping() {
        assert_eq!(
            gl_internal_format_for_ahb(AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM),
            Ok(GL_RGBA8)
        );
        assert_eq!(
            gl_internal_format_for_ahb(AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM),
            Ok(GL_RGB8)
        );
        assert_eq!(
            gl_internal_format_for_ahb(AHARDWAREBUFFER_FORMAT_R5G6B5_UNORM),
            Ok(GL_RGB565)
        );
        assert_eq!(
            gl_internal_format_for_ahb(AHARDWAREBUFFER_FORMAT_R16G16B16A16_FLOAT),
            Ok(GL_RGBA16F)
        );
        assert_eq!(
            gl_internal_format_for_ahb(AHARDWAREBUFFER_FORMAT_R10G10B10A2_UNORM),
            Ok(GL_RGB10_A2)
        );
    }

    #[test]
    fn ahb_format_reverse_roundtrip() {
        for fmt in [
            AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM,
            AHARDWAREBUFFER_FORMAT_R8G8B8_UNORM,
            AHARDWAREBUFFER_FORMAT_R5G6B5_UNORM,
            AHARDWAREBUFFER_FORMAT_R16G16B16A16_FLOAT,
            AHARDWAREBUFFER_FORMAT_R10G10B10A2_UNORM,
        ] {
            let gl = gl_internal_format_for_ahb(fmt).unwrap();
            assert_eq!(ahb_format_for_gl_internal(gl), Some(fmt), "fmt 0x{fmt:X}");
        }
        // X8 has no reverse mapping of its own: GL_RGB8 comes back as R8G8B8.
        assert_eq!(
            ahb_format_for_gl_internal(GL_RGB8),
            Some(AHARDWAREBUFFER_FORMAT_R8G8B8_UNORM)
        );
        assert_eq!(ahb_format_for_gl_internal(0xDEAD), None);
    }

    #[test]
    fn ahb_unsupported_format_is_error() {
        assert_eq!(
            gl_internal_format_for_ahb(0x7FFF),
            Err(AhbImportError::UnsupportedFormat(0x7FFF))
        );
    }

    #[test]
    fn ahb_error_names_and_display() {
        assert_eq!(egl_error_name(0x3008), "EGL_BAD_DISPLAY");
        assert_eq!(egl_error_name(0x3003), "EGL_BAD_ALLOC");
        assert_eq!(egl_error_name(0x1234), "EGL_UNKNOWN_ERROR");
        let msg = AhbImportError::EglImage(0x3004).to_string();
        assert!(msg.contains("EGL_BAD_ATTRIBUTE"), "{msg}");
        assert!(AhbImportError::InvalidSize {
            width: 0,
            height: 4
        }
        .to_string()
        .contains("0x4"));
    }

    #[test]
    fn ahb_argument_validation_before_ffi() {
        let dummy = 1usize as *const c_void;
        let mut buf = 0u8;
        let ahb = &mut buf as *mut u8 as *mut c_void;
        assert_eq!(
            import_ahb(std::ptr::null(), ahb, 4, 4),
            Err(AhbImportError::NullDisplay)
        );
        assert_eq!(
            import_ahb(dummy, std::ptr::null_mut(), 4, 4),
            Err(AhbImportError::NullBuffer)
        );
        assert_eq!(
            import_ahb(dummy, ahb, 0, 4),
            Err(AhbImportError::InvalidSize {
                width: 0,
                height: 4
            })
        );
        assert_eq!(
            import_ahb(dummy, ahb, 16, -1),
            Err(AhbImportError::InvalidSize {
                width: 16,
                height: -1
            })
        );
    }

    #[test]
    fn egl_error_name_covers_full_range() {
        let names: Vec<&str> = (0x3000..=0x300E).map(egl_error_name).collect();
        assert_eq!(names[0], "EGL_SUCCESS");
        assert_eq!(names[0x0E], "EGL_CONTEXT_LOST");
        for n in &names {
            assert!(!n.contains("UNKNOWN"), "{n}");
        }
        let mut sorted = names.clone();
        sorted.sort_unstable();
        sorted.dedup();
        assert_eq!(sorted.len(), names.len(), "duplicate EGL error names");
        assert_eq!(egl_error_name(0x2FFF), "EGL_UNKNOWN_ERROR");
        assert_eq!(egl_error_name(0x300F), "EGL_UNKNOWN_ERROR");
    }

    #[test]
    fn ahb_error_display_every_variant() {
        let cases: [(AhbImportError, &str); 8] = [
            (AhbImportError::NotAndroid, "Android"),
            (AhbImportError::NullDisplay, "EGLDisplay"),
            (AhbImportError::NullBuffer, "AHardwareBuffer"),
            (AhbImportError::MissingSymbol("x"), "missing"),
            (AhbImportError::LibraryUnavailable("libEGL.so"), "libEGL.so"),
            (AhbImportError::NullClientBuffer, "NULL"),
            (AhbImportError::GlGenFailed, "glGenTextures"),
            (AhbImportError::GlError(0x502), "0x502"),
        ];
        for (err, needle) in cases {
            assert!(err.to_string().contains(needle), "{err} lacks {needle}");
        }
        // Source is not overridden: the Error impl stays a plain Display wrapper.
        assert!(std::error::Error::source(&AhbImportError::NullDisplay).is_none());
    }

    #[test]
    fn ahb_texture_handle_equality_and_destroy_host_build() {
        let a = GlTexture {
            id: 7,
            target: GL_TEXTURE_EXTERNAL_OES,
            width: 640,
            height: 480,
        };
        let b = GlTexture { height: 480, ..a };
        assert_eq!(a, b);
        assert_ne!(a, GlTexture { id: 8, ..a });
        if !cfg!(target_os = "android") {
            assert_eq!(
                destroy_texture(a),
                Err(AhbImportError::NotAndroid),
                "host builds cannot delete GL textures"
            );
        }
    }

    #[test]
    fn ahb_host_build_reports_not_android() {
        let dummy = 1usize as *const c_void;
        let mut buf = 0u8;
        let ahb = &mut buf as *mut u8 as *mut c_void;
        if !cfg!(target_os = "android") {
            assert_eq!(
                import_ahb(dummy, ahb, 8, 8),
                Err(AhbImportError::NotAndroid)
            );
        }
    }
}
