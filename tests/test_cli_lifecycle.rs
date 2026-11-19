//! Integration tests for shellhost CLI lifecycle, instance management, and build atomicity.

use std::fs;
use std::path::PathBuf;
use std::process::Command;

fn get_shellhost_bin() -> PathBuf {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let debug_bin = manifest_dir.join("target/debug/shellhost");
    if debug_bin.exists() {
        debug_bin
    } else {
        // Build the binary if not present
        let status = Command::new("cargo")
            .args(["build", "--bin", "shellhost"])
            .status()
            .expect("cargo build failed");
        assert!(status.success());
        debug_bin
    }
}

#[test]
fn test_reload_and_stop_no_instance_exit_1() {
    let bin = get_shellhost_bin();

    // 1. Reload with no running instance
    let output = Command::new(&bin)
        .arg("reload")
        .env("WAYLAND_DISPLAY", "nonexistent-display-reload")
        .output()
        .expect("failed to execute shellhost reload");

    assert_eq!(output.status.code(), Some(1));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("No running instance found for Wayland display 'nonexistent-display-reload'"));

    // 2. Stop with no running instance
    let output = Command::new(&bin)
        .arg("stop")
        .env("WAYLAND_DISPLAY", "nonexistent-display-stop")
        .output()
        .expect("failed to execute shellhost stop");

    assert_eq!(output.status.code(), Some(1));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("No running instance found for Wayland display 'nonexistent-display-stop'"));
}

#[test]
fn test_second_run_on_same_display_fails_with_exit_1() {
    let bin = get_shellhost_bin();
    let display = "test-display-lock-conflict";

    // Simulate first instance holding the lock
    let xdg_dir = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let shellhost_dir = PathBuf::from(xdg_dir).join("shellhost");
    fs::create_dir_all(&shellhost_dir).unwrap();
    let lock_file_path = shellhost_dir.join(format!("{}.lock", display));

    use std::os::unix::fs::OpenOptionsExt;
    use std::os::unix::io::AsRawFd;
    let lock_file = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .open(&lock_file_path)
        .unwrap();

    let ret = unsafe { libc::flock(lock_file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    assert_eq!(ret, 0, "parent must acquire exclusive lock");

    // Attempt second run on same display
    let output = Command::new(&bin)
        .args(["run", "examples/spike"])
        .env("WAYLAND_DISPLAY", display)
        .output()
        .expect("failed to execute shellhost run");

    assert_eq!(output.status.code(), Some(1));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("Another shellhost instance is already running on Wayland display 'test-display-lock-conflict'"));

    // Cleanup
    drop(lock_file);
    fs::remove_file(lock_file_path).ok();
}

#[test]
fn test_failed_build_leaves_existing_bundle_untouched() {
    let bin = get_shellhost_bin();
    let temp = std::env::temp_dir().join("test_shellhost_failed_build_preserve");
    fs::create_dir_all(&temp).unwrap();

    let bundle_dir = temp.join("existing_bundle");
    fs::create_dir_all(&bundle_dir).unwrap();

    // Create existing bundle with marker file and manifest
    fs::write(bundle_dir.join("marker.txt"), "original_data").unwrap();
    let manifest_content = format!(
        r#"{{"format": 1, "engine": "{}"}}"#,
        env!("SHELLHOST_PINNED_ENGINE_REVISION")
    );
    fs::write(bundle_dir.join("manifest.json"), &manifest_content).unwrap();

    // Run build with an invalid project directory (missing pubspec.yaml)
    let invalid_proj = temp.join("invalid_proj");
    fs::create_dir_all(&invalid_proj).unwrap();

    let output = Command::new(&bin)
        .args(["build", invalid_proj.to_str().unwrap(), bundle_dir.to_str().unwrap()])
        .output()
        .expect("failed to execute shellhost build");

    assert_eq!(output.status.code(), Some(1));

    // Verify existing bundle is completely untouched
    assert!(bundle_dir.exists());
    assert_eq!(
        fs::read_to_string(bundle_dir.join("marker.txt")).unwrap(),
        "original_data"
    );
    assert_eq!(
        fs::read_to_string(bundle_dir.join("manifest.json")).unwrap(),
        manifest_content
    );

    fs::remove_dir_all(&temp).ok();
}

#[test]
fn test_build_output_inside_project_succeeds() {
    let bin = get_shellhost_bin();
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let spike_dir = manifest_dir.join("examples/spike");
    let dist_dir = spike_dir.join("dist_test_integration");

    let _ = fs::remove_dir_all(&dist_dir);

    let output = Command::new(&bin)
        .args(["build", spike_dir.to_str().unwrap(), dist_dir.to_str().unwrap()])
        .output()
        .expect("failed to execute shellhost build");

    assert_eq!(output.status.code(), Some(0));
    assert!(dist_dir.join("manifest.json").exists());
    assert!(dist_dir.join("app.so").exists());
    assert!(dist_dir.join("flutter_assets").exists());
    assert!(dist_dir.join("icudtl.dat").exists());

    let _ = fs::remove_dir_all(&dist_dir);
}

#[test]
fn test_run_aot_bundle_fails_cleanly_without_partial_startup() {
    let bin = get_shellhost_bin();
    let temp = std::env::temp_dir().join("test_shellhost_cli_aot_bundle");
    fs::create_dir_all(&temp).unwrap();

    let manifest = r#"{
  "format": 1,
  "engine_revision": "89c39edfdfae2949f6806e4a315c0c08522238b7",
  "build_time": "2026-11-19T14:00:00Z",
  "files": {}
}"#;
    fs::write(temp.join("manifest.json"), manifest).unwrap();
    fs::write(temp.join("app.so"), "dummy elf").unwrap();
    fs::create_dir_all(temp.join("flutter_assets")).unwrap();

    let output = Command::new(&bin)
        .args(["run", temp.to_str().unwrap()])
        .output()
        .expect("failed to execute shellhost run");

    assert_eq!(output.status.code(), Some(1));
    let stderr = String::from_utf8_lossy(&output.stderr);
    let stdout = String::from_utf8_lossy(&output.stdout);

    assert!(stdout.is_empty(), "stdout must be empty, got: {}", stdout);
    assert!(stderr.contains("AOT mode is not supported by the installed Flutter engine"));
    assert!(stderr.contains("expected release engine at"));
    assert!(!stderr.contains("kInvalidArguments"), "must not trigger raw kInvalidArguments");
    assert!(!stderr.contains("Instance ready"), "must not perform partial startup");

    fs::remove_dir_all(&temp).ok();
}
