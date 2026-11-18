//! CLI definitions and help generator for shellhost.
//!
//! Governing rule: All user-influenceable commands, flags, and environment variables
//! are listed in the help page, and nothing else exists.

use std::path::PathBuf;
use clap::{Args, CommandFactory, Parser, Subcommand, ValueEnum};

use crate::env::SANCTIONED_ENV_VARS;
use crate::render::RendererType;

#[derive(Parser, Debug, Clone)]
#[command(
    name = "shellhost",
    about = "zero-monolith Flutter shell host for Wayland",
    version = crate::env::CARGO_PKG_VERSION,
    disable_help_flag = true,
    disable_version_flag = true,
    disable_help_subcommand = true,
)]
pub struct Cli {
    /// print help
    #[arg(long, action = clap::ArgAction::Help)]
    pub help: Option<bool>,

    /// print version
    #[arg(long, action = clap::ArgAction::Version)]
    pub version: Option<bool>,

    #[command(subcommand)]
    pub command: Option<Commands>,
}

#[derive(Subcommand, Debug, Clone, PartialEq, Eq)]
pub enum Commands {
    /// run a Flutter shell application
    #[command(disable_help_flag = true)]
    Run(RunArgs),

    /// build an AOT bundle from a Flutter project directory
    #[command(disable_help_flag = true)]
    Build(BuildArgs),

    /// reload the running instance (jit hot-reloads, aot restarts)
    #[command(disable_help_flag = true)]
    Reload(EmptyArgs),

    /// stop the running shellhost instance
    #[command(disable_help_flag = true)]
    Stop(EmptyArgs),

    /// print this message or the help of the given subcommand(s)
    #[command(disable_help_flag = true)]
    Help {
        /// command name to display help for
        command: Option<String>,
    },
}

#[derive(Args, Debug, Clone, PartialEq, Eq, Default)]
pub struct EmptyArgs {
    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,
}

#[derive(Args, Debug, Clone, PartialEq, Eq)]
pub struct RunArgs {
    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,

    /// path to Flutter project directory or built bundle directory
    pub path: PathBuf,

    /// execution mode: jit (dev) or aot (release)
    #[arg(long, value_enum)]
    pub mode: Option<Mode>,

    /// reload automatically when Dart files change (jit only)
    #[arg(long)]
    pub watch: bool,

    /// renderer backend: auto or software (default: auto)
    #[arg(long, value_enum, default_value = "auto")]
    pub renderer: RendererType,

    /// enable verbose logging (DEBUG)
    #[arg(long)]
    pub verbose: bool,

    /// enable debug logging (TRACE)
    #[arg(long)]
    pub debug: bool,
}

#[derive(Args, Debug, Clone, PartialEq, Eq)]
pub struct BuildArgs {
    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,

    /// Flutter project directory
    pub project_dir: PathBuf,

    /// the output directory must be missing, empty, or a previous shellhost bundle (which is replaced)
    pub output_dir: PathBuf,

    /// enable verbose logging (DEBUG)
    #[arg(long)]
    pub verbose: bool,

    /// enable debug logging (TRACE)
    #[arg(long)]
    pub debug: bool,
}

#[derive(Copy, Clone, PartialEq, Eq, ValueEnum, Debug)]
pub enum Mode {
    Jit,
    Aot,
}

impl Mode {
    pub fn as_str(&self) -> &'static str {
        match self {
            Mode::Jit => "jit",
            Mode::Aot => "aot",
        }
    }
}

/// Builds the extra Environment and Exit codes sections dynamically from the static table.
pub fn build_after_help(is_root: bool) -> String {
    let mut out = String::new();

    if is_root {
        out.push_str("Environment:\n");
        let max_len = SANCTIONED_ENV_VARS
            .iter()
            .map(|v| v.name.len())
            .max()
            .unwrap_or(15);
        for var in SANCTIONED_ENV_VARS {
            out.push_str(&format!(
                "  {:<width$}  {}\n",
                var.name,
                var.description,
                width = max_len
            ));
        }
        out.push('\n');
    }

    out.push_str("Exit codes:\n");
    out.push_str("  0  success\n");
    out.push_str("  1  runtime or validation failure (path, permission, environment, engine, build)\n");
    out.push_str("  2  usage error (syntax, flags, arg count)\n");

    out
}

/// Creates a clap::Command configured with all help text and extra sections.
pub fn build_cli_command() -> clap::Command {
    let mut cmd = Cli::command();

    let root_after = build_after_help(true);
    cmd = cmd.after_help(root_after);

    let subcommands: Vec<String> = cmd.get_subcommands().map(|s| s.get_name().to_string()).collect();
    for sub_name in subcommands {
        let sub_after = build_after_help(false);
        cmd = cmd.mut_subcommand(&sub_name, |sub| sub.after_help(sub_after));
    }

    cmd
}

