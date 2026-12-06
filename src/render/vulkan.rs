#![allow(clippy::not_unsafe_ptr_arg_deref)]

use std::collections::HashMap;
use std::ffi::{CString, c_char, c_void};
use std::sync::OnceLock;
use wayland_client::Proxy;
use wayland_client::protocol::wl_surface::WlSurface;

use super::{DamageRect, RenderBackend, physical_size};
use crate::flutter_sys::*;

type VkResult = i32;
type VkHandle = u64;
type VkDispatchable = *mut c_void;

const VK_SUCCESS: VkResult = 0;
const VK_SUBOPTIMAL_KHR: VkResult = 1000001003;
const VK_ERROR_OUT_OF_DATE_KHR: VkResult = -1000001004;

const VK_STRUCTURE_TYPE_APPLICATION_INFO: u32 = 0;
const VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO: u32 = 1;
const VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO: u32 = 2;
const VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO: u32 = 3;
const VK_STRUCTURE_TYPE_SUBMIT_INFO: u32 = 4;
const VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO: u32 = 5;
const VK_STRUCTURE_TYPE_FENCE_CREATE_INFO: u32 = 8;
const VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO: u32 = 9;
const VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO: u32 = 14;
const VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO: u32 = 39;
const VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO: u32 = 40;
const VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO: u32 = 42;
const VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER: u32 = 45;
const VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR: u32 = 1000001000;
const VK_STRUCTURE_TYPE_PRESENT_INFO_KHR: u32 = 1000001001;
const VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR: u32 = 1000006000;

const VK_QUEUE_GRAPHICS_BIT: u32 = 0x0000_0001;
const VK_IMAGE_USAGE_TRANSFER_SRC_BIT: u32 = 0x0000_0001;
const VK_IMAGE_USAGE_TRANSFER_DST_BIT: u32 = 0x0000_0002;
const VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT: u32 = 0x0000_0010;
const VK_IMAGE_TYPE_2D: u32 = 1;
const VK_SAMPLE_COUNT_1_BIT: u32 = 1;
const VK_IMAGE_TILING_OPTIMAL: u32 = 0;
const VK_IMAGE_LAYOUT_UNDEFINED: u32 = 0;
const VK_SHARING_MODE_EXCLUSIVE: u32 = 0;
const VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR: u32 = 0x0000_0001;
const VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR: u32 = 0x0000_0002;
const VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR: u32 = 0x0000_0008;
const VK_PRESENT_MODE_IMMEDIATE_KHR: u32 = 0;
const VK_PRESENT_MODE_MAILBOX_KHR: u32 = 1;
const VK_PRESENT_MODE_FIFO_KHR: u32 = 2;
const VK_COLOR_SPACE_SRGB_NONLINEAR_KHR: u32 = 0;
const VK_FORMAT_B8G8R8A8_UNORM: u32 = 44;
const VK_FORMAT_R8G8B8A8_UNORM: u32 = 37;
const VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL: u32 = 2;
const VK_IMAGE_LAYOUT_PRESENT_SRC_KHR: u32 = 1000001002;
const VK_IMAGE_ASPECT_COLOR_BIT: u32 = 0x0000_0001;
const VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT: u32 = 0x0000_0400;
const VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT: u32 = 0x0000_2000;
const VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT: u32 = 0x0000_0100;
const VK_COMMAND_BUFFER_LEVEL_PRIMARY: u32 = 0;
const VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT: u32 = 0x0000_0002;
const VK_FENCE_CREATE_SIGNALED_BIT: u32 = 0x0000_0001;
const VK_QUEUE_FAMILY_IGNORED: u32 = 0xFFFF_FFFF;
const VK_WAIT_TIMEOUT_NS: u64 = 250_000_000;

const VK_KHR_SURFACE_EXTENSION_NAME: &str = "VK_KHR_surface";
const VK_KHR_WAYLAND_SURFACE_EXTENSION_NAME: &str = "VK_KHR_wayland_surface";
const VK_KHR_SWAPCHAIN_EXTENSION_NAME: &str = "VK_KHR_swapchain";

const ICD_DIRS: [&str; 3] = [
    "/etc/vulkan/icd.d",
    "/usr/local/share/vulkan/icd.d",
    "/usr/share/vulkan/icd.d",
];

