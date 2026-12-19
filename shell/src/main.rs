//! `neno`: the compiler shell. No Python and no other dependency.
//!
//!   neno build FILE.neno [-o OUT] [--model WEIGHTS.nmw]       compile with the model into one program
//!   neno run   FILE.neno [--model WEIGHTS.nmw] [--time SECS]  build, then run it in the sandbox
//!   neno new NAME                                             create the folder NAME with a small working project
//!   neno selftest WEIGHTS.nmw GOLDEN                          engine is identical to PyTorch on golden cases
//!   neno info WEIGHTS.nmw                                     model shape and size
//!   neno help | --help | --version                            usage (exit 0) and version
//!
//! The model is given by --model or the NENO_MODEL environment variable. The shell splits the source,
//! builds the context line, asks the model for each block, validates what it emitted, checks its strings
//! against the source, then places the units and links them. It never chooses a byte of app code.

mod abi;
mod abi_table;
mod asm;
mod boxy;
mod cache;
mod check;
mod engine;
mod format;
mod link;
mod native02;
mod lint;
mod sha256;
mod lines;
mod plugins;
mod runtime_cmd;
mod source;
mod testcmd;
mod validate;

use engine::Model;
use format::Output;
use std::{env, fs, path::PathBuf, process, process::Child, process::Command, time::Instant};

fn u32_at(b: &[u8], at: &mut usize) -> Result<usize, String> {
    if *at + 4 > b.len() {
        return Err("golden file is too short".into());
    }
    let v = u32::from_le_bytes([b[*at], b[*at + 1], b[*at + 2], b[*at + 3]]) as usize;
    *at += 4;
    Ok(v)
}

fn tokens_at(b: &[u8], at: &mut usize, n: usize) -> Result<Vec<usize>, String> {
    if *at + 2 * n > b.len() {
        return Err("golden file is too short".into());
    }
    let v = b[*at..*at + 2 * n].chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]]) as usize).collect();
    *at += 2 * n;
    Ok(v)
}

fn selftest(weights: &str, golden: &str) -> Result<bool, String> {
    let model = Model::load(weights)?;
    let g = fs::read(golden).map_err(|e| format!("{golden}: {e}"))?;
    let mut at = 0;
    let n = u32_at(&g, &mut at)?;
    let (mut ok, mut tokens) = (0, 0);
    let t0 = Instant::now();
    for i in 0..n {
        let plen = u32_at(&g, &mut at)?;
        let prefix = tokens_at(&g, &mut at, plen)?;
        let olen = u32_at(&g, &mut at)?;
        let want = tokens_at(&g, &mut at, olen)?;
        let got = model.greedy(&prefix, 400, format::END);
        tokens += got.len();
        if got == want {
            ok += 1;
        } else {
            let first = got.iter().zip(&want).position(|(a, b)| a != b).unwrap_or(got.len().min(want.len()));
            println!("case {i}: MISMATCH at output token {first} (got {} tokens, want {})", got.len(), want.len());
        }
    }
    let secs = t0.elapsed().as_secs_f64();
    println!("{ok}/{n} cases identical to PyTorch; {tokens} tokens in {secs:.2}s ({:.0} tokens/s, 1 CPU thread, f32)", tokens as f64 / secs);
    Ok(ok == n)
}

struct Opts {
    file: String,
    out: Option<String>,
    model: Option<String>,
    secs: u32,
    show: bool,
    explain: bool,
    yes: bool,
    direct: bool,
    forever: bool,
    watch: bool,
    /// Format v2: one unit per line, strings named by the shell (for models trained on data/m3 and later).
    lines: bool,
    /// Cores the model may use while reading lines (`--jobs N`, else NENO_JOBS, else half the cores).
    jobs: Option<usize>,
    /// Run the built program with --log: one line per request.
    log: bool,
    /// `--target android-arm64`: build an Android (Linux ELF, arm64) program on this machine; `--cc` is the NDK clang,
    /// `--sqlite-c` the SQLite amalgamation's sqlite3.c (both found automatically when possible).
    target: Option<String>,
    /// `--plugins FOLDER`, else NENO_PLUGINS: the folder searched first for plugins.
    plugins: Option<PathBuf>,
    cc: Option<String>,
    sqlite_c: Option<String>,
}

fn opts(a: &[String]) -> Result<Opts, String> {
    let mut o = Opts { file: String::new(), plugins: None, out: None, model: None, secs: 60, show: false, explain: false, yes: false, direct: false, forever: false, watch: false, lines: false, jobs: None, log: false, target: None, cc: None, sqlite_c: None };
    let mut i = 0;
    while i < a.len() {
        match a[i].as_str() {
            "--forever" => {
                o.forever = true;
                i += 1;
            }
            "--watch" | "-w" => {
                o.watch = true;
                i += 1;
            }
            "--direct" => {
                o.direct = true;
                i += 1;
            }
            "--yes" => {
                o.yes = true;
                i += 1;
            }
            "--explain" => {
                o.explain = true;
                i += 1;
            }
            "--show" => {
                o.show = true;
                i += 1;
            }
            "--log" => {
                o.log = true;
                i += 1;
            }
            "--lines" => {
                o.lines = true;
                i += 1;
            }
            "--jobs" | "-j" => {
                let v = a.get(i + 1).ok_or(format!("{} needs a number of cores", a[i]))?;
                o.jobs = Some(v.parse::<usize>().ok().filter(|&n| n > 0).ok_or("--jobs needs a number of cores, 1 or more")?);
                i += 2;
            }
            "--plugins" => {
                o.plugins = Some(PathBuf::from(a.get(i + 1).ok_or("--plugins needs a folder")?));
                i += 2;
            }
            "--target" | "--cc" | "--sqlite-c" => {
                let v = a.get(i + 1).ok_or(format!("{} needs a value", a[i]))?.clone();
                match a[i].as_str() {
                    "--target" => {
                        if !["android-arm64", "native", "linux-arm64", "linux-x86", "macos-arm64"].contains(&v.as_str()) {
                            return Err(format!("unknown target {v}: use native, linux-arm64, linux-x86, macos-arm64 or android-arm64"));
                        }
                        // an Android phone runs the Linux arm64 program as it is: the name is kept so that old command lines still work
                        let v = if v == "android-arm64" { "linux-arm64".to_string() } else { v };
                        o.target = if v == "native" { None } else { Some(v) };
                    }
                    "--cc" => o.cc = Some(v),
                    _ => o.sqlite_c = Some(v),
                }
                i += 2;
            }
            "-o" | "--model" | "--time" => {
                let v = a.get(i + 1).ok_or(format!("{} needs a value", a[i]))?.clone();
                match a[i].as_str() {
                    "-o" => o.out = Some(v),
                    "--model" => o.model = Some(v),
                    _ => {
                        o.secs = v.parse().map_err(|_| "--time needs a number of seconds (0 means forever)".to_string())?;
                        o.forever = o.secs == 0;
                    }
                }
                i += 2;
            }
            f if f.starts_with('-') => return Err(format!("unknown option {f}")),
            f => {
                if !o.file.is_empty() {
                    return Err("only one source file".into());
                }
                o.file = f.to_string();
                i += 1;
            }
        }
    }
    if o.file.is_empty() {
        return Err("no source file given".into());
    }
    // The link step reads the target from these variables (the flags win over what the environment already holds).
    if let Some(t) = &o.target {
        std::env::set_var("NENO_TARGET", t);
    } else {
        std::env::remove_var("NENO_TARGET");
    }
    if let Some(c) = &o.cc {
        std::env::set_var("NENO_CC", c);
    }
    if let Some(c) = &o.sqlite_c {
        std::env::set_var("NENO_SQLITE_C", c);
    }
    Ok(o)
}

