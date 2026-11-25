#![allow(clippy::not_unsafe_ptr_arg_deref)]

use khronos_egl as egl;
use std::collections::HashMap;
use std::ffi::c_void;
use wayland_client::Proxy;
use wayland_client::protocol::wl_surface::WlSurface;
use wayland_egl::WlEglSurface;

use super::RenderBackend;
use crate::flutter_sys::*;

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
    _width: u32,
    _height: u32,
    _scale: f64,
}

pub struct EglBackend {
    egl: egl::DynamicInstance<egl::EGL1_5>,
    display: egl::Display,
    context: egl::Context,
    resource_context: Option<egl::Context>,
    config: egl::Config,
    pbuffer: Option<egl::Surface>,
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
        crate::logging::debug(
            "EGL pbuffer support configured",
            Some("egl"),
            Some(&format!("available: {}", pbuffer.is_some())),
        );

        Ok(Self {
            egl,
            display,
            context,
            resource_context,
            config,
            pbuffer,
            views: HashMap::new(),
        })
    }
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
        let phys_w = ((width as f64) * scale).round().max(1.0) as u32;
        let phys_h = ((height as f64) * scale).round().max(1.0) as u32;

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
                _width: width,
                _height: height,
                _scale: scale,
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
            let phys_w = ((width as f64) * scale).round().max(1.0) as u32;
            let phys_h = ((height as f64) * scale).round().max(1.0) as u32;
            target.wl_egl.resize(phys_w as i32, phys_h as i32, 0, 0);
            target._width = width;
            target._height = height;
            target._scale = scale;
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
            res.is_ok()
        } else {
            let res = if let Some(pbuffer) = self.pbuffer {
                self.egl.make_current(
                    self.display,
                    Some(pbuffer),
                    Some(pbuffer),
                    Some(self.context),
                )
            } else {
                Err(egl::Error::BadSurface)
            };
            if res.is_err() {
                let surfaceless_res =
                    self.egl
                        .make_current(self.display, None, None, Some(self.context));
                if let Err(e) = &surfaceless_res {
                    crate::logging::error(
                        "Failed to make EGL context current surfaceless",
                        Some("egl"),
                        Some(&format!("error: {:?}", e)),
                    );
                }
                surfaceless_res.is_ok()
            } else {
                true
            }
        }
    }

    fn clear_current(&self, _view_id: i64) -> bool {
        self.egl
            .make_current(self.display, None, None, None)
            .is_ok()
    }

    fn present(&mut self, view_id: i64) -> bool {
        if let Some(target) = self.views.get_mut(&view_id) {
            if self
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
            let res = self.egl.swap_buffers(self.display, target.egl_surface);
            match res {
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
        } else {
            crate::logging::error(
                "Failed to present unknown view",
                Some("view"),
                Some(&format!("view_id: {}", view_id)),
            );
            true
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