/// Parses CLI arguments using the configured command.
pub fn parse_cli<I, T>(itr: I) -> Result<Cli, clap::Error>
where
    I: IntoIterator<Item = T>,
    T: Into<std::ffi::OsString> + Clone,
{
    let cmd = build_cli_command();
    let matches = cmd.try_get_matches_from(itr)?;
    <Cli as clap::FromArgMatches>::from_arg_matches(&matches)
}

/// Renders the general help text to string.
pub fn render_general_help() -> String {
    let mut cmd = build_cli_command();
    cmd.render_help().to_string()
}

/// Renders subcommand help text to string.
pub fn render_subcommand_help(name: &str) -> Option<String> {
    let mut cmd = build_cli_command();
    cmd.find_subcommand_mut(name).map(|sub| sub.render_help().to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_run_help() {
        let err = parse_cli(["shellhost", "run", "--help"]).unwrap_err();
        assert_eq!(err.kind(), clap::error::ErrorKind::DisplayHelp);
        let help_text = err.render().to_string();
        assert!(help_text.contains("reload automatically when Dart files change (jit only)"));
        assert!(help_text.contains("Exit codes:"));

        let err2 = parse_cli(["shellhost", "-h"]).unwrap_err();
        assert_eq!(err2.kind(), clap::error::ErrorKind::UnknownArgument);

        let err3 = parse_cli(["shellhost", "-V"]).unwrap_err();
        assert_eq!(err3.kind(), clap::error::ErrorKind::UnknownArgument);

        let err4 = parse_cli(["shellhost", "--version"]).unwrap_err();
        assert_eq!(err4.kind(), clap::error::ErrorKind::DisplayVersion);

        let err5 = parse_cli(["shellhost", "run", "-h"]).unwrap_err();
        assert_eq!(err5.kind(), clap::error::ErrorKind::UnknownArgument);
    }

    #[test]
    fn test_argument_matrix() {
        // Unknown flags
        assert!(parse_cli(["shellhost", "run", "examples/spike", "--force"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "--hot-reload"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "--engine-dir", "foo"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "--target", "foo"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "-o", "out"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "-w"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "-r", "software"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "-v"]).is_err());
        assert!(parse_cli(["shellhost", "run", "examples/spike", "-d"]).is_err());

        // Flags on wrong commands
        assert!(parse_cli(["shellhost", "reload", "--verbose"]).is_err());
        assert!(parse_cli(["shellhost", "reload", "--debug"]).is_err());
        assert!(parse_cli(["shellhost", "reload", "--watch"]).is_err());
        assert!(parse_cli(["shellhost", "stop", "--verbose"]).is_err());
        assert!(parse_cli(["shellhost", "stop", "--watch"]).is_err());
        assert!(parse_cli(["shellhost", "build", "proj", "out", "--watch"]).is_err());
        assert!(parse_cli(["shellhost", "build", "proj", "out", "--renderer", "software"]).is_err());

        // Missing positional arguments
        assert!(parse_cli(["shellhost", "run"]).is_err());
        assert!(parse_cli(["shellhost", "build"]).is_err());
        assert!(parse_cli(["shellhost", "build", "proj"]).is_err());

        // Extra positional arguments
        assert!(parse_cli(["shellhost", "run", "path1", "path2"]).is_err());
        assert!(parse_cli(["shellhost", "build", "proj", "out", "extra"]).is_err());
        assert!(parse_cli(["shellhost", "reload", "extra"]).is_err());
        assert!(parse_cli(["shellhost", "stop", "extra"]).is_err());

        // Unknown commands
        assert!(parse_cli(["shellhost", "fetch"]).is_err());
        assert!(parse_cli(["shellhost", "fetch-engine"]).is_err());
        assert!(parse_cli(["shellhost", "foobar"]).is_err());

        // Both --verbose and --debug allowed
        let cli = parse_cli(["shellhost", "run", "examples/spike", "--verbose", "--debug"]).unwrap();
        match cli.command {
            Some(Commands::Run(args)) => {
                assert!(args.verbose);
                assert!(args.debug);
            }
            _ => panic!("expected Commands::Run"),
        }
    }

    #[test]
    fn test_help_contains_environment_section() {
        let help = render_general_help();
        assert!(help.contains("Environment:"));
        assert!(help.contains("PATH"));
        assert!(help.contains("WAYLAND_DISPLAY"));
        assert!(help.contains("XDG_RUNTIME_DIR"));
    }

    #[test]
    fn test_help_contains_exit_codes_section() {
        let help = render_general_help();
        assert!(help.contains("Exit codes:"));
        assert!(help.contains("0  success"));
        assert!(help.contains("1  runtime or validation failure"));
        assert!(help.contains("2  usage error"));
    }

    #[test]
    fn test_subcommand_help() {
        let run_help = render_subcommand_help("run").expect("run help should exist");
        assert!(run_help.contains("reload automatically when Dart files change (jit only)"));
        assert!(run_help.contains("Exit codes:"));

        let build_help = render_subcommand_help("build").expect("build help should exist");
        assert!(build_help.contains("the output directory must be missing, empty, or a previous shellhost bundle"));
    }
}
