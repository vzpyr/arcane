//! Fixed internal constants for shellhost.
//!
//! Governing rule: Fixed internal constants are NOT user-influenceable and are not listed in help.

/// Default entry point Dart file for Flutter projects and bundles.
pub const DART_ENTRY_POINT: &str = "lib/main.dart";

/// JIT Flutter engine flags.
/// Configures VM service on loopback with a random port, auth codes enabled, and Dart profiling.
pub const JIT_ENGINE_FLAGS: &[&str] = &[
    "--vm-service-host=127.0.0.1",
    "--vm-service-port=0",
    "--enable-dart-profiling",
];

/// Child command arguments for JIT `run` Flutter bundle compilation.
pub const FLUTTER_BUILD_BUNDLE_ARGS: &[&str] = &[
    "build",
    "bundle",
    "--target-platform=linux-x64",
    "--target",
    DART_ENTRY_POINT,
];

/// Child command arguments for AOT release bundle assembly.
pub const FLUTTER_ASSEMBLE_BASE_ARGS: &[&str] = &[
    "assemble",
    "-dTargetPlatform=linux-x64",
    "-dBuildMode=release",
    "-dTargetFile=lib/main.dart",
    "release_bundle_linux-x64_assets",
];
