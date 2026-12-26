use smithay_client_toolkit::shell::WaylandSurface;
use smithay_client_toolkit::shell::wlr_layer::{Anchor, LayerSurface};
use smithay_client_toolkit::shell::xdg::XdgSurface as SctkXdgSurface;
use smithay_client_toolkit::shell::xdg::popup::Popup;
use smithay_client_toolkit::shell::xdg::window::Window;
use smithay_client_toolkit::shm::raw::RawPool;
use std::collections::HashMap;
use wayland_client::protocol::wl_buffer::WlBuffer;
use wayland_client::protocol::wl_output::WlOutput;
use wayland_client::protocol::wl_surface::WlSurface;
use wayland_protocols::ext::background_effect::v1::client::ext_background_effect_surface_v1::ExtBackgroundEffectSurfaceV1;
use wayland_protocols::ext::session_lock::v1::client::ext_session_lock_surface_v1::ExtSessionLockSurfaceV1;
use wayland_protocols::wp::fractional_scale::v1::client::wp_fractional_scale_v1::WpFractionalScaleV1;
use wayland_protocols::wp::viewporter::client::wp_viewport::WpViewport;
use wayland_protocols::xdg::shell::client::xdg_surface::XdgSurface;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WlEdges {
    pub top: bool,
    pub bottom: bool,
    pub left: bool,
    pub right: bool,
}

impl WlEdges {
    pub fn to_sctk_anchor(self) -> Anchor {
        let mut anchor = Anchor::empty();
        if self.top {
            anchor |= Anchor::TOP;
        }
        if self.bottom {
            anchor |= Anchor::BOTTOM;
        }
        if self.left {
            anchor |= Anchor::LEFT;
        }
        if self.right {
            anchor |= Anchor::RIGHT;
        }
        anchor
    }
}

pub struct LayerSurfaceState {
    pub layer_surface: LayerSurface,
    pub configured: bool,
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub anchor: WlEdges,
    pub pending_reply_handle: Option<usize>,
    pub target_output: Option<WlOutput>,
    pub viewport: Option<WpViewport>,
    pub fractional_scale: Option<WpFractionalScaleV1>,
    pub blur_surface: Option<ExtBackgroundEffectSurfaceV1>,
}

fn destroy_surface_protocols(
    blur_surface: &mut Option<ExtBackgroundEffectSurfaceV1>,
    viewport: &mut Option<WpViewport>,
    fractional_scale: &mut Option<WpFractionalScaleV1>,
) {
    if let Some(b) = blur_surface.take() {
        b.destroy();
    }
    if let Some(vp) = viewport.take() {
        vp.destroy();
    }
    if let Some(fs) = fractional_scale.take() {
        fs.destroy();
    }
}

impl Drop for LayerSurfaceState {
    fn drop(&mut self) {
        destroy_surface_protocols(
            &mut self.blur_surface,
            &mut self.viewport,
            &mut self.fractional_scale,
        );
    }
}

pub struct WindowSurfaceState {
    pub window: Window,
    pub configured: bool,
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub pending_reply_handle: Option<usize>,
    pub viewport: Option<WpViewport>,
    pub fractional_scale: Option<WpFractionalScaleV1>,
    pub title: String,
    pub app_id: String,
    pub min_size: Option<(u32, u32)>,
    pub max_size: Option<(u32, u32)>,
    pub decorated: bool,
    pub blur_surface: Option<ExtBackgroundEffectSurfaceV1>,
}

impl Drop for WindowSurfaceState {
    fn drop(&mut self) {
        destroy_surface_protocols(
            &mut self.blur_surface,
            &mut self.viewport,
            &mut self.fractional_scale,
        );
    }
}

pub struct PopupSurfaceState {
    pub popup: Popup,
    pub parent_view_id: i64,
    pub configured: bool,
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub pending_reply_handle: Option<usize>,
    pub viewport: Option<WpViewport>,
    pub fractional_scale: Option<WpFractionalScaleV1>,
    pub grab: bool,
    pub blur_surface: Option<ExtBackgroundEffectSurfaceV1>,
}

