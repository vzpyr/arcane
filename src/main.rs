pub mod bridge;
pub mod builder;
pub mod cli;
pub mod clipboard;
pub mod constants;
pub mod engine;
pub mod env;
pub mod ext_data_control;
pub mod ext_foreign_toplevel;
pub mod ext_workspace;
pub mod foreign_toplevel;
pub mod gamma;
pub mod idle;
pub mod image_capture;
pub mod input;
pub mod ipc;
pub mod keyboard_shortcuts_inhibit;
pub mod logging;
pub mod manifest;
pub mod memory;
pub mod output_management;
pub mod output_power_management;
pub mod outputs;
pub mod pointer_warp;
pub mod primary_selection;
pub mod reload;
pub mod render;
pub mod sdk;
pub mod surfaces;
pub mod text_input_v3;
pub mod validation;
pub mod watcher;
pub mod wayland;

pub mod flutter_sys;

use std::ffi::CStr;
use std::os::raw::c_void;
use std::sync::Arc;

use smithay_client_toolkit::{
    background_effect::BackgroundEffectState,
    compositor::CompositorState,
    output::OutputState,
    registry::RegistryState,
    seat::SeatState,
    shell::{wlr_layer::LayerShell, xdg::XdgShell},
    shm::Shm,
};
use wayland_client::{Connection, globals::registry_queue_init};

use crate::cli::{Commands, Mode, parse_cli, render_general_help};
use crate::constants::{FLUTTER_BUILD_BUNDLE_ARGS, JIT_ENGINE_FLAGS};
use crate::engine::{EngineConfig, FlutterEngineWrapper, TaskRunnerState};
use crate::flutter_sys::*;
use crate::render::create_render_backend;
use crate::validation::{validate_build, validate_run};
use crate::wayland::WaylandState;
use wayland_protocols::ext::data_control::v1::client::ext_data_control_manager_v1::ExtDataControlManagerV1;
use wayland_protocols::ext::foreign_toplevel_list::v1::client::ext_foreign_toplevel_list_v1::ExtForeignToplevelListV1;
use wayland_protocols::ext::idle_notify::v1::client::ext_idle_notifier_v1::ExtIdleNotifierV1;
use wayland_protocols::ext::workspace::v1::client::ext_workspace_manager_v1::ExtWorkspaceManagerV1;
use wayland_protocols::wp::pointer_warp::v1::client::wp_pointer_warp_v1::WpPointerWarpV1;
use wayland_protocols::wp::primary_selection::zv1::client::zwp_primary_selection_device_manager_v1::ZwpPrimarySelectionDeviceManagerV1;
use wayland_protocols_wlr::output_management::v1::client::zwlr_output_manager_v1::ZwlrOutputManagerV1;
use wayland_protocols_wlr::output_power_management::v1::client::zwlr_output_power_manager_v1::ZwlrOutputPowerManagerV1;
use wayland_protocols::ext::image_capture_source::v1::client::{
    ext_foreign_toplevel_image_capture_source_manager_v1::ExtForeignToplevelImageCaptureSourceManagerV1,
    ext_output_image_capture_source_manager_v1::ExtOutputImageCaptureSourceManagerV1,
};
use wayland_protocols::ext::image_copy_capture::v1::client::ext_image_copy_capture_manager_v1::ExtImageCopyCaptureManagerV1;
use wayland_protocols::ext::session_lock::v1::client::ext_session_lock_manager_v1::ExtSessionLockManagerV1;
use wayland_protocols::wp::cursor_shape::v1::client::wp_cursor_shape_manager_v1::WpCursorShapeManagerV1;
use wayland_protocols::wp::fractional_scale::v1::client::wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1;
use wayland_protocols::wp::idle_inhibit::zv1::client::zwp_idle_inhibit_manager_v1::ZwpIdleInhibitManagerV1;
use wayland_protocols::wp::keyboard_shortcuts_inhibit::zv1::client::zwp_keyboard_shortcuts_inhibit_manager_v1::ZwpKeyboardShortcutsInhibitManagerV1;
use wayland_protocols::wp::text_input::zv3::client::zwp_text_input_manager_v3::ZwpTextInputManagerV3;
use wayland_protocols::wp::viewporter::client::wp_viewporter::WpViewporter;
use wayland_protocols::xdg::activation::v1::client::xdg_activation_v1::XdgActivationV1;
use wayland_protocols_wlr::screencopy::v1::client::zwlr_screencopy_manager_v1::ZwlrScreencopyManagerV1;

