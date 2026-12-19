//! `use the NAME plugin` (0.1.1). The shell puts the plugin file's sentences in place of the
//! line before it splits the source, so the model sees ordinary `define` and `when the program starts` blocks. Same rules as
//! `tools/refc/plugins.py`: the file is `plugins/NAME.neno` beside the source, else `$NENO_HOME/plugins/NAME.neno` (default ~/.neno);
//! it may hold `define` blocks, `when the program starts` blocks, `use the NAME plugin` lines (each plugin comes in once, after the plugins it uses; a circle is
//! refused) and top-level `make a buffer of N bytes as NAME` / `remember V as NAME` lines; its sha256 is locked in FILE.lock as one line
//! `plugin NAME SHA256HEX` (a first use adds the line, a changed file is refused).

use crate::sha256;
use std::path::{Path, PathBuf};

/// `use the NAME plugin` (NAME: a lower case letter, then letters, digits, underscores), nothing else on the line but trailing white space.
fn use_name(line: &str) -> Option<&str> {
    let rest = line.strip_prefix("use the ")?;
    let end = rest.find(|c: char| !(c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')).unwrap_or(rest.len());
    let name = &rest[..end];
    if !name.chars().next().map_or(false, |c| c.is_ascii_lowercase()) {
        return None;
    }
    (rest[end..].strip_prefix(" plugin")?.trim().is_empty()).then_some(name)
}

/// The first place that holds the plugin: the chosen folder (`--plugins`, else NENO_PLUGINS), plugins/ beside the source, the home folder.
fn find(name: &str, src: &Path, chosen: Option<&Path>, home: Option<&Path>) -> Result<PathBuf, String> {
    let file = format!("{name}.neno");
    let picked = chosen.map(|c| c.join(&file));
    let beside = src.parent().unwrap_or(Path::new("")).join("plugins").join(&file);
    let in_home = home.map(|h| h.join("plugins").join(&file));
    [picked, Some(beside), in_home].into_iter().flatten().find(|f| f.is_file()).ok_or_else(|| {
        let first = chosen.map(|c| format!("in {}, ", c.display())).unwrap_or_default();
        format!("the {name} plugin was not found: looked for {first}plugins/{name}.neno beside {} and in ~/.neno/plugins", src.file_name().map(|f| f.to_string_lossy().into_owned()).unwrap_or_default())
    })
}

/// The `plugin NAME SHA` lines of a lock file (the other lines are accepted-line keys, see `main.rs`).
pub fn plugin_lines(lock_text: &str) -> Vec<String> {
    lock_text.lines().filter(|l| { let p: Vec<&str> = l.split_whitespace().collect(); p.len() == 3 && p[0] == "plugin" }).map(String::from).collect()
}

/// `make a buffer of N bytes as NAME` or `remember "TEXT" as NAME` / `remember N as NAME`: a value a plugin owns for the whole program (the regex OWN of `plugins.py`).
fn owns_value(line: &str) -> bool {
    let line = line.trim_end();
    let digits = |s: &str| !s.is_empty() && s.chars().all(|c| c.is_ascii_digit());
    let rest = if let Some(r) = line.strip_prefix("make a buffer of ") {
        let Some((n, r)) = r.split_once(" bytes as ") else { return false };
        if !digits(n) { return false }
        r
    } else if let Some(r) = line.strip_prefix("remember ") {
        let r = if let Some(q) = r.strip_prefix('"') {
            let Some(end) = q.find('"') else { return false };
            q[end + 1..].strip_prefix(" as ")
        } else {
            let end = r.find(' ').unwrap_or(r.len());
            if !digits(&r[..end]) { return false }
            r[end..].strip_prefix(" as ")
        };
        let Some(r) = r else { return false };
        r
    } else {
        return false;
    };
    let mut cs = rest.chars();
    cs.next().map_or(false, |c| c.is_ascii_lowercase() || c == '_') && cs.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
}

struct Loader<'a> {
    src: &'a Path,
    chosen: Option<&'a Path>,
    home: Option<&'a Path>,
    locked: Vec<(String, String)>,
    new: Vec<String>,
    done: Vec<String>,
}

impl Loader<'_> {
    /// The lines of the plugin NAME (the plugins it uses first, depth first, in the order of its use lines), or nothing if it is already in.
    fn body(&mut self, name: &str, chain: &[String]) -> Result<Vec<String>, String> {
        if let Some(at) = chain.iter().position(|c| c == name) {
            let mut ring: Vec<&str> = chain[at..].iter().map(|s| s.as_str()).collect();
            ring.push(name);
            return Err(format!("the plugins use each other in a circle: {}", ring.join(" -> ")));
        }
        if self.done.iter().any(|d| d == name) {
            return Ok(Vec::new());
        }
        let f = find(name, self.src, self.chosen, self.home)?;
        let data = std::fs::read(&f).map_err(|e| format!("{}: {e}", f.display()))?;
        let sha = sha256::hex_of_parts(&[&data]);
        match self.locked.iter().find(|(n, _)| n == name) {
            Some((_, s)) if *s != sha => return Err(format!("the {name} plugin changed: {} has sha256 {sha} but the lock file says {s}", f.display())),
            Some(_) => {}
            None => {
                self.locked.push((name.to_string(), sha.clone()));
                self.new.push(format!("plugin {name} {sha}"));
            }
        }
        let text = String::from_utf8(data).map_err(|_| format!("the {name} plugin is not text (UTF-8)"))?;
        let mut here = chain.to_vec();
        here.push(name.to_string());
        let mut out = Vec::new();
        for pl in text.lines() {
            if let Some(used) = use_name(pl) {
                out.extend(self.body(used, &here)?);
                continue;
            }
            if !pl.trim().is_empty() && !pl.starts_with([' ', '#']) && !pl.starts_with("define ") && !pl.starts_with("when the program starts") && !owns_value(pl) {
                return Err(format!("the {name} plugin may only hold define blocks, `when the program starts` blocks, `use the NAME plugin` lines and top-level `make a buffer of N bytes as NAME` / `remember V as NAME` lines; got: {}", pl.chars().take(60).collect::<String>()));
            }
            out.push(pl.to_string());
        }
        self.done.push(name.to_string());
        Ok(out)
    }
}

