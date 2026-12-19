//! `neno boxy`: a small game, written in Neno (examples/games02/boxy.neno), that comes with the compiler. Not in the help text: it is for those who find it.
//! Each build carries the finished program for its own system only (about 0.2 MB). shell/assets/README.md says how to make the files again.
use std::{env, fs, io::IsTerminal, io::Write, path::PathBuf, process, thread::sleep, time::Duration, time::Instant};

#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
const GAME: &[u8] = include_bytes!("../assets/boxy-macos-arm64");
#[cfg(all(any(target_os = "linux", target_os = "android"), target_arch = "aarch64"))]
const GAME: &[u8] = include_bytes!("../assets/boxy-linux-arm64");
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
const GAME: &[u8] = include_bytes!("../assets/boxy-linux-x86");
#[cfg(not(any(
    all(target_os = "macos", target_arch = "aarch64"),
    all(any(target_os = "linux", target_os = "android"), target_arch = "aarch64"),
    all(target_os = "linux", target_arch = "x86_64")
)))]
const GAME: &[u8] = &[];

fn place() -> Result<PathBuf, String> {
    put("boxy", GAME)
}

/// Puts a program that comes with the compiler in ~/.neno/cache (again when the file there is not this build's) and gives its path.
pub fn put(name: &str, program: &[u8]) -> Result<PathBuf, String> {
    let home = env::var_os("HOME").ok_or(format!("{name} needs a home folder (HOME is not set)"))?;
    let dir = PathBuf::from(home).join(".neno/cache");
    let path = dir.join(name);
    if fs::read(&path).map(|b| b == program).unwrap_or(false) {
        return Ok(path);
    }
    let tmp = dir.join(format!("{name}.{}", process::id()));
    let write = || -> std::io::Result<()> {
        fs::create_dir_all(&dir)?;
        fs::write(&tmp, program)?;
        #[cfg(unix)]
        fs::set_permissions(&tmp, std::os::unix::fs::PermissionsExt::from_mode(0o755))?;
        fs::rename(&tmp, &path)
    };
    write().map_err(|e| format!("{name} could not be written to {}: {e}", dir.display()))?;
    Ok(path)
}

extern "C" {
    fn signal(number: i32, action: usize) -> usize;
    fn tcflush(file: i32, queue: i32) -> i32;
}
const TCIFLUSH: i32 = if cfg!(target_os = "macos") { 1 } else { 0 };
extern "C" fn nothing(_: i32) {}

/// The terminal as it was before the game. Control and C stops the game and the command, not this program, so that it can put the terminal back.
struct Screen(Option<String>);
impl Screen {
    fn keep() -> Screen {
        let f: extern "C" fn(i32) = nothing;
        unsafe { signal(2, f as usize) }; // a program started from here gets the normal action again
        let out = process::Command::new("stty").arg("-g").stdin(process::Stdio::inherit()).output();
        Screen(out.ok().filter(|o| o.status.success()).map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string()))
    }
    fn back(&self) {
        print!("\x1b[?7h\x1b[?1049l\x1b[?25h");
        let _ = std::io::stdout().flush();
        if let Some(s) = &self.0 {
            let _ = process::Command::new("stty").arg(s).status();
        }
        unsafe { tcflush(0, TCIFLUSH) }; // keys meant for the game do not go to the prompt
    }
}

fn code(s: process::ExitStatus) -> i32 {
    s.code().unwrap_or(130) // ended by a signal: control and C
}

/// `neno boxy`
pub fn play() -> Result<i32, String> {
    if GAME.is_empty() {
        return Err("boxy has no version for this system yet".into());
    }
    if !std::io::stdin().is_terminal() || !std::io::stdout().is_terminal() {
        return Err("boxy is a game: start it in a terminal".into());
    }
    let path = place()?;
    let screen = Screen::keep();
    let status = process::Command::new(path).status().map_err(|e| format!("boxy did not start: {e}"))?;
    if !status.success() {
        screen.back();
    }
    Ok(code(status))
}

/// Set for the command that runs beside the game: it then tells how many lines it has read (`tell`).
pub const PROGRESS: &str = "NENO_PROGRESS";
/// How long the game stays open after the command has ended.
const STAY: Duration = Duration::from_secs(3);
const MARK: char = '\u{2}'; // a progress line starts with it: shown while the work runs, left out of the final text

pub fn tell(done: usize, all: usize, named: &[u8]) {
    // the named text has the mark 1 and a number where a name or text of the user stood
    let text = String::from_utf8_lossy(named);
    let mut parts = text.split('\u{1}');
    let mut line = parts.next().unwrap_or("").to_string();
    for p in parts {
        line += "..";
        line += p.trim_start_matches(|c: char| c.is_ascii_digit());
    }
    println!("{MARK}read {done} of {all}: {line}");
}

