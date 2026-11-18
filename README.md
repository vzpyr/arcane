# shellhost

A zero-monolith Flutter shell host for Wayland written in Rust.

## CLI Reference

```
zero-monolith Flutter shell host for Wayland

Usage: shellhost [COMMAND]

Commands:
  run     run a Flutter shell application
  build   build an AOT bundle from a Flutter project directory
  reload  reload the running instance (jit hot-reloads, aot restarts)
  stop    stop the running shellhost instance
  help    print this message or the help of the given subcommand(s)

Options:
      --help     print help
      --version  print version

Environment:
  PATH             directories to scan when resolving the 'flutter' executable
  WAYLAND_DISPLAY  name of the Wayland display socket to connect to
  XDG_RUNTIME_DIR  base directory for runtime files, locks, and IPC sockets

Exit codes:
  0  success
  1  runtime or validation failure (path, permission, environment, engine, build)
  2  usage error (syntax, flags, arg count)
```

### Commands

#### `shellhost run <path> [OPTIONS]`
Run a Flutter shell application.

```
Arguments:
  <PATH>  path to Flutter project directory or built bundle directory

Options:
      --help                 print help
      --mode <MODE>          execution mode: jit (dev) or aot (release) [possible values: jit, aot]
      --watch                reload automatically when Dart files change (jit only)
      --renderer <RENDERER>  renderer backend: auto or software (default: auto) [default: auto] [possible values: auto, software]
      --verbose              enable verbose logging (DEBUG)
      --debug                enable debug logging (TRACE)
```

#### `shellhost build <project-dir> <output-dir> [OPTIONS]`
Build an AOT bundle from a Flutter project directory. The output directory must be missing, empty, or a previous shellhost bundle (which is replaced).

```
Arguments:
  <PROJECT_DIR>  Flutter project directory
  <OUTPUT_DIR>   the output directory must be missing, empty, or a previous shellhost bundle (which is replaced)

Options:
      --help     print help
      --verbose  enable verbose logging (DEBUG)
      --debug    enable debug logging (TRACE)
```

#### `shellhost reload`
Reload the running instance (jit hot-reloads, aot restarts).

```
Options:
      --help  print help
```

#### `shellhost stop`
Stop the running shellhost instance.

```
Options:
      --help  print help
```

---

## Verification & Testing

```bash
# Rust linter (zero warnings enforced)
cargo clippy -- -D warnings

# Rust unit and integration tests
cargo test

# Dart package unit tests
cd packages/shellhost && flutter test && cd ../..

# Flutter analyzer
flutter analyze packages/shellhost examples/spike
```
