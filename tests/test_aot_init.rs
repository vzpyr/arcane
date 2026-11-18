use std::ffi::CString;

#[allow(non_upper_case_globals)]
#[allow(non_camel_case_types)]
#[allow(non_snake_case)]
#[allow(dead_code)]
mod flutter_sys {
    include!(concat!(env!("CARGO_MANIFEST_DIR"), "/.engine/bindings.rs"));
}

use flutter_sys::*;

#[test]
fn test_aot_mode_validation() {
    let temp_file = std::env::temp_dir().join("test_dummy_aot.so");
    std::fs::write(&temp_file, b"ELF dummy").unwrap();
    let c_elf_path = CString::new(temp_file.to_str().unwrap()).unwrap();

    let aot_source = FlutterEngineAOTDataSource {
        type_: FlutterEngineAOTDataSourceType_kFlutterEngineAOTDataSourceTypeElfPath,
        __bindgen_anon_1: FlutterEngineAOTDataSource__bindgen_ty_1 {
            elf_path: c_elf_path.as_ptr(),
        },
    };

    let mut aot_data: FlutterEngineAOTData = std::ptr::null_mut();
    let aot_res = unsafe { FlutterEngineCreateAOTData(&aot_source, &mut aot_data) };
    std::fs::remove_file(temp_file).ok();

    println!("FlutterEngineCreateAOTData result: {}", aot_res);
    // With JIT engine binaries, FlutterEngineCreateAOTData correctly validates runtime mode
    // and returns kInvalidArguments ("AOT data can only be created in AOT mode").
    // With AOT engine binaries, it returns kSuccess.
    assert!(
        aot_res == FlutterEngineResult_kSuccess
            || aot_res == FlutterEngineResult_kInvalidArguments
    );
    if aot_res == FlutterEngineResult_kSuccess && !aot_data.is_null() {
        unsafe {
            FlutterEngineCollectAOTData(aot_data);
        }
    }
}
