pub mod egl;
pub mod shm;

use std::ffi::c_void;
use wayland_client::protocol::wl_surface::WlSurface;
use crate::flutter_sys::*;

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
