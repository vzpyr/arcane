#![allow(clippy::not_unsafe_ptr_arg_deref)]

use khronos_egl as egl;
use std::collections::HashMap;
use std::ffi::c_void;
use wayland_client::Proxy;
use wayland_client::protocol::wl_surface::WlSurface;
use wayland_egl::WlEglSurface;

use super::{DamageRect, RenderBackend, physical_size};
use crate::flutter_sys::*;

type SwapBuffersWithDamageFn =
    unsafe extern "C" fn(*mut c_void, *mut c_void, *const i32, i32) -> egl::Boolean;

struct EglSurfaceUserData {
    backend_ptr: *mut EglBackend,
    view_id: i64,
}

unsafe extern "C" fn make_surface_current(
    user_data: *mut c_void,
    state_changed: *mut bool,
) -> bool {
    unsafe {
        let data = &*(user_data as *const EglSurfaceUserData);
        let backend = &*data.backend_ptr;
        let ok = backend.make_current(data.view_id);
        if !state_changed.is_null() {
            *state_changed = false;
        }
        ok
    }
}

unsafe extern "C" fn clear_surface_current(
    _user_data: *mut c_void,
    state_changed: *mut bool,
) -> bool {
    unsafe {
        if !state_changed.is_null() {
            *state_changed = false;
        }
        true
    }
}

unsafe extern "C" fn destroy_surface_user_data(user_data: *mut c_void) {
    unsafe {
        if !user_data.is_null() {
            drop(Box::from_raw(user_data as *mut EglSurfaceUserData));
        }
    }
}

struct EglViewTarget {
    wl_egl: WlEglSurface,
    egl_surface: egl::Surface,
    swap_interval_configured: bool,
    phys_width: u32,
    phys_height: u32,
}

pub struct EglBackend {
    egl: egl::DynamicInstance<egl::EGL1_5>,
    display: egl::Display,
    context: egl::Context,
    resource_context: Option<egl::Context>,
    config: egl::Config,
    pbuffer: Option<egl::Surface>,
    swap_buffers_with_damage: Option<SwapBuffersWithDamageFn>,
    views: HashMap<i64, EglViewTarget>,
}

impl EglBackend {
    pub fn new(wayland_display_ptr: *mut std::ffi::c_void) -> Result<Self, String> {
        let egl = unsafe { egl::DynamicInstance::<egl::EGL1_5>::load_required() }
            .map_err(|e| format!("Failed to dynamically load EGL 1.5: {:?}", e))?;

        let display = unsafe { egl.get_display(wayland_display_ptr) }
            .ok_or_else(|| "eglGetDisplay returned None for Wayland display".to_string())?;

        let (major, minor) = egl
            .initialize(display)
            .map_err(|e| format!("eglInitialize failed: {:?}", e))?;
        crate::logging::debug(
            "Initialized EGL display",
            Some("egl"),
            Some(&format!("version: {}.{}", major, minor)),
        );

        egl.bind_api(egl::OPENGL_ES_API)
            .map_err(|e| format!("eglBindAPI(OPENGL_ES_API) failed: {:?}", e))?;

        let config_attribs = [
            egl::SURFACE_TYPE,
            egl::WINDOW_BIT | egl::PBUFFER_BIT,
            egl::RENDERABLE_TYPE,
            egl::OPENGL_ES2_BIT,
            egl::RED_SIZE,
            8,
            egl::GREEN_SIZE,
            8,
            egl::BLUE_SIZE,
            8,
            egl::ALPHA_SIZE,
            8,
            egl::NONE,
        ];

        let config = egl
            .choose_first_config(display, &config_attribs)
            .map_err(|e| format!("eglChooseConfig error: {:?}", e))?
            .ok_or_else(|| "No suitable 8-bit alpha EGL config found".to_string())?;

        let context_attribs = [egl::CONTEXT_CLIENT_VERSION, 2, egl::NONE];

        let context = egl
            .create_context(display, config, None, &context_attribs)
            .map_err(|e| format!("eglCreateContext failed: {:?}", e))?;

        let resource_context = egl
            .create_context(display, config, Some(context), &context_attribs)
            .ok();

        let pbuffer_attribs = [egl::WIDTH, 1, egl::HEIGHT, 1, egl::NONE];
        let pbuffer = egl
            .create_pbuffer_surface(display, config, &pbuffer_attribs)
            .ok();
        let swap_buffers_with_damage = resolve_swap_buffers_with_damage(&egl, display);
        crate::logging::debug(
            "EGL pbuffer and damage capabilities configured",
            Some("egl"),
            Some(&format!(
                "pbuffer: {}, partial_damage: {}",
                pbuffer.is_some(),
                swap_buffers_with_damage.is_some()
            )),
        );

        Ok(Self {
            egl,
            display,
            context,
            resource_context,
            config,
            pbuffer,
            swap_buffers_with_damage,
            views: HashMap::new(),
        })
    }
}