/// 0 on success. Prints what the user needs to fix on any other result.
/// `serve the files in "folder"`: every file under the folder (relative to the source file) becomes data in the program.
fn collect_files(src_file: &str, text: &str) -> link::Files {
    let mut files: link::Files = Vec::new();
    let base = std::path::Path::new(src_file).parent().map(|p| p.to_path_buf()).unwrap_or_default();
    for line in text.lines() {
        let t = line.trim();
        let Some(rest) = t.strip_prefix("serve the files in \"") else { continue };
        let Some(folder) = rest.strip_suffix('"') else { continue };
        // the folder stays inside the source file's folder: an absolute path or `..` would embed (and then serve) other files
        let fp = std::path::Path::new(folder);
        if fp.is_absolute() || fp.components().any(|c| matches!(c, std::path::Component::ParentDir)) {
            println!("note: \"{folder}\" is outside the folder of your source file, so nothing was embedded; did you mean a folder next to your source file?");
            continue;
        }
        let root = base.join(folder);
        // a folder that is a link to somewhere else (say `public` pointing at your home folder) would embed and serve that place
        let inside = match (fs::canonicalize(if base.as_os_str().is_empty() { std::path::Path::new(".") } else { &base }), fs::canonicalize(&root)) {
            (Ok(b), Ok(r)) => r.starts_with(&b),
            (_, Err(_)) => true, // not there: nothing is read below
            _ => false,
        };
        if !inside {
            println!("note: \"{folder}\" leads outside the folder of your source file (it is a link), so nothing was embedded; put the files in a real folder next to your source file");
            continue;
        }
        let mut stack = vec![root.clone()];
        while let Some(d) = stack.pop() {
            let Ok(rd) = fs::read_dir(&d) else { continue };
            let mut ents: Vec<_> = rd.flatten().collect();
            ents.sort_by_key(|e| e.file_name());
            for e in ents {
                let p = e.path();
                // symlinks (a loop never ends) and dotfiles (.env, .git) are not embedded
                if e.file_type().map(|t| t.is_symlink()).unwrap_or(true) || e.file_name().to_string_lossy().starts_with('.') {
                    continue;
                }
                if p.is_dir() {
                    stack.push(p);
                } else if let (Ok(b), Ok(rel)) = (fs::read(&p), p.strip_prefix(&root)) {
                    let url = format!("/{}", rel.to_string_lossy().replace('\\', "/"));
                    files.push((url, b));
                }
            }
        }
    }
    files.sort_by(|a, b| a.0.cmp(&b.0));
    files
}

/// Unit format of the model: 0.2 models (context 16384) write instruction groups, 0.1 models write 12-byte chunks.
/// NENO_FORMAT=0.2 or NENO_FORMAT=0.1 overrides the guess.
fn unit_format_v2(model: &Model) -> bool {
    match env::var("NENO_FORMAT").as_deref() {
        Ok("0.2") => true,
        Ok("0.1") => false,
        _ => model.ctx_len > 8192,
    }
}

/// 0.1: the C runtime and the system C compiler. 0.2: the native linker (native02.rs), no C anywhere.
fn link_program(units: &[abi::Unit], out: &PathBuf, files: &link::Files) -> Result<(), String> {
    if !abi::v2() {
        return link::link_with(units, out, files);
    }
    native02::write_program(units, &native02::default_target(), out)?;
    if !files.is_empty() {
        // 0.2 programs read the served folder at run time (relative to the folder they start in), as tools/native/check_native.py assemble does:
        // the files are written next to the program, under the folder name of the `serve the files in` sentence.
        let folder = units.iter().filter_map(|u| native02::lift(u).ok()).find_map(|u| u.ops.iter().scan(0usize, |cur, &o| { let at = *cur; *cur += abi_table::OPS[o].nstr; Some((o, at)) }).find(|(o, _)| abi_table::OPS[*o].name == "d_files").map(|(_, at)| String::from_utf8_lossy(&u.strings[at]).into_owned()))
            .ok_or("the program serves files but has no folder name")?;
        if folder.starts_with('/') || folder.split('/').any(|p| p == "..") {
            return Err(format!("files folder {folder:?} is not a plain relative folder"));
        }
        let base = out.parent().map(|p| p.to_path_buf()).unwrap_or_default();
        for (url, data) in files {
            let f = base.join(&folder).join(url.trim_start_matches('/'));
            if let Some(d) = f.parent() { fs::create_dir_all(d).map_err(|e| format!("{}: {e}", d.display()))?; }
            fs::write(&f, data).map_err(|e| format!("{}: {e}", f.display()))?;
        }
        println!("neno: the served files are in {}; start the program from {} so that it finds them", base.join(&folder).display(), if base.as_os_str().is_empty() { ".".to_string() } else { base.display().to_string() });
    }
    Ok(())
}

fn build(o: &Opts, out: &PathBuf) -> Result<i32, String> {
    let text = fs::read_to_string(&o.file).map_err(|e| format!("{}: {e}", o.file))?;
    let chosen = o.plugins.clone().or_else(|| env::var_os("NENO_PLUGINS").filter(|v| !v.is_empty()).map(PathBuf::from));
    if let Some(c) = chosen.as_ref().filter(|c| !c.is_dir()) {
        return Err(format!("the plugins folder was not found: {}", c.display()));
    }
    let text = plugins::expand(&text, std::path::Path::new(&o.file), chosen.as_deref(), neno_home().as_deref())?;      // `use the NAME plugin` (0.1.1)
    let src = source::read(&text)?;
    if src.lines.is_empty() {
        return Err(format!("{}: there is nothing to build: the file has no sentences (only blank lines and # comments, or nothing at all). A server needs at least `serve on port 8080`; see examples/hello.neno", o.file));
    }
    if !src.lines.iter().any(|l| l.depth == 0 && l.text.contains(" on port")) {
        println!("note: {} has no `serve on port 8080` sentence, so the program will stop when it starts", o.file);
    }
    let mp = find_model(o.model.as_deref())?;
    let model = Model::load(&mp)?;
    println!("neno: {} blocks, model {} ({} parameters)", src.blocks.len(), mp, model.params());
    abi::set_v2(unit_format_v2(&model));
    // a model file says which format it speaks: v2.1 and v2.2 line models (NENOW2, NENOW3) always take the line path
    if o.lines || model.naming >= 2 {
        return build_lines(o, out, &src, &model);
    }
    let mut units = Vec::new();
    for b in &src.blocks {
        let input = format::input_tokens(&src.ctx, b.src.as_bytes());
        if input.len() >= model.ctx_len {
            println!("line {}: this block is too long for the model; did you mean to split it into smaller blocks?", b.lineno);
            return Ok(1);
        }
        let t0 = Instant::now();
        let toks = model.greedy(&input, model.ctx_len - input.len(), format::END);
        let ms = t0.elapsed().as_millis();
        let unit = match format::parse_output(&toks) {
            Ok(Output::Bin(u)) => u,
            Ok(Output::Fix(line, u)) => {
                println!("line {}: note: read as `{}`", b.lineno, String::from_utf8_lossy(&line));
                u
            }
            Ok(Output::Ask(q)) => {
                println!("line {}: did you mean: {}", b.lineno, String::from_utf8_lossy(&q));
                return Ok(1);
            }
            Err(e) => {
                println!("line {}: the model's output is not a unit ({e})", b.lineno);
                return Ok(1);
            }
        };
        let findings = validate::validate(&unit, true, &format!("line {}", b.lineno));
        if !findings.is_empty() {
            for f in findings {
                println!("{f}");
            }
            return Ok(1);
        }
        let missing = check::missing_strings(&unit, &src.ctx, b.src.as_bytes());
        if !missing.is_empty() {
            for m in missing {
                println!("line {}: the model wrote the text {:?}, which is not in your source", b.lineno, m);
            }
            return Ok(1);
        }
        println!("line {}: ok ({} bytes of code, {ms} ms)", b.lineno, unit.code.len());
        if o.show {
            for l in b.src.lines() {
                println!("    | {l}");
            }
            show_unit(&unit, 1);
        }
        units.push(unit);
    }
    link_program(&units, out, &collect_files(&o.file, &text))?;
    println!("built {}", out.display());
    Ok(0)
}

