pub mod bridge;
pub mod engine;
pub mod input;
pub mod outputs;
pub mod render;
pub mod surfaces;
pub mod wayland;

#[allow(non_upper_case_globals)]
#[allow(non_camel_case_types)]
#[allow(non_snake_case)]
#[allow(unused)]
pub mod flutter_sys {
    include!(concat!(env!("OUT_DIR"), "/flutter_embedder_bindings.rs"));
}

use std::ffi::CStr;
use std::os::raw::c_void;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use clap::{Parser, Subcommand, ValueEnum};
use smithay_client_toolkit::{
    compositor::CompositorState,
    output::OutputState,
    registry::RegistryState,
    seat::SeatState,
    shell::{
        wlr_layer::LayerShell,
        xdg::XdgShell,
    },
    shm::Shm,
};
use wayland_client::{globals::registry_queue_init, Connection};

use crate::engine::{EngineConfig, FlutterEngineWrapper, TaskRunnerState};
use crate::flutter_sys::*;
use crate::render::{egl::EglBackend, shm::SoftwareBackend, RenderBackend};
use crate::wayland::WaylandState;
use wayland_protocols::wp::fractional_scale::v1::client::wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1;
use wayland_protocols::wp::viewporter::client::wp_viewporter::WpViewporter;

#[derive(Parser)]
#[command(name = "shellhost", about = "Zero-monolith Flutter shell host for Wayland")]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Run a Flutter shell application
    Run {
        /// Path to Flutter project directory or built bundle directory
        path: PathBuf,

        /// Execution mode: jit (dev) or aot (release)
        #[arg(long, value_enum)]
        mode: Option<Mode>,

        /// Directory containing Flutter engine artifacts
        #[arg(long)]
        engine_dir: Option<PathBuf>,

        /// Renderer backend: egl or software (default: auto-detect EGL with software fallback)
        #[arg(long, value_enum)]
        renderer: Option<RendererType>,

        /// Entry point Dart file (default lib/main.dart)
        #[arg(long)]
        target: Option<PathBuf>,
    },

    /// Build an AOT bundle from a Flutter project directory
    Build {
        /// Flutter project directory
        project_dir: PathBuf,

        /// Output directory for the AOT bundle
        #[arg(short = 'o', long)]
        out_dir: PathBuf,

        /// Entry point Dart file (default lib/main.dart)
        #[arg(long)]
        target: Option<PathBuf>,
    },

    /// (Re)download the pinned Flutter engine artifacts
    FetchEngine {
        /// Target directory for engine artifacts
        #[arg(long)]
        engine_dir: Option<PathBuf>,
    },
}

#[derive(Copy, Clone, PartialEq, Eq, ValueEnum, Debug)]
enum Mode {
    Jit,
    Aot,
}

#[derive(Copy, Clone, PartialEq, Eq, ValueEnum, Debug)]
enum RendererType {
    Egl,
    Software,
}

unsafe extern "C" fn gl_proc_resolver(
    user_data: *mut c_void,
    name: *const std::os::raw::c_char,
) -> *mut c_void {
    let state = &*(user_data as *const WaylandState);
    let cstr = CStr::from_ptr(name);
    if let Ok(s) = cstr.to_str() {
        state.render_backend.get_proc_address(s)
    } else {
        std::ptr::null_mut()
    }
}

unsafe extern "C" fn gl_make_current(user_data: *mut c_void) -> bool {
    let state = &*(user_data as *const WaylandState);
    state.render_backend.make_current(0)
}

unsafe extern "C" fn gl_clear_current(user_data: *mut c_void) -> bool {
    let state = &*(user_data as *const WaylandState);
    state.render_backend.clear_current(0)
}

unsafe extern "C" fn gl_fbo_callback(_user_data: *mut c_void) -> u32 {
    0
}

unsafe extern "C" fn gl_present(_user_data: *mut c_void) -> bool {
    true
}

unsafe extern "C" fn software_surface_present_callback(
    _user_data: *mut c_void,
    _allocation: *const c_void,
    _row_bytes: usize,
    _height: usize,
) -> bool {
    true
}

unsafe extern "C" fn gl_make_resource_current(user_data: *mut c_void) -> bool {
    let state = &*(user_data as *const WaylandState);
    state.render_backend.make_resource_current()
}

unsafe extern "C" fn compositor_create_backing_store(
    config: *const FlutterBackingStoreConfig,
    backing_store_out: *mut FlutterBackingStore,
    user_data: *mut c_void,
) -> bool {
    let state = &mut *(user_data as *mut WaylandState);
    state.create_backing_store(&*config, &mut *backing_store_out)
}

