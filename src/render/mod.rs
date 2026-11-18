pub mod egl;
pub mod shm;

use std::ffi::c_void;
use clap::ValueEnum;
use wayland_client::protocol::wl_surface::WlSurface;
use crate::flutter_sys::*;

#[derive(Copy, Clone, PartialEq, Eq, ValueEnum, Debug, Default)]
pub enum RendererType {
    #[default]
    Auto,
    Software,
}

pub type EglInitFn = dyn Fn(*mut std::ffi::c_void) -> Result<Box<dyn RenderBackend>, String>;

pub fn default_egl_init(display_ptr: *mut std::ffi::c_void) -> Result<Box<dyn RenderBackend>, String> {
    egl::EglBackend::new(display_ptr).map(|b| Box::new(b) as Box<dyn RenderBackend>)
}

pub fn select_backend(
    renderer: RendererType,
    display_ptr: *mut std::ffi::c_void,
    egl_init: &EglInitFn,
    shm_init: &dyn Fn() -> Box<dyn RenderBackend>,
) -> Box<dyn RenderBackend> {
    match renderer {
        RendererType::Software => shm_init(),
        RendererType::Auto => match egl_init(display_ptr) {
            Ok(backend) => backend,
            Err(e) => {
                crate::logging::warn(
                    "Failed to initialize EGL renderer, falling back to software renderer",
                    Some("renderer"),
                    Some(&e),
                );
                shm_init()
            }
        },
    }
}

pub fn create_render_backend(
    renderer: RendererType,
    display_ptr: *mut std::ffi::c_void,
    shm: &smithay_client_toolkit::shm::Shm,
    egl_init: Option<&EglInitFn>,
) -> Result<Box<dyn RenderBackend>, String> {
    let init_fn = egl_init.unwrap_or(&default_egl_init);
    let backend = select_backend(
        renderer,
        display_ptr,
        init_fn,
        &|| Box::new(shm::SoftwareBackend::new(smithay_client_toolkit::shm::Shm::from(shm.wl_shm().clone()))),
    );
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
    fn present(&mut self, view_id: i64) -> bool;

    fn make_resource_current(&self) -> bool {
        false
    }

    fn clear_resource_current(&self) -> bool {
        false
    }

    fn get_proc_address(&self, procname: &str) -> *mut c_void;

    fn create_backing_store(
        &mut self,
        config: &FlutterBackingStoreConfig,
        backing_store_out: &mut FlutterBackingStore,
        state_ptr: *mut c_void,
    ) -> bool;

    fn collect_backing_store(&mut self, renderer: &FlutterBackingStore) -> bool;
}

#[cfg(test)]
mod tests {
    use super::*;

    struct DummyBackend {
        name: &'static str,
    }

    impl RenderBackend for DummyBackend {
        fn name(&self) -> &'static str {
            self.name
        }
        fn renderer_type(&self) -> FlutterRendererType {
            FlutterRendererType_kSoftware
        }
        fn create_surface(&mut self, _: i64, _: &WlSurface, _: u32, _: u32, _: f64) -> Result<(), String> {
            Ok(())
        }
        fn resize_surface(&mut self, _: i64, _: u32, _: u32, _: f64) -> Result<(), String> {
            Ok(())
        }
        fn destroy_surface(&mut self, _: i64) {}
        fn make_current(&self, _: i64) -> bool { true }
        fn clear_current(&self, _: i64) -> bool { true }
        fn present(&mut self, _: i64) -> bool { true }
        fn get_proc_address(&self, _: &str) -> *mut c_void { std::ptr::null_mut() }
        fn create_backing_store(&mut self, _: &FlutterBackingStoreConfig, _: &mut FlutterBackingStore, _: *mut c_void) -> bool { true }
        fn collect_backing_store(&mut self, _: &FlutterBackingStore) -> bool { true }
    }

    #[test]
    fn test_renderer_fallback_injection() {
        // Auto with successful EGL init
        let backend = select_backend(
            RendererType::Auto,
            std::ptr::null_mut(),
            &|_| Ok(Box::new(DummyBackend { name: "egl" })),
            &|| Box::new(DummyBackend { name: "software" }),
        );
        assert_eq!(backend.name(), "egl");

        // Auto with failed EGL init falls back to software
        let backend = select_backend(
            RendererType::Auto,
            std::ptr::null_mut(),
            &|_| Err("EGL display unavailable".to_string()),
            &|| Box::new(DummyBackend { name: "software" }),
        );
        assert_eq!(backend.name(), "software");

        // Explicit software never invokes EGL init
        let backend = select_backend(
            RendererType::Software,
            std::ptr::null_mut(),
            &|_| panic!("EGL init should not be called when Software is explicitly requested"),
            &|| Box::new(DummyBackend { name: "software" }),
        );
        assert_eq!(backend.name(), "software");
    }
}
