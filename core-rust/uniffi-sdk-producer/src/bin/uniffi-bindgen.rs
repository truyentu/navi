#![forbid(unsafe_code)]

//! Minimal zero-clap `uniffi-bindgen` CLI for `M08 uniffi-sdk-producer`.
//! Resolves the frozen `contracts/uniffi/navi_core.udl` contract via `BindgenPathsLayer`
//! while extracting live scaffolding metadata from the compiled `navi_core` library.

use std::env;
use std::process::ExitCode;

use camino::Utf8PathBuf;
use uniffi_bindgen::bindings::{generate_with_bindgen_paths, GenerateOptions, TargetLanguage};
use uniffi_bindgen::{BindgenPaths, BindgenPathsLayer};

struct NaviCorePathsLayer {
    crate_root: Utf8PathBuf,
    udl_path: Utf8PathBuf,
}

impl BindgenPathsLayer for NaviCorePathsLayer {
    fn get_crate_root(&self, crate_name: &str) -> Option<Utf8PathBuf> {
        (crate_name == "navi_core").then(|| self.crate_root.clone())
    }

    fn get_udl_path(&self, crate_name: &str, udl_name: &str) -> Option<Utf8PathBuf> {
        (crate_name == "navi_core" && udl_name == "navi_core").then(|| self.udl_path.clone())
    }
}

fn parse_language(raw: &str) -> Result<TargetLanguage, String> {
    match raw.to_ascii_lowercase().as_str() {
        "swift" => Ok(TargetLanguage::Swift),
        "kotlin" => Ok(TargetLanguage::Kotlin),
        "python" => Ok(TargetLanguage::Python),
        "ruby" => Ok(TargetLanguage::Ruby),
        other => Err(format!("unsupported target language: {other}")),
    }
}

fn next_arg(args: &mut impl Iterator<Item = String>, flag: &str) -> Result<String, String> {
    args.next()
        .ok_or_else(|| format!("missing value for {flag}"))
}

fn run() -> Result<(), String> {
    let mut args = env::args().skip(1);
    let Some(subcmd) = args.next() else {
        return Err(
            "usage: uniffi-bindgen generate --language <swift|kotlin> --out-dir <dir> [--crate <name>] [--udl <path>] [--no-format] <source>"
                .into(),
        );
    };
    if subcmd != "generate" {
        return Err(format!("unsupported subcommand: {subcmd} (expected 'generate')"));
    }

    let mut languages = Vec::new();
    let mut out_dir: Option<Utf8PathBuf> = None;
    let mut config_override: Option<Utf8PathBuf> = None;
    let mut crate_filter: Option<String> = None;
    let mut udl_override: Option<Utf8PathBuf> = None;
    let mut source: Option<Utf8PathBuf> = None;
    let mut format = true;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--language" | "-l" => languages.push(parse_language(&next_arg(&mut args, &arg)?)?),
            "--out-dir" | "-o" => out_dir = Some(Utf8PathBuf::from(next_arg(&mut args, &arg)?)),
            "--config" | "-c" => {
                config_override = Some(Utf8PathBuf::from(next_arg(&mut args, &arg)?));
            }
            "--crate" => crate_filter = Some(next_arg(&mut args, &arg)?),
            "--udl" => udl_override = Some(Utf8PathBuf::from(next_arg(&mut args, &arg)?)),
            "--no-format" => format = false,
            "--library" => {}
            flag if flag.starts_with('-') => return Err(format!("unknown flag: {flag}")),
            pos => {
                if source.is_some() {
                    return Err(format!("unexpected extra positional argument: {pos}"));
                }
                source = Some(Utf8PathBuf::from(pos));
            }
        }
    }

    if languages.is_empty() {
        return Err("at least one --language <swift|kotlin> is required".into());
    }
    let out_dir = out_dir.ok_or_else(|| "--out-dir is required".to_owned())?;
    let source = source.ok_or_else(|| "source library or UDL path is required".to_owned())?;

    let crate_root = Utf8PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let udl_path = udl_override
        .unwrap_or_else(|| crate_root.join("../../contracts/uniffi/navi_core.udl"));
    if !udl_path.is_file() {
        return Err(format!("frozen UDL contract not found at {udl_path}"));
    }

    let mut paths = BindgenPaths::default();
    paths.add_layer(NaviCorePathsLayer {
        crate_root,
        udl_path,
    });

    let options = GenerateOptions {
        languages,
        source,
        out_dir,
        config_override,
        format,
        crate_filter,
        ..GenerateOptions::default()
    };

    generate_with_bindgen_paths(options, paths).map_err(|e| format!("{e:#}"))
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(msg) => {
            eprintln!("uniffi-bindgen error: {msg}");
            ExitCode::FAILURE
        }
    }
}
