//! `neno runtime build`: the Neno runtime (run loop with its plugins, values, bytes) compiled by the model, line by line, exactly like user
//! source (the same naming, the same checks as `neno build`), and written as the runtime sections of assets/native02.txt.
//! Any line the model does not read cleanly stops the command with the line and the reason. There is no other compiler to fall back on:
//! the reference compiler for the runtime is archived (archive/runtime-by-refc/).

use crate::{abi, cache, check, engine::Model, format, format::Output, lines, native02, plugins, source, validate};
use std::{env, fs, path::{Path, PathBuf}};

pub const USAGE: &str = "usage: neno runtime build --model W.nmw --loop RUNLOOP.neno --plugins FOLDER --values VALUES.neno --bytes BYTES.neno --out SECTIONS.txt [--jobs N]
        compile the runtime files with the model, one line at a time like a user's source, and write the sections `R loop`, `R values`, `R bytes`
        (the runtime part of shell/assets/native02.txt; shell/tools/gen_native02.py calls this). Stops at the first line the model does not read exactly.";

fn hx(s: &[u8]) -> String {
    s.iter().map(|b| format!("{b:02x}")).collect()
}

fn write_unit(out: &mut Vec<String>, u: &native02::NUnit) {
    out.push(format!("U {} {} {}", u.ops.len(), u.strings.len(), u.children.len()));
    out.push(if u.ops.is_empty() { ".".to_string() } else { u.ops.iter().map(|&k| crate::abi_table::OPS[k].name).collect::<Vec<_>>().join(" ") });
    for s in &u.strings {
        out.push(format!("x{}", hx(s)));
    }
    for c in &u.children {
        write_unit(out, c);
    }
}

/// One file: every line read by the model, checked as `neno build` checks it, assembled into blocks, lifted to operations.
fn compile_file(name: &str, text: &str, model: &Model, jobs: Option<usize>) -> Result<Vec<native02::NUnit>, String> {
    let src = source::read(text).map_err(|e| format!("{name}: {e}"))?;
    if src.lines.is_empty() {
        return Err(format!("{name}: the file has no sentences"));
    }
    let ident = model.naming.saturating_sub(2);
    let named_of = |l: &source::LineItem| {
        let (named, lits) = lines::name_literals_v(&l.text, ident);
        (lines::top_mark(l.depth, named), lits)
    };
    let mut lcache = cache::LineCache::open(model.id);
    let mut seen: std::collections::HashSet<Vec<u8>> = Default::default();
    let mut todo: Vec<(Vec<u8>, Vec<usize>)> = Vec::new();
    for l in &src.lines {
        let (named, _) = named_of(l);
        let input = format::input_tokens(&[], &named);
        if input.len() >= model.ctx_len || lcache.get(&named).is_some() || !seen.insert(named.clone()) {
            continue;
        }
        todo.push((named, input));
    }
    let cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
    let jobs = jobs.or_else(|| env::var("NENO_JOBS").ok().and_then(|v| v.parse::<usize>().ok()).filter(|&n| n > 0)).unwrap_or((cores / 2).max(1)).min(cores).min(todo.len().max(1));
    eprintln!("neno: {name}: {} lines, reading {} new distinct line(s) on {jobs} of {cores} core(s)", src.lines.len(), todo.len());
    let next = std::sync::atomic::AtomicUsize::new(0);
    let done: Vec<Vec<(usize, Vec<usize>, Vec<f32>)>> = std::thread::scope(|sc| {
        let ws: Vec<_> = (0..jobs).map(|_| sc.spawn(|| {
            let mut mine = Vec::new();
            loop {
                let i = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let Some((_, input)) = todo.get(i) else { break };
                let (toks, conf) = model.greedy_scored(input, model.ctx_len - input.len(), format::END);
                mine.push((i, toks, conf));
            }
            mine
        })).collect();
        ws.into_iter().map(|w| w.join().unwrap_or_default()).collect()
    });
    for (i, toks, conf) in done.into_iter().flatten() {
        lcache.put(&todo[i].0, cache::Reading { toks, conf });
    }
    lcache.save();
    let mut items: Vec<(usize, abi::Unit)> = Vec::new();
    for l in &src.lines {
        let at = format!("{name} line {} (`{}`)", l.lineno, l.text);
        let (named, lits) = named_of(l);
        let input = format::input_tokens(&[], &named);
        if input.len() >= model.ctx_len {
            return Err(format!("{at}: too long for the model"));
        }
        let (toks, conf) = match lcache.get(&named) {
            Some(r) => (r.toks.clone(), r.conf.clone()),
            None => model.greedy_scored(&input, model.ctx_len - input.len(), format::END),
        };
        let mut unit = match format::parse_output(&toks) {
            Ok(Output::Bin(u)) => u,
            Ok(Output::Fix(line, _)) => return Err(format!("{at}: the model rewrote the line as `{}`", String::from_utf8_lossy(&line))),
            Ok(Output::Ask(q)) => return Err(format!("{at}: the model asked: {}", String::from_utf8_lossy(&q))),
            Err(e) => return Err(format!("{at}: the model's answer is not a unit ({e})")),
        };
        let lowest = conf.iter().cloned().fold(1.0f32, |m, c| if c.is_nan() { 0.0 } else { m.min(c) });
        if lowest < 0.90 {
            return Err(format!("{at}: the model is not sure (lowest confidence {:.0}%)", lowest * 100.0));
        }
        let t = l.text.trim_start();
        let checked = if t.starts_with("there is a table ") {
            Some(lines::check_names_used(&unit, lits.len()))
        } else if t.starts_with("set ") && t.contains(" of the new ") {
            None
        } else {
            Some(lines::check_names_at_least_once(&unit, lits.len()))
        };
        if let Some(Err(e)) = checked {
            return Err(format!("{at}: {e}"));
        }
        lines::resolve(&mut unit, &lits).map_err(|e| format!("{at}: {e}"))?;
        let own = validate::line_findings(&unit, &format!("line {}", l.lineno));
        if !own.is_empty() {
            return Err(format!("{at}: {}", own.join(" | ")));
        }
        let missing = check::missing_tokens(&unit, &src.ctx, l.text.as_bytes(), &lits);
        if !missing.is_empty() {
            return Err(format!("{at}: the model wrote the text {missing:?}, which is not in the source"));
        }
        items.push((l.depth, unit));
    }
    let units = lines::assemble(items).map_err(|e| format!("{name}: {e}"))?;
    let mut out = Vec::new();
    for (i, u) in units.iter().enumerate() {
        let findings = validate::validate(u, true, &format!("{name} block {}", i + 1));
        if !findings.is_empty() {
            return Err(findings.join("\n"));
        }
        out.push(native02::lift(u).map_err(|e| format!("{name} block {}: {e}", i + 1))?);
    }
    Ok(out)
}

