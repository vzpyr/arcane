#![allow(clippy::not_unsafe_ptr_arg_deref)]

use std::cmp::Ordering;
use std::collections::BinaryHeap;
use std::ffi::{CStr, CString};
use std::os::raw::c_void;
use std::sync::{Arc, Mutex};
use std::thread::ThreadId;

use crate::flutter_sys::*;

pub type VsyncCallback = Option<unsafe extern "C" fn(user_data: *mut c_void, baton: isize)>;

#[derive(Copy, Clone)]
pub struct QueuedTask {
    pub target_time: u64,
    pub task: FlutterTask,
}

impl PartialEq for QueuedTask {
    fn eq(&self, other: &Self) -> bool {
        self.target_time == other.target_time
    }
}

impl Eq for QueuedTask {}

impl PartialOrd for QueuedTask {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for QueuedTask {
    fn cmp(&self, other: &Self) -> Ordering {
        other.target_time.cmp(&self.target_time)
    }
}

unsafe impl Send for QueuedTask {}
unsafe impl Sync for QueuedTask {}

pub struct TaskRunnerState {
    pub main_thread_id: ThreadId,
    pub tasks: Mutex<BinaryHeap<QueuedTask>>,
    pub vsync_batons: Mutex<Vec<isize>>,
    pub ping: calloop::ping::Ping,
}

unsafe impl Send for TaskRunnerState {}
unsafe impl Sync for TaskRunnerState {}

impl TaskRunnerState {
    pub fn new(ping: calloop::ping::Ping) -> Self {
        Self {
            main_thread_id: std::thread::current().id(),
            tasks: Mutex::new(BinaryHeap::new()),
            vsync_batons: Mutex::new(Vec::new()),
            ping,
        }
    }

    pub fn clear_tasks(&self) {
        let mut tasks = self.tasks.lock().unwrap();
        tasks.clear();
        let mut batons = self.vsync_batons.lock().unwrap();
        batons.clear();
    }

    pub fn post_vsync(&self, baton: isize) {
        {
            let mut batons = self.vsync_batons.lock().unwrap();
            batons.push(baton);
        }
        self.ping.ping();
    }

    pub fn take_vsync_batons(&self) -> Vec<isize> {
        let mut batons = self.vsync_batons.lock().unwrap();
        std::mem::take(&mut *batons)
    }

    pub fn post_task(&self, task: FlutterTask, target_time: u64) {
        {
            let mut tasks = self.tasks.lock().unwrap();
            tasks.push(QueuedTask { target_time, task });
        }
        self.ping.ping();
    }

