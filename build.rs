use std::fs;
use std::path::{Path, PathBuf};

const DEFAULT_ENGINE_REVISION: &str = "89c39edfdfae2949f6806e4a315c0c08522238b7";

fn resolve_engine_revision() -> (String, Option<PathBuf>) {
    if let Ok(rev) = std::env::var("FLUTTER_ENGINE_REVISION") {
        let rev = rev.trim().to_string();
        if !rev.is_empty() {
            return (rev, None);
        }
    }
    if let Ok(path_var) = std::env::var("PATH") {
        for entry in path_var.split(':') {
            if entry.is_empty() {
                continue;
            }
            let candidate = Path::new(entry).join("flutter");
            if candidate.is_file()
                && let Ok(canonical) = fs::canonicalize(&candidate)
                && let Some(bin_dir) = canonical.parent()
                && let Some(sdk_root) = bin_dir.parent()
            {
                let version_file = sdk_root.join("bin/internal/engine.version");
                if version_file.is_file()
                    && let Ok(content) = fs::read_to_string(&version_file)
                {
                    let rev = content.trim().to_string();
                    if !rev.is_empty() {
                        return (rev, Some(version_file));
                    }
                }
            }
        }
    }
    (DEFAULT_ENGINE_REVISION.to_string(), None)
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
    let (engine_revision, version_file) = resolve_engine_revision();

    println!("cargo:rerun-if-env-changed=FLUTTER_ENGINE_REVISION");
    println!("cargo:rerun-if-env-changed=PATH");
    if let Some(ref vf) = version_file {
        println!("cargo:rerun-if-changed={}", vf.display());
    }
    println!(
        "cargo:rustc-env=ARCANE_BUILD_ENGINE_REVISION={}",
        engine_revision
    );

    let out_dir = PathBuf::from(std::env::var("OUT_DIR").unwrap());
    let engine_dir = out_dir.join("engine");
    fs::create_dir_all(&engine_dir).unwrap();

    let version_marker = engine_dir.join("engine.version");
    let is_cached = version_marker.exists()
        && fs::read_to_string(&version_marker)
            .map(|v| v.trim() == engine_revision)
            .unwrap_or(false)
        && engine_dir.join("libflutter_engine.so").exists()
        && engine_dir.join("flutter_embedder.h").exists()
        && engine_dir.join("icudtl.dat").exists();

    if !is_cached {
        let embedder_url = format!(
            "https://storage.googleapis.com/flutter_infra_release/flutter/{}/linux-x64/linux-x64-embedder.zip",
            engine_revision
        );
        let embedder_zip = engine_dir.join("embedder.zip");
        download_file(&embedder_url, &embedder_zip);
        extract_zip(&embedder_zip, &engine_dir);
        let _ = fs::remove_file(&embedder_zip);

        let artifacts_url = format!(
            "https://storage.googleapis.com/flutter_infra_release/flutter/{}/linux-x64/artifacts.zip",
            engine_revision
        );
        let artifacts_zip = engine_dir.join("artifacts.zip");
        download_file(&artifacts_url, &artifacts_zip);
        extract_zip(&artifacts_zip, &engine_dir);
        let _ = fs::remove_file(&artifacts_zip);

        fs::write(&version_marker, &engine_revision)
            .expect("Failed to write engine.version marker");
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
        let _ = fs::write(target_dir.join("engine.version"), &engine_revision);
        let deps_dir = target_dir.join("deps");
        if deps_dir.is_dir() {
            let _ = fs::write(deps_dir.join("engine.version"), &engine_revision);
        }
    }
}