pub fn command(a: &[String]) -> Result<i32, String> {
    if a.first().map(String::as_str) != Some("build") {
        return Err(format!("that is not a neno runtime command\n{USAGE}"));
    }
    let (mut model_p, mut runloop, mut plug, mut values, mut bytes, mut outp, mut jobs) = (None, None, None, None, None, None, None);
    let mut i = 1;
    while i < a.len() {
        let v = a.get(i + 1).cloned().ok_or_else(|| format!("{} needs a value\n{USAGE}", a[i]))?;
        match a[i].as_str() {
            "--model" => model_p = Some(v),
            "--loop" => runloop = Some(v),
            "--plugins" => plug = Some(v),
            "--values" => values = Some(v),
            "--bytes" => bytes = Some(v),
            "--out" => outp = Some(v),
            "--jobs" => jobs = Some(v.parse::<usize>().map_err(|_| "--jobs needs a number".to_string())?),
            other => return Err(format!("unknown option {other}\n{USAGE}")),
        }
        i += 2;
    }
    let need = |o: Option<String>, n: &str| o.ok_or_else(|| format!("{n} is missing\n{USAGE}"));
    let (model_p, runloop, plug, values, bytes, outp) = (need(model_p, "--model")?, need(runloop, "--loop")?, need(plug, "--plugins")?, need(values, "--values")?, need(bytes, "--bytes")?, need(outp, "--out")?);
    let model = Model::load(&model_p)?;
    if !crate::unit_format_v2(&model) {
        return Err("the runtime is written for 0.2 models (context 16384); this model speaks the 0.1 format".into());
    }
    abi::set_v2(true);
    if model.naming < 2 {
        return Err("this model was not trained on line format v2.1 or later".into());
    }
    let read = |p: &str| fs::read_to_string(p).map_err(|e| format!("{p}: {e}"));
    let plug = PathBuf::from(plug);
    if !plug.is_dir() {
        return Err(format!("the plugins folder was not found: {}", plug.display()));
    }
    let loop_text = plugins::expand(&read(&runloop)?, Path::new(&runloop), Some(&plug), None)?;
    let sections = [("loop", runloop.clone(), loop_text), ("values", values.clone(), read(&values)?), ("bytes", bytes.clone(), read(&bytes)?)];
    let mut out: Vec<String> = Vec::new();
    for (sec, file, text) in sections {
        if text.as_bytes().iter().any(|&b| b == 1 || b == 2) {
            return Err(format!("{file}: contains a control character 0x01 or 0x02, which Neno uses internally"));
        }
        let units = compile_file(&file, &text, &model, jobs)?;
        eprintln!("neno: {file}: {} blocks, every line read and checked", units.len());
        out.push(format!("R {sec} {}", units.len()));
        for u in &units {
            write_unit(&mut out, u);
        }
    }
    fs::write(&outp, out.join("\n") + "\n").map_err(|e| format!("{outp}: {e}"))?;
    println!("neno: runtime sections written to {outp}");
    Ok(0)
}