/// `--explain`: how sure the model was about the line it compiled (display only, never decides anything).
fn explain_line(lineno: usize, text: &str, conf: &[f32]) {
    if conf.is_empty() {
        return;
    }
    let (mut lowest, mut at) = (1.0f32, 0usize);
    for (i, &c) in conf.iter().enumerate() {
        if c < lowest {
            lowest = c;
            at = i;
        }
    }
    let unsure = conf.iter().filter(|&&c| c < 0.9).count();
    println!("line {lineno}: confidence: lowest {:.1}% at output token {} of {}, {} token(s) under 90%   | {}", lowest * 100.0, at + 1, conf.len(), unsure, text);
}

/// How many cores the model may use: `--jobs N`, else `NENO_JOBS`, else half of them (at least 1); never more than the
/// machine has or than there are lines to read. Returns (cores to use, cores the machine has).
fn pick_jobs(flag: Option<usize>, work: usize) -> (usize, usize) {
    let cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
    let asked = flag.or_else(|| env::var("NENO_JOBS").ok().and_then(|v| v.parse::<usize>().ok()).filter(|&n| n > 0));
    (asked.unwrap_or((cores / 2).max(1)).min(cores).min(work.max(1)), cores)
}

/// Build work runs at a lower priority than the user's own programs (the C compiler it starts inherits this).
fn lower_priority() {
    #[cfg(unix)]
    {
        extern "C" {
            fn nice(inc: i32) -> i32;
        }
        // SAFETY: nice(3) takes an int and has no memory effects; a failure just leaves the priority unchanged.
        unsafe {
            nice(10);
        }
    }
}

