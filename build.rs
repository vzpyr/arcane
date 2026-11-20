use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(serde::Deserialize)]
struct EngineConfigFile {
    url: String,
    sha256: String,
}

#[derive(serde::Deserialize)]
#[allow(dead_code)]
struct EngineConfig {
    engine_hash: String,
    files: std::collections::HashMap<String, EngineConfigFile>,
}

fn verify_checksum(path: &Path, expected_hex: &str) -> bool {
    let Ok(data) = fs::read(path) else {
        return false;
    };
    let hash = Sha256::digest(&data);
    let hex = hex::encode(hash);
    hex.eq_ignore_ascii_case(expected_hex)
}

fn extract_zip(zip_path: &Path, out_dir: &Path) {
    let file = fs::File::open(zip_path).expect("Failed to open zip file");
    let mut archive = zip::ZipArchive::new(file).expect("Failed to read zip archive");
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i).unwrap();
        let outpath = match entry.enclosed_name() {
            Some(path) => out_dir.join(path),
            None => continue,
        };
        if entry.is_dir() {
            fs::create_dir_all(&outpath).ok();
        } else {
            if let Some(p) = outpath.parent() {
                fs::create_dir_all(p).ok();
            }
            let mut outfile = fs::File::create(&outpath).unwrap();
            std::io::copy(&mut entry, &mut outfile).unwrap();
        }
    }
}

fn download_file(url: &str, dest: &Path) {
    println!("cargo:warning=Downloading {} to {}", url, dest.display());
    let response = ureq::get(url).call().expect("Failed to download file");
    let mut reader = response.into_reader();
    let mut file = fs::File::create(dest).expect("Failed to create destination file");
    std::io::copy(&mut reader, &mut file).expect("Failed to write downloaded content");
}

fn main() {
    let manifest_dir = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").unwrap());
    let config_path = manifest_dir.join("engine.json");
    let config_data = fs::read_to_string(&config_path).expect("Could not read engine.json");
    let config: EngineConfig = serde_json::from_str(&config_data).expect("Invalid engine.json");

    let out_dir = PathBuf::from(std::env::var("OUT_DIR").unwrap());
    let engine_dir = out_dir.join("engine");
    fs::create_dir_all(&engine_dir).unwrap();

    for (name, file_info) in &config.files {
        let zip_path = engine_dir.join(format!("{}.zip", name));
        if !zip_path.exists() || !verify_checksum(&zip_path, &file_info.sha256) {
            download_file(&file_info.url, &zip_path);
            if !verify_checksum(&zip_path, &file_info.sha256) {
                panic!("Checksum verification failed for {}", zip_path.display());
            }
            extract_zip(&zip_path, &engine_dir);
        }
    }

    let header_path = engine_dir.join("flutter_embedder.h");
    assert!(header_path.exists(), "flutter_embedder.h must exist");

    let bindings_path = out_dir.join("flutter_embedder_bindings.rs");

    let bindings = bindgen::Builder::default()
        .header(header_path.to_str().unwrap())
        .allowlist_function("FlutterEngine.*")
        .allowlist_type("Flutter.*")
        .allowlist_var("kFlutter.*")
        .allowlist_var("FLUTTER_.*")
        .derive_default(true)
        .parse_callbacks(Box::new(bindgen::CargoCallbacks::new()))
        .layout_tests(false)
        .generate()
        .expect("Unable to generate bindings for flutter_embedder.h");

    bindings
        .write_to_file(&bindings_path)
        .expect("Couldn't write bindings!");

    println!("cargo:rustc-link-search=native={}", engine_dir.display());
    println!("cargo:rustc-link-lib=dylib=flutter_engine");
    println!("cargo:rustc-link-arg=-Wl,-rpath,$ORIGIN");
    println!("cargo:rerun-if-changed=engine.json");
    println!("cargo:rerun-if-changed={}", header_path.display());

    if let Some(target_dir) = out_dir.ancestors().nth(3) {
        let src_engine = engine_dir.join("libflutter_engine.so");
        let src_icu = engine_dir.join("icudtl.dat");
        if src_engine.exists() {
            let _ = fs::copy(&src_engine, target_dir.join("libflutter_engine.so"));
            let deps_dir = target_dir.join("deps");
            if deps_dir.is_dir() {
                let _ = fs::copy(&src_engine, deps_dir.join("libflutter_engine.so"));
            }
        }
        if src_icu.exists() {
            let _ = fs::copy(&src_icu, target_dir.join("icudtl.dat"));
            let deps_dir = target_dir.join("deps");
            if deps_dir.is_dir() {
                let _ = fs::copy(&src_icu, deps_dir.join("icudtl.dat"));
            }
        }
        let _ = fs::write(target_dir.join("engine.version"), &config.engine_hash);
        let deps_dir = target_dir.join("deps");
        if deps_dir.is_dir() {
            let _ = fs::write(deps_dir.join("engine.version"), &config.engine_hash);
        }
    }
}