unsafe extern "C" fn gl_proc_resolver(
    user_data: *mut c_void,
    name: *const std::os::raw::c_char,
) -> *mut c_void {
    unsafe {
        let state = &*(user_data as *const WaylandState);
        let cstr = CStr::from_ptr(name);
        if let Ok(s) = cstr.to_str() {
            state.render_backend.get_proc_address(s)
        } else {
            std::ptr::null_mut()
        }
    }
}

unsafe extern "C" fn gl_make_current(user_data: *mut c_void) -> bool {
    unsafe {
        let state = &*(user_data as *const WaylandState);
        state.render_backend.make_current(0)
    }
}

unsafe extern "C" fn gl_clear_current(user_data: *mut c_void) -> bool {
    unsafe {
        let state = &*(user_data as *const WaylandState);
        state.render_backend.clear_current(0)
    }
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
    unsafe {
        let state = &*(user_data as *const WaylandState);
        state.render_backend.make_resource_current()
    }
}

unsafe extern "C" fn compositor_create_backing_store(
    config: *const FlutterBackingStoreConfig,
    backing_store_out: *mut FlutterBackingStore,
    user_data: *mut c_void,
) -> bool {
    unsafe {
        let state = &mut *(user_data as *mut WaylandState);
        state.create_backing_store(&*config, &mut *backing_store_out)
    }
}

unsafe extern "C" fn compositor_collect_backing_store(
    renderer: *const FlutterBackingStore,
    user_data: *mut c_void,
) -> bool {
    unsafe {
        let state = &mut *(user_data as *mut WaylandState);
        state.collect_backing_store(&*renderer)
    }
}

unsafe extern "C" fn compositor_present_view(present_info: *const FlutterPresentViewInfo) -> bool {
    unsafe {
        let info = &*present_info;
        let state = &mut *(info.user_data as *mut WaylandState);
        state.present_view(info)
    }
}

unsafe extern "C" fn platform_message_callback(
    message: *const FlutterPlatformMessage,
    user_data: *mut c_void,
) {
    unsafe {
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
}

unsafe extern "C" fn vsync_callback(user_data: *mut c_void, baton: isize) {
    unsafe {
        let state = &mut *(user_data as *mut WaylandState);
        state.on_vsync_request(baton);
    }
}

static FATAL_SOCK_PATH: [std::sync::atomic::AtomicU8; 256] =
    [const { std::sync::atomic::AtomicU8::new(0) }; 256];
static FATAL_LOCK_PATH: [std::sync::atomic::AtomicU8; 256] =
    [const { std::sync::atomic::AtomicU8::new(0) }; 256];

fn register_fatal_cleanup_paths(sock: &std::path::Path, lock: &std::path::Path) {
    use std::os::unix::ffi::OsStrExt;
    let sock_bytes = sock.as_os_str().as_bytes();
    for (i, &b) in sock_bytes.iter().enumerate().take(255) {
        FATAL_SOCK_PATH[i].store(b, std::sync::atomic::Ordering::Relaxed);
    }
    FATAL_SOCK_PATH[sock_bytes.len().min(255)].store(0, std::sync::atomic::Ordering::Relaxed);

    let lock_bytes = lock.as_os_str().as_bytes();
    for (i, &b) in lock_bytes.iter().enumerate().take(255) {
        FATAL_LOCK_PATH[i].store(b, std::sync::atomic::Ordering::Relaxed);
    }
    FATAL_LOCK_PATH[lock_bytes.len().min(255)].store(0, std::sync::atomic::Ordering::Relaxed);
}

unsafe extern "C" fn fatal_signal_handler(sig: libc::c_int) {
    unsafe {
        let sig_name = match sig {
            libc::SIGSEGV => "SIGSEGV (Segmentation fault)",
            libc::SIGBUS => "SIGBUS (Bus error)",
            libc::SIGILL => "SIGILL (Illegal instruction)",
            libc::SIGFPE => "SIGFPE (Floating point exception)",
            libc::SIGABRT => "SIGABRT (Abort / Dart VM Assertion Failure)",
            _ => "FATAL SIGNAL",
        };

        let now_secs = match std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH) {
            Ok(d) => d.as_secs(),
            Err(_) => 0,
        };
        let last_reload =
            crate::ipc::LAST_RELOAD_TIME_SECS.load(std::sync::atomic::Ordering::SeqCst);
        let is_reloading = crate::ipc::RELOAD_BUSY.load(std::sync::atomic::Ordering::SeqCst)
            || (now_secs > 0 && last_reload > 0 && now_secs.saturating_sub(last_reload) < 15);

        let banner = b"\n[Arcane] [FATAL] Fatal signal intercepted: ";
        libc::write(
            libc::STDERR_FILENO,
            banner.as_ptr() as *const libc::c_void,
            banner.len(),
        );
        libc::write(
            libc::STDERR_FILENO,
            sig_name.as_ptr() as *const libc::c_void,
            sig_name.len(),
        );
        libc::write(
            libc::STDERR_FILENO,
            b"\n" as *const u8 as *const libc::c_void,
            1,
        );

        if is_reloading {
            let msg = b"[Arcane] [FATAL] Crash occurred during or immediately following a hot reload.\n\
[Arcane] [FATAL] Cause: Incompatible structural Dart changes, broken AST nodes, or unmounted active widgets.\n\
[Arcane] [FATAL] Action: Please restart the instance using 'cargo run -- run <project>'.\n";
            libc::write(
                libc::STDERR_FILENO,
                msg.as_ptr() as *const libc::c_void,
                msg.len(),
            );
        } else {
            let msg = b"[Arcane] [FATAL] A runtime abort or memory access violation occurred in the Flutter engine or host runtime.\n\
[Arcane] [FATAL] Action: Check the log output or restart the instance.\n";
            libc::write(
                libc::STDERR_FILENO,
                msg.as_ptr() as *const libc::c_void,
                msg.len(),
            );
        }

        let mut sock_buf = [0u8; 256];
        for (i, slot) in sock_buf.iter_mut().enumerate() {
            *slot = FATAL_SOCK_PATH[i].load(std::sync::atomic::Ordering::Relaxed);
        }
        if sock_buf[0] != 0 {
            libc::unlink(sock_buf.as_ptr() as *const libc::c_char);
        }

        let mut lock_buf = [0u8; 256];
        for (i, slot) in lock_buf.iter_mut().enumerate() {
            *slot = FATAL_LOCK_PATH[i].load(std::sync::atomic::Ordering::Relaxed);
        }
        if lock_buf[0] != 0 {
            libc::unlink(lock_buf.as_ptr() as *const libc::c_char);
        }

        libc::_exit(128 + sig);
    }
}