fn resolve_swap_buffers_with_damage(
    egl: &egl::DynamicInstance<egl::EGL1_5>,
    display: egl::Display,
) -> Option<SwapBuffersWithDamageFn> {
    let extensions = egl.query_string(Some(display), egl::EXTENSIONS).ok()?;
    let ext_str = extensions.to_str().ok()?;
    let symbol = if ext_str
        .split_whitespace()
        .any(|ext| ext == "EGL_KHR_swap_buffers_with_damage")
    {
        "eglSwapBuffersWithDamageKHR"
    } else if ext_str
        .split_whitespace()
        .any(|ext| ext == "EGL_EXT_swap_buffers_with_damage")
    {
        "eglSwapBuffersWithDamageEXT"
    } else {
        return None;
    };
    let proc_fn = egl.get_proc_address(symbol)?;
    Some(unsafe { std::mem::transmute::<extern "system" fn(), SwapBuffersWithDamageFn>(proc_fn) })
}

impl RenderBackend for EglBackend {
    fn name(&self) -> &'static str {
        "EGL"
    }

    fn create_surface(
        &mut self,
        view_id: i64,
        surface: &WlSurface,
        width: u32,
        height: u32,
        scale: f64,
    ) -> Result<(), String> {
        let (phys_w, phys_h) = physical_size(width, height, scale);

        let wl_egl = WlEglSurface::new(surface.id(), phys_w as i32, phys_h as i32)
            .map_err(|e| format!("Failed to create WlEglSurface: {:?}", e))?;

        let egl_surface = unsafe {
            self.egl
                .create_window_surface(self.display, self.config, wl_egl.ptr() as *mut _, None)
        }
        .map_err(|e| format!("eglCreateWindowSurface failed: {:?}", e))?;

        self.views.insert(
            view_id,
            EglViewTarget {
                wl_egl,
                egl_surface,
                swap_interval_configured: false,
                phys_width: phys_w,
                phys_height: phys_h,
            },
        );

        crate::logging::debug(
            "Created EGL surface",
            Some("view"),
            Some(&format!(
                "view_id: {}, egl_surface: {:?}, size: {}x{}, scale: {}",
                view_id, egl_surface, phys_w, phys_h, scale
            )),
        );

        Ok(())
    }

    fn resize_surface(
        &mut self,
        view_id: i64,
        width: u32,
        height: u32,
        scale: f64,
    ) -> Result<(), String> {
        if let Some(target) = self.views.get_mut(&view_id) {
            let (phys_w, phys_h) = physical_size(width, height, scale);
            if target.phys_width == phys_w && target.phys_height == phys_h {
                return Ok(());
            }
            target.wl_egl.resize(phys_w as i32, phys_h as i32, 0, 0);
            target.phys_width = phys_w;
            target.phys_height = phys_h;
            crate::logging::debug(
                "Resized EGL surface",
                Some("view"),
                Some(&format!(
                    "view_id: {}, size: {}x{}",
                    view_id, phys_w, phys_h
                )),
            );
            Ok(())
        } else {
            Err(format!("EGL surface not found for view_id={}", view_id))
        }
    }

    fn destroy_surface(&mut self, view_id: i64) {
        if let Some(target) = self.views.remove(&view_id) {
            let _ = self.egl.destroy_surface(self.display, target.egl_surface);
            crate::logging::debug(
                "Destroyed EGL surface",
                Some("view"),
                Some(&format!("view_id: {}", view_id)),
            );
        }
    }

    fn make_current(&self, view_id: i64) -> bool {
        if let Some(target) = self.views.get(&view_id) {
            let res = self.egl.make_current(
                self.display,
                Some(target.egl_surface),
                Some(target.egl_surface),
                Some(self.context),
            );
            if let Err(e) = &res {
                crate::logging::error(
                    "Failed to make EGL context current",
                    Some("view"),
                    Some(&format!("view_id: {}, error: {:?}", view_id, e)),
                );
            } else {
                crate::logging::trace(
                    "Made EGL context current",
                    Some("view"),
                    Some(&format!("view_id: {}", view_id)),
                );
            }
            return res.is_ok();
        }

        if let Some(pbuffer) = self.pbuffer
            && self
                .egl
                .make_current(
                    self.display,
                    Some(pbuffer),
                    Some(pbuffer),
                    Some(self.context),
                )
                .is_ok()
        {
            return true;
        }

        let surfaceless_res = self
            .egl
            .make_current(self.display, None, None, Some(self.context));
        if let Err(e) = &surfaceless_res {
            crate::logging::error(
                "Failed to make EGL context current surfaceless",
                Some("egl"),
                Some(&format!("error: {:?}", e)),
            );
        }
        surfaceless_res.is_ok()
    }

    fn clear_current(&self, _view_id: i64) -> bool {
        self.egl
            .make_current(self.display, None, None, None)
            .is_ok()
    }

    fn commits_on_present(&self) -> bool {
        true
    }

    fn present(&mut self, view_id: i64, damage: &[DamageRect]) -> bool {
        let Some(target) = self.views.get_mut(&view_id) else {
            crate::logging::error(
                "Failed to present unknown view",
                Some("view"),
                Some(&format!("view_id: {}", view_id)),
            );
            return true;
        };

        let needs_make_current = !target.swap_interval_configured
            || self.egl.get_current_surface(egl::DRAW) != Some(target.egl_surface);
        if needs_make_current
            && self
                .egl
                .make_current(
                    self.display,
                    Some(target.egl_surface),
                    Some(target.egl_surface),
                    Some(self.context),
                )
                .is_ok()
            && !target.swap_interval_configured
        {
            if let Err(e) = self.egl.swap_interval(self.display, 0) {
                crate::logging::warn(
                    "Failed to disable EGL swap interval",
                    Some("egl"),
                    Some(&format!("view_id: {}, error: {:?}", view_id, e)),
                );
            }
            target.swap_interval_configured = true;
        }

        let swapped = if !damage.is_empty()
            && let Some(swap_with_damage) = self.swap_buffers_with_damage
        {
            let surf_h = target.phys_height as i32;
            let mut rects = Vec::with_capacity(damage.len() * 4);
            for rect in damage {
                let y = (surf_h - (rect.y + rect.height)).max(0);
                rects.push(rect.x.max(0));
                rects.push(y);
                rects.push(rect.width);
                rects.push(rect.height);
            }
            let ok = unsafe {
                swap_with_damage(
                    self.display.as_ptr(),
                    target.egl_surface.as_ptr(),
                    rects.as_ptr(),
                    damage.len() as i32,
                )
            };
            if ok == egl::TRUE {
                Ok(())
            } else {
                Err(self.egl.get_error().unwrap_or(egl::Error::BadSurface))
            }
        } else {
            self.egl.swap_buffers(self.display, target.egl_surface)
        };

        match swapped {
            Ok(_) => {
                crate::logging::trace(
                    "Swapped EGL buffers",
                    Some("view"),
                    Some(&format!("view_id: {}", view_id)),
                );
                true
            }
            Err(e) => {
                crate::logging::error(
                    "Failed to swap EGL buffers",
                    Some("view"),
                    Some(&format!("view_id: {}, error: {:?}", view_id, e)),
                );
                false
            }
        }
    }

    fn make_resource_current(&self) -> bool {
        if let (Some(res_ctx), Some(pbuffer)) = (self.resource_context, self.pbuffer) {
            self.egl
                .make_current(self.display, Some(pbuffer), Some(pbuffer), Some(res_ctx))
                .is_ok()
        } else {
            false
        }
    }

    fn clear_resource_current(&self) -> bool {
        self.egl
            .make_current(self.display, None, None, None)
            .is_ok()
    }

    fn get_proc_address(&self, procname: &str) -> *mut c_void {
        self.egl
            .get_proc_address(procname)
            .map(|f| f as *mut c_void)
            .unwrap_or(std::ptr::null_mut())
    }

    fn renderer_type(&self) -> FlutterRendererType {
        FlutterRendererType_kOpenGL
    }

    fn create_backing_store(
        &mut self,
        config: &FlutterBackingStoreConfig,
        backing_store_out: &mut FlutterBackingStore,
        _state_ptr: *mut c_void,
    ) -> bool {
        let view_id = config.view_id;
        let user_data = Box::into_raw(Box::new(EglSurfaceUserData {
            backend_ptr: self as *mut EglBackend,
            view_id,
        }));

        backing_store_out.struct_size = std::mem::size_of::<FlutterBackingStore>();
        backing_store_out.user_data = user_data as *mut c_void;
        backing_store_out.type_ = FlutterBackingStoreType_kFlutterBackingStoreTypeOpenGL;
        backing_store_out.did_update = true;

        backing_store_out.__bindgen_anon_1.open_gl.type_ =
            FlutterOpenGLTargetType_kFlutterOpenGLTargetTypeSurface;
        backing_store_out
            .__bindgen_anon_1
            .open_gl
            .__bindgen_anon_1
            .surface = FlutterOpenGLSurface {
            struct_size: std::mem::size_of::<FlutterOpenGLSurface>(),
            user_data: user_data as *mut c_void,
            make_current_callback: Some(make_surface_current),
            clear_current_callback: Some(clear_surface_current),
            destruction_callback: Some(destroy_surface_user_data),
            format: 0x8058,
        };

        true
    }

    fn collect_backing_store(&mut self, _renderer: &FlutterBackingStore) -> bool {
        true
    }
}

impl Drop for EglBackend {
    fn drop(&mut self) {
        let _ = self.egl.make_current(self.display, None, None, None);
        for (_, target) in self.views.drain() {
            let _ = self.egl.destroy_surface(self.display, target.egl_surface);
        }
        if let Some(pbuffer) = self.pbuffer.take() {
            let _ = self.egl.destroy_surface(self.display, pbuffer);
        }
        if let Some(res_ctx) = self.resource_context.take() {
            let _ = self.egl.destroy_context(self.display, res_ctx);
        }
        let _ = self.egl.destroy_context(self.display, self.context);
        let _ = self.egl.terminate(self.display);
    }
}