    pub fn run_ready_tasks(&self, engine: FlutterEngine) -> Option<std::time::Duration> {
        let now = unsafe { FlutterEngineGetCurrentTime() };
        loop {
            let next_task = {
                let mut tasks = self.tasks.lock().unwrap();
                if let Some(top) = tasks.peek() {
                    if top.target_time <= now {
                        tasks.pop()
                    } else {
                        None
                    }
                } else {
                    None
                }
            };

            if let Some(task) = next_task {
                unsafe {
                    FlutterEngineRunTask(engine, &task.task);
                }
            } else {
                break;
            }
        }

        let tasks = self.tasks.lock().unwrap();
        if let Some(top) = tasks.peek() {
            let current = unsafe { FlutterEngineGetCurrentTime() };
            if top.target_time > current {
                Some(std::time::Duration::from_nanos(top.target_time - current))
            } else {
                Some(std::time::Duration::ZERO)
            }
        } else {
            None
        }
    }
}

unsafe extern "C" fn runs_task_on_current_thread(user_data: *mut c_void) -> bool {
    unsafe {
        let runner = &*(user_data as *const TaskRunnerState);
        std::thread::current().id() == runner.main_thread_id
    }
}

unsafe extern "C" fn post_task_callback(
    task: FlutterTask,
    target_time_nanos: u64,
    user_data: *mut c_void,
) {
    unsafe {
        let runner = &*(user_data as *const TaskRunnerState);
        runner.post_task(task, target_time_nanos);
    }
}

unsafe extern "C" fn add_view_callback(result: *const FlutterAddViewResult) {
    unsafe {
        if !result.is_null() {
            crate::logging::debug(
                "Flutter add view callback received",
                Some("view"),
                Some(&format!("added: {}", (*result).added)),
            );
        }
    }
}

unsafe extern "C" fn remove_view_callback(result: *const FlutterRemoveViewResult) {
    unsafe {
        if !result.is_null() {
            crate::logging::debug(
                "Flutter remove view callback received",
                Some("view"),
                Some(&format!("removed: {}", (*result).removed)),
            );
        }
    }
}

static VM_SERVICE_URL: std::sync::Mutex<Option<String>> = std::sync::Mutex::new(None);

pub fn set_vm_service_url(url: String) {
    if let Ok(mut lock) = VM_SERVICE_URL.lock() {
        *lock = Some(url);
    }
}

pub fn get_vm_service_url() -> Option<String> {
    VM_SERVICE_URL.lock().ok().and_then(|lock| lock.clone())
}

unsafe extern "C" fn engine_log_message_callback(
    tag: *const std::os::raw::c_char,
    message: *const std::os::raw::c_char,
    _user_data: *mut c_void,
) {
    unsafe {
        if message.is_null() {
            return;
        }
        let msg_str = CStr::from_ptr(message).to_str().unwrap_or("");
        let tag_str = if tag.is_null() {
            "flutter"
        } else {
            CStr::from_ptr(tag).to_str().unwrap_or("flutter")
        };

        let (context, clean_msg) = if msg_str.starts_with("flutter:") {
            ("dart", msg_str.trim_start_matches("flutter:").trim())
        } else if tag_str.contains("flutter") {
            ("dart", msg_str.trim())
        } else {
            ("engine", msg_str.trim())
        };

        if clean_msg.starts_with("The Dart VM service is listening on") {
            if let Some(pos) = clean_msg.find("http://") {
                let url = clean_msg[pos..].trim().to_string();
                set_vm_service_url(url);
            }
            crate::logging::info("VM service URL", Some("engine"), Some(clean_msg));
        } else if let Some(rest) = clean_msg.strip_prefix("[error] ") {
            crate::logging::error(rest, Some(context), None);
        } else if let Some(rest) = clean_msg.strip_prefix("[warn] ") {
            crate::logging::warn(rest, Some(context), None);
        } else {
            crate::logging::debug(clean_msg, Some(context), None);
        }
    }
}

#[derive(Clone)]
pub struct EngineConfig {
    pub assets_path: String,
    pub icu_data_path: String,
    pub aot_lib_path: Option<String>,
    pub command_line_args: Vec<String>,
}

pub struct FlutterEngineWrapper {
    pub handle: FlutterEngine,
    pub task_runner: Arc<TaskRunnerState>,
    pub aot_data: FlutterEngineAOTData,
}

impl FlutterEngineWrapper {
    pub fn new(
        config: EngineConfig,
        task_runner: Arc<TaskRunnerState>,
        renderer_config: &FlutterRendererConfig,
        compositor: &FlutterCompositor,
        platform_message_callback: FlutterPlatformMessageCallback,
        vsync_callback: VsyncCallback,
        engine_user_data: *mut c_void,
    ) -> Result<Self, String> {
        let c_assets_path = CString::new(config.assets_path).unwrap();
        let c_icu_path = CString::new(config.icu_data_path).unwrap();

        let mut aot_data: FlutterEngineAOTData = std::ptr::null_mut();
        let mut _c_elf_path: Option<CString> = None;
        if let Some(ref aot_path) = config.aot_lib_path {
            if !crate::env::is_aot_supported() {
                return Err(
                    "AOT mode is not supported: Flutter engine artifacts missing".to_string(),
                );
            }
            let elf_path = std::fs::canonicalize(aot_path).map_err(|e| {
                format!("Failed to canonicalize AOT ELF path {:?}: {}", aot_path, e)
            })?;
            let c_str = CString::new(elf_path.to_str().unwrap())
                .map_err(|e| format!("Invalid AOT ELF path: {}", e))?;
            let aot_source = FlutterEngineAOTDataSource {
                type_: FlutterEngineAOTDataSourceType_kFlutterEngineAOTDataSourceTypeElfPath,
                __bindgen_anon_1: FlutterEngineAOTDataSource__bindgen_ty_1 {
                    elf_path: c_str.as_ptr(),
                },
            };
            let aot_res = unsafe { FlutterEngineCreateAOTData(&aot_source, &mut aot_data) };
            if aot_res != FlutterEngineResult_kSuccess {
                return Err(format!(
                    "FlutterEngineCreateAOTData failed with code {}. Note: AOT mode requires an AOT-capable Flutter engine binary.",
                    aot_res
                ));
            }
            _c_elf_path = Some(c_str);
        }

        let mut c_args: Vec<CString> = Vec::new();
        c_args.push(CString::new("arcane").unwrap());
        for arg in config.command_line_args {
            c_args.push(CString::new(arg).unwrap());
        }
        let c_arg_ptrs: Vec<*const std::os::raw::c_char> =
            c_args.iter().map(|s| s.as_ptr()).collect();

        let task_runner_desc = FlutterTaskRunnerDescription {
            struct_size: std::mem::size_of::<FlutterTaskRunnerDescription>(),
            user_data: Arc::as_ptr(&task_runner) as *mut c_void,
            runs_task_on_current_thread_callback: Some(runs_task_on_current_thread),
            post_task_callback: Some(post_task_callback),
            identifier: 1,
            destruction_callback: None,
        };

        let custom_task_runners = FlutterCustomTaskRunners {
            struct_size: std::mem::size_of::<FlutterCustomTaskRunners>(),
            platform_task_runner: &task_runner_desc,
            render_task_runner: &task_runner_desc,
            thread_priority_setter: None,
            ui_task_runner: std::ptr::null(),
        };

        let cache_dir = crate::env::cache_dir().join("skia");
        let _ = std::fs::create_dir_all(&cache_dir);
        let c_cache_path = cache_dir.to_str().and_then(|s| CString::new(s).ok());

        let project_args = FlutterProjectArgs {
            struct_size: std::mem::size_of::<FlutterProjectArgs>(),
            assets_path: c_assets_path.as_ptr(),
            icu_data_path: c_icu_path.as_ptr(),
            command_line_argc: c_arg_ptrs.len() as i32,
            command_line_argv: c_arg_ptrs.as_ptr(),
            platform_message_callback,
            persistent_cache_path: c_cache_path
                .as_ref()
                .map_or(std::ptr::null(), |s| s.as_ptr()),
            vsync_callback,
            custom_task_runners: &custom_task_runners,
            shutdown_dart_vm_when_done: true,
            compositor,
            dart_old_gen_heap_size: -1,
            aot_data,
            log_message_callback: Some(engine_log_message_callback),
            ..Default::default()
        };

        let mut engine_handle: FlutterEngine = std::ptr::null_mut();

        let result = unsafe {
            FlutterEngineInitialize(
                FLUTTER_ENGINE_VERSION as usize,
                renderer_config,
                &project_args,
                engine_user_data,
                &mut engine_handle,
            )
        };

        if result != FlutterEngineResult_kSuccess {
            if !aot_data.is_null() {
                unsafe {
                    FlutterEngineCollectAOTData(aot_data);
                }
            }
            return Err(format!(
                "FlutterEngineInitialize failed with code {}",
                result
            ));
        }

        let run_res = unsafe { FlutterEngineRunInitialized(engine_handle) };
        if run_res != FlutterEngineResult_kSuccess {
            if !aot_data.is_null() {
                unsafe {
                    FlutterEngineCollectAOTData(aot_data);
                }
            }
            return Err(format!(
                "FlutterEngineRunInitialized failed with code {}",
                run_res
            ));
        }

        crate::logging::debug(
            "Flutter engine initialized and running",
            Some("engine"),
            None,
        );

        Ok(Self {
            handle: engine_handle,
            task_runner,
            aot_data,
        })
    }

