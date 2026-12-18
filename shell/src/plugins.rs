//! `use the NAME plugin` (0.1.1). The shell puts the plugin file's sentences in place of the
//! line before it splits the source, so the model sees ordinary `define` and `when the program starts` blocks. Same rules as
//! `tools/refc/plugins.py`: the file is `plugins/NAME.neno` beside the source, else `$NENO_HOME/plugins/NAME.neno` (default ~/.neno);
//! it may hold only `define` blocks and `when the program starts` blocks and no `use`; its sha256 is locked in FILE.lock as one line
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

fn find(name: &str, src: &Path, home: Option<&Path>) -> Result<PathBuf, String> {
    let beside = src.parent().unwrap_or(Path::new("")).join("plugins").join(format!("{name}.neno"));
    let in_home = home.map(|h| h.join("plugins").join(format!("{name}.neno")));
    [Some(beside), in_home].into_iter().flatten().find(|f| f.is_file()).ok_or_else(|| {
        format!("the {name} plugin was not found: looked for plugins/{name}.neno beside {} and in ~/.neno/plugins", src.file_name().map(|f| f.to_string_lossy().into_owned()).unwrap_or_default())
    })
}

/// The `plugin NAME SHA` lines of a lock file (the other lines are accepted-line keys, see `main.rs`).
pub fn plugin_lines(lock_text: &str) -> Vec<String> {
    lock_text.lines().filter(|l| { let p: Vec<&str> = l.split_whitespace().collect(); p.len() == 3 && p[0] == "plugin" }).map(String::from).collect()
}

/// The source with every `use the NAME plugin` line replaced by the plugin's lines. A first use adds `plugin NAME SHA` to FILE.lock.
pub fn expand(text: &str, src: &Path, home: Option<&Path>) -> Result<String, String> {
    if !text.lines().any(|l| use_name(l).is_some()) {
        return Ok(text.to_string());
    }
    let lock = PathBuf::from(format!("{}.lock", src.display()));
    let old = std::fs::read_to_string(&lock).unwrap_or_default();
    let mut locked: Vec<(String, String)> = plugin_lines(&old).iter().map(|l| { let p: Vec<&str> = l.split_whitespace().collect(); (p[1].to_string(), p[2].to_string()) }).collect();
    let (mut out, mut new): (Vec<String>, Vec<String>) = (Vec::new(), Vec::new());
    for l in text.lines() {
        let Some(name) = use_name(l) else { out.push(l.to_string()); continue };
        let f = find(name, src, home)?;
        let data = std::fs::read(&f).map_err(|e| format!("{}: {e}", f.display()))?;
        let sha = sha256::hex_of_parts(&[&data]);
        match locked.iter().find(|(n, _)| n == name) {
            Some((_, s)) if *s != sha => return Err(format!("the {name} plugin changed: {} has sha256 {sha} but the lock file says {s}", f.display())),
            Some(_) => {}
            None => {
                locked.push((name.to_string(), sha.clone()));
                new.push(format!("plugin {name} {sha}"));
            }
        }
        let body = String::from_utf8(data).map_err(|_| format!("the {name} plugin is not text (UTF-8)"))?;
        for pl in body.lines() {
            if !pl.trim().is_empty() && !pl.starts_with([' ', '#']) && !pl.starts_with("define ") && !pl.starts_with("when the program starts") {
                return Err(format!("the {name} plugin may only hold define blocks and `when the program starts` blocks; got: {}", pl.chars().take(60).collect::<String>()));
            }
            if pl.starts_with("use ") {
                return Err(format!("the {name} plugin uses another plugin; plugins do not nest in 0.1.1"));
            }
            out.push(pl.to_string());
        }
    }
    if !new.is_empty() {
        let sep = if old.is_empty() || old.ends_with('\n') { "" } else { "\n" };
        std::fs::write(&lock, format!("{old}{sep}{}\n", new.join("\n"))).map_err(|e| format!("{}: {e}", lock.display()))?;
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
        let got = expand(text, &src, None).unwrap();
        assert_eq!(got, "define \"twice\" taking x\n  give back the x\nwhen the program starts\n  log 1\n");
        let sha = sha256::hex_of_parts(&[&std::fs::read(d.join("plugins/twice.neno")).unwrap()]);
        assert_eq!(std::fs::read_to_string(d.join("app.neno.lock")).unwrap(), format!("plugin twice {sha}\n"));
        assert_eq!(expand(text, &src, None).unwrap(), got, "a locked plugin expands the same again");
        std::fs::write(d.join("plugins/twice.neno"), "define \"twice\" taking x\n  give back 1\n").unwrap();
        assert!(expand(text, &src, None).unwrap_err().contains("changed"));
        std::fs::write(d.join("plugins/twice.neno"), "log 1\n").unwrap();
        std::fs::remove_file(d.join("app.neno.lock")).unwrap();
        assert!(expand(text, &src, None).unwrap_err().contains("may only hold"));
        assert!(expand(text, &d.join("x/app.neno"), None).unwrap_err().contains("not found"));
    }

    #[test]
    fn the_home_folder_is_the_second_place_and_a_missing_plugin_is_named() {
        let d = tmp("b");
        let home = tmp("home");
        std::fs::write(home.join("plugins/p.neno"), "define \"p\" taking x\n  give back the x\n").unwrap();
        let got = expand("use the p plugin\n", &d.join("app.neno"), Some(&home)).unwrap();
        assert!(got.starts_with("define \"p\""));
        assert!(expand("use the q plugin\n", &d.join("app.neno"), Some(&home)).unwrap_err().contains("the q plugin was not found"));
    }

    #[test]
    fn expands_the_shared_fixture_exactly_as_the_reference_path_does() {
        // shell/tests/fixtures/plugins/expected.txt is written by tools/refc/plugins.py; tools/tests/lang011/run.py checks refc against it too
        let d = tmp("fx");
        for (f, text) in [("app.neno", include_str!("../tests/fixtures/plugins/app.neno")), ("plugins/twice.neno", include_str!("../tests/fixtures/plugins/plugins/twice.neno")), ("plugins/label.neno", include_str!("../tests/fixtures/plugins/plugins/label.neno"))] {
            std::fs::write(d.join(f), text).unwrap();
        }
        let got = expand(include_str!("../tests/fixtures/plugins/app.neno"), &d.join("app.neno"), None).unwrap();
        assert_eq!(got, include_str!("../tests/fixtures/plugins/expected.txt"));
        let lock = std::fs::read_to_string(d.join("app.neno.lock")).unwrap();
        assert_eq!(plugin_lines(&lock).len(), 2);
    }

    #[test]
    fn plugin_lines_are_picked_out_of_a_lock_file() {
        assert_eq!(plugin_lines("1f 2a\nplugin x abc\nplugin y\nzz 11\nplugin z def\n"), vec!["plugin x abc".to_string(), "plugin z def".to_string()]);
    }
}