/// Format v2 build: each source line is its own unit (strings named by the shell), bodies attach by indentation.
fn build_lines(o: &Opts, out: &PathBuf, src: &source::Source, model: &Model) -> Result<i32, String> {
    if model.naming < 2 {
        return Err("this model was not trained on line format v2.1 or later (the shell names numbers and paths too, so the model would see lines it has never seen); use a model exported with --naming 2 or 3".into());
    }
    if src.lines.iter().any(|l| l.text.as_bytes().contains(&1)) {
        println!("your source contains the control character 0x01, which Neno uses internally; please remove it");
        return Ok(1);
    }
    if src.lines.iter().any(|l| l.text.as_bytes().contains(&2)) {
        println!("your source contains the control character 0x02, which Neno uses internally; please remove it");
        return Ok(1);
    }
    // A wide table line is cut into one line per clause first (lines::split_table_line): the model never has to count a
    // long run of field ops. Each piece keeps the number of the line it came from.
    // A condition chain (`if A or B or C, ...`) is cut the same way into one single-condition line per condition
    // (lines::split_chain_line); `chain_of[i]` = (is_or, number of pieces) for each piece, and the units are joined again
    // below (lines::join_chain).
    let mut src_lines: Vec<source::LineItem> = Vec::new();
    let mut chain_of: Vec<Option<(bool, usize)>> = Vec::new();
    for l in &src.lines {
        let pieces = if abi::v2() { vec![l.text.clone()] } else { lines::split_table_line(&l.text) };
        if pieces.len() > 1 {
            println!("line {}: a table with {} clauses is read one clause at a time", l.lineno, pieces.len());
        }
        for text in pieces {
            match if abi::v2() { None } else { lines::split_chain_line(&text) } {
                Some((is_or, parts)) => {
                    println!("line {}: a chain of {} conditions is read one condition at a time", l.lineno, parts.len());
                    let n = parts.len();
                    for t in parts {
                        src_lines.push(source::LineItem { lineno: l.lineno, depth: l.depth, text: t });
                        chain_of.push(Some((is_or, n)));
                    }
                }
                None => {
                    src_lines.push(source::LineItem { lineno: l.lineno, depth: l.depth, text });
                    chain_of.push(None);
                }
            }
        }
    }
    let mut chain_units: Vec<abi::Unit> = Vec::new();
    {
        let view: Vec<(usize, usize, &str)> = src.lines.iter().map(|l| (l.lineno, l.depth, l.text.as_str())).collect();
        for (later, first, route) in lines::duplicate_routes(&view) {
            println!("line {later}: warning: the route {route} is already defined at line {first}; the first one that replies wins, so this one is never used");
        }
    }
    let mut items: Vec<(usize, abi::Unit)> = Vec::new();
    let mut asked = false;      // lines to confirm: all of them are listed in one pass, then the build stops
    // Phase 1: every distinct line text is read by the model once. The lines do not depend on each other, so they run
    // on all cores; a text the model already read (same weights) comes from the line cache. Both give the same tokens
    // the one-at-a-time loop gave, because the model is greedy. Phase 2 below uses the readings in source order.
    let mut lcache = cache::LineCache::open(model.id);
    let mut fresh_ms: std::collections::HashMap<Vec<u8>, u128> = Default::default();
    {
        let mut seen: std::collections::HashSet<Vec<u8>> = Default::default();
        let mut todo: Vec<(Vec<u8>, Vec<usize>)> = Vec::new();
        for l in &src_lines {
            let (named, _) = lines::name_literals_v(&l.text, model.naming.saturating_sub(2));
            let named = if model.naming >= 7 || abi::v2() { lines::top_mark(l.depth, named) } else { named };
            let input = format::input_tokens(&[], &named);
            if input.len() >= model.ctx_len || lcache.get(&named).is_some() || !seen.insert(named.clone()) {
                continue;
            }
            todo.push((named, input));
        }
        let (jobs, cores) = pick_jobs(o.jobs, todo.len());
        if jobs > 1 {
            lower_priority(); // the machine stays usable while a build runs
        }
        if !todo.is_empty() {
            println!("neno: reading {} new distinct line(s) on {jobs} of {cores} core(s); the rest are cached or repeats", todo.len());
        }
        let progress = env::var_os(boxy::PROGRESS).is_some();
        let read = std::sync::atomic::AtomicUsize::new(0);
        let next = std::sync::atomic::AtomicUsize::new(0);
        let done: Vec<Vec<(usize, Vec<usize>, Vec<f32>, u128)>> = std::thread::scope(|sc| {
            let workers: Vec<_> = (0..jobs).map(|_| sc.spawn(|| {
                let mut mine = Vec::new();
                loop {
                    let i = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    let Some((named, input)) = todo.get(i) else { break };
                    let t0 = Instant::now();
                    let (toks, conf) = model.greedy_scored(input, model.ctx_len - input.len(), format::END);
                    if progress {
                        boxy::tell(read.fetch_add(1, std::sync::atomic::Ordering::Relaxed) + 1, todo.len(), named.as_ref());
                    }
                    mine.push((i, toks, conf, t0.elapsed().as_millis()));
                }
                mine
            })).collect();
            workers.into_iter().map(|w| w.join().unwrap_or_default()).collect()
        });
        for (i, toks, conf, ms) in done.into_iter().flatten() {
            fresh_ms.insert(todo[i].0.clone(), ms);
            lcache.put(&todo[i].0, cache::Reading { toks, conf });
        }
        lcache.save();
    }
    // Lines you accepted with --yes (a changed reading, or one the model was unsure about) are remembered in FILE.lock for
    // this model, so the next build does not ask about the same line again (review 6a). The key is the model id and the
    // named line; a different model, or a line you edited, asks again.
    let lock_path = format!("{}.lock", o.file);
    let mut lock: std::collections::BTreeSet<(u64, u64)> = fs::read_to_string(&lock_path).unwrap_or_default().lines()
        .filter_map(|r| { let (a, b) = r.split_once(' ')?; Some((u64::from_str_radix(a, 16).ok()?, u64::from_str_radix(b, 16).ok()?)) }).collect();
    let lock_before = lock.len();
    for (li, l) in src_lines.iter().enumerate() {
        let (named, lits) = lines::name_literals_v(&l.text, model.naming.saturating_sub(2));
        let named = if model.naming >= 7 || abi::v2() { lines::top_mark(l.depth, named) } else { named };
        // the line model is trained with an empty context line: the table and field words are named in the line itself (format v2.3)
        let input = format::input_tokens(&[], &named);
        if input.len() >= model.ctx_len {
            println!("line {}: this line is too long for the model; did you mean to split it?", l.lineno);
            return Ok(1);
        }
        // a damaged cache entry list can never lack a line that phase 1 read, but if it does, read the line now
        let reading = match lcache.get(&named) {
            Some(r) => r.clone(),
            None => {
                let (toks, conf) = model.greedy_scored(&input, model.ctx_len - input.len(), format::END);
                cache::Reading { toks, conf }
            }
        };
        let (toks, conf) = (reading.toks, reading.conf);
        let ms = fresh_ms.get(&named).copied();
        if o.explain {
            explain_line(l.lineno, &l.text, &conf);
        }
        let lock_key = (model.id, cache::fnv64(&[named.as_slice()]));
        let accepted = lock.contains(&lock_key);
        let mut needed_ok = false;                   // this reading needed your OK (and got it): remember it
        let mut fixed_line: Option<String> = None;   // the line the model rewrote, if it did: the name checks below read it too
        let mut unit = match format::parse_output(&toks) {
            Ok(Output::Bin(u)) => u,
            Ok(Output::Fix(line, u)) => {
                fixed_line = Some(String::from_utf8_lossy(&line).into_owned());
                if !o.yes && !accepted {
                    // a changed reading of the user's line is confirmed first (`--yes` accepts it)
                    println!("line {}: did you mean `{}`? Add --yes to accept this reading.   | {}", l.lineno, String::from_utf8_lossy(&line), l.text);
                    asked = true;
                    continue;
                }
                println!("line {}: note: read as `{}`", l.lineno, String::from_utf8_lossy(&line));
                needed_ok = true;
                u
            }
            Ok(Output::Ask(q)) => {
                println!("line {}: did you mean: {}", l.lineno, String::from_utf8_lossy(&q));
                return Ok(1);
            }
            Err(e) => {
                println!("line {}: I could not understand this line ({e}); did you mean a different wording?", l.lineno);
                return Ok(1);
            }
        };
        // The model is a learned compiler, so a line it was unsure about is shown back and confirmed (`--yes` accepts it).
        // It chooses no byte; on the example apps it asks about very few lines.
        if !o.yes && !accepted || o.yes {
            // a NaN score (damaged weights) counts as no confidence at all
            let lowest = conf.iter().cloned().fold(1.0f32, |m, c| if c.is_nan() { 0.0 } else { m.min(c) });
            if lowest < 0.90 && o.yes {
                needed_ok = true;
            } else if lowest < 0.90 {
                println!(
                    "line {}: I am not sure I read this line right (lowest confidence {:.0}%); did you mean a clearer or shorter wording? Check it with `neno build --show`, or add --yes to keep it as read.   | {}",
                    l.lineno, lowest * 100.0, l.text
                );
                asked = true;
                continue;
            }
        }
        // Only table lines: every name there (table, fields, defaults) belongs to the unit, once, in order. Other shapes
        // name context words the unit may leave out or use in another order (`set 1 of the new 2 to the 3`).
        let t = l.text.trim_start();
        // a rewritten line that is a table line gets the table check even if the user's own line is not one (review 6e)
        let is_table = t.starts_with("there is a table ") || fixed_line.as_deref().is_some_and(|f| f.trim_start().starts_with("there is a table "));
        let checked = if is_table {
            Some(lines::check_names_used(&unit, lits.len()))
        } else if t.starts_with("set ") && t.contains(" of the new ") {
            None
        } else {
            Some(lines::check_names_at_least_once(&unit, lits.len()))
        };
        if let Some(Err(e)) = checked {
            println!("line {}: {e}", l.lineno);
            return Ok(1);
        }
        if let Err(e) = lines::resolve(&mut unit, &lits) {
            println!("line {}: {e}", l.lineno);
            return Ok(1);
        }
        // Each line must stand on its own before it is joined with anything: an extra string in one line and a
        // missing one in another would cancel out in a merged unit.
        let own = validate::line_findings(&unit, &format!("line {}", l.lineno));
        if !own.is_empty() {
            for f in own {
                println!("{f}");
            }
            return Ok(1);
        }
        // Unquoted words the model copied (method, path, numbers, names) must still be in the line.
        let missing = check::missing_tokens(&unit, &src.ctx, l.text.as_bytes(), &lits);
        if !missing.is_empty() {
            for m in missing {
                println!("line {}: the model wrote the text {:?}, which is not in your source", l.lineno, m);
            }
            return Ok(1);
        }
        match ms {
            Some(ms) => println!("line {}: ok ({} bytes of code, {ms} ms)", l.lineno, unit.code.len()),
            None => println!("line {}: ok ({} bytes of code, cached)", l.lineno, unit.code.len()),
        }
        if o.show {
            println!("    | {}", l.text);
            show_unit(&unit, 1);
        }
        if needed_ok {
            lock.insert(lock_key);
        }
        match chain_of[li] {
            None => items.push((l.depth, unit)),
            Some((is_or, n)) => {
                chain_units.push(unit);
                if chain_units.len() == n {
                    match lines::join_chain(is_or, std::mem::take(&mut chain_units)) {
                        Ok(u) => items.push((l.depth, u)),
                        Err(e) => {
                            println!("line {}: the conditions of this line were not read the same way ({e}); did you mean a shorter or clearer wording?", l.lineno);
                            return Ok(1);
                        }
                    }
                }
            }
        }
    }
    if asked {
        return Ok(1);
    }
    let units = lines::assemble(items)?;
    for (i, u) in units.iter().enumerate() {
        let findings = validate::validate(u, true, &format!("block {}", i + 1));
        if !findings.is_empty() {
            for f in findings {
                println!("{f}");
            }
            return Ok(1);
        }
    }
    link_program(&units, out, &collect_files(&o.file, &fs::read_to_string(&o.file).unwrap_or_default()))?;
    if lock.len() != lock_before {
        write_lock(&lock_path, &lock);
        println!("neno: {} accepted line(s) remembered in {lock_path}", lock.len() - lock_before);
    }
    println!("built {}", out.display());
    Ok(0)
}