pub fn prune_software_drivers() {
    if std::env::var_os("VK_LOADER_DRIVERS_DISABLE").is_some() {
        return;
    }
    let mut disabled = Vec::new();
    let mut hardware = false;
    for dir in ICD_DIRS {
        let Ok(entries) = std::fs::read_dir(dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()) != Some("json") {
                continue;
            }
            let Ok(text) = std::fs::read_to_string(&path) else {
                continue;
            };
            let Ok(manifest) = serde_json::from_str::<serde_json::Value>(&text) else {
                continue;
            };
            let Some(library) = manifest["ICD"]["library_path"].as_str() else {
                continue;
            };
            let name = std::path::Path::new(library)
                .file_name()
                .map(|n| n.to_string_lossy().to_lowercase())
                .unwrap_or_default();
            if name.contains("lvp") || name.contains("lavapipe") || name.contains("swiftshader") {
                if let Some(file) = path.file_name() {
                    disabled.push(file.to_string_lossy().to_string());
                }
            } else {
                hardware = true;
            }
        }
    }
    if hardware && !disabled.is_empty() {
        unsafe {
            std::env::set_var("VK_LOADER_DRIVERS_DISABLE", disabled.join(","));
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkExtent2D {
    width: u32,
    height: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkExtent3D {
    width: u32,
    height: u32,
    depth: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkApplicationInfo {
    s_type: u32,
    p_next: *const c_void,
    p_application_name: *const c_char,
    application_version: u32,
    p_engine_name: *const c_char,
    engine_version: u32,
    api_version: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkInstanceCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    p_application_info: *const VkApplicationInfo,
    enabled_layer_count: u32,
    pp_enabled_layer_names: *const *const c_char,
    enabled_extension_count: u32,
    pp_enabled_extension_names: *const *const c_char,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkDeviceQueueCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    queue_family_index: u32,
    queue_count: u32,
    p_queue_priorities: *const f32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkDeviceCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    queue_create_info_count: u32,
    p_queue_create_infos: *const VkDeviceQueueCreateInfo,
    enabled_layer_count: u32,
    pp_enabled_layer_names: *const *const c_char,
    enabled_extension_count: u32,
    pp_enabled_extension_names: *const *const c_char,
    p_enabled_features: *const c_void,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkQueueFamilyProperties {
    queue_flags: u32,
    queue_count: u32,
    timestamp_valid_bits: u32,
    min_image_transfer_granularity: VkExtent3D,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkWaylandSurfaceCreateInfoKHR {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    display: *mut c_void,
    surface: *mut c_void,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkSurfaceCapabilitiesKHR {
    min_image_count: u32,
    max_image_count: u32,
    current_extent: VkExtent2D,
    min_image_extent: VkExtent2D,
    max_image_extent: VkExtent2D,
    max_image_array_layers: u32,
    supported_transforms: u32,
    current_transform: u32,
    supported_composite_alpha: u32,
    supported_usage_flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkSurfaceFormatKHR {
    format: u32,
    color_space: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkImageCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    image_type: u32,
    format: u32,
    extent: VkExtent3D,
    mip_levels: u32,
    array_layers: u32,
    samples: u32,
    tiling: u32,
    usage: u32,
    sharing_mode: u32,
    queue_family_index_count: u32,
    p_queue_family_indices: *const u32,
    initial_layout: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkMemoryRequirements {
    size: u64,
    alignment: u64,
    memory_type_bits: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkMemoryAllocateInfo {
    s_type: u32,
    p_next: *const c_void,
    allocation_size: u64,
    memory_type_index: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkMemoryType {
    property_flags: u32,
    heap_index: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkMemoryHeap {
    size: u64,
    flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkPhysicalDeviceMemoryProperties {
    memory_type_count: u32,
    memory_types: [VkMemoryType; 32],
    memory_heap_count: u32,
    memory_heaps: [VkMemoryHeap; 16],
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkSwapchainCreateInfoKHR {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    surface: VkHandle,
    min_image_count: u32,
    image_format: u32,
    image_color_space: u32,
    image_extent: VkExtent2D,
    image_array_layers: u32,
    image_usage: u32,
    image_sharing_mode: u32,
    queue_family_index_count: u32,
    p_queue_family_indices: *const u32,
    pre_transform: u32,
    composite_alpha: u32,
    present_mode: u32,
    clipped: u32,
    old_swapchain: VkHandle,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkImageSubresourceRange {
    aspect_mask: u32,
    base_mip_level: u32,
    level_count: u32,
    base_array_layer: u32,
    layer_count: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkImageMemoryBarrier {
    s_type: u32,
    p_next: *const c_void,
    src_access_mask: u32,
    dst_access_mask: u32,
    old_layout: u32,
    new_layout: u32,
    src_queue_family_index: u32,
    dst_queue_family_index: u32,
    image: VkHandle,
    subresource_range: VkImageSubresourceRange,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkCommandPoolCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    queue_family_index: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkCommandBufferAllocateInfo {
    s_type: u32,
    p_next: *const c_void,
    command_pool: VkHandle,
    level: u32,
    command_buffer_count: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkCommandBufferBeginInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
    p_inheritance_info: *const c_void,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkFenceCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkSemaphoreCreateInfo {
    s_type: u32,
    p_next: *const c_void,
    flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkSubmitInfo {
    s_type: u32,
    p_next: *const c_void,
    wait_semaphore_count: u32,
    p_wait_semaphores: *const VkHandle,
    p_wait_dst_stage_mask: *const u32,
    command_buffer_count: u32,
    p_command_buffers: *const VkHandle,
    signal_semaphore_count: u32,
    p_signal_semaphores: *const VkHandle,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct VkPresentInfoKHR {
    s_type: u32,
    p_next: *const c_void,
    wait_semaphore_count: u32,
    p_wait_semaphores: *const VkHandle,
    swapchain_count: u32,
    p_swapchains: *const VkHandle,
    p_image_indices: *const u32,
    p_results: *mut VkResult,
}

type FnGetInstanceProcAddr = unsafe extern "C" fn(VkDispatchable, *const c_char) -> *mut c_void;
type FnCreateInstance = unsafe extern "C" fn(
    *const VkInstanceCreateInfo,
    *const c_void,
    *mut VkDispatchable,
) -> VkResult;
type FnEnumeratePhysicalDevices =
    unsafe extern "C" fn(VkDispatchable, *mut u32, *mut VkDispatchable) -> VkResult;
type FnGetQueueFamilyProps =
    unsafe extern "C" fn(VkDispatchable, *mut u32, *mut VkQueueFamilyProperties);
type FnCreateDevice = unsafe extern "C" fn(
    VkDispatchable,
    *const VkDeviceCreateInfo,
    *const c_void,
    *mut VkDispatchable,
) -> VkResult;
type FnGetDeviceQueue = unsafe extern "C" fn(VkDispatchable, u32, u32, *mut VkDispatchable);
type FnCreateWaylandSurface = unsafe extern "C" fn(
    VkDispatchable,
    *const VkWaylandSurfaceCreateInfoKHR,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnGetSurfaceCapabilities =
    unsafe extern "C" fn(VkDispatchable, VkHandle, *mut VkSurfaceCapabilitiesKHR) -> VkResult;
type FnGetSurfaceFormats =
    unsafe extern "C" fn(VkDispatchable, VkHandle, *mut u32, *mut VkSurfaceFormatKHR) -> VkResult;
type FnGetSurfacePresentModes =
    unsafe extern "C" fn(VkDispatchable, VkHandle, *mut u32, *mut u32) -> VkResult;
type FnCreateSwapchain = unsafe extern "C" fn(
    VkDispatchable,
    *const VkSwapchainCreateInfoKHR,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnGetSwapchainImages =
    unsafe extern "C" fn(VkDispatchable, VkHandle, *mut u32, *mut VkHandle) -> VkResult;
type FnAcquireNextImage =
    unsafe extern "C" fn(VkDispatchable, VkHandle, u64, VkHandle, VkHandle, *mut u32) -> VkResult;
type FnQueuePresent = unsafe extern "C" fn(VkDispatchable, *const VkPresentInfoKHR) -> VkResult;
type FnQueueSubmit =
    unsafe extern "C" fn(VkDispatchable, u32, *const VkSubmitInfo, VkHandle) -> VkResult;
type FnWaitForFences =
    unsafe extern "C" fn(VkDispatchable, u32, *const VkHandle, u32, u64) -> VkResult;
type FnResetFences = unsafe extern "C" fn(VkDispatchable, u32, *const VkHandle) -> VkResult;
type FnCreateFence = unsafe extern "C" fn(
    VkDispatchable,
    *const VkFenceCreateInfo,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnDestroyFence = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnCreateSemaphore = unsafe extern "C" fn(
    VkDispatchable,
    *const VkSemaphoreCreateInfo,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnDestroySemaphore = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnCreateCommandPool = unsafe extern "C" fn(
    VkDispatchable,
    *const VkCommandPoolCreateInfo,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnDestroyCommandPool = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnAllocateCommandBuffers = unsafe extern "C" fn(
    VkDispatchable,
    *const VkCommandBufferAllocateInfo,
    *mut VkHandle,
) -> VkResult;
type FnBeginCommandBuffer =
    unsafe extern "C" fn(VkHandle, *const VkCommandBufferBeginInfo) -> VkResult;
type FnEndCommandBuffer = unsafe extern "C" fn(VkHandle) -> VkResult;
type FnResetCommandBuffer = unsafe extern "C" fn(VkHandle, u32) -> VkResult;
type FnCmdPipelineBarrier = unsafe extern "C" fn(
    VkHandle,
    u32,
    u32,
    u32,
    u32,
    *const c_void,
    u32,
    *const c_void,
    u32,
    *const VkImageMemoryBarrier,
);
type FnDeviceWaitIdle = unsafe extern "C" fn(VkDispatchable) -> VkResult;
type FnDestroySwapchain = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnDestroySurface = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnDestroyDevice = unsafe extern "C" fn(VkDispatchable, *const c_void);
type FnDestroyInstance = unsafe extern "C" fn(VkDispatchable, *const c_void);
type FnGetPhysicalDeviceMemoryProperties =
    unsafe extern "C" fn(VkDispatchable, *mut VkPhysicalDeviceMemoryProperties);
type FnCreateImage = unsafe extern "C" fn(
    VkDispatchable,
    *const VkImageCreateInfo,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnDestroyImage = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnGetImageMemoryRequirements =
    unsafe extern "C" fn(VkDispatchable, VkHandle, *mut VkMemoryRequirements);
type FnAllocateMemory = unsafe extern "C" fn(
    VkDispatchable,
    *const VkMemoryAllocateInfo,
    *const c_void,
    *mut VkHandle,
) -> VkResult;
type FnFreeMemory = unsafe extern "C" fn(VkDispatchable, VkHandle, *const c_void);
type FnBindImageMemory = unsafe extern "C" fn(VkDispatchable, VkHandle, VkHandle, u64) -> VkResult;

struct Vk {
    create_device: FnCreateDevice,
    get_device_queue: FnGetDeviceQueue,
    create_wayland_surface: FnCreateWaylandSurface,
    get_surface_capabilities: FnGetSurfaceCapabilities,
    get_surface_formats: FnGetSurfaceFormats,
    get_surface_present_modes: FnGetSurfacePresentModes,
    create_swapchain: FnCreateSwapchain,
    get_swapchain_images: FnGetSwapchainImages,
    acquire_next_image: FnAcquireNextImage,
    queue_present: FnQueuePresent,
    queue_submit: FnQueueSubmit,
    wait_for_fences: FnWaitForFences,
    reset_fences: FnResetFences,
    create_fence: FnCreateFence,
    destroy_fence: FnDestroyFence,
    create_semaphore: FnCreateSemaphore,
    destroy_semaphore: FnDestroySemaphore,
    create_command_pool: FnCreateCommandPool,
    destroy_command_pool: FnDestroyCommandPool,
    allocate_command_buffers: FnAllocateCommandBuffers,
    begin_command_buffer: FnBeginCommandBuffer,
    end_command_buffer: FnEndCommandBuffer,
    reset_command_buffer: FnResetCommandBuffer,
    cmd_pipeline_barrier: FnCmdPipelineBarrier,
    device_wait_idle: FnDeviceWaitIdle,
    destroy_swapchain: FnDestroySwapchain,
    destroy_surface: FnDestroySurface,
    destroy_device: FnDestroyDevice,
    destroy_instance: FnDestroyInstance,
    get_physical_device_memory_properties: FnGetPhysicalDeviceMemoryProperties,
    create_image: FnCreateImage,
    destroy_image: FnDestroyImage,
    get_image_memory_requirements: FnGetImageMemoryRequirements,
    allocate_memory: FnAllocateMemory,
    free_memory: FnFreeMemory,
    bind_image_memory: FnBindImageMemory,
}

static GET_INSTANCE_PROC_ADDR: OnceLock<FnGetInstanceProcAddr> = OnceLock::new();

unsafe fn resolve<T: Copy>(
    proc: FnGetInstanceProcAddr,
    instance: VkDispatchable,
    name: &str,
) -> Option<T> {
    let cname = CString::new(name).ok()?;
    let raw = unsafe { proc(instance, cname.as_ptr()) };
    if raw.is_null() {
        return None;
    }
    Some(unsafe { std::mem::transmute_copy::<*mut c_void, T>(&raw) })
}

struct VkLoader {
    _lib: libloading::Library,
    get_instance_proc_addr: FnGetInstanceProcAddr,
    create_instance: FnCreateInstance,
}

impl VkLoader {
    fn new() -> Result<Self, String> {
        let lib = unsafe { libloading::Library::new("libvulkan.so.1") }
            .or_else(|_| unsafe { libloading::Library::new("libvulkan.so") })
            .map_err(|e| format!("Failed to load libvulkan: {}", e))?;

        let get_instance_proc_addr: FnGetInstanceProcAddr = unsafe {
            let sym: libloading::Symbol<FnGetInstanceProcAddr> = lib
                .get(b"vkGetInstanceProcAddr\0")
                .map_err(|e| format!("libvulkan is missing vkGetInstanceProcAddr: {}", e))?;
            *sym
        };
        let _ = GET_INSTANCE_PROC_ADDR.set(get_instance_proc_addr);

        let create_instance: FnCreateInstance = unsafe {
            resolve(
                get_instance_proc_addr,
                std::ptr::null_mut(),
                "vkCreateInstance",
            )
        }
        .ok_or_else(|| "vkCreateInstance not resolvable".to_string())?;

        Ok(Self {
            _lib: lib,
            get_instance_proc_addr,
            create_instance,
        })
    }
}

impl Vk {
    fn resolve(proc: FnGetInstanceProcAddr, instance: VkDispatchable) -> Result<Self, String> {
        Ok(Self {
            create_device: unsafe { resolve(proc, instance, "vkCreateDevice") }
                .ok_or_else(|| "vkCreateDevice not resolvable".to_string())?,
            get_device_queue: unsafe { resolve(proc, instance, "vkGetDeviceQueue") }
                .ok_or_else(|| "vkGetDeviceQueue not resolvable".to_string())?,
            create_wayland_surface: unsafe { resolve(proc, instance, "vkCreateWaylandSurfaceKHR") }
                .ok_or_else(|| "vkCreateWaylandSurfaceKHR not resolvable".to_string())?,
            get_surface_capabilities: unsafe {
                resolve(proc, instance, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR")
            }
            .ok_or_else(|| {
                "vkGetPhysicalDeviceSurfaceCapabilitiesKHR not resolvable".to_string()
            })?,
            get_surface_formats: unsafe {
                resolve(proc, instance, "vkGetPhysicalDeviceSurfaceFormatsKHR")
            }
            .ok_or_else(|| "vkGetPhysicalDeviceSurfaceFormatsKHR not resolvable".to_string())?,
            get_surface_present_modes: unsafe {
                resolve(proc, instance, "vkGetPhysicalDeviceSurfacePresentModesKHR")
            }
            .ok_or_else(|| {
                "vkGetPhysicalDeviceSurfacePresentModesKHR not resolvable".to_string()
            })?,
            create_swapchain: unsafe { resolve(proc, instance, "vkCreateSwapchainKHR") }
                .ok_or_else(|| "vkCreateSwapchainKHR not resolvable".to_string())?,
            get_swapchain_images: unsafe { resolve(proc, instance, "vkGetSwapchainImagesKHR") }
                .ok_or_else(|| "vkGetSwapchainImagesKHR not resolvable".to_string())?,
            acquire_next_image: unsafe { resolve(proc, instance, "vkAcquireNextImageKHR") }
                .ok_or_else(|| "vkAcquireNextImageKHR not resolvable".to_string())?,
            queue_present: unsafe { resolve(proc, instance, "vkQueuePresentKHR") }
                .ok_or_else(|| "vkQueuePresentKHR not resolvable".to_string())?,
            queue_submit: unsafe { resolve(proc, instance, "vkQueueSubmit") }
                .ok_or_else(|| "vkQueueSubmit not resolvable".to_string())?,
            wait_for_fences: unsafe { resolve(proc, instance, "vkWaitForFences") }
                .ok_or_else(|| "vkWaitForFences not resolvable".to_string())?,
            reset_fences: unsafe { resolve(proc, instance, "vkResetFences") }
                .ok_or_else(|| "vkResetFences not resolvable".to_string())?,
            create_fence: unsafe { resolve(proc, instance, "vkCreateFence") }
                .ok_or_else(|| "vkCreateFence not resolvable".to_string())?,
            destroy_fence: unsafe { resolve(proc, instance, "vkDestroyFence") }
                .ok_or_else(|| "vkDestroyFence not resolvable".to_string())?,
            create_semaphore: unsafe { resolve(proc, instance, "vkCreateSemaphore") }
                .ok_or_else(|| "vkCreateSemaphore not resolvable".to_string())?,
            destroy_semaphore: unsafe { resolve(proc, instance, "vkDestroySemaphore") }
                .ok_or_else(|| "vkDestroySemaphore not resolvable".to_string())?,
            create_command_pool: unsafe { resolve(proc, instance, "vkCreateCommandPool") }
                .ok_or_else(|| "vkCreateCommandPool not resolvable".to_string())?,
            destroy_command_pool: unsafe { resolve(proc, instance, "vkDestroyCommandPool") }
                .ok_or_else(|| "vkDestroyCommandPool not resolvable".to_string())?,
            allocate_command_buffers: unsafe {
                resolve(proc, instance, "vkAllocateCommandBuffers")
            }
            .ok_or_else(|| "vkAllocateCommandBuffers not resolvable".to_string())?,
            begin_command_buffer: unsafe { resolve(proc, instance, "vkBeginCommandBuffer") }
                .ok_or_else(|| "vkBeginCommandBuffer not resolvable".to_string())?,
            end_command_buffer: unsafe { resolve(proc, instance, "vkEndCommandBuffer") }
                .ok_or_else(|| "vkEndCommandBuffer not resolvable".to_string())?,
            reset_command_buffer: unsafe { resolve(proc, instance, "vkResetCommandBuffer") }
                .ok_or_else(|| "vkResetCommandBuffer not resolvable".to_string())?,
            cmd_pipeline_barrier: unsafe { resolve(proc, instance, "vkCmdPipelineBarrier") }
                .ok_or_else(|| "vkCmdPipelineBarrier not resolvable".to_string())?,
            device_wait_idle: unsafe { resolve(proc, instance, "vkDeviceWaitIdle") }
                .ok_or_else(|| "vkDeviceWaitIdle not resolvable".to_string())?,
            destroy_swapchain: unsafe { resolve(proc, instance, "vkDestroySwapchainKHR") }
                .ok_or_else(|| "vkDestroySwapchainKHR not resolvable".to_string())?,
            destroy_surface: unsafe { resolve(proc, instance, "vkDestroySurfaceKHR") }
                .ok_or_else(|| "vkDestroySurfaceKHR not resolvable".to_string())?,
            destroy_device: unsafe { resolve(proc, instance, "vkDestroyDevice") }
                .ok_or_else(|| "vkDestroyDevice not resolvable".to_string())?,
            destroy_instance: unsafe { resolve(proc, instance, "vkDestroyInstance") }
                .ok_or_else(|| "vkDestroyInstance not resolvable".to_string())?,
            get_physical_device_memory_properties: unsafe {
                resolve(proc, instance, "vkGetPhysicalDeviceMemoryProperties")
            }
            .ok_or_else(|| "vkGetPhysicalDeviceMemoryProperties not resolvable".to_string())?,
            create_image: unsafe { resolve(proc, instance, "vkCreateImage") }
                .ok_or_else(|| "vkCreateImage not resolvable".to_string())?,
            destroy_image: unsafe { resolve(proc, instance, "vkDestroyImage") }
                .ok_or_else(|| "vkDestroyImage not resolvable".to_string())?,
            get_image_memory_requirements: unsafe {
                resolve(proc, instance, "vkGetImageMemoryRequirements")
            }
            .ok_or_else(|| "vkGetImageMemoryRequirements not resolvable".to_string())?,
            allocate_memory: unsafe { resolve(proc, instance, "vkAllocateMemory") }
                .ok_or_else(|| "vkAllocateMemory not resolvable".to_string())?,
            free_memory: unsafe { resolve(proc, instance, "vkFreeMemory") }
                .ok_or_else(|| "vkFreeMemory not resolvable".to_string())?,
            bind_image_memory: unsafe { resolve(proc, instance, "vkBindImageMemory") }
                .ok_or_else(|| "vkBindImageMemory not resolvable".to_string())?,
        })
    }
}

unsafe extern "C" fn vulkan_get_instance_proc_address(
    _user_data: *mut c_void,
    instance: FlutterVulkanInstanceHandle,
    name: *const c_char,
) -> *mut c_void {
    match GET_INSTANCE_PROC_ADDR.get() {
        Some(proc) => unsafe { proc(instance, name) },
        None => std::ptr::null_mut(),
    }
}

unsafe extern "C" fn vulkan_get_next_image(
    _user_data: *mut c_void,
    _frame_info: *const FlutterFrameInfo,
) -> FlutterVulkanImage {
    FlutterVulkanImage {
        struct_size: std::mem::size_of::<FlutterVulkanImage>(),
        image: 0,
        format: 0,
    }
}

unsafe extern "C" fn vulkan_present_image(
    _user_data: *mut c_void,
    _image: *const FlutterVulkanImage,
) -> bool {
    true
}

struct VulkanView {
    surface: VkHandle,
    swapchain: VkHandle,
    images: Vec<VkHandle>,
    format: u32,
    width: u32,
    height: u32,
    image_index: u32,
    has_image: bool,
    command_pool: VkHandle,
    command_buffer: VkHandle,
    acquire_fence: VkHandle,
    render_finished: VkHandle,
    fence: VkHandle,
    image_desc: Box<FlutterVulkanImage>,
}

struct DummyVulkanTarget {
    image: VkHandle,
    memory: VkHandle,
    width: u32,
    height: u32,
    image_desc: Box<FlutterVulkanImage>,
}

pub struct VulkanBackend {
    _loader: VkLoader,
    vk: Vk,
    display: *mut c_void,
    instance: VkDispatchable,
    physical_device: VkDispatchable,
    device: VkDispatchable,
    queue: VkDispatchable,
    queue_family_index: u32,
    version: u32,
    instance_extensions: Vec<CString>,
    instance_extension_ptrs: Vec<*const c_char>,
    device_extensions: Vec<CString>,
    device_extension_ptrs: Vec<*const c_char>,
    views: HashMap<i64, VulkanView>,
    dummy_target: Option<DummyVulkanTarget>,
}

fn zeroed<T: Copy>() -> T {
    unsafe { std::mem::zeroed() }
}

impl VulkanBackend {
    pub fn new(display_ptr: *mut c_void) -> Result<Self, String> {
        let loader = VkLoader::new()?;

        let app_name = CString::new("arcane").unwrap();
        let engine_name = CString::new("arcane").unwrap();
        let api_version = (1u32 << 22) | (1u32 << 12);

        let instance_extensions: Vec<CString> = vec![
            CString::new(VK_KHR_SURFACE_EXTENSION_NAME).unwrap(),
            CString::new(VK_KHR_WAYLAND_SURFACE_EXTENSION_NAME).unwrap(),
        ];
        let instance_extension_ptrs: Vec<*const c_char> =
            instance_extensions.iter().map(|c| c.as_ptr()).collect();

        let app_info = VkApplicationInfo {
            s_type: VK_STRUCTURE_TYPE_APPLICATION_INFO,
            p_next: std::ptr::null(),
            p_application_name: app_name.as_ptr(),
            application_version: 1,
            p_engine_name: engine_name.as_ptr(),
            engine_version: 1,
            api_version,
        };

        let create_info = VkInstanceCreateInfo {
            s_type: VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: 0,
            p_application_info: &app_info,
            enabled_layer_count: 0,
            pp_enabled_layer_names: std::ptr::null(),
            enabled_extension_count: instance_extension_ptrs.len() as u32,
            pp_enabled_extension_names: instance_extension_ptrs.as_ptr(),
        };

        let mut instance: VkDispatchable = std::ptr::null_mut();
        let res =
            unsafe { (loader.create_instance)(&create_info, std::ptr::null(), &mut instance) };
        if res != VK_SUCCESS || instance.is_null() {
            return Err(format!("vkCreateInstance failed with code {}", res));
        }

        let proc = loader.get_instance_proc_addr;
        let vk = Vk::resolve(proc, instance)?;
        let enumerate_devices: FnEnumeratePhysicalDevices = unsafe {
            resolve(proc, instance, "vkEnumeratePhysicalDevices")
        }
        .ok_or_else(|| "vkEnumeratePhysicalDevices unavailable after instance".to_string())?;
        let get_queue_props: FnGetQueueFamilyProps =
            unsafe { resolve(proc, instance, "vkGetPhysicalDeviceQueueFamilyProperties") }
                .ok_or_else(|| {
                    "vkGetPhysicalDeviceQueueFamilyProperties unavailable".to_string()
                })?;

        let mut device_count: u32 = 0;
        if unsafe { enumerate_devices(instance, &mut device_count, std::ptr::null_mut()) }
            != VK_SUCCESS
            || device_count == 0
        {
            unsafe { (vk.destroy_instance)(instance, std::ptr::null()) };
            return Err("No Vulkan physical devices found".to_string());
        }
        let mut devices: Vec<VkDispatchable> = vec![std::ptr::null_mut(); device_count as usize];
        if unsafe { enumerate_devices(instance, &mut device_count, devices.as_mut_ptr()) }
            != VK_SUCCESS
        {
            unsafe { (vk.destroy_instance)(instance, std::ptr::null()) };
            return Err("vkEnumeratePhysicalDevices (second call) failed".to_string());
        }

        let mut selected: Option<(VkDispatchable, u32)> = None;
        'outer: for device in devices.iter().take(device_count as usize) {
            let mut family_count: u32 = 0;
            unsafe { get_queue_props(*device, &mut family_count, std::ptr::null_mut()) };
            if family_count == 0 {
                continue;
            }
            let mut families: Vec<VkQueueFamilyProperties> =
                vec![zeroed::<VkQueueFamilyProperties>(); family_count as usize];
            unsafe { get_queue_props(*device, &mut family_count, families.as_mut_ptr()) };
            for (index, family) in families.iter().enumerate() {
                if family.queue_flags & VK_QUEUE_GRAPHICS_BIT != 0 && family.queue_count > 0 {
                    selected = Some((*device, index as u32));
                    break 'outer;
                }
            }
        }

        let Some((physical_device, queue_family_index)) = selected else {
            unsafe { (vk.destroy_instance)(instance, std::ptr::null()) };
            return Err("No Vulkan queue family with graphics support".to_string());
        };

        let device_extensions: Vec<CString> =
            vec![CString::new(VK_KHR_SWAPCHAIN_EXTENSION_NAME).unwrap()];
        let device_extension_ptrs: Vec<*const c_char> =
            device_extensions.iter().map(|c| c.as_ptr()).collect();

        let priority: f32 = 1.0;
        let queue_info = VkDeviceQueueCreateInfo {
            s_type: VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: 0,
            queue_family_index,
            queue_count: 1,
            p_queue_priorities: &priority,
        };

        let device_create_info = VkDeviceCreateInfo {
            s_type: VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: 0,
            queue_create_info_count: 1,
            p_queue_create_infos: &queue_info,
            enabled_layer_count: 0,
            pp_enabled_layer_names: std::ptr::null(),
            enabled_extension_count: device_extension_ptrs.len() as u32,
            pp_enabled_extension_names: device_extension_ptrs.as_ptr(),
            p_enabled_features: std::ptr::null(),
        };

        let mut device: VkDispatchable = std::ptr::null_mut();
        let res = unsafe {
            (vk.create_device)(
                physical_device,
                &device_create_info,
                std::ptr::null(),
                &mut device,
            )
        };
        if res != VK_SUCCESS || device.is_null() {
            unsafe { (vk.destroy_instance)(instance, std::ptr::null()) };
            return Err(format!("vkCreateDevice failed with code {}", res));
        }

        let mut queue: VkDispatchable = std::ptr::null_mut();
        unsafe { (vk.get_device_queue)(device, queue_family_index, 0, &mut queue) };

        crate::logging::info(
            "Initialized Vulkan renderer",
            Some("vulkan"),
            Some(&format!(
                "api: {}.{}.{}, queue family: {}",
                api_version >> 22,
                (api_version >> 12) & 0x3ff,
                api_version & 0xfff,
                queue_family_index
            )),
        );

        Ok(Self {
            _loader: loader,
            vk,
            display: display_ptr,
            instance,
            physical_device,
            device,
            queue,
            queue_family_index,
            version: api_version,
            instance_extensions,
            instance_extension_ptrs,
            device_extensions,
            device_extension_ptrs,
            views: HashMap::new(),
            dummy_target: None,
        })
    }

    pub fn renderer_config(&self) -> FlutterVulkanRendererConfig {
        let _ = (&self.instance_extensions, &self.device_extensions);
        FlutterVulkanRendererConfig {
            struct_size: std::mem::size_of::<FlutterVulkanRendererConfig>(),
            version: self.version,
            instance: self.instance,
            physical_device: self.physical_device,
            device: self.device,
            queue_family_index: self.queue_family_index,
            queue: self.queue,
            enabled_instance_extension_count: self.instance_extension_ptrs.len(),
            enabled_instance_extensions: self.instance_extension_ptrs.as_ptr()
                as *mut *const c_char,
            enabled_device_extension_count: self.device_extension_ptrs.len(),
            enabled_device_extensions: self.device_extension_ptrs.as_ptr() as *mut *const c_char,
            get_instance_proc_address_callback: Some(vulkan_get_instance_proc_address),
            get_next_image_callback: Some(vulkan_get_next_image),
            present_image_callback: Some(vulkan_present_image),
        }
    }

    fn ensure_dummy_target(
        &mut self,
        width: u32,
        height: u32,
    ) -> Option<*const FlutterVulkanImage> {
        if let Some(ref existing) = self.dummy_target
            && existing.width == width
            && existing.height == height
        {
            return Some(&*existing.image_desc);
        }

        if let Some(old) = self.dummy_target.take() {
            unsafe {
                let _ = (self.vk.device_wait_idle)(self.device);
                (self.vk.destroy_image)(self.device, old.image, std::ptr::null());
                (self.vk.free_memory)(self.device, old.memory, std::ptr::null());
            }
        }

        let image_info = VkImageCreateInfo {
            s_type: VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: 0,
            image_type: VK_IMAGE_TYPE_2D,
            format: VK_FORMAT_B8G8R8A8_UNORM,
            extent: VkExtent3D {
                width,
                height,
                depth: 1,
            },
            mip_levels: 1,
            array_layers: 1,
            samples: VK_SAMPLE_COUNT_1_BIT,
            tiling: VK_IMAGE_TILING_OPTIMAL,
            usage: VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
                | VK_IMAGE_USAGE_TRANSFER_SRC_BIT
                | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
            sharing_mode: VK_SHARING_MODE_EXCLUSIVE,
            queue_family_index_count: 0,
            p_queue_family_indices: std::ptr::null(),
            initial_layout: VK_IMAGE_LAYOUT_UNDEFINED,
        };

        let mut image: VkHandle = 0;
        if unsafe { (self.vk.create_image)(self.device, &image_info, std::ptr::null(), &mut image) }
            != VK_SUCCESS
        {
            return None;
        }

        let mut reqs = zeroed::<VkMemoryRequirements>();
        unsafe { (self.vk.get_image_memory_requirements)(self.device, image, &mut reqs) };

        let mut props = zeroed::<VkPhysicalDeviceMemoryProperties>();
        unsafe {
            (self.vk.get_physical_device_memory_properties)(self.physical_device, &mut props)
        };

        let memory_type_index = (0..props.memory_type_count)
            .find(|&i| (reqs.memory_type_bits & (1u32 << i)) != 0)
            .unwrap_or(0);

        let alloc_info = VkMemoryAllocateInfo {
            s_type: VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            p_next: std::ptr::null(),
            allocation_size: reqs.size,
            memory_type_index,
        };

        let mut memory: VkHandle = 0;
        if unsafe {
            (self.vk.allocate_memory)(self.device, &alloc_info, std::ptr::null(), &mut memory)
        } != VK_SUCCESS
        {
            unsafe { (self.vk.destroy_image)(self.device, image, std::ptr::null()) };
            return None;
        }

        if unsafe { (self.vk.bind_image_memory)(self.device, image, memory, 0) } != VK_SUCCESS {
            unsafe {
                (self.vk.destroy_image)(self.device, image, std::ptr::null());
                (self.vk.free_memory)(self.device, memory, std::ptr::null());
            }
            return None;
        }

        let image_desc = Box::new(FlutterVulkanImage {
            struct_size: std::mem::size_of::<FlutterVulkanImage>(),
            image,
            format: VK_FORMAT_B8G8R8A8_UNORM,
        });
        let ptr: *const FlutterVulkanImage = &*image_desc;
        self.dummy_target = Some(DummyVulkanTarget {
            image,
            memory,
            width,
            height,
            image_desc,
        });
        Some(ptr)
    }

    fn build_swapchain(
        vk: &Vk,
        physical_device: VkDispatchable,
        device: VkDispatchable,
        view: &mut VulkanView,
        width: u32,
        height: u32,
    ) -> Result<(), String> {
        let mut caps: VkSurfaceCapabilitiesKHR = zeroed();
        let res =
            unsafe { (vk.get_surface_capabilities)(physical_device, view.surface, &mut caps) };
        if res != VK_SUCCESS {
            return Err(format!(
                "vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed: {}",
                res
            ));
        }

        let mut format_count: u32 = 0;
        unsafe {
            (vk.get_surface_formats)(
                physical_device,
                view.surface,
                &mut format_count,
                std::ptr::null_mut(),
            )
        };
        let mut formats: Vec<VkSurfaceFormatKHR> =
            vec![zeroed::<VkSurfaceFormatKHR>(); format_count.max(1) as usize];
        if format_count > 0 {
            unsafe {
                (vk.get_surface_formats)(
                    physical_device,
                    view.surface,
                    &mut format_count,
                    formats.as_mut_ptr(),
                )
            };
        }

        let mut chosen = formats.first().copied().unwrap_or(VkSurfaceFormatKHR {
            format: VK_FORMAT_B8G8R8A8_UNORM,
            color_space: VK_COLOR_SPACE_SRGB_NONLINEAR_KHR,
        });
        for f in &formats {
            if (f.format == VK_FORMAT_B8G8R8A8_UNORM || f.format == VK_FORMAT_R8G8B8A8_UNORM)
                && f.color_space == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR
            {
                chosen = *f;
                break;
            }
        }

        let extent = if caps.current_extent.width != u32::MAX {
            VkExtent2D {
                width: caps.current_extent.width.max(1),
                height: caps.current_extent.height.max(1),
            }
        } else {
            VkExtent2D {
                width: width
                    .clamp(caps.min_image_extent.width, caps.max_image_extent.width)
                    .max(1),
                height: height
                    .clamp(caps.min_image_extent.height, caps.max_image_extent.height)
                    .max(1),
            }
        };

        let mut image_count = caps.min_image_count;
        if caps.max_image_count > 0 && image_count > caps.max_image_count {
            image_count = caps.max_image_count;
        }

        let composite_alpha =
            if caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR != 0 {
                VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR
            } else if caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR != 0 {
                VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR
            } else {
                VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
            };

        let mut mode_count: u32 = 0;
        unsafe {
            (vk.get_surface_present_modes)(
                physical_device,
                view.surface,
                &mut mode_count,
                std::ptr::null_mut(),
            )
        };
        let mut modes: Vec<u32> = vec![0; mode_count.max(1) as usize];
        if mode_count > 0 {
            unsafe {
                (vk.get_surface_present_modes)(
                    physical_device,
                    view.surface,
                    &mut mode_count,
                    modes.as_mut_ptr(),
                )
            };
        }
        modes.truncate(mode_count as usize);
        let present_mode = if modes.contains(&VK_PRESENT_MODE_MAILBOX_KHR) {
            VK_PRESENT_MODE_MAILBOX_KHR
        } else if modes.contains(&VK_PRESENT_MODE_IMMEDIATE_KHR) {
            VK_PRESENT_MODE_IMMEDIATE_KHR
        } else {
            VK_PRESENT_MODE_FIFO_KHR
        };

        let create_info = VkSwapchainCreateInfoKHR {
            s_type: VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
            p_next: std::ptr::null(),
            flags: 0,
            surface: view.surface,
            min_image_count: image_count,
            image_format: chosen.format,
            image_color_space: chosen.color_space,
            image_extent: extent,
            image_array_layers: 1,
            image_usage: VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
            image_sharing_mode: VK_SHARING_MODE_EXCLUSIVE,
            queue_family_index_count: 0,
            p_queue_family_indices: std::ptr::null(),
            pre_transform: caps.current_transform,
            composite_alpha,
            present_mode,
            clipped: 1,
            old_swapchain: view.swapchain,
        };

        let mut swapchain: VkHandle = 0;
        let res = unsafe {
            (vk.create_swapchain)(device, &create_info, std::ptr::null(), &mut swapchain)
        };
        if res != VK_SUCCESS {
            return Err(format!("vkCreateSwapchainKHR failed: {}", res));
        }

        let mut image_count: u32 = 0;
        unsafe {
            (vk.get_swapchain_images)(device, swapchain, &mut image_count, std::ptr::null_mut())
        };
        let mut images: Vec<VkHandle> = vec![0; image_count.max(1) as usize];
        if image_count > 0 {
            unsafe {
                (vk.get_swapchain_images)(device, swapchain, &mut image_count, images.as_mut_ptr())
            };
        }
        images.truncate(image_count as usize);

        crate::logging::debug(
            "Vulkan swapchain configured",
            Some("vulkan"),
            Some(&format!(
                "size: {}x{}, format: {}, composite_alpha: 0x{:x} (supported: 0x{:x}), images: {}, present_mode: {} (modes: {:?})",
                extent.width,
                extent.height,
                chosen.format,
                composite_alpha,
                caps.supported_composite_alpha,
                image_count,
                present_mode,
                modes
            )),
        );

        if view.swapchain != 0 {
            unsafe { (vk.destroy_swapchain)(device, view.swapchain, std::ptr::null()) };
        }
        view.swapchain = swapchain;
        view.images = images;
        view.format = chosen.format;
        view.width = extent.width;
        view.height = extent.height;
        view.has_image = false;

        Ok(())
    }
}

fn populate_vulkan_backing_store(
    backing_store_out: &mut FlutterBackingStore,
    image: *const FlutterVulkanImage,
) {
    backing_store_out.struct_size = std::mem::size_of::<FlutterBackingStore>();
    backing_store_out.user_data = std::ptr::null_mut();
    backing_store_out.type_ = FlutterBackingStoreType_kFlutterBackingStoreTypeVulkan;
    backing_store_out.did_update = true;
    backing_store_out.__bindgen_anon_1.vulkan = FlutterVulkanBackingStore {
        struct_size: std::mem::size_of::<FlutterVulkanBackingStore>(),
        image,
        user_data: std::ptr::null_mut(),
        destruction_callback: None,
    };
}

impl RenderBackend for VulkanBackend {
    fn name(&self) -> &'static str {
        "Vulkan"
    }

    fn renderer_type(&self) -> FlutterRendererType {
        FlutterRendererType_kVulkan
    }

    fn vulkan_renderer_config(&self) -> Option<FlutterVulkanRendererConfig> {
        Some(self.renderer_config())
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

        let create_info = VkWaylandSurfaceCreateInfoKHR {
            s_type: VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR,
            p_next: std::ptr::null(),
            flags: 0,
            display: self.display,
            surface: surface.id().as_ptr() as *mut c_void,
        };

        let mut vk_surface: VkHandle = 0;
        let res = unsafe {
            (self.vk.create_wayland_surface)(
                self.instance,
                &create_info,
                std::ptr::null(),
                &mut vk_surface,
            )
        };
        if res != VK_SUCCESS {
            return Err(format!("vkCreateWaylandSurfaceKHR failed: {}", res));
        }

        let command_pool_info = VkCommandPoolCreateInfo {
            s_type: VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
            queue_family_index: self.queue_family_index,
        };
        let mut command_pool: VkHandle = 0;
        if unsafe {
            (self.vk.create_command_pool)(
                self.device,
                &command_pool_info,
                std::ptr::null(),
                &mut command_pool,
            )
        } != VK_SUCCESS
        {
            unsafe { (self.vk.destroy_surface)(self.instance, vk_surface, std::ptr::null()) };
            return Err("vkCreateCommandPool failed".to_string());
        }

        let alloc_info = VkCommandBufferAllocateInfo {
            s_type: VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            p_next: std::ptr::null(),
            command_pool,
            level: VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            command_buffer_count: 1,
        };
        let mut command_buffer: VkHandle = 0;
        if unsafe {
            (self.vk.allocate_command_buffers)(self.device, &alloc_info, &mut command_buffer)
        } != VK_SUCCESS
        {
            unsafe { (self.vk.destroy_command_pool)(self.device, command_pool, std::ptr::null()) };
            unsafe { (self.vk.destroy_surface)(self.instance, vk_surface, std::ptr::null()) };
            return Err("vkAllocateCommandBuffers failed".to_string());
        }

        let sem_info = VkSemaphoreCreateInfo {
            s_type: VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: 0,
        };
        let mut render_finished: VkHandle = 0;
        if unsafe {
            (self.vk.create_semaphore)(
                self.device,
                &sem_info,
                std::ptr::null(),
                &mut render_finished,
            )
        } != VK_SUCCESS
        {
            unsafe { (self.vk.destroy_command_pool)(self.device, command_pool, std::ptr::null()) };
            unsafe { (self.vk.destroy_surface)(self.instance, vk_surface, std::ptr::null()) };
            return Err("vkCreateSemaphore failed".to_string());
        }

        let fence_info = VkFenceCreateInfo {
            s_type: VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: VK_FENCE_CREATE_SIGNALED_BIT,
        };
        let mut fence: VkHandle = 0;
        let mut acquire_fence: VkHandle = 0;
        let unsignaled_fence_info = VkFenceCreateInfo {
            s_type: VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            p_next: std::ptr::null(),
            flags: 0,
        };
        if unsafe { (self.vk.create_fence)(self.device, &fence_info, std::ptr::null(), &mut fence) }
            != VK_SUCCESS
            || unsafe {
                (self.vk.create_fence)(
                    self.device,
                    &unsignaled_fence_info,
                    std::ptr::null(),
                    &mut acquire_fence,
                )
            } != VK_SUCCESS
        {
            unsafe { (self.vk.destroy_command_pool)(self.device, command_pool, std::ptr::null()) };
            unsafe { (self.vk.destroy_surface)(self.instance, vk_surface, std::ptr::null()) };
            return Err("vkCreateFence failed".to_string());
        }

        let mut view = VulkanView {
            surface: vk_surface,
            swapchain: 0,
            images: Vec::new(),
            format: VK_FORMAT_B8G8R8A8_UNORM,
            width: phys_w,
            height: phys_h,
            image_index: 0,
            has_image: false,
            command_pool,
            command_buffer,
            acquire_fence,
            render_finished,
            fence,
            image_desc: Box::new(FlutterVulkanImage {
                struct_size: std::mem::size_of::<FlutterVulkanImage>(),
                image: 0,
                format: VK_FORMAT_B8G8R8A8_UNORM,
            }),
        };

        Self::build_swapchain(
            &self.vk,
            self.physical_device,
            self.device,
            &mut view,
            phys_w,
            phys_h,
        )?;
        self.views.insert(view_id, view);

        crate::logging::debug(
            "Created Vulkan surface",
            Some("view"),
            Some(&format!(
                "view_id: {}, size: {}x{}, scale: {}",
                view_id, phys_w, phys_h, scale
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
        let (phys_w, phys_h) = physical_size(width, height, scale);
        let vk = &self.vk;
        let physical_device = self.physical_device;
        let device = self.device;
        let Some(view) = self.views.get_mut(&view_id) else {
            return Err(format!("Vulkan surface not found for view_id={}", view_id));
        };
        if view.width == phys_w && view.height == phys_h {
            return Ok(());
        }
        if view.swapchain != 0 {
            unsafe { (vk.device_wait_idle)(device) };
        }
        Self::build_swapchain(vk, physical_device, device, view, phys_w, phys_h)
    }

    fn destroy_surface(&mut self, view_id: i64) {
        if let Some(view) = self.views.remove(&view_id) {
            unsafe {
                (self.vk.device_wait_idle)(self.device);
                (self.vk.destroy_fence)(self.device, view.fence, std::ptr::null());
                (self.vk.destroy_fence)(self.device, view.acquire_fence, std::ptr::null());
                (self.vk.destroy_semaphore)(self.device, view.render_finished, std::ptr::null());
                (self.vk.destroy_command_pool)(self.device, view.command_pool, std::ptr::null());
                if view.swapchain != 0 {
                    (self.vk.destroy_swapchain)(self.device, view.swapchain, std::ptr::null());
                }
                (self.vk.destroy_surface)(self.instance, view.surface, std::ptr::null());
            }
        }
    }

    fn make_current(&self, _view_id: i64) -> bool {
        true
    }

    fn clear_current(&self, _view_id: i64) -> bool {
        true
    }

    fn present(&mut self, view_id: i64, _damage: &[DamageRect]) -> bool {
        let Some(view) = self.views.get_mut(&view_id) else {
            return true;
        };
        if !view.has_image || view.swapchain == 0 {
            return true;
        }

        let vk = &self.vk;
        let image = view.images[view.image_index as usize];

        let barrier = VkImageMemoryBarrier {
            s_type: VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            p_next: std::ptr::null(),
            src_access_mask: VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
            dst_access_mask: 0,
            old_layout: VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
            new_layout: VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
            src_queue_family_index: VK_QUEUE_FAMILY_IGNORED,
            dst_queue_family_index: VK_QUEUE_FAMILY_IGNORED,
            image,
            subresource_range: VkImageSubresourceRange {
                aspect_mask: VK_IMAGE_ASPECT_COLOR_BIT,
                base_mip_level: 0,
                level_count: 1,
                base_array_layer: 0,
                layer_count: 1,
            },
        };

        let begin_info = VkCommandBufferBeginInfo {
            s_type: VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            p_next: std::ptr::null(),
            flags: 0,
            p_inheritance_info: std::ptr::null(),
        };

        unsafe {
            if (vk.reset_command_buffer)(view.command_buffer, 0) != VK_SUCCESS {
                return false;
            }
            if (vk.begin_command_buffer)(view.command_buffer, &begin_info) != VK_SUCCESS {
                return false;
            }
            (vk.cmd_pipeline_barrier)(
                view.command_buffer,
                VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                0,
                0,
                std::ptr::null(),
                0,
                std::ptr::null(),
                1,
                &barrier,
            );
            if (vk.end_command_buffer)(view.command_buffer) != VK_SUCCESS {
                return false;
            }

            let submit = VkSubmitInfo {
                s_type: VK_STRUCTURE_TYPE_SUBMIT_INFO,
                p_next: std::ptr::null(),
                wait_semaphore_count: 0,
                p_wait_semaphores: std::ptr::null(),
                p_wait_dst_stage_mask: std::ptr::null(),
                command_buffer_count: 1,
                p_command_buffers: &view.command_buffer,
                signal_semaphore_count: 1,
                p_signal_semaphores: &view.render_finished,
            };
            if (vk.reset_fences)(self.device, 1, &view.fence) != VK_SUCCESS {
                return false;
            }
            if (vk.queue_submit)(self.queue, 1, &submit, view.fence) != VK_SUCCESS {
                return false;
            }

            let present_info = VkPresentInfoKHR {
                s_type: VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
                p_next: std::ptr::null(),
                wait_semaphore_count: 1,
                p_wait_semaphores: &view.render_finished,
                swapchain_count: 1,
                p_swapchains: &view.swapchain,
                p_image_indices: &view.image_index,
                p_results: std::ptr::null_mut(),
            };
            let res = (vk.queue_present)(self.queue, &present_info);
            if res == VK_ERROR_OUT_OF_DATE_KHR || res == VK_SUBOPTIMAL_KHR {
                let (w, h) = (view.width, view.height);
                let _ = (vk.device_wait_idle)(self.device);
                let _ = Self::build_swapchain(vk, self.physical_device, self.device, view, w, h);
            } else if res != VK_SUCCESS {
                crate::logging::error(
                    "vkQueuePresentKHR failed",
                    Some("vulkan"),
                    Some(&format!("view_id: {}, code: {}", view_id, res)),
                );
            }
        }

        view.has_image = false;
        true
    }

    fn commits_on_present(&self) -> bool {
        false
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
        let req_w = (config.size.width.max(1.0)) as u32;
        let req_h = (config.size.height.max(1.0)) as u32;

        let needs_resize = self
            .views
            .get(&view_id)
            .map(|view| view.width != req_w || view.height != req_h)
            .unwrap_or(false);
        if needs_resize {
            let _ = self.resize_surface(view_id, req_w, req_h, 1.0);
        }

        let Some(view) = self.views.get_mut(&view_id) else {
            let Some(dummy_image) = self.ensure_dummy_target(req_w, req_h) else {
                return false;
            };
            populate_vulkan_backing_store(backing_store_out, dummy_image);
            return true;
        };
        if view.swapchain == 0 || view.images.is_empty() {
            return false;
        }

        let vk = &self.vk;
        let physical_device = self.physical_device;
        let device = self.device;
        unsafe {
            if (vk.wait_for_fences)(device, 1, &view.fence, 1, VK_WAIT_TIMEOUT_NS) != VK_SUCCESS {
                return false;
            }
            let mut acquired = false;
            let mut index: u32 = 0;
            for attempt in 0..2 {
                if (vk.reset_fences)(device, 1, &view.acquire_fence) != VK_SUCCESS {
                    return false;
                }
                let res = (vk.acquire_next_image)(
                    device,
                    view.swapchain,
                    VK_WAIT_TIMEOUT_NS,
                    0,
                    view.acquire_fence,
                    &mut index,
                );
                if (res == VK_ERROR_OUT_OF_DATE_KHR || res == VK_SUBOPTIMAL_KHR) && attempt == 0 {
                    let (w, h) = (view.width, view.height);
                    let _ = (vk.device_wait_idle)(device);
                    if Self::build_swapchain(vk, physical_device, device, view, w, h).is_err() {
                        return false;
                    }
                    continue;
                }
                if res != VK_SUCCESS && res != VK_SUBOPTIMAL_KHR {
                    return false;
                }
                if (vk.wait_for_fences)(device, 1, &view.acquire_fence, 1, VK_WAIT_TIMEOUT_NS)
                    != VK_SUCCESS
                {
                    return false;
                }
                acquired = true;
                break;
            }
            if !acquired {
                return false;
            }
            view.image_index = index;
            view.has_image = true;
            view.image_desc.image = view.images[index as usize];
            view.image_desc.format = view.format;
        }

        populate_vulkan_backing_store(backing_store_out, &*view.image_desc);
        true
    }

    fn collect_backing_store(&mut self, _renderer: &FlutterBackingStore) -> bool {
        true
    }
}

impl Drop for VulkanBackend {
    fn drop(&mut self) {
        unsafe {
            (self.vk.device_wait_idle)(self.device);
        }
        let view_ids: Vec<i64> = self.views.keys().copied().collect();
        for view_id in view_ids {
            self.destroy_surface(view_id);
        }
        if let Some(dummy) = self.dummy_target.take() {
            unsafe {
                (self.vk.destroy_image)(self.device, dummy.image, std::ptr::null());
                (self.vk.free_memory)(self.device, dummy.memory, std::ptr::null());
            }
        }
        unsafe {
            (self.vk.destroy_device)(self.device, std::ptr::null());
            (self.vk.destroy_instance)(self.instance, std::ptr::null());
        }
    }
}
