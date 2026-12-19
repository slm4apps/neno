//! `neno test [FILE or FOLDER]`: finds the `*.test.neno` files, builds and runs each one the way `neno run` does, and counts.
//! A check prints `ok NAME`, or `bad NAME` and then `  got ...` and `  want ...` (plugins02/test.neno does this), and the
//! last line of a test is `test.done`. A test without test is compared with NAME.expect beside it, line by line.
use std::fs;
use std::path::{Path, PathBuf};

const DONE: &str = "test.done";

#[derive(Debug, Default, PartialEq)]
pub struct Outcome {
    pub passed: usize,
    /// one text per failure, ready to print
    pub failed: Vec<String>,
}

/// How the program ended.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum End {
    Code(i32),
    Timeout(u32),
}

/// The test files of a path: the file itself, or every `*.test.neno` under the folder, sorted. Hidden folders, `target` and links are skipped.
pub fn find(path: &Path) -> Result<Vec<PathBuf>, String> {
    if path.is_file() {
        return Ok(vec![path.to_path_buf()]);
    }
    if !path.is_dir() {
        return Err(format!("{} was not found", path.display()));
    }
    let mut out = vec![];
    walk(path, &mut out)?;
    out.sort();
    Ok(out)
}

fn walk(dir: &Path, out: &mut Vec<PathBuf>) -> Result<(), String> {
    for e in fs::read_dir(dir).map_err(|e| format!("{}: {e}", dir.display()))? {
        let e = e.map_err(|e| e.to_string())?;
        let (name, kind) = (e.file_name().to_string_lossy().into_owned(), e.file_type().map_err(|e| e.to_string())?);
        if kind.is_dir() && !name.starts_with('.') && name != "target" {
            walk(&e.path(), out)?;
        } else if kind.is_file() && name.ends_with(".test.neno") {
            out.push(e.path());
        }
    }
    Ok(())
}

pub fn uses_testkit(source: &str) -> bool {
    source.lines().any(|l| l.trim_end() == "use the test plugin")
}

/// `want` is the text of NAME.expect; it is used only when the test does not use test.
pub fn judge(log: &str, end: End, test: bool, want: Option<&str>) -> Outcome {
    let mut o = Outcome::default();
    let lines: Vec<&str> = log.lines().collect();
    match (test, want) {
        (false, None) => o.failed.push("it has no checks: use the test plugin, or put the wanted output in a .expect file beside it".into()),
        (false, Some(w)) => {
            let w: Vec<&str> = w.lines().collect();
            for i in 0..w.len().max(lines.len()) {
                match (lines.get(i), w.get(i)) {
                    (Some(a), Some(b)) if a == b => o.passed += 1,
                    (a, b) => {
                        let show = |x: Option<&&str>| x.map_or("<no line>".to_string(), |s| s.to_string());
                        o.failed.push(format!("line {}\n  got {}\n  want {}", i + 1, show(a), show(b)));
                    }
                }
            }
            if w.is_empty() {
                o.failed.push("the .expect file is empty".into());
            }
        }
        (true, _) => {
            for (i, l) in lines.iter().enumerate() {
                if l.starts_with("ok ") {
                    o.passed += 1;
                } else if let Some(name) = l.strip_prefix("bad ") {
                    let more: Vec<&str> = lines[i + 1..].iter().take(2).take_while(|x| x.starts_with("  ")).copied().collect();
                    o.failed.push(std::iter::once(name).chain(more).collect::<Vec<_>>().join("\n"));
                }
            }
            if o.passed + o.failed.len() == 0 {
                o.failed.push("it made no checks".into());
            }
            if end == End::Code(0) && lines.last() != Some(&DONE) {
                o.failed.push(format!("it stopped before its end: the last line is not {DONE}"));
            }
        }
    }
    match end {
        End::Code(0) => {}
        End::Code(c) => o.failed.push(format!("the program ended with exit code {c}")),
        End::Timeout(s) => o.failed.push(format!("it did not end within {s} s")),
    }
    o
}