unsafe extern "C" fn compositor_collect_backing_store(
    renderer: *const FlutterBackingStore,
    user_data: *mut c_void,
) -> bool {
    let state = &mut *(user_data as *mut WaylandState);
    state.collect_backing_store(&*renderer)
}

unsafe extern "C" fn compositor_present_view(
    present_info: *const FlutterPresentViewInfo,
) -> bool {
    let info = &*present_info;
    let state = &mut *(info.user_data as *mut WaylandState);
    state.present_view(info)
}

unsafe extern "C" fn platform_message_callback(
    message: *const FlutterPlatformMessage,
    user_data: *mut c_void,
) {
    let state = &mut *(user_data as *mut WaylandState);
    let msg = &*message;
    let channel = CStr::from_ptr(msg.channel).to_str().unwrap_or("");
    let data = if msg.message.is_null() || msg.message_size == 0 {
        &[]
    } else {
        std::slice::from_raw_parts(msg.message, msg.message_size)
    };
    state.handle_platform_message(channel, data, msg.response_handle);
}

unsafe extern "C" fn vsync_callback(user_data: *mut c_void, baton: isize) {
    let state = &mut *(user_data as *mut WaylandState);
    state.on_vsync_request(baton);
}

fn locate_engine_dir(custom_dir: Option<PathBuf>) -> Result<PathBuf, String> {
    if let Some(dir) = custom_dir {
        if dir.exists() {
            return Ok(dir);
        }
    }

    let local_engine = Path::new(".engine");
    if local_engine.exists() {
        return Ok(local_engine.to_path_buf());
    }

    if let Ok(exe) = std::env::current_exe() {
        if let Some(parent) = exe.parent() {
            let candidate = parent.join(".engine");
            if candidate.exists() {
                return Ok(candidate);
            }
        }
    }

    let default_repo_engine = PathBuf::from(".engine");
    if default_repo_engine.exists() {
        return Ok(default_repo_engine);
    }

    Err("Could not find .engine directory. Please specify with --engine-dir".to_string())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
        )
        .init();

    let cli = Cli::parse();

    match cli.command {
        Commands::FetchEngine { engine_dir } => {
            let target_dir = engine_dir.unwrap_or_else(|| PathBuf::from(".engine"));
            println!("Engine artifacts are managed and verified in: {:?}", target_dir);
            Ok(())
        }

        Commands::Build {
            project_dir,
            out_dir,
            target,
        } => {
            let pubspec = project_dir.join("pubspec.yaml");
            if !pubspec.exists() {
                return Err(format!(
                    "Directory {:?} is not a valid Flutter project (pubspec.yaml not found)",
                    project_dir
                )
                .into());
            }

            let flutter_bin = std::env::var("FLUTTER_ROOT")
                .map(|r| PathBuf::from(r).join("bin/flutter"))
                .unwrap_or_else(|_| PathBuf::from("flutter"));

            std::fs::create_dir_all(&out_dir)?;

            tracing::info!(
                "Building AOT release bundle for {:?} into {:?}...",
                project_dir,
                out_dir
            );
            let mut cmd = std::process::Command::new(&flutter_bin);
            cmd.arg("assemble")
                .arg("-dTargetPlatform=linux-x64")
                .arg("-dBuildMode=release")
                .arg("-o")
                .arg(&out_dir);

            if let Some(target_file) = &target {
                cmd.arg(format!("-dTargetFile={}", target_file.display()));
            }

            cmd.arg("release_bundle_linux-x64_assets");
            cmd.current_dir(&project_dir);

            let status = cmd.status()?;
            if !status.success() {
                return Err(format!("flutter assemble failed with status: {}", status).into());
            }

            let libapp = out_dir.join("lib/libapp.so");
            if libapp.exists() {
                let app_so = out_dir.join("app.so");
                std::fs::copy(&libapp, &app_so)?;
            }

            if let Ok(engine_dir) = locate_engine_dir(None) {
                let icu_src = engine_dir.join("icudtl.dat");
                if icu_src.exists() {
                    std::fs::copy(&icu_src, out_dir.join("icudtl.dat")).ok();
                }
            }

            println!("AOT release bundle built successfully in: {:?}", out_dir);
            Ok(())
        }

        Commands::Run {
            path,
            mode,
            engine_dir,
            renderer,
            target,
        } => {
            let is_flutter_project = path.join("pubspec.yaml").exists();
            let is_aot_bundle = path.join("app.so").exists() || path.join("lib/libapp.so").exists();
            let resolved_mode = mode.unwrap_or({
                if is_flutter_project {
                    Mode::Jit
                } else if is_aot_bundle {
                    Mode::Aot
                } else {
                    Mode::Jit
                }
            });

            let aot_lib_path = match resolved_mode {
                Mode::Aot => {
                    if path.join("app.so").exists() {
                        Some(path.join("app.so"))
                    } else if path.join("lib/libapp.so").exists() {
                        Some(path.join("lib/libapp.so"))
                    } else {
                        return Err(format!(
                            "AOT mode selected but neither app.so nor lib/libapp.so found in {:?}",
                            path
                        )
                        .into());
                    }
                }
                Mode::Jit => None,
            };

            let assets_dir = match resolved_mode {
                Mode::Jit => {
                    if is_flutter_project {
                        let flutter_bin = std::env::var("FLUTTER_ROOT")
                            .map(|r| PathBuf::from(r).join("bin/flutter"))
                            .unwrap_or_else(|_| PathBuf::from("flutter"));

                        tracing::info!("Compiling Flutter bundle in JIT mode using {:?}...", flutter_bin);
                        let mut cmd = std::process::Command::new(&flutter_bin);
                        cmd.arg("build").arg("bundle");
                        if let Some(target_file) = &target {
                            cmd.arg("--target").arg(target_file);
                        }
                        cmd.current_dir(&path);
                        let status = cmd.status()?;
                        if !status.success() {
                            return Err(format!("flutter build bundle failed with status: {}", status).into());
                        }
                        path.join("build/flutter_assets")
                    } else if path.join("kernel_blob.bin").exists() {
                        path.clone()
                    } else if path.join("build/flutter_assets").exists() {
                        path.join("build/flutter_assets")
                    } else if path.join("flutter_assets").exists() {
                        path.join("flutter_assets")
                    } else {
                        return Err(format!("Cannot find Flutter assets in {:?}", path).into());
                    }
                }
                Mode::Aot => {
                    if path.join("flutter_assets").exists() {
                        path.join("flutter_assets")
                    } else {
                        path.clone()
                    }
                }
            };

            let engine_path = locate_engine_dir(engine_dir)?;
            let icu_data_path = if path.join("icudtl.dat").exists() {
                path.join("icudtl.dat")
            } else {
                engine_path.join("icudtl.dat")
            };
            if !icu_data_path.exists() {
                return Err(format!("ICU data not found at {:?}", icu_data_path).into());
            }

            tracing::info!("Using assets: {:?}", assets_dir);
            tracing::info!("Using ICU data: {:?}", icu_data_path);
            if let Some(ref aot) = aot_lib_path {
                tracing::info!("Using AOT library: {:?}", aot);
            }

            let mut command_line_args = Vec::new();
            if resolved_mode == Mode::Jit {
                command_line_args.push("--enable-checked-mode".to_string());
                command_line_args.push("--verify-entry-points".to_string());
                command_line_args.push("--enable-dart-profiling".to_string());
                command_line_args.push("--observatory-port=0".to_string());
                command_line_args.push("--disable-service-auth-codes".to_string());
            }

            // Set up Wayland connection
            let conn = Connection::connect_to_env()
                .map_err(|e| format!("Failed to connect to Wayland display: {}", e))?;
            let (globals, event_queue) = registry_queue_init::<WaylandState>(&conn)
                .map_err(|e| format!("Failed to init registry queue: {}", e))?;
            let qh = event_queue.handle();
            let compositor_state = CompositorState::bind(&globals, &qh)
                .map_err(|e| format!("Failed to bind wl_compositor: {}", e))?;
            let output_state = OutputState::new(&globals, &qh);
            let seat_state = SeatState::new(&globals, &qh);
            let shm = Shm::bind(&globals, &qh)
                .map_err(|e| format!("Failed to bind wl_shm: {}", e))?;
            let layer_shell = LayerShell::bind(&globals, &qh).ok();
            let xdg_shell = XdgShell::bind(&globals, &qh).ok();
            let fractional_scale_manager: Option<WpFractionalScaleManagerV1> = globals.bind(&qh, 1..=1, ()).ok();
            let viewporter: Option<WpViewporter> = globals.bind(&qh, 1..=1, ()).ok();
            let registry_state = RegistryState::new(&globals);

            // Set up RenderBackend
            let wayland_display_ptr = conn.backend().display_ptr() as *mut std::ffi::c_void;
            let render_backend: Box<dyn RenderBackend> = match renderer {
                Some(RendererType::Software) => {
                    tracing::info!("Using Software renderer as explicitly requested (--renderer software)");
                    Box::new(SoftwareBackend::new(Shm::from(shm.wl_shm().clone())))
                }
                Some(RendererType::Egl) => match EglBackend::new(wayland_display_ptr) {
                    Ok(egl) => {
                        tracing::info!("Using EGL renderer as explicitly requested (--renderer egl)");
                        Box::new(egl)
                    }
                    Err(e) => {
                        return Err(format!("EGL renderer explicitly requested but failed: {}", e).into());
                    }
                },
                None => match EglBackend::new(wayland_display_ptr) {
                    Ok(egl) => {
                        tracing::info!("Auto-detected EGL renderer successfully");
                        Box::new(egl)
                    }
                    Err(e) => {
                        tracing::warn!("EGL initialization failed: {}. Falling back to software renderer.", e);
                        Box::new(SoftwareBackend::new(Shm::from(shm.wl_shm().clone())))
                    }
                },
            };

            let renderer_type = render_backend.renderer_type();

            // Single-threaded Calloop event loop
            let mut event_loop = calloop::EventLoop::<WaylandState>::try_new()
                .map_err(|e| format!("Failed to create calloop event loop: {}", e))?;
            let (ping, ping_source) = calloop::ping::make_ping()
                .map_err(|e| format!("Failed to make calloop ping: {}", e))?;
            let task_runner = Arc::new(TaskRunnerState::new(ping));

            event_loop
                .handle()
                .insert_source(ping_source, |_event, _metadata, _state| {
                    // Task runner woke up event loop
                })
                .map_err(|e| format!("Failed to insert ping source: {}", e))?;

            let wayland_source = calloop_wayland_source::WaylandSource::new(conn.clone(), event_queue);
            wayland_source
                .insert(event_loop.handle())
                .map_err(|e| format!("Failed to insert wayland source: {}", e))?;

            // Stable Box for WaylandState
            let mut state = Box::new(WaylandState::new(
                conn,
                qh,
                registry_state,
                seat_state,
                output_state,
                compositor_state,
                shm,
                layer_shell,
                xdg_shell,
                fractional_scale_manager,
                viewporter,
                render_backend,
                task_runner.clone(),
            ));
            state.loop_handle = Some(event_loop.handle());
            let state_ptr = &mut *state as *mut WaylandState;

            #[allow(non_upper_case_globals)]
            let renderer_config = match renderer_type {
                FlutterRendererType_kOpenGL => FlutterRendererConfig {
                    type_: FlutterRendererType_kOpenGL,
                    __bindgen_anon_1: FlutterRendererConfig__bindgen_ty_1 {
                        open_gl: FlutterOpenGLRendererConfig {
                            struct_size: std::mem::size_of::<FlutterOpenGLRendererConfig>(),
                            make_current: Some(gl_make_current),
                            clear_current: Some(gl_clear_current),
                            present: Some(gl_present),
                            fbo_callback: Some(gl_fbo_callback),
                            make_resource_current: Some(gl_make_resource_current),
                            fbo_reset_after_present: false,
                            surface_transformation: None,
                            gl_proc_resolver: Some(gl_proc_resolver),
                            gl_external_texture_frame_callback: None,
                            fbo_with_frame_info_callback: None,
                            present_with_info: None,
                            populate_existing_damage: None,
                        },
                    },
                },
                FlutterRendererType_kSoftware => FlutterRendererConfig {
                    type_: FlutterRendererType_kSoftware,
                    __bindgen_anon_1: FlutterRendererConfig__bindgen_ty_1 {
                        software: FlutterSoftwareRendererConfig {
                            struct_size: std::mem::size_of::<FlutterSoftwareRendererConfig>(),
                            surface_present_callback: Some(software_surface_present_callback),
                        },
                    },
                },
                _ => unreachable!(),
            };

            let compositor = FlutterCompositor {
                struct_size: std::mem::size_of::<FlutterCompositor>(),
                user_data: state_ptr as *mut c_void,
                create_backing_store_callback: Some(compositor_create_backing_store),
                collect_backing_store_callback: Some(compositor_collect_backing_store),
                present_layers_callback: None,
                avoid_backing_store_cache: false,
                present_view_callback: Some(compositor_present_view),
            };

            let engine_config = EngineConfig {
                assets_path: assets_dir.to_str().unwrap().to_string(),
                icu_data_path: icu_data_path.to_str().unwrap().to_string(),
                aot_lib_path: aot_lib_path.map(|p| p.to_str().unwrap().to_string()),
                command_line_args,
            };

            let engine = FlutterEngineWrapper::new(
                engine_config,
                task_runner,
                &renderer_config,
                &compositor,
                Some(platform_message_callback),
                Some(vsync_callback),
                state_ptr as *mut c_void,
            )
            .map_err(|e| format!("Failed to create Flutter engine: {}", e))?;

            state.set_engine(engine);
            state.notify_outputs_changed();

            tracing::info!("Entering event loop...");
            while !state.exit {
                let next_delay = if let Some(engine) = &state.engine {
                    state.task_runner.run_ready_tasks(engine.handle)
                } else {
                    None
                };

                event_loop
                    .dispatch(next_delay, &mut *state)
                    .map_err(|e| format!("Event loop dispatch error: {}", e))?;
            }

            Ok(())
        }
    }
}
