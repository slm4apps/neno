//! Links the units with the C runtime into one program. For now this calls the system C compiler on the
//! runtime source (embedded in this tool) and the generated assembly. That needs `clang`/`cc` on the
//! machine; writing the executable directly (no C compiler needed) is a later step.
//! Model-emitted code is aarch64, so this machine must be aarch64 to run what it builds.

use crate::abi::Unit;
use crate::asm;
use std::{fs, path::{Path, PathBuf}, process::Command};

const RUNTIME_C: &str = include_str!("../../runtime/runtime.c");
const M3_INC: &str = include_str!("../../runtime/m3.inc");
const M5_INC: &str = include_str!("../../runtime/m5.inc");
const M6_INC: &str = include_str!("../../runtime/m6.inc");
const OPS_H: &str = include_str!("ops_gen.h");

/// Hash of the runtime source that is embedded in this shell and compiled into every program: runtime.c, m3.inc,
/// m5.inc, m6.inc and ops_gen.h, in that order. Reproduce it from a checkout with
/// `cat runtime/runtime.c runtime/m3.inc runtime/m5.inc runtime/m6.inc shell/src/ops_gen.h | shasum -a 256`.
pub fn runtime_hash() -> String {
    crate::sha256::hex_of_parts(&[RUNTIME_C.as_bytes(), M3_INC.as_bytes(), M5_INC.as_bytes(), M6_INC.as_bytes(), OPS_H.as_bytes()])
}

/// Files the program serves (`serve the files in "folder"`): URL path, bytes. The shell places them as data.
pub type Files = Vec<(String, Vec<u8>)>;

fn content_type(path: &str) -> &'static str {
    match path.rsplit('.').next().unwrap_or("") {
        "html" | "htm" => "text/html; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "js" | "mjs" => "text/javascript; charset=utf-8",
        "json" => "application/json",
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "ico" => "image/x-icon",
        "txt" => "text/plain; charset=utf-8",
        "woff2" => "font/woff2",
        _ => "application/octet-stream",
    }
}

fn files_c(files: &Files) -> String {
    let mut s = String::from("struct nfile { const char *path, *type; const unsigned char *data; unsigned long len; };\n");
    for (i, (_, b)) in files.iter().enumerate() {
        s.push_str(&format!("static const unsigned char f{i}[] = {{"));
        for (k, x) in b.iter().enumerate() {
            if k % 32 == 0 { s.push('\n'); }
            s.push_str(&format!("{x},"));
        }
        s.push_str("0};\n");
    }
    s.push_str("const struct nfile neno_files[] = {\n");
    for (i, (p, b)) in files.iter().enumerate() {
        s.push_str(&format!("  {{\"{}\", \"{}\", f{i}, {}}},\n", p.replace('\\', "\\\\").replace('\"', "\\\""), content_type(p), b.len()));
    }
    s.push_str("  {0, 0, 0, 0}};\n");
    s.push_str(&format!("const long neno_file_count = {};\n", files.len()));
    s
}

/// A new private folder under the system temp folder: random name, mode 0700, and it must not exist already (std Rust has no
/// mkdtemp, so this tries `create_dir` on random names). Another user cannot pre-create it or swap the files inside.
pub fn fresh_dir(prefix: &str) -> Result<PathBuf, String> {
    use std::io::Read;
    let mut last = String::new();
    for attempt in 0..100u32 {
        let mut b = [0u8; 8];
        let ok = fs::File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut b)).is_ok();
        if !ok {
            // no random device: time, process id and the attempt number still make the name hard to guess and unique
            let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0);
            b = ((t as u64) ^ ((std::process::id() as u64) << 32) ^ (attempt as u64).wrapping_mul(0x9e3779b97f4a7c15)).to_le_bytes();
        }
        let name: String = b.iter().map(|x| format!("{x:02x}")).collect();
        let dir = std::env::temp_dir().join(format!("{prefix}-{name}"));
        let mut builder = fs::DirBuilder::new();
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            builder.mode(0o700);
        }
        match builder.create(&dir) {
            Ok(()) => return Ok(dir),
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => last = e.to_string(),
            Err(e) => return Err(format!("{}: {e}", dir.display())),
        }
    }
    Err(format!("could not create a private temporary folder: {last}"))
}