/// The source with every `use the NAME plugin` line replaced by the plugin's lines (a plugin's own `use` lines are replaced the same way: each plugin
/// comes in once, at its first use, after the plugins it uses). A first use adds `plugin NAME SHA` to FILE.lock, in the order the plugins came in.
pub fn expand(text: &str, src: &Path, chosen: Option<&Path>, home: Option<&Path>) -> Result<String, String> {
    if !text.lines().any(|l| use_name(l).is_some()) {
        return Ok(text.to_string());
    }
    let lock = PathBuf::from(format!("{}.lock", src.display()));
    let old = std::fs::read_to_string(&lock).unwrap_or_default();
    let locked: Vec<(String, String)> = plugin_lines(&old).iter().map(|l| { let p: Vec<&str> = l.split_whitespace().collect(); (p[1].to_string(), p[2].to_string()) }).collect();
    let mut ld = Loader { src, chosen, home, locked, new: Vec::new(), done: Vec::new() };
    let mut out: Vec<String> = Vec::new();
    for l in text.lines() {
        match use_name(l) {
            Some(name) => out.extend(ld.body(name, &[])?),
            None => out.push(l.to_string()),
        }
    }
    if !ld.new.is_empty() {
        let sep = if old.is_empty() || old.ends_with('\n') { "" } else { "\n" };
        std::fs::write(&lock, format!("{old}{sep}{}\n", ld.new.join("\n"))).map_err(|e| format!("{}: {e}", lock.display()))?;
    }
    Ok(format!("{}\n", out.join("\n")))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("neno-plug-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(d.join("plugins")).unwrap();
        d
    }

    #[test]
    fn recognises_the_use_line() {
        assert_eq!(use_name("use the bytes plugin"), Some("bytes"));
        assert_eq!(use_name("use the a_1 plugin  "), Some("a_1"));
        for bad in ["use the Bytes plugin", "  use the x plugin", "use the x plugins", "use the plugin", "use the x plugin now", "use the 1x plugin"] {
            assert_eq!(use_name(bad), None, "{bad}");
        }
    }

    #[test]
    fn expands_locks_and_refuses_a_changed_plugin() {
        let d = tmp("a");
        std::fs::write(d.join("plugins/twice.neno"), "define \"twice\" taking x\n  give back the x\n").unwrap();
        let src = d.join("app.neno");
        let text = "use the twice plugin\nwhen the program starts\n  log 1\n";
        let got = expand(text, &src, None, None).unwrap();
        assert_eq!(got, "define \"twice\" taking x\n  give back the x\nwhen the program starts\n  log 1\n");
        let sha = sha256::hex_of_parts(&[&std::fs::read(d.join("plugins/twice.neno")).unwrap()]);
        assert_eq!(std::fs::read_to_string(d.join("app.neno.lock")).unwrap(), format!("plugin twice {sha}\n"));
        assert_eq!(expand(text, &src, None, None).unwrap(), got, "a locked plugin expands the same again");
        std::fs::write(d.join("plugins/twice.neno"), "define \"twice\" taking x\n  give back 1\n").unwrap();
        assert!(expand(text, &src, None, None).unwrap_err().contains("changed"));
        std::fs::write(d.join("plugins/twice.neno"), "log 1\n").unwrap();
        std::fs::remove_file(d.join("app.neno.lock")).unwrap();
        assert!(expand(text, &src, None, None).unwrap_err().contains("may only hold"));
        assert!(expand(text, &d.join("x/app.neno"), None, None).unwrap_err().contains("not found"));
    }

    #[test]
    fn the_chosen_folder_comes_first_and_the_others_still_count() {
        let (d, c) = (tmp("near"), tmp("chosen"));
        std::fs::write(d.join("plugins/p.neno"), "define \"p\"\n  give back 1\n").unwrap();
        std::fs::write(d.join("plugins/q.neno"), "define \"q\"\n  give back 3\n").unwrap();
        std::fs::write(c.join("p.neno"), "define \"p\"\n  give back 2\n").unwrap();
        let app = d.join("app.neno");
        assert_eq!(find("p", &app, Some(&c), None).unwrap(), c.join("p.neno"));
        assert_eq!(find("p", &app, None, None).unwrap(), d.join("plugins/p.neno"));
        assert_eq!(find("q", &app, Some(&c), None).unwrap(), d.join("plugins/q.neno"));
        assert!(find("z", &app, Some(&c), None).unwrap_err().contains(&c.display().to_string()));
    }

    #[test]
    fn the_home_folder_is_the_second_place_and_a_missing_plugin_is_named() {
        let d = tmp("b");
        let home = tmp("home");
        std::fs::write(home.join("plugins/p.neno"), "define \"p\" taking x\n  give back the x\n").unwrap();
        let got = expand("use the p plugin\n", &d.join("app.neno"), None, Some(&home)).unwrap();
        assert!(got.starts_with("define \"p\""));
        assert!(expand("use the q plugin\n", &d.join("app.neno"), None, Some(&home)).unwrap_err().contains("the q plugin was not found"));
    }

    #[test]
    fn expands_the_shared_fixture_exactly_as_the_reference_path_does() {
        // shell/tests/fixtures/plugins/expected.txt is written by tools/refc/plugins.py; tools/tests/lang011/run.py checks refc against it too
        let d = tmp("fx");
        for (f, text) in [("app.neno", include_str!("../tests/fixtures/plugins/app.neno")), ("plugins/twice.neno", include_str!("../tests/fixtures/plugins/plugins/twice.neno")), ("plugins/label.neno", include_str!("../tests/fixtures/plugins/plugins/label.neno"))] {
            std::fs::write(d.join(f), text).unwrap();
        }
        let got = expand(include_str!("../tests/fixtures/plugins/app.neno"), &d.join("app.neno"), None, None).unwrap();
        assert_eq!(got, include_str!("../tests/fixtures/plugins/expected.txt"));
        let lock = std::fs::read_to_string(d.join("app.neno.lock")).unwrap();
        assert_eq!(plugin_lines(&lock).len(), 2);
    }

    #[test]
    fn a_plugin_may_use_another_plugin_once_dependencies_first_and_a_circle_is_refused() {
        // mirrors test_plugin_nesting in tools/tests/lang02/run.py
        let d = tmp("nest");
        std::fs::write(d.join("plugins/json.neno"), "define \"json.field\" taking doc\n  give back the doc\n\ndefine \"json.count\" taking doc\n  give back 1\n").unwrap();
        std::fs::write(d.join("plugins/small.neno"), "use the json plugin\n\ndefine \"small.count\" taking doc\n  do \"json.count\" with the doc as n\n  give back the n\n").unwrap();
        let both = "use the json plugin\nuse the small plugin\nuse the json plugin\n\nwhen the program starts\n  log 1\n";
        let got = expand(both, &d.join("both.neno"), None, None).unwrap();
        assert_eq!(got.matches("define \"json.field\"").count(), 1);
        assert!(got.find("define \"json.field\"").unwrap() < got.find("define \"small.count\"").unwrap());
        let lock = std::fs::read_to_string(d.join("both.neno.lock")).unwrap();
        let names: Vec<&str> = lock.lines().map(|l| l.split(' ').nth(1).unwrap()).collect();
        assert_eq!(names, ["json", "small"]);
        // only the outer plugin: the plugin it uses comes in, and is locked after it
        let only = expand("use the small plugin\n", &d.join("only.neno"), None, None).unwrap();
        assert!(only.starts_with("define \"json.field\""));
        let lock = std::fs::read_to_string(d.join("only.neno.lock")).unwrap();
        assert_eq!(lock.lines().map(|l| l.split(' ').nth(1).unwrap()).collect::<Vec<_>>(), ["small", "json"]);
        std::fs::write(d.join("plugins/a.neno"), "use the b plugin\n").unwrap();
        std::fs::write(d.join("plugins/b.neno"), "use the a plugin\n").unwrap();
        let e = expand("use the a plugin\n", &d.join("circle.neno"), None, None).unwrap_err();
        assert_eq!(e, "the plugins use each other in a circle: a -> b -> a");
        std::fs::write(d.join("plugins/s.neno"), "use the s plugin\n").unwrap();
        assert_eq!(expand("use the s plugin\n", &d.join("self.neno"), None, None).unwrap_err(), "the plugins use each other in a circle: s -> s");
        assert!(!d.join("circle.neno.lock").exists(), "a refused program writes no lock");
    }

    #[test]
    fn a_plugin_may_own_a_buffer_and_a_value_but_no_other_top_level_line() {
        // mirrors test_plugin_state in tools/tests/lang02/run.py
        let d = tmp("state");
        let tally = "make a buffer of 4 bytes as tally_count\nremember 7 as tally_step\nremember \"a b\" as tally_name\n\ndefine \"tally.get\"\n  give back 1\n";
        std::fs::write(d.join("plugins/tally.neno"), tally).unwrap();
        let got = expand("use the tally plugin\n", &d.join("p.neno"), None, None).unwrap();
        assert_eq!(got, tally);
        for bad in ["log 1", "make a buffer of x bytes as a", "make a buffer of 4 bytes as A", "remember 7 as", "remember \"x as y", "remember the x as y", "remember 7 as a b", "make a buffer of 4 bytes as a extra"] {
            std::fs::write(d.join("plugins/bad.neno"), format!("{bad}\n")).unwrap();
            let e = expand("use the bad plugin\n", &d.join(format!("q{}.neno", bad.len())), None, None).unwrap_err();
            assert!(e.starts_with("the bad plugin may only hold define blocks, `when the program starts` blocks, `use the NAME plugin` lines"), "{bad}: {e}");
            assert!(e.ends_with(&format!("; got: {bad}")), "{e}");
        }
    }

    #[test]
    fn expands_nested_plugins_exactly_as_the_reference_path_does() {
        // shell/tests/fixtures/plugins_nested/expected.txt and expected.lock were written by tools/refc/plugins.py (plugins.expand on app.neno beside plugins/; the lock file is app.neno.lock):
        //   python3 -I -c 'import sys,shutil,tempfile; from pathlib import Path; sys.path.insert(0,"tools/refc"); import plugins; fx=Path("shell/tests/fixtures/plugins_nested"); d=Path(tempfile.mkdtemp()); shutil.copytree(fx/"plugins",d/"plugins"); shutil.copy(fx/"app.neno",d/"app.neno"); (fx/"expected.txt").write_text(plugins.expand((d/"app.neno").read_text(),d/"app.neno")); (fx/"expected.lock").write_text((d/"app.neno.lock").read_text())'
        let d = tmp("fxn");
        for (f, text) in [("app.neno", include_str!("../tests/fixtures/plugins_nested/app.neno")), ("plugins/tally.neno", include_str!("../tests/fixtures/plugins_nested/plugins/tally.neno")), ("plugins/small.neno", include_str!("../tests/fixtures/plugins_nested/plugins/small.neno")), ("plugins/util.neno", include_str!("../tests/fixtures/plugins_nested/plugins/util.neno"))] {
            std::fs::write(d.join(f), text).unwrap();
        }
        let got = expand(include_str!("../tests/fixtures/plugins_nested/app.neno"), &d.join("app.neno"), None, None).unwrap();
        assert_eq!(got, include_str!("../tests/fixtures/plugins_nested/expected.txt"));
        assert_eq!(std::fs::read_to_string(d.join("app.neno.lock")).unwrap(), include_str!("../tests/fixtures/plugins_nested/expected.lock"));
    }

    #[test]
    fn plugin_lines_are_picked_out_of_a_lock_file() {
        assert_eq!(plugin_lines("1f 2a\nplugin x abc\nplugin y\nzz 11\nplugin z def\n"), vec!["plugin x abc".to_string(), "plugin z def".to_string()]);
    }
}
