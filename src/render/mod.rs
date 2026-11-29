pub mod egl;
pub mod shm;
pub mod vulkan;

use crate::flutter_sys::*;
use clap::ValueEnum;
use std::ffi::c_void;
use wayland_client::protocol::wl_surface::WlSurface;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DamageRect {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

pub fn physical_size(width: u32, height: u32, scale: f64) -> (u32, u32) {
    let safe_scale = if scale.is_finite() && scale > 0.0 {
        scale
    } else {
        1.0
    };
    (
        ((width as f64) * safe_scale).round().max(1.0) as u32,
        ((height as f64) * safe_scale).round().max(1.0) as u32,
    )
}

#[derive(Copy, Clone, PartialEq, Eq, ValueEnum, Debug, Default)]
pub enum RendererType {
    #[default]
    Auto,
    Vulkan,
    Gl,
    Software,
}

pub type EglInitFn = dyn Fn(*mut std::ffi::c_void) -> Result<Box<dyn RenderBackend>, String>;

pub fn default_egl_init(
    display_ptr: *mut std::ffi::c_void,
) -> Result<Box<dyn RenderBackend>, String> {
    egl::EglBackend::new(display_ptr).map(|b| Box::new(b) as Box<dyn RenderBackend>)
}

pub fn select_backend(
    renderer: RendererType,
    display_ptr: *mut std::ffi::c_void,
    egl_init: &EglInitFn,
    shm_init: &dyn Fn() -> Box<dyn RenderBackend>,
) -> Box<dyn RenderBackend> {
    let gl_or_software = || match egl_init(display_ptr) {
        Ok(backend) => backend,
        Err(e) => {
            crate::logging::warn(
                "Failed to initialize EGL renderer, falling back to software renderer",
                Some("renderer"),
                Some(&e),
            );
            shm_init()
        }
    };
    let vulkan_or_gl = || match vulkan::VulkanBackend::new(display_ptr) {
        Ok(backend) => Box::new(backend),
        Err(e) => {
            crate::logging::warn(
                "Failed to initialize Vulkan renderer, falling back to OpenGL",
                Some("renderer"),
                Some(&e),
            );
            gl_or_software()
        }
    };
    match renderer {
        RendererType::Software => shm_init(),
        RendererType::Gl => gl_or_software(),
        RendererType::Auto | RendererType::Vulkan => vulkan_or_gl(),
    }
}

pub fn create_render_backend(
    renderer: RendererType,
    display_ptr: *mut std::ffi::c_void,
    shm: &smithay_client_toolkit::shm::Shm,
    egl_init: Option<&EglInitFn>,
) -> Result<Box<dyn RenderBackend>, String> {
    let init_fn = egl_init.unwrap_or(&default_egl_init);
    let backend = select_backend(renderer, display_ptr, init_fn, &|| {
        Box::new(shm::SoftwareBackend::new(
            smithay_client_toolkit::shm::Shm::from(shm.wl_shm().clone()),
        ))
    });
    Ok(backend)
}

pub trait RenderBackend {
    fn name(&self) -> &'static str;
    fn renderer_type(&self) -> FlutterRendererType;

    fn create_surface(
        &mut self,
        view_id: i64,
        surface: &WlSurface,
        width: u32,
        height: u32,
        scale: f64,
    ) -> Result<(), String>;

    fn resize_surface(
        &mut self,
        view_id: i64,
        width: u32,
        height: u32,
        scale: f64,
    ) -> Result<(), String>;

    fn destroy_surface(&mut self, view_id: i64);

    fn make_current(&self, view_id: i64) -> bool;
    fn clear_current(&self, view_id: i64) -> bool;
    fn present(&mut self, view_id: i64, damage: &[DamageRect]) -> bool;

    fn commits_on_present(&self) -> bool {
        false
    }

    fn make_resource_current(&self) -> bool {
        false
    }

    fn clear_resource_current(&self) -> bool {
        false
    }

    fn get_proc_address(&self, procname: &str) -> *mut c_void;

    fn vulkan_renderer_config(&self) -> Option<FlutterVulkanRendererConfig> {
        None
    }

    fn create_backing_store(
        &mut self,
        config: &FlutterBackingStoreConfig,
        backing_store_out: &mut FlutterBackingStore,
        state_ptr: *mut c_void,
    ) -> bool;

    fn collect_backing_store(&mut self, renderer: &FlutterBackingStore) -> bool;
}