/// What the program is built for. The model writes arm64 code, so every target is an arm64 one.
#[derive(Clone, Copy, PartialEq)]
enum Target {
    Macos,
    LinuxArm64,
    AndroidArm64,
}

/// NENO_TARGET (set from --target): android-arm64, linux-arm64, else this machine's own kind (macOS, else linux-arm64).
fn target() -> Target {
    match std::env::var("NENO_TARGET").unwrap_or_default().as_str() {
        "android-arm64" => Target::AndroidArm64,
        "linux-arm64" => Target::LinuxArm64,
        _ if cfg!(target_os = "macos") => Target::Macos,
        _ => Target::LinuxArm64,
    }
}

/// A C compiler to run: the program and the arguments that come first (Zig is `zig cc -target aarch64-linux-musl`).
struct Cc {
    prog: String,
    pre: Vec<String>,
    zig: bool,
}

impl Cc {
    fn command(&self) -> Command {
        let mut c = Command::new(&self.prog);
        c.args(&self.pre);
        // Zig keeps its own compiled parts (the C library for the target) in a cache: keep it with Neno's, so that
        // removing ~/.neno removes it too
        if self.zig && std::env::var_os("ZIG_GLOBAL_CACHE_DIR").is_none() {
            if let Some(d) = crate::cache::dir() {
                c.env("ZIG_GLOBAL_CACHE_DIR", d.join("zig"));
            }
        }
        c
    }
}

fn file_stem_is(path: &str, name: &str) -> bool {
    Path::new(path).file_stem().map(|s| s.to_string_lossy().eq_ignore_ascii_case(name)).unwrap_or(false)
}

fn zig_cc(prog: String) -> Cc {
    Cc { prog, pre: vec!["cc".into(), "-target".into(), "aarch64-linux-musl".into()], zig: true }
}

/// The C compiler for a Linux program: NENO_CC (--cc), else the Zig that the installer put in NENO_HOME/tools/zig, else
/// `zig` on the PATH, else the system `cc` when this machine is itself a Linux arm64 one.
fn find_linux_cc(explicit: &str) -> Result<Cc, String> {
    let exe = if cfg!(windows) { "zig.exe" } else { "zig" };
    if !explicit.is_empty() {
        return Ok(if file_stem_is(explicit, "zig") { zig_cc(explicit.to_string()) } else { Cc { prog: explicit.to_string(), pre: vec!["-static".into()], zig: false } });
    }
    if let Some(h) = crate::cache::home_dir() {
        let z = h.join("tools/zig").join(exe);
        if z.is_file() {
            return Ok(zig_cc(z.display().to_string()));
        }
    }
    if let Some(path) = std::env::var_os("PATH") {
        for d in std::env::split_paths(&path) {
            let z = d.join(exe);
            if z.is_file() {
                return Ok(zig_cc(z.display().to_string()));
            }
        }
    }
    if cfg!(all(target_os = "linux", target_arch = "aarch64")) {
        return Ok(Cc { prog: "cc".into(), pre: vec!["-static".into()], zig: false });
    }
    Err("neno build needs a C compiler to link the program: run the installer again (it fetches Zig into ~/.neno/tools/zig), or pass --cc PATH/TO/zig".to_string())
}

/// The compiler's own version text, part of the object cache key (an updated compiler never reuses an older one's object).
fn cc_version_text(cc: &Cc) -> Vec<u8> {
    let mut c = Command::new(&cc.prog);
    if cc.zig { c.arg("version"); } else { c.arg("--version"); }
    c.output().map(|o| o.stdout).unwrap_or_default()
}

fn tail_of(b: &[u8]) -> String {
    let err = String::from_utf8_lossy(b);
    err.chars().rev().take(600).collect::<Vec<_>>().into_iter().rev().collect::<String>()
}