    pub fn add_view(
        &self,
        view_id: i64,
        width: usize,
        height: usize,
        pixel_ratio: f64,
    ) -> Result<(), String> {
        let metrics = FlutterWindowMetricsEvent {
            struct_size: std::mem::size_of::<FlutterWindowMetricsEvent>(),
            width,
            height,
            pixel_ratio,
            left: 0,
            top: 0,
            physical_view_inset_top: 0.0,
            physical_view_inset_right: 0.0,
            physical_view_inset_bottom: 0.0,
            physical_view_inset_left: 0.0,
            display_id: 0,
            view_id,
            has_constraints: false,
            min_width_constraint: 0,
            max_width_constraint: 0,
            min_height_constraint: 0,
            max_height_constraint: 0,
        };

        let info = FlutterAddViewInfo {
            struct_size: std::mem::size_of::<FlutterAddViewInfo>(),
            view_id,
            view_metrics: &metrics,
            user_data: std::ptr::null_mut(),
            add_view_callback: Some(add_view_callback),
        };

        let res = unsafe { FlutterEngineAddView(self.handle, &info) };
        if res == FlutterEngineResult_kSuccess {
            Ok(())
        } else {
            Err(format!("FlutterEngineAddView failed with code {}", res))
        }
    }

    pub fn remove_view(&self, view_id: i64) {
        let info = FlutterRemoveViewInfo {
            struct_size: std::mem::size_of::<FlutterRemoveViewInfo>(),
            view_id,
            user_data: std::ptr::null_mut(),
            remove_view_callback: Some(remove_view_callback),
        };
        unsafe { FlutterEngineRemoveView(self.handle, &info) };
    }