/// Writes FILE.lock: the accepted-line keys, then the `plugin NAME SHA256HEX` lines that were already in the file (0.1.1: a rewrite keeps them).
fn write_lock(lock_path: &str, lock: &std::collections::BTreeSet<(u64, u64)>) {
    let keep: String = plugins::plugin_lines(&fs::read_to_string(lock_path).unwrap_or_default()).iter().map(|l| format!("{l}\n")).collect();
    let body: String = lock.iter().map(|(m, h)| format!("{m:x} {h:x}\n")).collect::<String>() + &keep;
    cache::write_atomic(std::path::Path::new(lock_path), body.as_bytes());
}

/// Plain-English disassembly of what the model emitted: the chunk names in order, then the strings and children.
fn show_unit(u: &abi::Unit, depth: usize) {
    let pad = "    ".repeat(depth);
    match abi::decode_code(&u.code) {
        Ok(ops) => {
            let spaced = |b: &[u8]| b.iter().map(|x| format!("{x:02x}")).collect::<Vec<_>>().join(" ");
            println!("{pad}binary : {} bytes the model emitted", u.code.len());
            println!("{pad}  {}   setup", spaced(&abi::prologue()));
            for &k in &ops {
                println!("{pad}  {}   {}", spaced(&abi::chunk(k)), abi::op(k).name);
            }
            println!("{pad}  {}   end", spaced(&abi::epilogue()));
        }
        Err(e) => println!("{pad}chunks : (unreadable: {e})"),
    }
    if !u.strings.is_empty() {
        let s: Vec<String> = u.strings.iter().map(|s| format!("{:?}", String::from_utf8_lossy(s))).collect();
        println!("{pad}strings: {}", s.join(", "));
    }
    for (i, c) in u.children.iter().enumerate() {
        println!("{pad}child {i}:");
        show_unit(c, depth + 1);
    }
}

/// Where install.sh puts things: $NENO_HOME, else ~/.neno.
fn neno_home() -> Option<PathBuf> {
    if let Ok(h) = env::var("NENO_HOME") {
        return Some(PathBuf::from(h));
    }
    env::var("HOME").ok().map(|h| PathBuf::from(h).join(".neno"))
}

/// Where to get the model file: the file is named by what it is, the version is only in the tag.
const MODEL_URL: &str = "https://huggingface.co/slm4apps/Neno/resolve/v0.2.0/neno.nmw";

fn model_help() -> String {
    let home = neno_home().map(|h| h.join("models/default.nmw").display().to_string()).unwrap_or_else(|| "~/.neno/models/default.nmw".into());
    let get = format!("Download the model file (a .nmw file) from {MODEL_URL}");
    format!("{get}, then either run `./install.sh --model PATH/TO/MODEL.nmw` (copies it to {home}), or pass it to this command with --model PATH/TO/MODEL.nmw, or set NENO_MODEL=PATH/TO/MODEL.nmw")
}

/// The model file to use: --model, else NENO_MODEL, else the installed one. The error says where each was looked for.
fn find_model(flag: Option<&str>) -> Result<String, String> {
    if let Some(m) = flag {
        if !std::path::Path::new(m).is_file() {
            return Err(format!("the model file given with --model was not found: {m}. {}", model_help()));
        }
        return Ok(m.to_string());
    }
    if let Ok(m) = env::var("NENO_MODEL") {
        if !std::path::Path::new(&m).is_file() {
            return Err(format!("the model file named by NENO_MODEL was not found: {m}. {}", model_help()));
        }
        return Ok(m);
    }
    default_model().ok_or_else(|| {
        let at = neno_home().map(|h| h.join("models/default.nmw").display().to_string()).unwrap_or_else(|| "~/.neno/models/default.nmw".into());
        format!("no model file found. Looked for: --model, the NENO_MODEL variable, and {at}. {}", model_help())
    })
}

/// The model to use when neither --model nor NENO_MODEL is given: the one the installer put in place.
fn default_model() -> Option<String> {
    let p = neno_home()?.join("models/default.nmw");
    p.is_file().then(|| p.to_string_lossy().into_owned())
}

fn find_sandbox() -> Option<PathBuf> {
    if let Some(h) = neno_home() {
        let c = h.join("tools/sandbox/neno-sandbox");
        if c.is_file() {
            return Some(c);
        }
    }
    // Only places that belong to this install: NENO_HOME (above) and the folders above the neno program itself (a source
    // checkout built in place). The current folder is never searched: a cloned repository must not choose what runs.
    let exe = env::current_exe().ok()?;
    let mut d = Some(exe.as_path());
    while let Some(p) = d {
        let c = p.join("tools/sandbox/neno-sandbox");
        if c.is_file() {
            return Some(c);
        }
        d = p.parent();
    }
    None
}

/// A year: what "forever" means to the sandbox's own timer.
const FOREVER_SECS: u32 = 31_536_000;

fn nap(ms: u64) {
    std::thread::sleep(std::time::Duration::from_millis(ms));
}

fn spawn_app(o: &Opts, sandbox: &Option<PathBuf>, out: &PathBuf) -> Result<Child, String> {
    match sandbox {
        None => {
            let mut c = Command::new(out);
            if o.log {
                c.arg("--log");
            }
            c.spawn().map_err(|e| e.to_string())
        }
        Some(sb) => {
            let secs = if o.forever { FOREVER_SECS } else { o.secs };
            let mut c = Command::new(sb);
            c.arg("-t").arg(secs.to_string()).arg(out);
            if o.log {
                c.arg("--log");
            }
            c.spawn().map_err(|e| e.to_string())
        }
    }
}

/// Asks the program to stop (so the sandbox cleans up after it), then forces it after two seconds.
fn stop_app(c: &mut Child) {
    let _ = Command::new("kill").arg("-TERM").arg(c.id().to_string()).status();
    for _ in 0..40 {
        if matches!(c.try_wait(), Ok(Some(_))) {
            return;
        }
        nap(50);
    }
    let _ = c.kill();
    let _ = c.wait();
}

/// Size and modification time: a change in either means the source was saved.
fn stamp(path: &str) -> Option<(u64, std::time::SystemTime)> {
    fs::metadata(path).ok().and_then(|m| m.modified().ok().map(|t| (m.len(), t)))
}