pub fn link_with(units: &[Unit], out: &Path, files: &Files) -> Result<(), String> {
    // NENO_TARGET=android-arm64 builds an ELF app for an Android phone from any host: NENO_CC is the NDK clang
    // (aarch64-linux-android<api>-clang) and NENO_SQLITE_C the SQLite amalgamation's sqlite3.c (compiled in, no -lsqlite3).
    // linux-arm64 (the default on Linux and Windows) is the same kind of ELF with musl: NENO_CC is Zig or an aarch64 Linux gcc.
    let tgt = target();
    let android = tgt == Target::AndroidArm64;
    let elf = tgt != Target::Macos;
    let macho = !elf;
    let mut sqlite_c = std::env::var("NENO_SQLITE_C").unwrap_or_default();
    if elf && sqlite_c.is_empty() {
        sqlite_c = find_sqlite_c().unwrap_or_default();
    }
    let cc_explicit = std::env::var("NENO_CC").unwrap_or_default();
    let cc: Cc = if android {
        let c = if cc_explicit.is_empty() { find_ndk_clang().unwrap_or_default() } else { cc_explicit };
        if c.is_empty() {
            return Err("--target android-arm64 needs the Android NDK: install it (sdkmanager \"ndk;27.3.13750724\") or pass --cc PATH to aarch64-linux-android30-clang (or set ANDROID_NDK_HOME)".to_string());
        }
        Cc { prog: c, pre: vec![], zig: false }
    } else if macho {
        Cc { prog: "clang".into(), pre: vec!["-arch".into(), "arm64".into()], zig: false }
    } else {
        find_linux_cc(&cc_explicit)?
    };
    if elf && sqlite_c.is_empty() {
        return Err("--target needs the SQLite amalgamation: the installer puts it in ~/.neno/vendor/sqlite3.c; or download sqlite-amalgamation from sqlite.org and pass --sqlite-c PATH/sqlite3.c".to_string());
    }
    let dir = fresh_dir("neno-build")?;
    let res = (|| {
        fs::write(dir.join("units.s"), asm::emit(units, macho)).map_err(|e| e.to_string())?;
        fs::write(dir.join("ops_gen.h"), OPS_H).map_err(|e| e.to_string())?;
        fs::write(dir.join("runtime.c"), RUNTIME_C).map_err(|e| e.to_string())?;
        fs::write(dir.join("m3.inc"), M3_INC).map_err(|e| e.to_string())?;
        fs::write(dir.join("m5.inc"), M5_INC).map_err(|e| e.to_string())?;
        fs::write(dir.join("m6.inc"), M6_INC).map_err(|e| e.to_string())?;
        let sqlite_inc = Path::new(&sqlite_c).parent().map(|d| d.display().to_string()).unwrap_or_default();
        let cc_version = cc_version_text(&cc);
        let kind: &[u8] = match tgt { Target::Macos => b"macos", Target::LinuxArm64 => b"linux", Target::AndroidArm64 => b"android" };
        // A C source that is compiled once and kept as an object file (per its text, compiler and target); a build then
        // only assembles units.s (and files.c) and links. A cache miss compiles as before.
        let cached_obj = |src: &Path, tag: &str, extra: &[String], texts: &[&[u8]]| -> Result<PathBuf, String> {
            // the key holds the compiler's own version text, so an updated compiler never reuses an object an older one made
            let mut parts: Vec<&[u8]> = texts.to_vec();
            parts.extend([cc.prog.as_bytes(), &cc_version, std::env::consts::ARCH.as_bytes(), kind, b"O2"]);
            let flags = extra.join(" ");
            parts.push(flags.as_bytes());
            let key = crate::cache::fnv64(&parts);
            let cached = crate::cache::dir().map(|d| d.join(format!("{tag}-{key:016x}.o")));
            match cached {
                Some(p) if p.is_file() => Ok(p),
                other => {
                    let tmp_obj = dir.join(format!("{tag}.o"));
                    let mut c = cc.command();
                    c.args(["-O2", "-c"]).args(extra).arg(format!("-I{}", dir.display())).arg(src).arg("-o").arg(&tmp_obj);
                    let r = c.output().map_err(|e| format!("could not run the C compiler: {e}"))?;
                    if !r.status.success() {
                        return Err(format!("linking failed: {}", tail_of(&r.stderr)));
                    }
                    Ok(match other {
                        Some(p) => {
                            if let Ok(b) = fs::read(&tmp_obj) {
                                crate::cache::write_atomic(&p, &b);
                            }
                            if p.is_file() { p } else { tmp_obj }
                        }
                        None => tmp_obj,
                    })
                }
            }
        };
        let mut rt_flags: Vec<String> = vec!["-Wall".into()];
        if elf {
            rt_flags.push(format!("-I{sqlite_inc}"));
        }
        let runtime_obj = cached_obj(&dir.join("runtime.c"), "runtime", &rt_flags, &[RUNTIME_C.as_bytes(), OPS_H.as_bytes(), M3_INC.as_bytes(), M5_INC.as_bytes(), M6_INC.as_bytes()])?;
        let sqlite_obj = if elf {
            let flags: Vec<String> = ["-DSQLITE_THREADSAFE=0", "-DSQLITE_OMIT_LOAD_EXTENSION", "-DSQLITE_OMIT_SHARED_CACHE"].iter().map(|s| s.to_string()).collect();
            let text = fs::read(&sqlite_c).map_err(|e| format!("cannot read {sqlite_c}: {e}"))?;
            Some(cached_obj(Path::new(&sqlite_c), "sqlite", &flags, &[&text])?)
        } else {
            None
        };
        let mut cmd = cc.command();
        cmd.args(["-O2", "-Wall"]).arg(format!("-I{}", dir.display()));
        if !files.is_empty() {
            fs::write(dir.join("files.c"), files_c(files)).map_err(|e| e.to_string())?;
            cmd.arg(dir.join("files.c"));
        }
        cmd.arg(&runtime_obj).arg(dir.join("units.s"));
        match &sqlite_obj {
            Some(o) => {
                cmd.arg(o).arg("-lm");
            }
            None => {
                cmd.arg("-lsqlite3");   // storage of M3 (macOS has the system SQLite)
            }
        }
        if tgt == Target::LinuxArm64 {
            cmd.arg("-s");   // no debug info: it holds this build's temporary folder name, and the program must be the same bytes every time
        }
        cmd.arg("-o").arg(out);
        let r = cmd.output().map_err(|e| format!("could not run the C compiler: {e}"))?;
        if !r.status.success() {
            return Err(format!("linking failed: {}", tail_of(&r.stderr)));
        }
        Ok(())
    })();
    let _ = fs::remove_dir_all(&dir);
    res
}

