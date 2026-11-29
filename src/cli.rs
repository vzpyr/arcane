use clap::{Args, CommandFactory, Parser, Subcommand, ValueEnum};
use std::path::PathBuf;

use crate::env::SANCTIONED_ENV_VARS;
use crate::render::RendererType;

#[derive(Parser, Debug, Clone)]
#[command(
    name = "arcane",
    about = "Zero-monolith Flutter shell host for Wayland",
    version,
    disable_help_flag = true,
    disable_version_flag = true,
    disable_help_subcommand = true
)]
pub struct Cli {
    #[arg(long, action = clap::ArgAction::Help)]
    pub help: Option<bool>,

    #[arg(long, action = clap::ArgAction::Version)]
    pub version: Option<bool>,

    #[command(subcommand)]
    pub command: Option<Commands>,
}

#[derive(Subcommand, Debug, Clone, PartialEq, Eq)]
pub enum Commands {
    #[command(disable_help_flag = true)]
    Build(BuildArgs),

    #[command(disable_help_flag = true)]
    Reload(EmptyArgs),

    #[command(disable_help_flag = true)]
    Run(RunArgs),

    #[command(disable_help_flag = true)]
    Send(SendArgs),

    #[command(disable_help_flag = true)]
    Stop(EmptyArgs),
}

#[derive(Args, Debug, Clone, PartialEq, Eq)]
pub struct SendArgs {
    pub message: String,

    pub payload: Option<String>,

    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,
}

#[derive(Args, Debug, Clone, PartialEq, Eq, Default)]
pub struct EmptyArgs {
    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,
}

#[derive(Args, Debug, Clone, PartialEq, Eq)]
pub struct RunArgs {
    pub path: PathBuf,

    #[arg(long)]
    pub debug: bool,

    #[arg(
        long,
        value_name = "DIR",
        help = "custom Flutter engine directory to load instead of the cached engine"
    )]
    pub engine: Option<PathBuf>,

    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,

    #[arg(long, value_enum)]
    pub mode: Option<Mode>,

    #[arg(long, value_enum, default_value = "auto")]
    pub renderer: RendererType,

    #[arg(
        long,
        value_name = "DIR",
        help = "Flutter SDK root to use instead of resolving 'flutter' from PATH"
    )]
    pub sdk: Option<PathBuf>,

    #[arg(long)]
    pub verbose: bool,

    #[arg(long)]
    pub watch: bool,
}

#[derive(Args, Debug, Clone, PartialEq, Eq)]
pub struct BuildArgs {
    pub project_dir: PathBuf,

    pub output_dir: PathBuf,

    #[arg(long)]
    pub debug: bool,

    #[arg(
        long,
        value_name = "DIR",
        help = "custom AOT Flutter engine directory to use instead of the cached engine"
    )]
    pub engine: Option<PathBuf>,

    #[arg(long, action = clap::ArgAction::Help, help = "print help")]
    pub help: Option<bool>,

    #[arg(
        long,
        value_name = "DIR",
        help = "Flutter SDK root to use instead of resolving 'flutter' from PATH"
    )]
    pub sdk: Option<PathBuf>,

    #[arg(long)]
    pub verbose: bool,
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
    out.push_str(
        "  1  runtime or validation failure (path, permission, environment, engine, build)\n",
    );
    out.push_str("  2  usage error (syntax, flags, arg count)\n");

    out
}

pub fn build_cli_command() -> clap::Command {
    let mut cmd = Cli::command();

    let root_after = build_after_help(true);
    cmd = cmd.after_help(root_after);

    let subcommands: Vec<String> = cmd
        .get_subcommands()
        .map(|s| s.get_name().to_string())
        .collect();
    for sub_name in subcommands {
        let sub_after = build_after_help(false);
        cmd = cmd.mut_subcommand(&sub_name, |sub| sub.after_help(sub_after));
    }

    cmd
}

pub fn parse_cli<I, T>(itr: I) -> Result<Cli, clap::Error>
where
    I: IntoIterator<Item = T>,
    T: Into<std::ffi::OsString> + Clone,
{
    let cmd = build_cli_command();
    let matches = cmd.try_get_matches_from(itr)?;
    <Cli as clap::FromArgMatches>::from_arg_matches(&matches)
}

pub fn render_general_help() -> String {
    let mut cmd = build_cli_command();
    cmd.render_help().to_string()
}

pub fn render_subcommand_help(name: &str) -> Option<String> {
    let mut cmd = build_cli_command();
    cmd.find_subcommand_mut(name)
        .map(|sub| sub.render_help().to_string())
}