fn install_fatal_signal_handlers() {
    unsafe {
        let mut sa: libc::sigaction = std::mem::zeroed();
        sa.sa_sigaction = fatal_signal_handler as *const () as usize;
        sa.sa_flags = libc::SA_RESETHAND;
        libc::sigemptyset(&mut sa.sa_mask);
        libc::sigaction(libc::SIGSEGV, &sa, std::ptr::null_mut());
        libc::sigaction(libc::SIGBUS, &sa, std::ptr::null_mut());
        libc::sigaction(libc::SIGILL, &sa, std::ptr::null_mut());
        libc::sigaction(libc::SIGFPE, &sa, std::ptr::null_mut());
        libc::sigaction(libc::SIGABRT, &sa, std::ptr::null_mut());
    }
}

fn main() {
    crate::memory::tune_allocator();
    let args: Vec<std::ffi::OsString> = std::env::args_os().collect();
    if args.len() <= 1 {
        let help = render_general_help();
        eprint!("{}", help);
        std::process::exit(2);
    }

    let cli = match parse_cli(&args) {
        Ok(c) => c,
        Err(err) => match err.kind() {
            clap::error::ErrorKind::DisplayHelp => {
                print!("{}", err.render());
                std::process::exit(0);
            }
            clap::error::ErrorKind::DisplayVersion => {
                print!("{}", err.render());
                std::process::exit(0);
            }
            _ => {
                crate::logging::init(false, false);
                let clean = crate::logging::strip_ansi(&err.render().to_string());
                let first_line = clean.lines().next().unwrap_or("syntax error").trim();
                crate::logging::error("CLI parse error", Some("cli"), Some(first_line));
                let subcmd = args.get(1).and_then(|s| s.to_str()).unwrap_or("");
                if ["build", "reload", "run", "send", "stop"].contains(&subcmd) {
                    eprintln!("Run 'arcane {} --help' for usage", subcmd);
                } else {
                    eprintln!("Run 'arcane --help' for usage");
                }
                std::process::exit(2);
            }
        },
    };

    let command = match cli.command {
        Some(cmd) => cmd,
        None => {
            let help = render_general_help();
            eprint!("{}", help);
            std::process::exit(2);
        }
    };

    let (verbose, debug) = match &command {
        Commands::Build(args) => (args.verbose, args.debug),
        Commands::Run(args) => (args.verbose, args.debug),
        _ => (false, false),
    };

    crate::logging::init(verbose, debug);

    if let Err(e) = run_command(command) {
        crate::logging::error("Execution failed", None, Some(&e));
        std::process::exit(1);
    }
}