/// The NDK's arm64 clang: ANDROID_NDK_HOME, else the newest ndk folder under ANDROID_HOME or the usual SDK places.
fn find_ndk_clang() -> Option<String> {
    let mut roots: Vec<PathBuf> = Vec::new();
    if let Ok(p) = std::env::var("ANDROID_NDK_HOME") {
        roots.push(PathBuf::from(p));
    }
    let mut sdks: Vec<PathBuf> = Vec::new();
    for v in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
        if let Ok(p) = std::env::var(v) {
            sdks.push(PathBuf::from(p));
        }
    }
    if let Ok(h) = std::env::var("HOME") {
        sdks.push(PathBuf::from(&h).join("Library/Android/sdk"));
        sdks.push(PathBuf::from(&h).join("Android/Sdk"));
    }
    for sdk in sdks {
        if let Ok(rd) = fs::read_dir(sdk.join("ndk")) {
            let mut v: Vec<PathBuf> = rd.filter_map(|e| e.ok()).map(|e| e.path()).collect();
            v.sort();
            v.reverse();
            roots.extend(v);
        }
    }
    for r in roots {
        if let Ok(rd) = fs::read_dir(r.join("toolchains/llvm/prebuilt")) {
            for host in rd.filter_map(|e| e.ok()) {
                let c = host.path().join("bin/aarch64-linux-android30-clang");
                if c.is_file() {
                    return Some(c.display().to_string());
                }
            }
        }
    }
    None
}

/// sqlite3.c from the SQLite amalgamation: ~/.neno/vendor (or NENO_HOME/vendor).
fn find_sqlite_c() -> Option<String> {
    let c = crate::cache::home_dir()?.join("vendor/sqlite3.c");
    if c.is_file() { Some(c.display().to_string()) } else { None }
}