    pub fn notify_low_memory_warning(&self) {
        unsafe {
            FlutterEngineNotifyLowMemoryWarning(self.handle);
        }
    }

    pub fn send_window_metrics(&self, view_id: i64, width: usize, height: usize, pixel_ratio: f64) {
        let metrics = FlutterWindowMetricsEvent {
            struct_size: std::mem::size_of::<FlutterWindowMetricsEvent>(),
            width,
            height,
            pixel_ratio,
            left: 0,
            top: 0,
            physical_view_inset_top: 0.0,
            physical_view_inset_right: 0.0,
            physical_view_inset_bottom: 0.0,
            physical_view_inset_left: 0.0,
            display_id: 0,
            view_id,
            has_constraints: false,
            min_width_constraint: 0,
            max_width_constraint: 0,
            min_height_constraint: 0,
            max_height_constraint: 0,
        };
        unsafe { FlutterEngineSendWindowMetricsEvent(self.handle, &metrics) };
    }

    pub fn send_pointer_event(&self, event: &FlutterPointerEvent) {
        unsafe { FlutterEngineSendPointerEvent(self.handle, event, 1) };
    }

    pub fn send_key_event(&self, event: &FlutterKeyEvent) {
        unsafe { FlutterEngineSendKeyEvent(self.handle, event, None, std::ptr::null_mut()) };
    }

    pub fn send_platform_message(&self, channel: &str, message: &[u8]) {
        let c_channel = CString::new(channel).unwrap();
        let msg = FlutterPlatformMessage {
            struct_size: std::mem::size_of::<FlutterPlatformMessage>(),
            channel: c_channel.as_ptr(),
            message: message.as_ptr(),
            message_size: message.len(),
            response_handle: std::ptr::null(),
        };
        unsafe { FlutterEngineSendPlatformMessage(self.handle, &msg) };
    }

    pub fn send_platform_message_response(
        &self,
        handle: *const FlutterPlatformMessageResponseHandle,
        data: &[u8],
    ) {
        if !handle.is_null() {
            unsafe {
                FlutterEngineSendPlatformMessageResponse(
                    self.handle,
                    handle,
                    data.as_ptr(),
                    data.len(),
                );
            }
        }
    }

    pub fn notify_displays(&self, displays: &[FlutterEngineDisplay]) {
        if displays.is_empty() {
            return;
        }
        unsafe {
            FlutterEngineNotifyDisplayUpdate(
                self.handle,
                FlutterEngineDisplaysUpdateType_kFlutterEngineDisplaysUpdateTypeStartup,
                displays.as_ptr(),
                displays.len(),
            );
        }
    }
}

impl Drop for FlutterEngineWrapper {
    fn drop(&mut self) {
        if !self.handle.is_null() {
            unsafe {
                FlutterEngineDeinitialize(self.handle);
                FlutterEngineShutdown(self.handle);
            }
        }
        if !self.aot_data.is_null() {
            unsafe {
                FlutterEngineCollectAOTData(self.aot_data);
            }
        }
    }
}