fn run_command(command: Commands) -> Result<(), String> {
    match command {
        Commands::Build(args) => {
            let validated = match validate_build(&args) {
                Ok(v) => v,
                Err(errors) => {
                    let has_usage_err = errors.iter().any(|e| e.is_usage_error);
                    for err in errors {
                        crate::logging::error(&err.message, Some(&err.context), Some(&err.detail));
                    }
                    if has_usage_err {
                        eprintln!("Run 'arcane build --help' for usage");
                        std::process::exit(2);
                    } else {
                        std::process::exit(1);
                    }
                }
            };

            crate::builder::execute_build(&validated).map(|_| ())
        }

        Commands::Reload(_) => {
            let display = crate::ipc::resolve_display(None);
            crate::ipc::client_reload(&display)
        }

        Commands::Run(args) => {
            let validated = match validate_run(&args) {
                Ok(v) => v,
                Err(errors) => {
                    let has_usage_err = errors.iter().any(|e| e.is_usage_error);
                    for err in errors {
                        crate::logging::error(&err.message, Some(&err.context), Some(&err.detail));
                    }
                    if has_usage_err {
                        eprintln!("Run 'arcane run --help' for usage");
                        std::process::exit(2);
                    } else {
                        std::process::exit(1);
                    }
                }
            };

            let wayland_display =
                crate::env::get_wayland_display().unwrap_or_else(|| "wayland-0".to_string());
            let lock = crate::ipc::InstanceLock::acquire(&wayland_display)?;
            let instance_socket = crate::ipc::InstanceSocket::bind(&wayland_display)?;
            if let Ok(lpath) = crate::ipc::lock_path(&wayland_display) {
                register_fatal_cleanup_paths(&instance_socket.path, &lpath);
            }
            install_fatal_signal_handlers();

            let path = &validated.path;
            let resolved_mode = validated.mode;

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
                        ));
                    }
                }
                Mode::Jit => None,
            };

            let assets_dir = match resolved_mode {
                Mode::Jit => {
                    let is_flutter_project = path.join("pubspec.yaml").exists();
                    if is_flutter_project {
                        let sdk_info = validated
                            .sdk_info
                            .as_ref()
                            .ok_or_else(|| "Flutter SDK not available for JIT mode".to_string())?;

                        let mut cmd = std::process::Command::new(&sdk_info.flutter_bin);
                        for arg in FLUTTER_BUILD_BUNDLE_ARGS {
                            cmd.arg(arg);
                        }
                        cmd.current_dir(path);
                        crate::logging::run_subprocess(&mut cmd, "flutter build bundle", "flutter")
                            .map_err(|e| format!("Failed to compile Flutter bundle: {}", e))?;
                        path.join("build/flutter_assets")
                    } else if path.join("kernel_blob.bin").exists() {
                        path.clone()
                    } else if path.join("build/flutter_assets").exists() {
                        path.join("build/flutter_assets")
                    } else if path.join("flutter_assets").exists() {
                        path.join("flutter_assets")
                    } else {
                        return Err(format!("Cannot find Flutter assets in {:?}", path));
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

            let engine_path = &validated.engine_dir;
            let icu_data_path = if path.join("icudtl.dat").exists() {
                path.join("icudtl.dat")
            } else {
                engine_path.join("icudtl.dat")
            };
            if !icu_data_path.exists() {
                return Err(format!("ICU data not found at {:?}", icu_data_path));
            }

            crate::logging::debug(
                "Configuring engine assets",
                Some("engine"),
                Some(&format!("{:?}", assets_dir)),
            );
            crate::logging::debug(
                "Configuring ICU data",
                Some("engine"),
                Some(&format!("{:?}", icu_data_path)),
            );
            if let Some(ref aot) = aot_lib_path {
                crate::logging::debug(
                    "Configuring AOT library",
                    Some("engine"),
                    Some(&format!("{:?}", aot)),
                );
            }

            let mut command_line_args = Vec::new();
            if resolved_mode == Mode::Jit {
                for flag in JIT_ENGINE_FLAGS {
                    command_line_args.push(flag.to_string());
                }
                crate::logging::debug(
                    "Configured JIT engine flags",
                    Some("engine"),
                    Some(&format!("{:?}", command_line_args)),
                );
            }

            let conn = Connection::connect_to_env()
                .map_err(|e| format!("Failed to connect to Wayland display: {}", e))?;
            let (globals, event_queue) = registry_queue_init::<WaylandState>(&conn)
                .map_err(|e| format!("Failed to init registry queue: {}", e))?;
            let qh = event_queue.handle();
            let compositor_state = CompositorState::bind(&globals, &qh)
                .map_err(|e| format!("Failed to bind wl_compositor: {}", e))?;
            let output_state = OutputState::new(&globals, &qh);
            let seat_state = SeatState::new(&globals, &qh);
            let shm =
                Shm::bind(&globals, &qh).map_err(|e| format!("Failed to bind wl_shm: {}", e))?;
            let layer_shell = LayerShell::bind(&globals, &qh).ok();
            let xdg_shell = XdgShell::bind(&globals, &qh).ok();
            let fractional_scale_manager: Option<WpFractionalScaleManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let viewporter: Option<WpViewporter> = globals.bind(&qh, 1..=1, ()).ok();
            let cursor_shape_manager: Option<WpCursorShapeManagerV1> =
                globals.bind(&qh, 1..=2, ()).ok();
            let xdg_activation: Option<XdgActivationV1> = globals.bind(&qh, 1..=1, ()).ok();
            let session_lock_manager: Option<ExtSessionLockManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let screencopy_manager: Option<ZwlrScreencopyManagerV1> =
                globals.bind(&qh, 1..=3, ()).ok();
            let data_device_manager_state =
                smithay_client_toolkit::data_device_manager::DataDeviceManagerState::bind(
                    &globals, &qh,
                )
                .ok();
            let data_control_manager: Option<wayland_protocols_wlr::data_control::v1::client::zwlr_data_control_manager_v1::ZwlrDataControlManagerV1> = globals.bind(&qh, 1..=2, ()).ok();
            let gamma_control_manager: Option<wayland_protocols_wlr::gamma_control::v1::client::zwlr_gamma_control_manager_v1::ZwlrGammaControlManagerV1> = globals.bind(&qh, 1..=1, ()).ok();
            let foreign_toplevel_manager: Option<wayland_protocols_wlr::foreign_toplevel::v1::client::zwlr_foreign_toplevel_manager_v1::ZwlrForeignToplevelManagerV1> = globals.bind(&qh, 1..=3, ()).ok();
            let idle_notifier: Option<ExtIdleNotifierV1> = globals.bind(&qh, 1..=2, ()).ok();
            let idle_inhibit_manager: Option<ZwpIdleInhibitManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let keyboard_shortcuts_inhibit_manager: Option<ZwpKeyboardShortcutsInhibitManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let ext_foreign_toplevel_list: Option<ExtForeignToplevelListV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let image_capture_manager: Option<ExtImageCopyCaptureManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let output_source_manager: Option<ExtOutputImageCaptureSourceManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let toplevel_source_manager: Option<ExtForeignToplevelImageCaptureSourceManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let text_input_manager: Option<ZwpTextInputManagerV3> =
                globals.bind(&qh, 1..=2, ()).ok();
            let ext_workspace_manager: Option<ExtWorkspaceManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let output_manager: Option<ZwlrOutputManagerV1> = globals.bind(&qh, 1..=4, ()).ok();
            let output_power_manager: Option<ZwlrOutputPowerManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let primary_selection_manager: Option<ZwpPrimarySelectionDeviceManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let ext_data_control_manager: Option<ExtDataControlManagerV1> =
                globals.bind(&qh, 1..=1, ()).ok();
            let pointer_warp: Option<WpPointerWarpV1> = globals.bind(&qh, 1..=1, ()).ok();
            let background_effect_state = BackgroundEffectState::new(&globals, &qh);
            let registry_state = RegistryState::new(&globals);

            let wayland_display_ptr = conn.backend().display_ptr() as *mut std::ffi::c_void;
            crate::render::vulkan::prune_software_drivers();
            let render_backend =
                create_render_backend(validated.renderer, wayland_display_ptr, &shm, None)?;
            let renderer_name = render_backend.name();
            let wayland_display =
                crate::env::get_wayland_display().unwrap_or_else(|| "wayland-0".to_string());

            let renderer_type = render_backend.renderer_type();

            let mut event_loop = calloop::EventLoop::<WaylandState>::try_new()
                .map_err(|e| format!("Failed to create calloop event loop: {}", e))?;
            let (ping, ping_source) = calloop::ping::make_ping()
                .map_err(|e| format!("Failed to make calloop ping: {}", e))?;
            let task_runner = Arc::new(TaskRunnerState::new(ping));

            event_loop
                .handle()
                .insert_source(ping_source, |_event, _metadata, _state| {})
                .map_err(|e| format!("Failed to insert ping source: {}", e))?;

            let wayland_source =
                calloop_wayland_source::WaylandSource::new(conn.clone(), event_queue);
            wayland_source
                .insert(event_loop.handle())
                .map_err(|e| format!("Failed to insert wayland source: {}", e))?;

            use calloop::signals::{Signal, Signals};
            let signals = Signals::new(&[Signal::SIGINT, Signal::SIGTERM])
                .map_err(|e| format!("Failed to create signal source: {}", e))?;
            event_loop
                .handle()
                .insert_source(signals, |event, _metadata, state| {
                    let sig_name = match event.signal() {
                        Signal::SIGINT => "SIGINT",
                        Signal::SIGTERM => "SIGTERM",
                        _ => "SIGNAL",
                    };
                    crate::logging::info(
                        "Shutdown signal received",
                        Some("instance"),
                        Some(sig_name),
                    );
                    state.request_exit();
                })
                .map_err(|e| format!("Failed to insert signal source: {}", e))?;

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
                cursor_shape_manager,
                xdg_activation,
                session_lock_manager,
                screencopy_manager,
                background_effect_state,
                data_device_manager_state,
                data_control_manager,
                gamma_control_manager,
                foreign_toplevel_manager,
                idle_notifier,
                idle_inhibit_manager,
                keyboard_shortcuts_inhibit_manager,
                ext_foreign_toplevel_list,
                image_capture_manager,
                output_source_manager,
                toplevel_source_manager,
                text_input_manager,
                ext_workspace_manager,
                output_manager,
                output_power_manager,
                primary_selection_manager,
                ext_data_control_manager,
                pointer_warp,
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
                FlutterRendererType_kVulkan => {
                    let vulkan = state.render_backend.vulkan_renderer_config().ok_or_else(|| {
                        "Vulkan renderer selected but the backend did not provide a renderer config"
                            .to_string()
                    })?;
                    FlutterRendererConfig {
                        type_: FlutterRendererType_kVulkan,
                        __bindgen_anon_1: FlutterRendererConfig__bindgen_ty_1 { vulkan },
                    }
                }
                _ => unreachable!(),
            };

            let compositor = FlutterCompositor {
                struct_size: std::mem::size_of::<FlutterCompositor>(),
                user_data: state_ptr as *mut c_void,
                create_backing_store_callback: Some(compositor_create_backing_store),
                collect_backing_store_callback: Some(compositor_collect_backing_store),
                present_layers_callback: None,
                avoid_backing_store_cache: renderer_type == FlutterRendererType_kVulkan,
                present_view_callback: Some(compositor_present_view),
            };

            let engine_config = EngineConfig {
                assets_path: assets_dir.to_str().unwrap().to_string(),
                icu_data_path: icu_data_path.to_str().unwrap().to_string(),
                aot_lib_path: aot_lib_path.map(|p| p.to_str().unwrap().to_string()),
                command_line_args,
            };

            let engine = FlutterEngineWrapper::new(
                engine_config.clone(),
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

            let reload_path = path.clone();
            let reload_sdk_info = validated.sdk_info.clone();

            let (reload_tx, reload_channel) =
                calloop::channel::channel::<crate::reload::ReloadMessage>();

            let (image_capture_tx, image_capture_channel) =
                calloop::channel::channel::<crate::image_capture::ImageCaptureReadyEvent>();
            state.image_capture.set_frame_ready_tx(image_capture_tx);
            event_loop
                .handle()
                .insert_source(image_capture_channel, |event, &mut (), state| {
                    if let calloop::channel::Event::Msg(msg) = event {
                        state.emit("imageCapture.frameReady", msg.payload);
                    }
                })
                .map_err(|e| format!("Failed to insert image capture channel source: {}", e))?;

            let channel_engine_config = engine_config.clone();
            let channel_renderer_config = renderer_config;
            let channel_compositor = compositor;
            event_loop
                .handle()
                .insert_source(reload_channel, move |event, &mut (), state| match event {
                    calloop::channel::Event::Msg(msg) => match msg {
                        crate::reload::ReloadMessage::JitReady {
                            project_dir,
                            assets_dir,
                            client_stream,
                        } => {
                            state.pause_vsync();
                            let res = crate::reload::apply_jit_reload(
                                &project_dir,
                                &assets_dir,
                                state,
                                &channel_engine_config,
                                &channel_renderer_config,
                                &channel_compositor,
                                Some(platform_message_callback),
                                Some(vsync_callback),
                                state_ptr as *mut c_void,
                            );
                            state.resume_vsync();
                            crate::ipc::mark_reload_finished();

                            if let Some(mut stream) = client_stream {
                                let resp = match res {
                                    Ok(_) => crate::ipc::IpcResponse {
                                        version: 1,
                                        ok: true,
                                        error: None,
                                    },
                                    Err(e) => crate::ipc::IpcResponse {
                                        version: 1,
                                        ok: false,
                                        error: Some(e),
                                    },
                                };
                                crate::ipc::send_ipc_response(&mut stream, &resp);
                            }
                        }
                        crate::reload::ReloadMessage::AotReady {
                            bundle_dir,
                            client_stream,
                        } => {
                            state.pause_vsync();
                            let res = crate::reload::trigger_aot_reload(
                                &bundle_dir,
                                state,
                                &channel_engine_config,
                                &channel_renderer_config,
                                &channel_compositor,
                                Some(platform_message_callback),
                                Some(vsync_callback),
                                state_ptr as *mut c_void,
                            );
                            state.resume_vsync();
                            crate::ipc::mark_reload_finished();

                            if let Some(mut stream) = client_stream {
                                let resp = match res {
                                    Ok(()) => crate::ipc::IpcResponse {
                                        version: 1,
                                        ok: true,
                                        error: None,
                                    },
                                    Err(e) => crate::ipc::IpcResponse {
                                        version: 1,
                                        ok: false,
                                        error: Some(e),
                                    },
                                };
                                crate::ipc::send_ipc_response(&mut stream, &resp);
                            }
                        }
                        crate::reload::ReloadMessage::Failed {
                            error,
                            client_stream,
                        } => {
                            crate::ipc::mark_reload_finished();
                            if let Some(mut stream) = client_stream {
                                let resp = crate::ipc::IpcResponse {
                                    version: 1,
                                    ok: false,
                                    error: Some(error),
                                };
                                crate::ipc::send_ipc_response(&mut stream, &resp);
                            }
                        }
                    },
                    calloop::channel::Event::Closed => {}
                })
                .map_err(|e| format!("Failed to insert reload channel source: {}", e))?;

            let listener_source = calloop::generic::Generic::new(
                instance_socket
                    .listener
                    .try_clone()
                    .map_err(|e| format!("Failed to clone IPC socket listener: {}", e))?,
                calloop::Interest::READ,
                calloop::Mode::Level,
            );
            let ipc_reload_tx = reload_tx.clone();
            event_loop
                .handle()
                .insert_source(listener_source, move |_readiness, listener, state| {
                    while let Ok((stream, _)) = listener.accept() {
                        let reload_tx = ipc_reload_tx.clone();
                        crate::ipc::handle_client_connection(
                            stream,
                            |req, client_stream| match req.action.as_str() {
                                "stop" => {
                                    state.request_exit();
                                    (crate::ipc::IpcActionOutcome::Done, Ok(()))
                                }
                                "reload" => match resolved_mode {
                                    Mode::Jit => {
                                        let sdk_bin =
                                            reload_sdk_info.as_ref().unwrap().flutter_bin.clone();
                                        let reload_path = reload_path.clone();
                                        let tx = reload_tx.clone();
                                        let client = client_stream.try_clone().ok();
                                        std::thread::spawn(move || {
                                            let compile_res = crate::reload::compile_jit_bundle(
                                                &reload_path,
                                                &sdk_bin,
                                            );
                                            match compile_res {
                                                Ok(assets_dir) => {
                                                    let _ = tx.send(
                                                        crate::reload::ReloadMessage::JitReady {
                                                            project_dir: reload_path,
                                                            assets_dir,
                                                            client_stream: client,
                                                        },
                                                    );
                                                }
                                                Err(e) => {
                                                    let _ = tx.send(
                                                        crate::reload::ReloadMessage::Failed {
                                                            error: e,
                                                            client_stream: client,
                                                        },
                                                    );
                                                }
                                            }
                                        });
                                        (crate::ipc::IpcActionOutcome::Handled, Ok(()))
                                    }
                                    Mode::Aot => {
                                        let reload_path = reload_path.clone();
                                        let tx = reload_tx.clone();
                                        let client = client_stream.try_clone().ok();
                                        let _ = tx.send(crate::reload::ReloadMessage::AotReady {
                                            bundle_dir: reload_path,
                                            client_stream: client,
                                        });
                                        (crate::ipc::IpcActionOutcome::Handled, Ok(()))
                                    }
                                },
                                "send" => {
                                    let message = match &req.message {
                                        Some(m) if !m.is_empty() => m,
                                        _ => {
                                            return (
                                                crate::ipc::IpcActionOutcome::Done,
                                                Err("Missing message for send action".to_string()),
                                            );
                                        }
                                    };
                                    let res =
                                        state.send_custom_message(message, req.payload.as_deref());
                                    (crate::ipc::IpcActionOutcome::Done, res)
                                }
                                _ => (
                                    crate::ipc::IpcActionOutcome::Done,
                                    Err("Unknown action".to_string()),
                                ),
                            },
                        );
                    }
                    Ok(calloop::PostAction::Continue)
                })
                .map_err(|e| format!("Failed to insert IPC source: {}", e))?;

            let mut watcher = if validated.watch {
                Some(
                    crate::watcher::ProjectWatcher::new(path)
                        .map_err(|e| format!("Failed to initialize file watcher: {}", e))?,
                )
            } else {
                None
            };

            let mode_str = match resolved_mode {
                Mode::Jit => "jit",
                Mode::Aot => "aot",
            };
            crate::logging::info(
                "Instance ready",
                Some("instance"),
                Some(&format!(
                    "mode: {}, renderer: {}, display: {}",
                    mode_str, renderer_name, wayland_display
                )),
            );

            crate::logging::debug("Entering event loop", Some("engine"), None);
            let mut trim_at = std::time::Instant::now();
            while !state.exit {
                if let Some(ref mut w) = watcher {
                    w.poll_events();
                    if !crate::ipc::RELOAD_BUSY.load(std::sync::atomic::Ordering::SeqCst)
                        && w.check_debounced()
                        && crate::ipc::RELOAD_BUSY
                            .compare_exchange(
                                false,
                                true,
                                std::sync::atomic::Ordering::SeqCst,
                                std::sync::atomic::Ordering::SeqCst,
                            )
                            .is_ok()
                    {
                        let path_clone = path.clone();
                        let sdk_bin = validated.sdk_info.as_ref().unwrap().flutter_bin.clone();
                        let tx = reload_tx.clone();
                        std::thread::spawn(move || {
                            let compile_res =
                                crate::reload::compile_jit_bundle(&path_clone, &sdk_bin);
                            match compile_res {
                                Ok(assets_dir) => {
                                    let _ = tx.send(crate::reload::ReloadMessage::JitReady {
                                        project_dir: path_clone,
                                        assets_dir,
                                        client_stream: None,
                                    });
                                }
                                Err(e) => {
                                    let _ = tx.send(crate::reload::ReloadMessage::Failed {
                                        error: e,
                                        client_stream: None,
                                    });
                                }
                            }
                        });
                    }
                }

                if trim_at.elapsed() >= std::time::Duration::from_secs(120) {
                    trim_at = std::time::Instant::now();
                    crate::memory::trim_allocator();
                }

                state.check_vsync_deadline();

                let next_delay = if let Some(engine) = &state.engine {
                    state.task_runner.run_ready_tasks(engine.handle)
                } else {
                    None
                };

                let mut timeout = if watcher.is_some() {
                    Some(
                        next_delay
                            .unwrap_or(std::time::Duration::from_millis(50))
                            .min(std::time::Duration::from_millis(50)),
                    )
                } else {
                    next_delay
                };

                if let Some(vsync_timeout) = state.vsync_timeout() {
                    timeout = Some(timeout.map_or(vsync_timeout, |t| t.min(vsync_timeout)));
                }

                event_loop
                    .dispatch(timeout, &mut *state)
                    .map_err(|e| format!("Event loop dispatch error: {}", e))?;
            }

            state.release_host_resources();
            drop(instance_socket);
            drop(lock);
            crate::logging::info("Instance stopped", Some("instance"), None);
            std::process::exit(0);
        }

        Commands::Send(args) => {
            let display = crate::ipc::resolve_display(None);
            crate::ipc::client_send(&display, &args.message, args.payload.as_deref())
        }

        Commands::Stop(_) => {
            let display = crate::ipc::resolve_display(None);
            crate::ipc::client_stop(&display)
        }
    }
}