impl Drop for PopupSurfaceState {
    fn drop(&mut self) {
        destroy_surface_protocols(
            &mut self.blur_surface,
            &mut self.viewport,
            &mut self.fractional_scale,
        );
    }
}

pub struct LockSurfaceState {
    pub lock_surface: ExtSessionLockSurfaceV1,
    pub wl_surface: WlSurface,
    pub configured: bool,
    pub view_created: bool,
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub target_output: WlOutput,
    pub viewport: Option<WpViewport>,
    pub fractional_scale: Option<WpFractionalScaleV1>,
    pub pending_reply_handle: Option<usize>,
    pub blur_surface: Option<ExtBackgroundEffectSurfaceV1>,
    pub backdrop_pool: Option<RawPool>,
    pub backdrop_buffer: Option<WlBuffer>,
}

impl Drop for LockSurfaceState {
    fn drop(&mut self) {
        destroy_surface_protocols(
            &mut self.blur_surface,
            &mut self.viewport,
            &mut self.fractional_scale,
        );
        if let Some(buffer) = self.backdrop_buffer.take() {
            buffer.destroy();
        }
        self.lock_surface.destroy();
        self.wl_surface.destroy();
    }
}

pub struct SolidLayerSurfaceState {
    pub layer_surface: LayerSurface,
    pub configured: bool,
    pub width: u32,
    pub height: u32,
    pub anchor: WlEdges,
    pub color: [u8; 4],
    pub viewport: Option<WpViewport>,
    pub buffer: Option<WlBuffer>,
    pub shm_pool: Option<RawPool>,
}

impl Drop for SolidLayerSurfaceState {
    fn drop(&mut self) {
        if let Some(buffer) = self.buffer.take() {
            buffer.destroy();
        }
        if let Some(vp) = self.viewport.take() {
            vp.destroy();
        }
    }
}

pub enum ManagedSurface {
    Layer(LayerSurfaceState),
    Window(WindowSurfaceState),
    Popup(PopupSurfaceState),
    Lock(LockSurfaceState),
}

impl ManagedSurface {
    pub fn wl_surface(&self) -> &WlSurface {
        match self {
            ManagedSurface::Layer(state) => state.layer_surface.wl_surface(),
            ManagedSurface::Window(state) => state.window.wl_surface(),
            ManagedSurface::Popup(state) => state.popup.wl_surface(),
            ManagedSurface::Lock(state) => &state.wl_surface,
        }
    }

    pub fn scale(&self) -> f64 {
        match self {
            ManagedSurface::Layer(state) => state.scale,
            ManagedSurface::Window(state) => state.scale,
            ManagedSurface::Popup(state) => state.scale,
            ManagedSurface::Lock(state) => state.scale,
        }
    }

    pub fn is_configured(&self) -> bool {
        match self {
            ManagedSurface::Layer(state) => state.configured,
            ManagedSurface::Window(state) => state.configured,
            ManagedSurface::Popup(state) => state.configured,
            ManagedSurface::Lock(state) => state.configured,
        }
    }

    pub fn xdg_surface(&self) -> Option<&XdgSurface> {
        match self {
            ManagedSurface::Layer(_) => None,
            ManagedSurface::Window(state) => Some(state.window.xdg_surface()),
            ManagedSurface::Popup(state) => Some(state.popup.xdg_surface()),
            ManagedSurface::Lock(_) => None,
        }
    }

    pub fn blur_surface(&self) -> Option<&ExtBackgroundEffectSurfaceV1> {
        match self {
            ManagedSurface::Layer(state) => state.blur_surface.as_ref(),
            ManagedSurface::Window(state) => state.blur_surface.as_ref(),
            ManagedSurface::Popup(state) => state.blur_surface.as_ref(),
            ManagedSurface::Lock(state) => state.blur_surface.as_ref(),
        }
    }

