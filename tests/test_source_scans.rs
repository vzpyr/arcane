//! Source-scan verification tests ensuring strict compliance with governing rules:
//! 1. Zero `env::var`, `env::var_os`, `option_env!`, `env!` outside `src/env.rs` and `build.rs`.
//! 2. Zero `/home/` string literals in `src/`.
//! 3. Zero `println!`, `eprintln!`, `dbg!` outside help/version output and test code.
//! 4. Zero mentions of removed commands/flags in production code.

use std::fs;
use std::path::{Path, PathBuf};

fn collect_rs_files(dir: &Path) -> Vec<PathBuf> {
    let mut files = Vec::new();
    if let Ok(entries) = fs::read_dir(dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() {
                files.extend(collect_rs_files(&path));
            } else if path.extension().and_then(|s| s.to_str()) == Some("rs") {
                files.push(path);
            }
        }
    }
    files
}

#[test]
fn test_zero_env_access_outside_env_module() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let src_dir = manifest_dir.join("src");
    let files = collect_rs_files(&src_dir);

    let env_rs = src_dir.join("env.rs");

    for file in files {
        if file == env_rs {
            continue;
        }

        let content = fs::read_to_string(&file).unwrap();
        for (line_num, line) in content.lines().enumerate() {
            let trimmed = line.trim();
            // Skip comments
            if trimmed.starts_with("//") || trimmed.starts_with("/*") || trimmed.starts_with('*') {
                continue;
            }

            assert!(
                !line.contains("env::var")
                    && !line.contains("env::var_os")
                    && !line.contains("option_env!")
                    && !line.contains("env!"),
                "Forbidden env macro/call found in {}:{} -> {}",
                file.display(),
                line_num + 1,
                line
            );
        }
    }
}

#[test]
fn test_zero_home_literals_in_src() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let src_dir = manifest_dir.join("src");
    let files = collect_rs_files(&src_dir);

    for file in files {
        let content = fs::read_to_string(&file).unwrap();
        for (line_num, line) in content.lines().enumerate() {
            assert!(
                !line.contains("/home/"),
                "Hard-coded /home/ literal found in {}:{} -> {}",
                file.display(),
                line_num + 1,
                line
            );
        }
    }
}

#[test]
fn test_zero_ad_hoc_prints_in_src() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let src_dir = manifest_dir.join("src");
    let files = collect_rs_files(&src_dir);

    for file in files {
        let content = fs::read_to_string(&file).unwrap();
        let mut in_tests = false;

        for (line_num, line) in content.lines().enumerate() {
            let trimmed = line.trim();
            if trimmed.starts_with("#[cfg(test)]") || trimmed.starts_with("mod tests") {
                in_tests = true;
            }

            if in_tests {
                continue;
            }
            if trimmed.starts_with("//") {
                continue;
            }

            // Allowed:
            // 1. `print!("{}", err.render())` or `print!("{}", help)` for CLI help / version
            // 2. `eprint!("{}", help)` for no-arg general help
            // 3. `eprintln!("Run 'shellhost ... --help' for usage")` for error hint lines
            if line.contains("dbg!") {
                panic!(
                    "Forbidden dbg! macro found in {}:{} -> {}",
                    file.display(),
                    line_num + 1,
                    line
                );
            }

            if line.contains("println!") && !line.contains("eprintln!") {
                panic!(
                    "Forbidden println! macro found in {}:{} -> {}",
                    file.display(),
                    line_num + 1,
                    line
                );
            }

            if line.contains("eprintln!") {
                assert!(
                    line.contains("Run 'shellhost") && line.contains("--help"),
                    "eprintln! outside sanctioned hint lines in {}:{} -> {}",
                    file.display(),
                    line_num + 1,
                    line
                );
            }
        }
    }
}

#[test]
fn test_zero_removed_flags_in_production_code() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let src_dir = manifest_dir.join("src");
    let files = collect_rs_files(&src_dir);

    let forbidden_terms = [
        "fetch-engine",
        "fetch",
        "--engine-dir",
        "--hot-reload",
        "--force",
        "RUST_LOG",
        "FLUTTER_ROOT",
        "SHELLHOST_TEST_EGL_FAIL",
        "--enable-checked-mode",
        "--verify-entry-points",
        "--disable-service-auth-codes",
    ];

    for file in files {
        let content = fs::read_to_string(&file).unwrap();
        let mut in_tests = false;

        for (line_num, line) in content.lines().enumerate() {
            let trimmed = line.trim();
            if trimmed.starts_with("#[cfg(test)]") || trimmed.starts_with("mod tests") {
                in_tests = true;
            }

            if in_tests || trimmed.starts_with("//") {
                continue;
            }

            for term in &forbidden_terms {
                // Ignore "fetch" as a substring of other words like "prefetch" or similar if any
                if *term == "fetch" {
                    // Match whole word or command
                    let has_fetch = line.split_whitespace().any(|w| w == "\"fetch\"" || w == "fetch");
                    if has_fetch {
                        panic!(
                            "Removed command 'fetch' found in {}:{} -> {}",
                            file.display(),
                            line_num + 1,
                            line
                        );
                    }
                } else if line.contains(term) {
                    panic!(
                        "Forbidden removed term '{}' found in {}:{} -> {}",
                        term,
                        file.display(),
                        line_num + 1,
                        line
                    );
                }
            }
        }
    }
}
