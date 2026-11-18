pub mod egl;

use wayland_client::protocol::wl_surface::WlSurface;

pub trait RenderBackend {
    fn name(&self) -> &'static str;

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

    fn get_proc_address(&self, procname: &str) -> *mut std::ffi::c_void;
}
