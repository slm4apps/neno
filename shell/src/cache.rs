//! Build caches. Everything here is an accelerator only: a missing, damaged or unwritable cache falls back to
//! doing the work, and a hit returns exactly the bytes the work would have produced (the model is greedy and
//! deterministic, the runtime is a constant), so a cache can never change what a build emits.
use std::{fs, path::PathBuf};

/// FNV-1a, 64 bit. Keys only; an entry also stores the full text it belongs to, so a collision cannot be served.
pub fn fnv64(parts: &[&[u8]]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for p in parts {
        for &b in *p {
            h ^= b as u64;
            h = h.wrapping_mul(0x100000001b3);
        }
        h ^= 0xff; // a separator, so ["ab","c"] and ["a","bc"] differ
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

/// `$NENO_HOME`, else `~/.neno` (the home folder is HOME, or USERPROFILE on Windows).
pub fn home_dir() -> Option<PathBuf> {
    if let Ok(h) = std::env::var("NENO_HOME") {
        return Some(PathBuf::from(h));
    }
    let h = std::env::var("HOME").or_else(|_| std::env::var("USERPROFILE")).ok()?;
    Some(PathBuf::from(h).join(".neno"))
}

/// `$NENO_HOME/cache`, else `~/.neno/cache`; `NENO_NO_CACHE=1` turns every cache off.
pub fn dir() -> Option<PathBuf> {
    if std::env::var("NENO_NO_CACHE").map(|v| v == "1").unwrap_or(false) {
        return None;
    }
    let d = home_dir()?.join("cache");
    fs::create_dir_all(&d).ok()?;
    Some(d)
}

/// Write to a temporary name, then rename: a reader never sees half a file, and two builds at once are safe.
pub fn write_atomic(path: &std::path::Path, bytes: &[u8]) {
    let tmp = path.with_extension(format!("tmp{}", std::process::id()));
    if fs::write(&tmp, bytes).is_ok() && fs::rename(&tmp, path).is_err() {
        let _ = fs::remove_file(&tmp);
    }
}

/// One finished line: the model's output tokens and the confidence of each.
#[derive(Clone)]
pub struct Reading {
    pub toks: Vec<usize>,
    pub conf: Vec<f32>,
}

/// The line cache of one model: key = the exact text the model saw (after the shell named the literals).
pub struct LineCache {
    path: Option<PathBuf>,
    pub entries: std::collections::HashMap<Vec<u8>, Reading>,
    dirty: bool,
}

impl LineCache {
    /// `model_id` identifies the weights and the format they speak (hash of the weights file).
    pub fn open(model_id: u64) -> LineCache {
        let path = dir().map(|d| d.join(format!("lines-{model_id:016x}.bin")));
        let mut c = LineCache { path, entries: Default::default(), dirty: false };
        if let Some(buf) = c.path.as_ref().and_then(|p| fs::read(p).ok()) {
            c.parse(&buf);
        }
        c
    }

    fn parse(&mut self, b: &[u8]) {
        let u32at = |at: usize| b.get(at..at + 4).map(|x| u32::from_le_bytes([x[0], x[1], x[2], x[3]]) as usize);
        let mut at = 0;
        while at < b.len() {
            let Some(n) = u32at(at) else { break };
            let Some(text) = b.get(at + 4..at + 4 + n) else { break };
            at += 4 + n;
            let Some(k) = u32at(at) else { break };
            at += 4;
            if b.len() < at + k * 6 {
                break; // a torn tail: keep what was read
            }
            let toks = (0..k).map(|i| u16::from_le_bytes([b[at + 2 * i], b[at + 2 * i + 1]]) as usize).collect();
            at += 2 * k;
            let conf = (0..k).map(|i| f32::from_le_bytes([b[at + 4 * i], b[at + 4 * i + 1], b[at + 4 * i + 2], b[at + 4 * i + 3]])).collect();
            at += 4 * k;
            self.entries.insert(text.to_vec(), Reading { toks, conf });
        }
    }

    pub fn get(&self, text: &[u8]) -> Option<&Reading> {
        self.entries.get(text)
    }

    pub fn put(&mut self, text: &[u8], r: Reading) {
        if self.path.is_some() && !self.entries.contains_key(text) {
            self.entries.insert(text.to_vec(), r);
            self.dirty = true;
        }
    }

    /// Writes the whole file again when something was added (a few KB per hundred lines).
    pub fn save(&self) {
        let (Some(p), true) = (&self.path, self.dirty) else { return };
        let mut keys: Vec<&Vec<u8>> = self.entries.keys().collect();
        keys.sort(); // same cache, same bytes
        let mut out = Vec::new();
        for k in keys {
            let r = &self.entries[k];
            out.extend((k.len() as u32).to_le_bytes());
            out.extend(k.iter());
            out.extend((r.toks.len() as u32).to_le_bytes());
            for &t in &r.toks {
                out.extend((t as u16).to_le_bytes());
            }
            for &c in &r.conf {
                out.extend(c.to_le_bytes());
            }
        }
        write_atomic(p, &out);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fnv_separates_parts() {
        assert_ne!(fnv64(&[b"ab", b"c"]), fnv64(&[b"a", b"bc"]));
        assert_eq!(fnv64(&[b"x"]), fnv64(&[b"x"]));
    }

    #[test]
    fn line_cache_round_trip_and_torn_tail() {
        let mut c = LineCache { path: None, entries: Default::default(), dirty: false };
        let mut bytes = Vec::new();
        for (k, toks, conf) in [(&b"line one"[..], vec![1usize, 2, 264], vec![0.5f32, 1.0, 0.25]), (&b"line two"[..], vec![7], vec![0.9])] {
            bytes.extend((k.len() as u32).to_le_bytes());
            bytes.extend(k);
            bytes.extend((toks.len() as u32).to_le_bytes());
            for &t in &toks { bytes.extend((t as u16).to_le_bytes()); }
            for &x in &conf { bytes.extend(x.to_le_bytes()); }
        }
        c.parse(&bytes);
        assert_eq!(c.get(b"line one").unwrap().toks, vec![1, 2, 264]);
        assert_eq!(c.get(b"line two").unwrap().conf, vec![0.9]);
        // a file cut anywhere keeps only whole entries and never panics
        for cut in 0..bytes.len() {
            let mut t = LineCache { path: None, entries: Default::default(), dirty: false };
            t.parse(&bytes[..cut]);
            assert!(t.entries.len() <= 2);
        }
    }
}