fn run(o: &Opts) -> Result<i32, String> {
    // every program this run builds goes into one private random folder (mode 0700), removed at the end
    let dir = link::fresh_dir("neno-run")?;
    let r = run_in(o, &dir);
    let _ = fs::remove_dir_all(&dir);
    r
}

fn run_in(o: &Opts, dir: &std::path::Path) -> Result<i32, String> {
    let sandbox = if o.direct {
        None
    } else {
        Some(find_sandbox().ok_or("cannot find the sandbox (tools/sandbox/neno-sandbox in NENO_HOME, or next to the neno program); run ./install.sh from the Neno folder to install it")?)
    };
    let mut n = 0;
    let tmp = |n: u32| dir.join(format!("app-{n}"));
    let mut out = tmp(n);
    let mut child: Option<Child> = None;
    let how = if o.direct { "DIRECTLY (no sandbox, it listens on all network interfaces)" } else { "in the sandbox" };
    let limit = if o.forever { "until you press Ctrl-C".to_string() } else { format!("for up to {} s (Ctrl-C stops it)", o.secs) };
    let announce = || println!("running {how} {limit}; try: curl -i http://127.0.0.1:PORT/ (PORT is the number in your `serve on port` sentence)");
    let code = build(o, &out)?;
    if code == 0 {
        announce();
        child = Some(spawn_app(o, &sandbox, &out)?);
    } else if !o.watch {
        return Ok(code);
    } else {
        println!("neno: waiting for you to fix {} (watching for changes)", o.file);
    }
    if o.watch && code == 0 {
        println!("neno: watching {} for changes", o.file);
    }
    let mut seen = stamp(&o.file);
    let t0 = Instant::now();
    let result = loop {
        if let Some(c) = child.as_mut() {
            if let Some(st) = c.try_wait().map_err(|e| e.to_string())? {
                if !o.watch {
                    let c = end_code(&st);
                    if let Some(why) = ended_by(c) {
                        eprintln!("neno: {why}");
                    }
                    break c;
                }
                println!("neno: {}; waiting for a change", ended_by(end_code(&st)).map_or(format!("the program exited ({st})"), str::to_string));
                child = None;
            }
        }
        if o.direct && !o.forever && t0.elapsed().as_secs() >= o.secs as u64 {
            if let Some(c) = child.as_mut() {
                stop_app(c);
            }
            println!("neno: stopped after {} s", o.secs);
            break 124;
        }
        if o.watch {
            let now = stamp(&o.file);
            if now != seen && now.is_some() {
                seen = now;
                n += 1;
                let next = tmp(n);
                println!("neno: {} changed, rebuilding", o.file);
                match build(o, &next) {
                    Ok(0) => {
                        if let Some(c) = child.as_mut() {
                            stop_app(c);
                        }
                        let _ = fs::remove_file(&out);
                        out = next;
                        child = Some(spawn_app(o, &sandbox, &out)?);
                        println!("neno: restarted with the new build");
                    }
                    Ok(_) => {
                        println!("neno: not rebuilt; {}", if child.is_some() { "the previous version keeps running" } else { "waiting for the next change" });
                        let _ = fs::remove_file(&next);
                    }
                    Err(e) => {
                        println!("neno: not rebuilt ({e}); {}", if child.is_some() { "the previous version keeps running" } else { "waiting for the next change" });
                        let _ = fs::remove_file(&next);
                    }
                }
            }
        }
        nap(100);
    };
    let _ = fs::remove_file(&out);
    Ok(result)
}

/// Builds one test file and runs it in the sandbox with its log caught in a file: the log and how the program ended.
fn run_test(o: &Opts, dir: &std::path::Path) -> Result<(String, testcmd::End), String> {
    let sb = find_sandbox().ok_or("cannot find the sandbox (tools/sandbox/neno-sandbox in NENO_HOME, or next to the neno program)")?;
    let (out, log) = (dir.join("app"), dir.join("log"));
    let code = build(o, &out)?;
    if code != 0 {
        return Err(format!("the build ended with code {code} (the reason is above)"));
    }
    let f = fs::File::create(&log).map_err(|e| e.to_string())?;
    let t0 = Instant::now();
    let st = Command::new(sb).arg("-t").arg(o.secs.to_string()).arg(&out).stdin(process::Stdio::null()).stdout(f).status().map_err(|e| e.to_string())?;
    let text = String::from_utf8_lossy(&fs::read(&log).map_err(|e| e.to_string())?).into_owned();
    // the sandbox ends with 124 when its timer ran out; a program that itself ends with 124 earlier is an exit code
    let end = match st.code() {
        Some(124) if t0.elapsed().as_secs() >= o.secs as u64 => testcmd::End::Timeout(o.secs),
        c => testcmd::End::Code(c.unwrap_or(1)),
    };
    Ok((text, end))
}

/// the exit code of a program; one ended by a signal counts as 128 + the signal, as in a terminal (the sandbox reports it the same way)
fn end_code(st: &process::ExitStatus) -> i32 {
    use std::os::unix::process::ExitStatusExt;
    st.code().unwrap_or_else(|| 128 + st.signal().unwrap_or(0))
}

/// what to tell the user when the program did not end by itself
fn ended_by(code: i32) -> Option<&'static str> {
    match code {
        137 => Some("the system stopped the program; the usual reason is that it needed more memory than it may use"),
        133 => Some("the program stopped at an error: a value or position was out of range, or the system gave it no more memory"),
        138 | 139 => Some("the program crashed: it used memory that is not its own, or too many phrases were called inside each other"),
        _ => None,
    }
}

/// `neno test [FILE or FOLDER] [--model W.nmw] [--time SECS]`
fn test(a: &[String]) -> Result<i32, String> {
    let has_path = a.first().is_some_and(|x| !x.starts_with('-'));
    let path = if has_path { a[0].clone() } else { ".".to_string() };
    let rest = if has_path { &a[1..] } else { a };
    // a wrong option is a usage error (exit 2) once, not a failure of every file
    opts(&std::iter::once(path.clone()).chain(rest.iter().cloned()).collect::<Vec<_>>())?;
    testcmd::run(std::path::Path::new(&path), |f| {
        let o = opts(&std::iter::once(f.to_string_lossy().into_owned()).chain(rest.iter().cloned()).collect::<Vec<_>>())?;
        let dir = link::fresh_dir("neno-test")?;
        let r = run_test(&o, &dir);
        let _ = fs::remove_dir_all(&dir);
        r
    })
}

/// The files of `neno new`, compiled in so the installed program needs nothing else. (path in the project, text)
const NEW_FILES: [(&str, &str); 4] = [
    ("app.neno", include_str!("../templates/new/app.neno")),
    ("public/index.html", include_str!("../templates/new/public/index.html")),
    ("README.md", include_str!("../templates/new/README.md")),
    (".gitignore", include_str!("../templates/new/gitignore")),
];

/// A project name is letters, digits, `-` and `_`, at least one.
fn check_project_name(name: &str) -> Result<(), String> {
    if name.is_empty() {
        return Err("the project name is empty: neno new my-app".into());
    }
    if !name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_') {
        return Err(format!("\"{name}\" is not a project name: use letters, digits, - and _"));
    }
    Ok(())
}

