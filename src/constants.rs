pub const DART_ENTRY_POINT: &str = "lib/main.dart";

pub const ENGINE_MEMORY_FLAGS: &[&str] = &["--resource-cache-max-bytes-threshold=33554432"];

pub const JIT_ENGINE_FLAGS: &[&str] = &[
    "--vm-service-host=127.0.0.1",
    "--vm-service-port=0",
    "--enable-dart-profiling",
];

pub const FLUTTER_BUILD_BUNDLE_ARGS: &[&str] = &[
    "build",
    "bundle",
    "--target-platform=linux-x64",
    "--target",
    DART_ENTRY_POINT,
];

pub const FLUTTER_ASSEMBLE_DEBUG_ARGS: &[&str] = &[
    "assemble",
    "-dTargetPlatform=linux-x64",
    "-dBuildMode=debug",
    "-dTargetFile=lib/main.dart",
    "debug_bundle_linux-x64_assets",
];

pub const FLUTTER_ASSEMBLE_RELEASE_ARGS: &[&str] = &[
    "assemble",
    "-dTargetPlatform=linux-x64",
    "-dBuildMode=release",
    "-dTargetFile=lib/main.dart",
    "-dTreeShakeIcons=true",
    "release_bundle_linux-x64_assets",
];

pub const FLUTTER_ASSEMBLE_BASE_ARGS: &[&str] = FLUTTER_ASSEMBLE_RELEASE_ARGS;
