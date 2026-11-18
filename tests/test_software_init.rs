use std::ffi::{c_void, CString};

#[allow(non_upper_case_globals)]
#[allow(non_camel_case_types)]
#[allow(non_snake_case)]
#[allow(dead_code)]
mod flutter_sys {
    include!(concat!(env!("CARGO_MANIFEST_DIR"), "/.engine/bindings.rs"));
}

use flutter_sys::*;

unsafe extern "C" fn sw_present(
    _user_data: *mut c_void,
    _allocation: *const c_void,
    _row_bytes: usize,
    _height: usize,
) -> bool {
    true
}

unsafe extern "C" fn sw_create_backing_store(
    config: *const FlutterBackingStoreConfig,
    backing_store_out: *mut FlutterBackingStore,
    _user_data: *mut c_void,
) -> bool {
    let conf = &*config;
    let b = &mut *backing_store_out;
    println!("sw_create_backing_store called: size={}x{} view_id={}", conf.size.width, conf.size.height, conf.view_id);
    
    // Allocate dummy buffer
    let w = (conf.size.width as usize).max(1);
    let h = (conf.size.height as usize).max(1);
    let buf = vec![0u8; w * h * 4].into_boxed_slice();
    let ptr = Box::into_raw(buf) as *mut c_void;

    b.struct_size = std::mem::size_of::<FlutterBackingStore>();
    b.type_ = FlutterBackingStoreType_kFlutterBackingStoreTypeSoftware;
    b.user_data = ptr;
    b.did_update = true;
    b.__bindgen_anon_1.software = FlutterSoftwareBackingStore {
        allocation: ptr,
        row_bytes: w * 4,
        height: h,
        user_data: ptr,
        destruction_callback: Some(sw_destroy_backing_store),
    };

    true
}

unsafe extern "C" fn sw_destroy_backing_store(user_data: *mut c_void) {
    if !user_data.is_null() {
        // Drop boxed slice
        // In real code we track length
    }
}

unsafe extern "C" fn sw_collect_backing_store(
    _renderer: *const FlutterBackingStore,
    _user_data: *mut c_void,
) -> bool {
    true
}

unsafe extern "C" fn sw_present_view(
    present_info: *const FlutterPresentViewInfo,
) -> bool {
    let info = &*present_info;
    println!("sw_present_view called for view_id={} layers_count={}", info.view_id, info.layers_count);
    true
}

#[test]
fn test_software_engine_init() {
    let assets_path = CString::new("examples/spike/build/flutter_assets").unwrap();
    let icu_path = CString::new(".engine/icudtl.dat").unwrap();

    let renderer_config = FlutterRendererConfig {
        type_: FlutterRendererType_kSoftware,
        __bindgen_anon_1: FlutterRendererConfig__bindgen_ty_1 {
            software: FlutterSoftwareRendererConfig {
                struct_size: std::mem::size_of::<FlutterSoftwareRendererConfig>(),
                surface_present_callback: Some(sw_present),
            },
        },
    };

    let compositor = FlutterCompositor {
        struct_size: std::mem::size_of::<FlutterCompositor>(),
        user_data: std::ptr::null_mut(),
        create_backing_store_callback: Some(sw_create_backing_store),
        collect_backing_store_callback: Some(sw_collect_backing_store),
        present_layers_callback: None,
        avoid_backing_store_cache: false,
        present_view_callback: Some(sw_present_view),
    };

    let project_args = FlutterProjectArgs {
        struct_size: std::mem::size_of::<FlutterProjectArgs>(),
        assets_path: assets_path.as_ptr(),
        icu_data_path: icu_path.as_ptr(),
        command_line_argc: 0,
        command_line_argv: std::ptr::null(),
        platform_message_callback: None,
        vsync_callback: None,
        custom_task_runners: std::ptr::null(),
        shutdown_dart_vm_when_done: true,
        compositor: &compositor,
        dart_old_gen_heap_size: -1,
        ..Default::default()
    };

    let mut engine: FlutterEngine = std::ptr::null_mut();
    let result = unsafe {
        FlutterEngineInitialize(
            FLUTTER_ENGINE_VERSION as usize,
            &renderer_config,
            &project_args,
            std::ptr::null_mut(),
            &mut engine,
        )
    };

    println!("FlutterEngineInitialize result: {}", result);
    assert_eq!(result, FlutterEngineResult_kSuccess);

    let run_res = unsafe { FlutterEngineRunInitialized(engine) };
    println!("FlutterEngineRunInitialized result: {}", run_res);
    assert_eq!(run_res, FlutterEngineResult_kSuccess);

    let deinit_res = unsafe { FlutterEngineDeinitialize(engine) };
    println!("FlutterEngineDeinitialize result: {}", deinit_res);
    assert_eq!(deinit_res, FlutterEngineResult_kSuccess);
}