/// Create `parent/name` with the starter files. Never touches a folder or file that is already there.
fn create_project(parent: &std::path::Path, name: &str) -> Result<PathBuf, String> {
    check_project_name(name)?;
    let dir = parent.join(name);
    // symlink_metadata: a dangling link counts as existing too
    if fs::symlink_metadata(&dir).is_ok() {
        return Err(format!("{name} already exists: choose another name"));
    }
    fs::create_dir(&dir).map_err(|e| format!("{name}: {e}"))?;
    for (path, text) in NEW_FILES {
        let at = dir.join(path);
        if let Some(up) = at.parent() {
            fs::create_dir_all(up).map_err(|e| format!("{name}/{path}: {e}"))?;
        }
        fs::write(&at, text).map_err(|e| format!("{name}/{path}: {e}"))?;
    }
    Ok(dir)
}

/// `neno new NAME`: create the project in the current folder and say what to type next.
fn new_project(name: &str) -> Result<(), String> {
    create_project(std::path::Path::new("."), name)?;
    println!("created {name}/ (app.neno, public/index.html, README.md, .gitignore)\nnext:\n  cd {name}\n  neno run app.neno");
    Ok(())
}

const USAGE: &str = "usage:
  neno new NAME               create the folder NAME with a small working app (app.neno, public/, README.md)
        example: neno new my-app
  neno build FILE.neno [-o OUT] [--model W.nmw] [--show] [--explain] [--yes] [--jobs N]
                       [--target linux-arm64|linux-x86|android-arm64]   (android-arm64 is the linux-arm64 program: no NDK, no --cc, no SQLite file)
                       [--target linux-x86]   (0.2 models: the model's arm64 operations written again as x86-64 groups; Linux x86-64 program)
        compile FILE.neno into one program (OUT, default: the file name without .neno, in the current folder)
        example: neno build examples/hello.neno
  neno run FILE.neno [--model W.nmw] [--log] [--time SECS|0] [--forever] [--watch] [--direct]
        build, then run it in the sandbox for 60 s (--time SECS, 0 or --forever: until Ctrl-C;
        --direct: no sandbox, listens on all interfaces)
        the sandbox (tools/sandbox/neno-sandbox): on a Mac it allows outbound network only to this machine and writes
        only to a scratch folder; on Linux it makes the file system read-only except the scratch folder when bwrap
        (bubblewrap) is installed, and otherwise only enforces the time limit and the scratch folder (no file or network
        guard, it says so when it starts). The network is not restricted on Linux. Reading is never restricted.
        example: neno run --time 15 examples/hello.neno
  neno lint FILE.neno [--write]   correct capitals and spaces, ask about words that look misspelled
  neno dev FILE.neno          run forever and rebuild when the file is saved (Ctrl-C stops it)
  neno test [FILE|FOLDER] [--model W.nmw] [--time SECS]
        run every *.test.neno file in the sandbox and count the checks; exit code 0 only if all pass
  neno runtime build --model W.nmw --loop F --plugins D --values F --bytes F --out OUT
        compile the runtime files of a 0.2 release with the model, line by line (shell/tools/gen_native02.py calls it)
  neno info W.nmw             show the shape and size of a model file
  neno selftest W.nmw GOLDEN  check the engine against recorded cases
  neno help | --help | -h     show this text
  neno --version              show the version
Plugins come from --plugins FOLDER (else the NENO_PLUGINS variable), then plugins/ beside FILE.neno, then ~/.neno/plugins.
The model file comes from --model, else the NENO_MODEL variable, else ~/.neno/models/default.nmw (NENO_HOME moves ~/.neno).
Install it once with ./install.sh --model W.nmw.";

/// The language version of the sentences this shell understands: "language v3" in the model's training notes (typed fields,
/// data operations, logic and text, security, responses, files). Raise it when a new kind of sentence is added.
const LANGUAGE_VERSION: u32 = 3;

/// What a built program contains besides the model's code: 0.1 links the C runtime (`model + runtime`); 0.2 is planned as `model only`.
const EDITION: &str = "model only";

/// `neno --version`: six lines. The edition (what is shipped inside every program: 0.1 is `model + runtime`, 0.2 is `model only`), the version of the shell (Cargo.toml), language version, ABI version of the chunk table
/// (the one the runtime checks at start), the newest model file marker this shell reads, and the compiler hash
/// (sha256 of the runtime source embedded in this shell, see `link::runtime_hash`).
fn version_text() -> String {
    format!(
        "neno {}\nedition {}\nlanguage {}\nabi {}\nmodel format {}\ncompiler {}\n",
        env!("CARGO_PKG_VERSION"),
        EDITION,
        LANGUAGE_VERSION,
        abi_table::ABI_VERSION,
        engine::NEWEST_MAGIC,
        link::runtime_hash()
    )
}

fn main() {
    let a: Vec<String> = env::args().collect();
    let sub = a.get(1).map(String::as_str);
    if matches!(sub, Some("help" | "--help" | "-h")) || (matches!(sub, Some("build" | "run" | "dev" | "test" | "info" | "selftest" | "new")) && a[2..].iter().any(|x| x == "--help" || x == "-h")) {
        println!("{USAGE}");
        process::exit(0);
    }
    if matches!(sub, Some("--version" | "-V" | "version")) {
        print!("{}", version_text());
        process::exit(0);
    }
    if matches!(sub, Some("build" | "test")) && a.iter().any(|x| x == "--boxy") {
        let rest: Vec<String> = a[1..].iter().filter(|x| *x != "--boxy").cloned().collect();
        process::exit(boxy::beside(&rest).unwrap_or_else(|e| {
            eprintln!("neno: {e}");
            2
        }));
    }
    if sub == Some("link02") {
        // test tool: neno link02 TARGET OUT UNITS.txt (op level units, no model)
        let r = match a.get(2..5) {
            Some([t, o, u]) => fs::read_to_string(u).map_err(|e| format!("{u}: {e}")).and_then(|txt| native02::link_text(t, std::path::Path::new(o), &txt)),
            _ => Err("usage: neno link02 TARGET OUT UNITS.txt".to_string()),
        };
        match r { Ok(()) => process::exit(0), Err(e) => { eprintln!("neno: {e}"); process::exit(2) } }
    }
    let res = match sub {
        Some("build") => opts(&a[2..]).and_then(|o| {
            let out = PathBuf::from(o.out.clone().unwrap_or_else(|| {
                std::path::Path::new(&o.file).file_stem().map_or("app".into(), |s| s.to_string_lossy().into_owned())
            }));
            build(&o, &out)
        }),
        Some("run") => opts(&a[2..]).and_then(|o| if o.target.is_some() { Err("neno run builds for this machine: use neno build --target ... and copy the program to the phone".into()) } else { run(&o) }),
        // neno dev FILE: run forever and rebuild whenever the file is saved.
        Some("dev") => opts(&a[2..]).and_then(|mut o| {
            o.watch = true;
            o.forever = true;
            run(&o)
        }),
        Some("new") if a.len() == 3 => new_project(&a[2]).map(|()| 0),
        Some("new") => Err("neno new needs one name: neno new my-app".into()),
        Some("test") => test(&a[2..]),
        Some("selftest") if a.len() == 4 => selftest(&a[2], &a[3]).map(|ok| if ok { 0 } else { 1 }),
        Some("boxy") => boxy::play(),
        Some("lint") => lint::command(&a[2..]),
        Some("runtime") => runtime_cmd::command(&a[2..]),
        Some("info") if a.len() == 3 => Model::load(&a[2]).map(|m| {
            println!("d={} layers={} heads={} vocab={} ctx={} params={}", m.d, m.layers, m.heads, m.vocab, m.ctx_len, m.params());
            0
        }),
        _ => Err(format!("that is not a neno command\n{USAGE}")),
    };
    match res {
        Ok(code) => process::exit(code),
        Err(e) => {
            eprintln!("neno: {e}");
            process::exit(2);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn jobs_default_is_half_the_cores_and_flag_wins_but_is_capped() {
        let cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
        // NENO_JOBS is not set in the test run; the flag beats the default and can not exceed the machine or the work
        assert_eq!(pick_jobs(Some(1), 100).0, 1);
        assert_eq!(pick_jobs(Some(1000), 100).0, cores);
        assert_eq!(pick_jobs(Some(1000), 2).0.min(cores), cores.min(2));
        assert_eq!(pick_jobs(None, 0).0, 1);
        if env::var("NENO_JOBS").is_err() {
            assert_eq!(pick_jobs(None, 1000).0, (cores / 2).max(1));
        }
        assert!(opts(&["f.neno".into(), "--jobs".into(), "0".into()]).is_err());
        assert_eq!(opts(&["f.neno".into(), "-j".into(), "3".into()]).unwrap().jobs, Some(3));
    }

    #[test]
    fn a_served_folder_that_is_a_link_outside_the_source_folder_is_not_embedded() {
        let work = link::fresh_dir("neno-test").unwrap();
        let outside = work.join("secret");
        let site = work.join("site");
        fs::create_dir_all(&outside).unwrap();
        fs::create_dir_all(site.join("real")).unwrap();
        fs::write(outside.join("key.txt"), "private").unwrap();
        fs::write(site.join("real/a.txt"), "fine").unwrap();
        #[cfg(unix)]
        std::os::unix::fs::symlink(&outside, site.join("public")).unwrap();
        let src = site.join("app.neno");
        let src = src.to_string_lossy().into_owned();
        let linked = collect_files(&src, "serve the files in \"public\"\n");
        let real = collect_files(&src, "serve the files in \"real\"\n");
        let _ = fs::remove_dir_all(&work);
        #[cfg(unix)]
        assert!(linked.is_empty());
        assert_eq!(real.len(), 1);
    }

    #[test]
    fn rewriting_the_lock_file_keeps_the_plugin_lines() {
        let f = env::temp_dir().join(format!("neno-lock-{}.neno.lock", process::id()));
        let p = f.to_str().unwrap();
        fs::write(&f, "1f 2a\nplugin twice abc123\nplugin bytes def456\n").unwrap();
        let mut keys = std::collections::BTreeSet::new();
        keys.insert((0x1f, 0x2a));
        keys.insert((0x3, 0x4));
        write_lock(p, &keys);
        assert_eq!(fs::read_to_string(&f).unwrap(), "1f 2a\n3 4\nplugin twice abc123\nplugin bytes def456\n".replace("1f 2a\n3 4", "3 4\n1f 2a"));
        write_lock(p, &keys);
        assert_eq!(fs::read_to_string(&f).unwrap().matches("plugin ").count(), 2, "a second rewrite does not duplicate them");
        let _ = fs::remove_file(&f);
    }

    #[test]
    fn version_prints_six_lines_with_real_values() {
        let v = version_text();
        let lines: Vec<&str> = v.lines().collect();
        assert_eq!(lines.len(), 6, "{v}");
        assert_eq!(lines[0], format!("neno {}", env!("CARGO_PKG_VERSION")));
        assert_eq!(lines[1], "edition model only");
        assert_eq!(lines[2], format!("language {LANGUAGE_VERSION}"));
        assert_eq!(lines[3], format!("abi {}", abi_table::ABI_VERSION));
        assert_eq!(lines[4], "model format NENOW7");
        let hash = lines[5].strip_prefix("compiler ").expect("compiler line");
        assert_eq!(hash.len(), 64);
        assert!(hash.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)));
        assert_eq!(hash, link::runtime_hash());
    }

    #[test]
    fn model_search_error_says_where_it_looked() {
        let e = find_model(Some("/no/such/model.nmw")).unwrap_err();
        assert!(e.contains("/no/such/model.nmw") && e.contains("--model"));
    }

    #[test]
    fn project_names_are_letters_digits_dash_and_underscore() {
        for ok in ["demo-app", "demo_app", "App2", "1", "a-b_c"] {
            assert!(check_project_name(ok).is_ok(), "{ok}");
        }
        for bad in ["", "a b", "a/b", "../x", ".", "..", "a.b", "naïve", "a\n"] {
            assert!(check_project_name(bad).is_err(), "{bad:?}");
        }
        assert!(check_project_name("").unwrap_err().contains("empty"));
    }

    #[test]
    fn new_refuses_an_existing_name_and_changes_nothing() {
        let work = link::fresh_dir("neno-test-new").unwrap();
        fs::create_dir(work.join("taken")).unwrap();
        fs::write(work.join("taken/mine.txt"), "keep").unwrap();
        fs::write(work.join("file"), "keep").unwrap();
        let e = create_project(&work, "taken").unwrap_err();
        let f = create_project(&work, "file").unwrap_err();
        let kept = fs::read_to_string(work.join("taken/mine.txt")).unwrap();
        let listed = fs::read_dir(work.join("taken")).unwrap().count();
        let _ = fs::remove_dir_all(&work);
        assert!(e.contains("already exists") && f.contains("already exists"));
        assert_eq!((kept.as_str(), listed), ("keep", 1));
    }

    #[test]
    fn new_creates_the_starter_files() {
        let work = link::fresh_dir("neno-test-new").unwrap();
        let dir = create_project(&work, "demo-app").unwrap();
        let read = |p: &str| fs::read_to_string(dir.join(p)).unwrap();
        let (app, page, readme, ignore) = (read("app.neno"), read("public/index.html"), read("README.md"), read(".gitignore"));
        let twice = create_project(&work, "demo-app");
        let _ = fs::remove_dir_all(&work);
        assert!(app.contains("serve on port 8080") && app.contains("there is a table notes with title"));
        assert!(app.contains("serve the files in \"public\""));
        assert!(page.contains("/api/notes"));
        assert!(readme.contains("neno run app.neno") && readme.contains("neno build app.neno"));
        assert!(ignore.lines().any(|l| l == "/app"));
        assert!(twice.is_err());
    }

    #[test]
    fn the_android_target_is_the_linux_arm64_program() {
        let o = opts(&["f.neno".into(), "--target".into(), "android-arm64".into()]).unwrap();
        assert_eq!(o.target.as_deref(), Some("linux-arm64"));
    }
}

#[cfg(test)]
mod ending_tests {
    use super::*;
    #[test]
    fn a_stopped_program_is_explained() {
        for (sig, code) in [("KILL", 137), ("TRAP", 133), ("SEGV", 139)] {
            let st = Command::new("sh").arg("-c").arg(format!("kill -{sig} $$")).status().unwrap();
            assert_eq!(end_code(&st), code);
            assert!(ended_by(code).is_some());
        }
        let st = Command::new("sh").arg("-c").arg("exit 3").status().unwrap();
        assert_eq!(end_code(&st), 3);
        assert!(ended_by(3).is_none() && ended_by(0).is_none());
    }
}
