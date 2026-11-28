use smithay_client_toolkit::shm::{Shm, slot::SlotPool};
use std::collections::HashMap;
use std::ffi::c_void;
use wayland_client::protocol::{wl_shm, wl_surface::WlSurface};

use super::{DamageRect, RenderBackend, physical_size};
use crate::flutter_sys::*;

pub struct SoftwareSurface {
    pub wl_surface: WlSurface,
    pub pool: SlotPool,
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub phys_width: usize,
    pub phys_height: usize,
    pub raster_buffer: Vec<u8>,
}

pub struct SoftwareBackend {
    shm: Shm,
    surfaces: HashMap<i64, SoftwareSurface>,
    dummy_buffer: Vec<u8>,
}

impl SoftwareBackend {
    pub fn new(shm: Shm) -> Self {
        Self {
            shm,
            surfaces: HashMap::new(),
            dummy_buffer: vec![0u8; 4],
        }
    }
}

impl RenderBackend for SoftwareBackend {
    fn name(&self) -> &'static str {
        "Software (wl_shm)"
    }

    fn renderer_type(&self) -> FlutterRendererType {
        FlutterRendererType_kSoftware
    }

    fn create_surface(
        &mut self,
        view_id: i64,
        surface: &WlSurface,
        width: u32,
        height: u32,
        scale: f64,
    ) -> Result<(), String> {
        let (pw, ph) = physical_size(width, height, scale);
        let phys_width = pw as usize;
        let phys_height = ph as usize;
        let stride = phys_width * 4;
        let byte_len = phys_height * stride;

        let pool = SlotPool::new(byte_len * 2, &self.shm)
            .map_err(|e| format!("Failed to create SlotPool for view {}: {:?}", view_id, e))?;

        let raster_buffer = vec![0u8; byte_len];

        self.surfaces.insert(
            view_id,
            SoftwareSurface {
                wl_surface: surface.clone(),
                pool,
                width,
                height,
                scale,
                phys_width,
                phys_height,
                raster_buffer,
            },
        );

        crate::logging::debug(
            "Created software surface",
            Some("view"),
            Some(&format!(
                "view_id: {}, size: {}x{}, scale: {}",
                view_id, phys_width, phys_height, scale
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
        if let Some(surf) = self.surfaces.get_mut(&view_id) {
            let (pw, ph) = physical_size(width, height, scale);
            surf.width = width;
            surf.height = height;
            surf.scale = scale;
            if surf.phys_width == pw as usize && surf.phys_height == ph as usize {
                return Ok(());
            }
            surf.phys_width = pw as usize;
            surf.phys_height = ph as usize;
            let byte_len = surf.phys_width * surf.phys_height * 4;
            surf.raster_buffer.resize(byte_len, 0);
        }
        Ok(())
    }

    fn destroy_surface(&mut self, view_id: i64) {
        self.surfaces.remove(&view_id);
    }

    fn make_current(&self, _view_id: i64) -> bool {
        true
    }

    fn clear_current(&self, _view_id: i64) -> bool {
        true
    }

    fn present(&mut self, view_id: i64, damage: &[DamageRect]) -> bool {
        let Some(surf) = self.surfaces.get_mut(&view_id) else {
            return true;
        };
        let (w, h) = (surf.phys_width as i32, surf.phys_height as i32);
        let stride = w * 4;
        match surf
            .pool
            .create_buffer(w, h, stride, wl_shm::Format::Argb8888)
        {
            Ok((buffer, canvas)) => {
                let copy_len = surf.raster_buffer.len().min(canvas.len());
                canvas[..copy_len].copy_from_slice(&surf.raster_buffer[..copy_len]);
                if let Err(e) = buffer.attach_to(&surf.wl_surface) {
                    crate::logging::error(
                        "Failed to attach SHM buffer",
                        Some("view"),
                        Some(&format!("view_id: {}, error: {:?}", view_id, e)),
                    );
                    return false;
                }
                if damage.is_empty() {
                    surf.wl_surface.damage_buffer(0, 0, w, h);
                } else {
                    for rect in damage {
                        surf.wl_surface
                            .damage_buffer(rect.x, rect.y, rect.width, rect.height);
                    }
                }
                true
            }
            Err(e) => {
                crate::logging::error(
                    "Failed to create SHM buffer",
                    Some("view"),
                    Some(&format!("view_id: {}, error: {:?}", view_id, e)),
                );
                false
            }
        }
    }

    fn get_proc_address(&self, _procname: &str) -> *mut c_void {
        std::ptr::null_mut()
    }

    fn create_backing_store(
        &mut self,
        config: &FlutterBackingStoreConfig,
        backing_store_out: &mut FlutterBackingStore,
        _state_ptr: *mut c_void,
    ) -> bool {
        let view_id = config.view_id;
        if let Some(surf) = self.surfaces.get_mut(&view_id) {
            let req_w = (config.size.width as usize).max(1);
            let req_h = (config.size.height as usize).max(1);
            if surf.phys_width != req_w || surf.phys_height != req_h {
                surf.phys_width = req_w;
                surf.phys_height = req_h;
                surf.raster_buffer.resize(req_w * req_h * 4, 0);
            }
            populate_software_backing_store(
                backing_store_out,
                surf.raster_buffer.as_mut_ptr(),
                surf.phys_width * 4,
                surf.phys_height,
            );
        } else {
            self.dummy_buffer.resize(4, 0);
            populate_software_backing_store(
                backing_store_out,
                self.dummy_buffer.as_mut_ptr(),
                4,
                1,
            );
        }
        true
    }

    fn collect_backing_store(&mut self, _renderer: &FlutterBackingStore) -> bool {
        true
    }
}

fn populate_software_backing_store(
    backing_store_out: &mut FlutterBackingStore,
    allocation: *mut u8,
    row_bytes: usize,
    height: usize,
) {
    backing_store_out.struct_size = std::mem::size_of::<FlutterBackingStore>();
    backing_store_out.type_ = FlutterBackingStoreType_kFlutterBackingStoreTypeSoftware;
    backing_store_out.user_data = std::ptr::null_mut();
    backing_store_out.did_update = true;
    backing_store_out.__bindgen_anon_1.software = FlutterSoftwareBackingStore {
        allocation: allocation as *const c_void,
        row_bytes,
        height,
        user_data: std::ptr::null_mut(),
        destruction_callback: None,
    };
}