/// The last lines of what the command said, under the 12 rows of the game, written in one piece so that the game's pictures and these lines do not mix.
fn panel(title: &str, said: &str, rows: usize, cols: usize) {
    const TOP: usize = 14;
    if rows <= TOP {
        return;
    }
    let cut = |s: &str| s.chars().filter(|c| !c.is_control()).take(cols.saturating_sub(1)).collect::<String>();
    let room = (rows - TOP).min(6);
    let lines: Vec<&str> = said.lines().filter(|l| !l.trim().is_empty()).collect();
    let mut out = format!("\x1b7\x1b[{TOP};1H\x1b[1m{}\x1b[0m\x1b[K", cut(title));
    for i in 0..room {
        let l = lines.get(lines.len().saturating_sub(room) + i).copied().unwrap_or("");
        out += &format!("\x1b[{};1H{}\x1b[K", TOP + 1 + i, cut(l));
    }
    out += "\x1b8";
    let mut o = std::io::stdout().lock();
    let _ = o.write_all(out.as_bytes());
    let _ = o.flush();
}

/// Rows and columns of the terminal.
fn size() -> (usize, usize) {
    let out = process::Command::new("stty").arg("size").stdin(process::Stdio::inherit()).output();
    let text = out.map(|o| String::from_utf8_lossy(&o.stdout).to_string()).unwrap_or_default();
    let mut n = text.split_whitespace().filter_map(|x| x.parse().ok());
    (n.next().unwrap_or(24), n.next().unwrap_or(80))
}

/// Prints the complete lines after `from` and gives the new place. Progress lines replace each other, or are left out.
fn follow(said: &str, from: usize, progress: bool) -> usize {
    let end = said.rfind('\n').map_or(0, |i| i + 1).max(from);
    for l in said[from..end].lines() {
        match l.strip_prefix(MARK) {
            Some(p) if progress => print!("\r\x1b[K{p}"),
            Some(_) => {}
            None => println!("{}{l}", if progress { "\r\x1b[K" } else { "" }),
        }
    }
    let _ = std::io::stdout().flush();
    end
}

/// `neno build ... --boxy`: the same command without the word runs beside the game, its last lines stand under the game. Three seconds after it ends, the game closes and everything the command said is shown;
/// its status is the status. Who leaves the game early sees the command go on.
/// The game never decides about the work: without a terminal, without a game for this system, or for a command that is done at once, the command just runs.
pub fn beside(args: &[String]) -> Result<i32, String> {
    let me = env::current_exe().map_err(|e| e.to_string())?;
    let mut work = process::Command::new(me);
    work.args(args);
    let terminal = std::io::stdin().is_terminal() && std::io::stdout().is_terminal();
    let game = if terminal && !GAME.is_empty() { place().ok() } else { None };
    let Some(game) = game else {
        return work.status().map(code).map_err(|e| e.to_string());
    };
    let log = env::temp_dir().join(format!("neno-boxy-{}.txt", process::id()));
    let file = fs::File::create(&log).map_err(|e| format!("{}: {e}", log.display()))?;
    if std::io::stderr().is_terminal() {
        work.stderr(file.try_clone().map_err(|e| e.to_string())?);
    }
    let said = || String::from_utf8_lossy(&fs::read(&log).unwrap_or_default()).to_string();
    let screen = Screen::keep();
    let mut work = work.env(PROGRESS, "1").stdin(process::Stdio::null()).stdout(file).spawn().map_err(|e| e.to_string())?;
    let start = Instant::now();
    let (mut player, mut asked, mut left, mut shown, mut tick) = (None, false, false, 0, 0usize);
    let (mut rows, mut cols) = (24, 80);
    let status = loop {
        if let Some(s) = work.try_wait().map_err(|e| e.to_string())? {
            break s;
        }
        if !asked && start.elapsed() > Duration::from_millis(700) {
            asked = true;
            player = process::Command::new(&game).spawn().ok();
        }
        if let Some(p) = player.as_mut() {
            if let Ok(Some(_)) = p.try_wait() {
                (player, left) = (None, true);
                screen.back();
            } else if tick % 4 == 0 {
                if tick % 20 == 0 {
                    (rows, cols) = size();
                }
                panel(&format!("{} s   neno {}", start.elapsed().as_secs(), args.join(" ")), &said(), rows, cols);
            }
            tick += 1;
        }
        if left {
            shown = follow(&said(), shown, true);
        }
        sleep(Duration::from_millis(50));
    };
    if let Some(mut p) = player {
        // the game stays a moment, so that it does not vanish in the middle of a jump; leaving it (q, control and C) ends the wait
        let end = Instant::now();
        let word = if status.success() { "done" } else { "failed" };
        while end.elapsed() < STAY && matches!(p.try_wait(), Ok(None)) {
            let left = (STAY - end.elapsed().min(STAY)).as_millis().div_ceil(1000);
            panel(&format!("{word}, the game closes in {left} s   neno {}", args.join(" ")), &said(), rows, cols);
            sleep(Duration::from_millis(100));
        }
        let _ = p.kill();
        let _ = p.wait();
        screen.back();
    }
    let mut text = said();
    if !text.ends_with('\n') && !text.is_empty() {
        text.push('\n');
    }
    follow(&text, shown, left);
    let _ = fs::remove_file(&log);
    Ok(code(status))
}
