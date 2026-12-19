//! `neno lint FILE [--write]`: the linter, a program written in Neno (plugins02/lint.neno). It corrects capitals and spaces, which cannot change the meaning, and asks about words that look misspelled.
//! Text in, text out: it takes no part in compiling.
use std::{fs, io::Write, process::Command, process::Stdio};

#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
const LINT: &[u8] = include_bytes!("../assets/lint-macos-arm64");
#[cfg(all(any(target_os = "linux", target_os = "android"), target_arch = "aarch64"))]
const LINT: &[u8] = include_bytes!("../assets/lint-linux-arm64");
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
const LINT: &[u8] = include_bytes!("../assets/lint-linux-x86");
#[cfg(not(any(
    all(target_os = "macos", target_arch = "aarch64"),
    all(any(target_os = "linux", target_os = "android"), target_arch = "aarch64"),
    all(target_os = "linux", target_arch = "x86_64")
)))]
const LINT: &[u8] = &[];

/// The corrected text and what was seen, one line each.
pub fn lint(source: &str) -> Result<(String, String), String> {
    if LINT.is_empty() {
        return Err("the linter has no version for this system yet".into());
    }
    let path = crate::boxy::put("lint", LINT)?;
    let mut p = Command::new(path).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn().map_err(|e| format!("the linter did not start: {e}"))?;
    let mut input = p.stdin.take().ok_or("the linter takes no input")?;
    input.write_all(source.as_bytes()).map_err(|e| format!("the linter stopped: {e}"))?; // it reads everything before it writes
    drop(input);
    let out = p.wait_with_output().map_err(|e| e.to_string())?;
    let text = String::from_utf8(out.stdout).map_err(|_| "the linter gave back damaged text; your file is unchanged")?;
    // only words change, spaces go and a bare decimal gets quote marks: text that is much shorter means that the linter failed
    let bare = |s: &str| s.chars().filter(|c| !c.is_whitespace() && *c != '"').count();   // a decimal gets quote marks around it, nothing else is added
    if !out.status.success() || bare(&text) != bare(source) {
        return Err("the linter did not finish; your file is unchanged".into());
    }
    Ok((text, String::from_utf8_lossy(&out.stderr).to_string()))
}

/// Shows what it saw; `--write` puts the corrected text in the file.
pub fn command(args: &[String]) -> Result<i32, String> {
    let write = args.iter().any(|a| a == "--write");
    let files: Vec<&String> = args.iter().filter(|a| *a != "--write").collect();
    let [file] = files[..] else { return Err("did you mean: neno lint FILE.neno [--write]".into()) };
    let source = fs::read_to_string(file).map_err(|e| format!("{file}: {e}"))?;
    let (text, seen) = lint(&source)?;
    for l in seen.lines() {
        match (l.strip_prefix("fixed "), write) {
            (Some(rest), false) => println!("line {rest}   (--write makes this change)"),
            (Some(rest), true) => println!("line {rest}   changed"),
            _ => println!("line {}", l.strip_prefix("ask ").unwrap_or(l)),
        }
    }
    if seen.is_empty() {
        println!("{file}: nothing to correct");
    }
    if write && text != source {
        let tmp = format!("{file}.lint");
        fs::write(&tmp, &text).and_then(|_| fs::rename(&tmp, file)).map_err(|e| format!("{file}: {e}"))?;
    }
    Ok(0)
}