pub fn report(file: &Path, o: &Outcome) -> String {
    let mut s = format!("{} {}: {} passed, {} failed\n", if o.failed.is_empty() { "ok  " } else { "FAIL" }, file.display(), o.passed, o.failed.len());
    for f in &o.failed {
        s.push_str(&format!("       {}\n", f.replace('\n', "\n       ")));
    }
    s
}

/// `one` builds and runs a file and gives its log and how it ended; an error is a failed test, not the end of the run.
pub fn run(path: &Path, mut one: impl FnMut(&Path) -> Result<(String, End), String>) -> Result<i32, String> {
    let files = find(path)?;
    if files.is_empty() {
        println!("no test files (*.test.neno) in {}", path.display());
        return Ok(1);
    }
    let (mut passed, mut failed, mut bad_files) = (0, 0, 0);
    for f in &files {
        let o = match fs::read_to_string(f).map_err(|e| e.to_string()).and_then(|src| one(f).map(|r| (src, r))) {
            Ok((src, (log, end))) => {
                let expect = f.to_string_lossy().strip_suffix(".test.neno").and_then(|b| fs::read_to_string(format!("{b}.expect")).ok());
                judge(&log, end, uses_testkit(&src), expect.as_deref())
            }
            Err(e) => Outcome { passed: 0, failed: vec![format!("it was not built: {e}")] },
        };
        print!("{}", report(f, &o));
        passed += o.passed;
        failed += o.failed.len();
        bad_files += usize::from(!o.failed.is_empty());
    }
    println!("{} files, {passed} passed, {failed} failed", files.len());
    Ok(if bad_files == 0 { 0 } else { 1 })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_clean_run_passes_and_every_bad_end_fails() {
        let good = "ok a\nok b\ntest.done\n";
        assert_eq!(judge(good, End::Code(0), true, None), Outcome { passed: 2, failed: vec![] });
        assert_eq!(judge(good, End::Code(1), true, None).failed.len(), 1);
        assert_eq!(judge(good, End::Timeout(5), true, None).failed, vec!["it did not end within 5 s"]);
        assert_eq!(judge("ok a\n", End::Code(0), true, None).failed.len(), 1);
        assert_eq!(judge("test.done\n", End::Code(0), true, None).failed, vec!["it made no checks"]);
        assert_eq!(judge("ok a\n", End::Code(0), false, None).failed.len(), 1);
    }

    #[test]
    fn a_bad_check_shows_what_it_got_and_wanted() {
        let o = judge("ok a\nbad sum\n  got 3\n  want 4\nok b\ntest.done\n", End::Code(0), true, None);
        assert_eq!((o.passed, o.failed), (2, vec!["sum\n  got 3\n  want 4".to_string()]));
    }

    #[test]
    fn an_expect_file_is_compared_line_by_line_both_ways() {
        assert_eq!(judge("1\n2\n", End::Code(0), false, Some("1\n2\n")).failed.len(), 0);
        assert_eq!(judge("1\n", End::Code(0), false, Some("1\n2\n")).failed.len(), 1);
        assert_eq!(judge("1\n2\n3\n", End::Code(0), false, Some("1\n2\n")).failed.len(), 1);
        assert_eq!(judge("", End::Code(0), false, Some("")).failed.len(), 1);
    }

    #[test]
    fn the_finder_sorts_and_skips_hidden_folders_and_target() {
        let d = std::env::temp_dir().join(format!("neno-testcmd-{}", std::process::id()));
        for p in ["b.test.neno", "a/x.test.neno", ".git/h.test.neno", "target/t.test.neno", "plain.neno"] {
            fs::create_dir_all(d.join(p).parent().unwrap()).unwrap();
            fs::write(d.join(p), "").unwrap();
        }
        let got: Vec<String> = find(&d).unwrap().iter().map(|p| p.strip_prefix(&d).unwrap().to_string_lossy().into_owned()).collect();
        assert_eq!(got, ["a/x.test.neno", "b.test.neno"]);
        assert!(find(&d.join("none")).is_err());
        fs::remove_dir_all(&d).unwrap();
    }
}