    pub fn set_blur_surface(&mut self, blur: Option<ExtBackgroundEffectSurfaceV1>) {
        match self {
            ManagedSurface::Layer(state) => state.blur_surface = blur,
            ManagedSurface::Window(state) => state.blur_surface = blur,
            ManagedSurface::Popup(state) => state.blur_surface = blur,
            ManagedSurface::Lock(state) => state.blur_surface = blur,
        }
    }

    pub fn viewport(&self) -> Option<&WpViewport> {
        match self {
            ManagedSurface::Layer(state) => state.viewport.as_ref(),
            ManagedSurface::Window(state) => state.viewport.as_ref(),
            ManagedSurface::Popup(state) => state.viewport.as_ref(),
            ManagedSurface::Lock(state) => state.viewport.as_ref(),
        }
    }

    pub fn take_pending_reply_handle(&mut self) -> Option<usize> {
        match self {
            ManagedSurface::Layer(state) => state.pending_reply_handle.take(),
            ManagedSurface::Window(state) => state.pending_reply_handle.take(),
            ManagedSurface::Popup(state) => state.pending_reply_handle.take(),
            ManagedSurface::Lock(state) => state.pending_reply_handle.take(),
        }
    }

    pub fn dimensions(&self) -> (u32, u32) {
        match self {
            ManagedSurface::Layer(state) => (state.width, state.height),
            ManagedSurface::Window(state) => (state.width, state.height),
            ManagedSurface::Popup(state) => (state.width, state.height),
            ManagedSurface::Lock(state) => (state.width, state.height),
        }
    }
}

pub struct SurfaceManager {
    next_view_id: i64,
    surfaces: HashMap<i64, ManagedSurface>,
}

impl Default for SurfaceManager {
    fn default() -> Self {
        Self::new()
    }
}

impl SurfaceManager {
    pub fn new() -> Self {
        Self {
            next_view_id: 1,
            surfaces: HashMap::new(),
        }
    }

    pub fn next_view_id(&mut self) -> i64 {
        let id = self.next_view_id;
        self.next_view_id += 1;
        id
    }

    pub fn insert(&mut self, view_id: i64, surface: ManagedSurface) {
        self.surfaces.insert(view_id, surface);
    }

    pub fn get(&self, view_id: i64) -> Option<&ManagedSurface> {
        self.surfaces.get(&view_id)
    }

    pub fn get_mut(&mut self, view_id: i64) -> Option<&mut ManagedSurface> {
        self.surfaces.get_mut(&view_id)
    }

    pub fn remove(&mut self, view_id: i64) -> Option<ManagedSurface> {
        self.surfaces.remove(&view_id)
    }

    pub fn is_empty(&self) -> bool {
        self.surfaces.is_empty()
    }

    pub fn clear(&mut self) {
        self.surfaces.clear();
    }

    pub fn find_by_wl_surface(&self, wl_surface: &WlSurface) -> Option<(i64, &ManagedSurface)> {
        for (&view_id, surface) in &self.surfaces {
            if surface.wl_surface() == wl_surface {
                return Some((view_id, surface));
            }
        }
        None
    }

    pub fn find_by_wl_surface_mut(
        &mut self,
        wl_surface: &WlSurface,
    ) -> Option<(i64, &mut ManagedSurface)> {
        for (&view_id, surface) in &mut self.surfaces {
            if surface.wl_surface() == wl_surface {
                return Some((view_id, surface));
            }
        }
        None
    }

    pub fn iter(&self) -> impl Iterator<Item = (&i64, &ManagedSurface)> {
        self.surfaces.iter()
    }

    pub fn iter_mut(&mut self) -> impl Iterator<Item = (&i64, &mut ManagedSurface)> {
        self.surfaces.iter_mut()
    }
}

pub fn validate_layer_config(
    width: u32,
    height: u32,
    anchor: &WlEdges,
) -> Result<(), &'static str> {
    if width == 0 && !(anchor.left && anchor.right) {
        return Err("Zero width is only legal when anchored to both left and right edges");
    }
    if height == 0 && !(anchor.top && anchor.bottom) {
        return Err("Zero height is only legal when anchored to both top and bottom edges");
    }
    Ok(())
}
