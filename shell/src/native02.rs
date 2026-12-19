//! Neno 0.2 without C: the model's units are instruction groups (tools/native/groups.py); this module decodes them, links them with the
//! Neno runtime (run loop, values, bytes; precompiled units in assets/native02.txt, made by shell/tools/gen_native02.py) and writes the
//! program file (ELF for linux-arm64, Mach-O for macos-arm64). It is a port of tools/native/link.py, elfwrite.py and machwrite.py: the same
//! input gives the same bytes. It lays no instruction of its own except the fixed start stub; every code byte is a group's.

use crate::abi_table::OPS;
use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap, HashSet};
use std::sync::OnceLock;

type R<T> = Result<T, String>;
const DATA_TXT: &str = include_str!("../assets/native02.txt");

pub struct Group {
    pub bytes: Vec<u8>,
    pub offs: Vec<(usize, String, Option<usize>, String)>,
    pub lp: Option<usize>,
}
pub struct Target {
    pub groups: HashMap<String, Group>,
    pub writes: HashSet<String>,
    /// linux-x86: the groups are x86-64 code (the converter target); the 0.2 model never writes them, the shell links the same operations with them.
    pub x86: bool,
}
#[derive(Clone, Debug, PartialEq)]
pub struct NUnit {
    pub ops: Vec<usize>,
    pub strings: Vec<Vec<u8>>,
    pub children: Vec<NUnit>,
}
pub struct Data {
    pub targets: HashMap<String, Target>,
    pub runtime: HashMap<String, Vec<NUnit>>,
    index: HashMap<[u8; 4], Vec<usize>>,
}

pub fn ix(name: &str) -> usize {
    static M: OnceLock<HashMap<&'static str, usize>> = OnceLock::new();
    *M.get_or_init(|| OPS.iter().enumerate().map(|(i, o)| (o.name, i)).collect()).get(name).unwrap_or_else(|| panic!("no op {name}"))
}
fn nm(i: usize) -> &'static str {
    OPS[i].name
}
fn unhex(h: &str) -> Vec<u8> {
    (0..h.len() / 2).map(|i| u8::from_str_radix(&h[2 * i..2 * i + 2], 16).unwrap()).collect()
}

fn read_unit<'a>(it: &mut impl Iterator<Item = &'a str>) -> NUnit {
    let h: Vec<usize> = it.next().unwrap().split(' ').skip(1).map(|x| x.parse().unwrap()).collect();
    let ops_line = it.next().unwrap();
    let ops = if ops_line == "." { vec![] } else { ops_line.split(' ').map(ix).collect() };
    let strings = (0..h[1]).map(|_| unhex(&it.next().unwrap()[1..])).collect();
    let children = (0..h[2]).map(|_| read_unit(it)).collect();
    NUnit { ops, strings, children }
}

pub fn data() -> &'static Data {
    static D: OnceLock<Data> = OnceLock::new();
    D.get_or_init(|| {
        let mut targets: HashMap<String, Target> = HashMap::new();
        let mut runtime = HashMap::new();
        let mut cur = String::new();
        let mut lastg = String::new();
        let mut it = DATA_TXT.lines().peekable();
        while let Some(l) = it.next() {
            let p: Vec<&str> = l.split(' ').collect();
            match p[0] {
                "T" => { cur = p[1].to_string(); targets.insert(cur.clone(), Target { groups: HashMap::new(), writes: HashSet::new(), x86: cur == "linux-x86" }); }
                "G" => {
                    lastg = p[1].to_string();
                    let lp: i64 = p[3].parse().unwrap();
                    targets.get_mut(&cur).unwrap().groups.insert(lastg.clone(), Group { bytes: unhex(p[2]), offs: vec![], lp: if lp < 0 { None } else { Some(lp as usize) } });
                }
                "O" => {
                    let si: i64 = p[3].parse().unwrap();
                    targets.get_mut(&cur).unwrap().groups.get_mut(&lastg).unwrap().offs.push((p[1].parse().unwrap(), p[2].to_string(), if si < 0 { None } else { Some(si as usize) }, p[4].to_string()));
                }
                "W" => { targets.get_mut(&cur).unwrap().writes = p[1..].iter().map(|s| s.to_string()).collect(); }
                "R" => {
                    let n: usize = p[2].parse().unwrap();
                    let v = (0..n).map(|_| read_unit(&mut it)).collect();
                    runtime.insert(p[1].to_string(), v);
                }
                _ => {}
            }
        }
        // decoding index: the model's groups are the linux-arm64 ones; the first four bytes find the candidates
        let a = &targets["linux-arm64"];
        let mut index: HashMap<[u8; 4], Vec<usize>> = HashMap::new();
        for (i, o) in OPS.iter().enumerate() {
            if let Some(g) = a.groups.get(o.name) {
                if g.bytes.len() >= 4 {
                    index.entry([g.bytes[0], g.bytes[1], g.bytes[2], g.bytes[3]]).or_default().push(i);
                }
            }
        }
        Data { targets, runtime, index }
    })
}

/// The bytes of the group of op k (what the 0.2 model writes for it).
pub fn group_bytes(k: usize) -> Vec<u8> {
    data().targets["linux-arm64"].groups[nm(k)].bytes.clone()
}

/// Group bytes -> op indexes (every data word must be zero, as the model writes it).
pub fn decode(code: &[u8]) -> R<Vec<usize>> {
    let d = data();
    let g = &d.targets["linux-arm64"].groups;
    let (mut ops, mut i) = (Vec::new(), 0);
    while i < code.len() {
        if code.len() - i < 4 {
            return Err(format!("unknown bytes at {i}: {}", crate::abi::hex(&code[i..])));
        }
        let mut hit: Option<usize> = None;
        for &k in d.index.get(&[code[i], code[i + 1], code[i + 2], code[i + 3]]).map(|v| v.as_slice()).unwrap_or(&[]) {
            let b = &g[nm(k)].bytes;
            if code[i..].starts_with(b) {
                if let Some(h) = hit {
                    return Err(format!("ambiguous at {i}: {} {}", nm(h), nm(k)));
                }
                hit = Some(k);
            }
        }
        let k = hit.ok_or_else(|| format!("unknown bytes at {i}: {}", crate::abi::hex(&code[i..(i + 8).min(code.len())])))?;
        ops.push(k);
        i += g[nm(k)].bytes.len();
    }
    Ok(ops)
}

/// abi::Unit (group bytes) -> the op level unit.
pub fn lift(u: &crate::abi::Unit) -> R<NUnit> {
    Ok(NUnit { ops: decode(&u.code)?, strings: u.strings.clone(), children: u.children.iter().map(lift).collect::<R<Vec<_>>>()? })
}

// ---------------------------------------------------------------------------------------------------------------- the linker

const RT_OPS: [&str; 4] = ["d_route", "d_before_all", "d_before_path", "d_on_error"];
const HANDLER_OPS: [&str; 4] = ["d_route", "d_before_all", "d_before_path", "d_on_error"];
const RT_SLOT: &str = "\0handlers";
const CALLS: [(&str, [Option<i64>; 3]); 21] = [
    ("dup", [Some(23), Some(32), Some(41)]), ("unlinkat", [Some(35), Some(263), Some(472)]), ("renameat", [Some(38), Some(264), Some(465)]), ("openat", [Some(56), Some(257), Some(463)]),
    ("close", [Some(57), Some(3), Some(6)]), ("read", [Some(63), Some(0), Some(3)]), ("write", [Some(64), Some(1), Some(4)]), ("ppoll", [Some(73), Some(271), None]),
    ("fsync", [Some(82), Some(74), Some(95)]), ("clock_gettime", [Some(113), Some(228), None]), ("socket", [Some(198), Some(41), Some(97)]), ("bind", [Some(200), Some(49), Some(104)]),
    ("listen", [Some(201), Some(50), Some(106)]), ("getsockname", [Some(204), Some(51), Some(32)]), ("recvfrom", [Some(207), Some(45), Some(29)]), ("setsockopt", [Some(208), Some(54), Some(105)]),
    ("accept4", [Some(242), Some(288), None]), ("getrandom", [Some(278), Some(318), Some(563)]), ("exit_group", [Some(94), Some(231), Some(1)]), ("ioctl", [Some(29), Some(16), Some(54)]),
    ("nanosleep", [Some(101), Some(35), None]),
];

fn parse_int0(s: &str) -> R<i128> {
    let t = s.trim().replace('_', "");
    let (neg, t) = match t.strip_prefix('-') { Some(r) => (true, r.to_string()), None => (false, t.strip_prefix('+').unwrap_or(&t).to_string()) };
    let v = if let Some(h) = t.strip_prefix("0x").or_else(|| t.strip_prefix("0X")) { i128::from_str_radix(h, 16) }
        else if let Some(h) = t.strip_prefix("0o").or_else(|| t.strip_prefix("0O")) { i128::from_str_radix(h, 8) }
        else if let Some(h) = t.strip_prefix("0b").or_else(|| t.strip_prefix("0B")) { i128::from_str_radix(h, 2) }
        else { t.parse::<i128>() };
    let v = v.map_err(|_| {
        let t = s.trim();
        let dec = t.split_once('.').is_some_and(|(a, b)| !a.is_empty() && !b.is_empty() && a.trim_start_matches('-').chars().all(|c| c.is_ascii_digit()) && b.chars().all(|c| c.is_ascii_digit()));
        if dec {
            // the model was taught whole numbers as bare numbers; a decimal is held as text and the arithmetic reads it as a number
            format!("number {s}: a number written in a line must be whole; did you mean \"{t}\" in quotes (a text that calculate and the comparisons read as a number), or a division such as 25 divided by 10? `neno lint FILE --write` puts it in quotes for you.")
        } else {
            format!("number {s}: not a number")
        }
    })?;
    Ok(if neg { -v } else { v })
}

fn unesc(b: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut i = 0;
    while i < b.len() {
        if b[i] == 92 && i + 1 < b.len() && matches!(b[i + 1], b'"' | b'\\' | b'n' | b't') {
            out.push(match b[i + 1] { b'"' => 34, b'\\' => 92, b'n' => 10, _ => 9 });
            i += 2;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    out
}

fn phrase_name(op: &str) -> &str {
    match op {
        "c_matches" => "password matches", "hash_as" => "password hash", "sign_token_as" => "token sign", "read_token_as" => "token read", "join_as" => "join text",
        "v_part" => "part of", "v_position" => "position of", "v_find_one_of" => "first of", "v_find_not_one_of" => "first not of", _ => op,
    }
}
fn cold_name(op: &str) -> Option<&'static str> {
    Some(match op {
        "d_remember" => "global value", "for_each" => "row after", "v_length" => "text of number", "v_byte_at" => "byte slow", "copy_bytes" => "text of number", "log_pop" => "text of number",
        "c_equal" | "c_not_equal" => "cold equal", "c_more" => "cold more", "c_less" => "cold less", "c_at_least" => "cold at least", "c_at_most" => "cold at most",
        "plus_as" => "cold plus", "minus_as" => "cold minus", "times_as" => "cold times", "divided_by_as" => "cold divided by", "remainder_as" => "cold remainder",
        "and_bits_as" => "cold and bits", "or_bits_as" => "cold or bits", "xor_bits_as" => "cold xor bits", "shl_as" => "cold shifted left", "shr_as" => "cold shifted right",
        _ => return None,
    })
}
fn pairkey(op: &str) -> Option<&'static str> {
    Some(match op { "find_one_end" | "find_all_end" => "find", "update_end" => "upd", "add_to" | "row_add" => "=new", _ => return None })
}
fn pend_of(op: &str) -> Option<&'static str> {
    Some(match op { "find_one_begin" | "find_all_begin" => "find", "update_begin" => "upd", _ => return None })
}
fn hidden_size(op: &str) -> Option<usize> {
    Some(match op { "for_range" | "for_each_in" => 2, "for_each" => 3, _ => return None })
}

struct Frame {
    n: HashMap<String, usize>,
    count: usize,
    top: usize,
    glob: std::rc::Rc<HashMap<String, usize>>,
    gb: usize,
    free: HashMap<usize, Vec<usize>>,
    hid_next: usize,
    hid_end: Option<usize>,
    own: HashSet<String>,
}
impl Frame {
    fn new(glob: std::rc::Rc<HashMap<String, usize>>, gb: usize) -> Frame {
        Frame { n: HashMap::new(), count: 0, top: 0, glob, gb, free: HashMap::new(), hid_next: 0, hid_end: None, own: HashSet::new() }
    }
    fn alloc(&mut self, k: usize) -> usize {
        let mut i = self.count;
        if !self.glob.is_empty() && i < self.gb + self.glob.len() && i + k > self.gb {
            i = self.gb + self.glob.len();
        }
        self.count = i + k;
        self.top = self.top.max(self.count);
        i
    }
    fn slot(&mut self, name: &str) -> usize {
        if let Some(g) = self.glob.get(name) {
            if !self.own.contains(name) {
                return (self.gb + g) * 16;
            }
        }
        if let Some(i) = self.n.get(name) {
            return i * 16;
        }
        let i = self.alloc(1);
        self.n.insert(name.to_string(), i);
        i * 16
    }
    fn hidden(&mut self, k: usize) -> usize {
        if let Some(v) = self.free.get_mut(&k) {
            if let Some(x) = v.pop() {
                return x * 16;
            }
        }
        if let Some(e) = self.hid_end {
            if self.hid_next + k <= e {
                let i = self.hid_next;
                self.hid_next += k;
                return i * 16;
            }
        }
        self.alloc(k) * 16
    }
    fn give(&mut self, byte_offset: usize, k: usize) {
        self.free.entry(k).or_default().push(byte_offset / 16);
    }
    fn size(&self) -> usize {
        (self.top.max(self.gb + self.glob.len()) + 1) * 16
    }
}

enum Fix {
    Text(usize, Vec<u8>, String),
    Numd(usize, u64, String),
    Phrase(usize, String, String),
    Rel(usize, usize, String),
}

struct Info {
    start: usize,
    lp: Option<usize>,
    words: Vec<(String, usize, String)>,
}

pub struct Linker<'a> {
    tgt: &'a Target,
    mac: bool,
    x86: bool,
    glob: std::rc::Rc<HashMap<String, usize>>,
    gb: usize,
    pending: Vec<(String, NUnit)>,
    nh: usize,
    cur_handler: String,
    pub code: Vec<u8>,
    fix: Vec<Fix>,
    pub phr: HashMap<String, usize>,
    pub missing: HashSet<String>,
    hl: Vec<(&'static str, usize, Vec<String>)>,
    ends: Vec<usize>,
    pend: HashMap<String, Option<String>>,
    mark: usize,
    bg: Vec<String>,
    arity: HashMap<String, usize>,
}

fn call_number(mac: bool, x86: bool, s: &str) -> R<i64> {
    let col = if mac { 2 } else if x86 { 1 } else { 0 };
    if mac && s.chars().all(|c| c.is_ascii_digit()) && !s.is_empty() && matches!(s.parse::<i64>(), Ok(93) | Ok(500)) {
        return Ok(s.parse().unwrap());
    }
    let row = CALLS.iter().find(|(n, _)| *n == s).or_else(|| CALLS.iter().find(|(_, r)| r[0].map(|x| x.to_string()) == Some(s.to_string())));
    match row {
        None => {
            if !s.is_empty() && s.chars().all(|c| c.is_ascii_digit()) && col == 0 { return Ok(parse_int0(s)? as i64); }
            Err(format!("system call {s}: not in the call table"))
        }
        Some((_, r)) => r[col].ok_or_else(|| format!("system call {s}: the target has no such call")),
    }
}

impl<'a> Linker<'a> {
    pub fn new(tgt: &'a Target, mac: bool, glob: std::rc::Rc<HashMap<String, usize>>, gb: usize) -> Linker<'a> {
        Linker { tgt, mac, x86: tgt.x86, glob, gb, pending: vec![], nh: 0, cur_handler: String::new(), code: vec![], fix: vec![], phr: HashMap::new(), missing: HashSet::new(), hl: vec![], ends: vec![], pend: HashMap::new(), mark: 0, bg: vec![], arity: HashMap::new() }
    }

    fn w32(&self, pos: usize) -> u32 {
        u32::from_le_bytes(self.code[pos..pos + 4].try_into().unwrap())
    }
    fn set32(&mut self, pos: usize, w: u32) {
        self.code[pos..pos + 4].copy_from_slice(&w.to_le_bytes());
    }

    pub fn patch(&mut self, pos: usize, enc: &str, v: i64) -> R<()> {
        if matches!(enc, "disp" | "dispq" | "imm32") {
            // x86: a 32 bit field (the byte offset of a slot, the number of a slot times 16, an immediate); the group holds zero there
            let v = if enc == "dispq" { v * 16 } else { v };
            if !(0..1i64 << 32).contains(&v) { return Err(format!("value {v}: more than 32 bits")); }
            self.code[pos..pos + 4].copy_from_slice(&(v as u32).to_le_bytes());
            return Ok(());
        }
        let mut w = self.w32(pos);
        match enc {
            "imm12" => { if !(0..4096).contains(&v) { return Err(format!("slot or offset {v}: more than 12 bits (a frame of more than 255 names is not supported)")); } w |= (v as u32) << 10; }
            "q12" => { if !(0..4096).contains(&v) { return Err(format!("slot {v}: more than 4095")); } w |= (v as u32) << 10; }
            "imm16" | "lo16" | "hi16" => {
                let v = if enc == "lo16" { v & 0xFFFF } else if enc == "hi16" { v >> 16 } else { v };
                if !(0..65536).contains(&v) { return Err(format!("value {v}: more than 16 bits")); }
                w |= (v as u32) << 5;
            }
            _ => return Err(format!("enc {enc}")),
        }
        self.set32(pos, w);
        Ok(())
    }

    pub fn patch_rel(&mut self, pos: usize, enc: &str, target: usize) -> R<()> {
        if enc == "rel32" {
            // x86: the distance from the end of the field (rip relative, call and jmp rel32); the field is the last 4 bytes of its instruction
            let d = target as i64 - (pos as i64 + 4);
            if !(-(1i64 << 31)..(1i64 << 31)).contains(&d) { return Err(format!("distance {d}: more than 2 GB")); }
            self.code[pos..pos + 4].copy_from_slice(&(d as i32).to_le_bytes());
            return Ok(());
        }
        let d = target as i64 - pos as i64;
        let mut w = self.w32(pos);
        match enc {
            "adr" => {
                if !(-(1 << 20)..(1 << 20)).contains(&d) { return Err(format!("adr distance {d}: more than 1 MB")); }
                w |= (((d & 3) as u32) << 29) | ((((d >> 2) & 0x7FFFF) as u32) << 5);
            }
            "pg21" => {
                let pg = (target as i64 >> 12) - (pos as i64 >> 12);
                if !(-(1 << 20)..(1 << 20)).contains(&pg) { return Err(format!("adrp distance {pg} pages: more than 4 GB")); }
                w |= (((pg & 3) as u32) << 29) | ((((pg >> 2) & 0x7FFFF) as u32) << 5);
            }
            "lo12" => { w |= ((target & 0xFFF) as u32) << 10; }
            "b26" => {
                if d % 4 != 0 { return Err("unaligned branch".into()); }
                if !(-(1 << 27)..(1 << 27)).contains(&d) { return Err(format!("branch distance {d}: more than 128 MB")); }
                w |= ((d >> 2) & 0x3FFFFFF) as u32;
            }
            _ => return Err(format!("enc {enc}")),
        }
        self.set32(pos, w);
        Ok(())
    }

    fn group(&mut self, op: &str, strs: &[Vec<u8>], cursor: usize, frame: &mut Frame) -> R<Info> {
        let g = self.tgt.groups.get(op).ok_or_else(|| format!("op {op} has no {} group: nothing is converted that the target cannot write", if self.x86 { "x86-64" } else { "target" }))?;
        let start = self.code.len();
        self.code.extend_from_slice(&g.bytes);
        let mut info = Info { start, lp: g.lp.map(|l| start + l), words: vec![] };
        for (p, kind, si, enc) in &g.offs {
            let pos = start + p;
            info.words.push((kind.clone(), pos, enc.clone()));
            let raw = si.map(|si| strs.get(cursor + si).ok_or_else(|| format!("op {op}: a string is missing")).cloned()).transpose()?;
            let s = raw.as_ref().map(|r| String::from_utf8_lossy(r).into_owned());
            let enc = enc.clone();
            match kind.as_str() {
                "text" => self.fix.push(Fix::Text(pos, unesc(raw.as_ref().ok_or("text without a string")?), enc)),
                "numd" => {
                    let s = s.as_deref().ok_or("number without a string")?;
                    let v: i128 = if op == "sys_begin" && (self.mac || self.x86 || CALLS.iter().any(|(n, _)| *n == s)) { call_number(self.mac, self.x86, s)? as i128 } else { parse_int0(s)? };
                    if !(-(1i128 << 63)..(1i128 << 64)).contains(&v) { return Err(format!("number {s}: more than 64 bits")); }
                    self.fix.push(Fix::Numd(pos, (v & ((1i128 << 64) - 1)) as u64, enc));
                }
                "slot" => { let o = frame.slot(s.as_deref().ok_or("slot without a name")?); self.patch(pos, &enc, o as i64)?; }
                "slotq" => { let o = frame.slot(s.as_deref().ok_or("slot without a name")?); self.patch(pos, &enc, (o / 16) as i64)?; }
                "pslot" => {
                    let k = pairkey(op).ok_or("pslot without a pair key")?;
                    let name = if let Some(f) = k.strip_prefix('=') { f.to_string() } else { self.pend.get(k).cloned().flatten().ok_or_else(|| format!("{op} without its begin"))? };
                    let o = frame.slot(&name);
                    self.patch(pos, &enc, (o / 16) as i64)?;
                }
                "cold" => self.fix.push(Fix::Phrase(pos, cold_name(op).ok_or_else(|| format!("no cold phrase for {op}"))?.to_string(), enc)),
                "cold2" => self.fix.push(Fix::Phrase(pos, "row at".to_string(), enc)),
                "hnd" | "hndlo" => self.fix.push(Fix::Phrase(pos, self.cur_handler.clone(), enc)),
                "rtd" => { let o = frame.slot("rt_done"); self.patch(pos, &enc, o as i64)?; }
                "endj" => self.ends.push(pos),
                "rt" => { let o = frame.slot(RT_SLOT); self.patch(pos, &enc, o as i64)?; }
                "gbase" => { let v = self.gb * 16; self.patch(pos, &enc, v as i64)?; }
                "gcount" => { let v = self.glob.len() * 16; self.patch(pos, &enc, v as i64)?; }
                "phrase" | "phlo" | "phrb" => self.fix.push(Fix::Phrase(pos, s.ok_or("phrase without a name")?, enc)),
                "phr" => self.fix.push(Fix::Phrase(pos, phrase_name(op).to_string(), enc)),
                "blk" | "ifslot" | "hid" | "size" => {}
                k => return Err(format!("word kind {k}")),
            }
        }
        Ok(info)
    }

    fn setv(&mut self, info: &Info, kind: &str, v: usize) -> R<()> {
        let ws: Vec<_> = info.words.iter().filter(|w| w.0 == kind).cloned().collect();
        if ws.is_empty() { return Err(format!("group has no {kind} word")); }
        for (_, pos, enc) in ws { self.patch(pos, &enc, v as i64)?; }
        Ok(())
    }
    fn setrel(&mut self, info: &Info, kind: &str, target: usize) -> R<()> {
        let ws: Vec<_> = info.words.iter().filter(|w| w.0 == kind).cloned().collect();
        if ws.is_empty() { return Err(format!("group has no {kind} word")); }
        for (_, pos, enc) in ws { self.fix.push(Fix::Rel(pos, target, enc)); }
        Ok(())
    }

    fn body(&mut self, unit: &NUnit, frame: &mut Frame) -> R<()> {
        let (mut cur, mut kid, mut last_if): (usize, usize, Option<usize>) = (0, 0, None);
        for &opi in &unit.ops {
            let op = nm(opi);
            let o = &OPS[opi];
            if op == "repeat_while" {
                let (cond, body) = (unit.children.get(kid).ok_or("repeat while without its blocks")?, unit.children.get(kid + 1).ok_or("repeat while without its blocks")?);
                kid += 2;
                let top0 = self.code.len();
                self.body(cond, frame)?;
                let g = self.group(op, &unit.strings, cur, frame)?;
                self.body(body, frame)?;
                let gt = self.group("goto", &[], 0, frame)?;
                self.setrel(&gt, "blk", top0)?;
                let here = self.code.len();
                self.setrel(&g, "blk", here)?;
            } else if HANDLER_OPS.contains(&op) {
                let child = unit.children.get(kid).ok_or("handler without its block")?.clone();
                kid += 1;
                self.nh += 1;
                self.cur_handler = format!("route handler {}", self.nh);
                self.pending.push((self.cur_handler.clone(), child));
                let ss = unit.strings[cur..cur + o.nstr].iter().map(|s| String::from_utf8_lossy(s).into_owned()).collect();
                self.hl.push((OPS[opi].name, self.nh, ss));
                self.group(op, &unit.strings, cur, frame)?;
            } else if let Some(hs) = hidden_size(op) {
                let child = unit.children.get(kid).ok_or("loop without its block")?;
                kid += 1;
                let h = frame.hidden(hs);
                let g = self.group(op, &unit.strings, cur, frame)?;
                self.setv(&g, "hid", h)?;
                self.body(child, frame)?;
                let gt = self.group("goto", &[], 0, frame)?;
                self.setrel(&gt, "blk", g.lp.ok_or("loop group without a loop label")?)?;
                let here = self.code.len();
                self.setrel(&g, "blk", here)?;
                frame.give(h, hs);
            } else if op == "if_then" || op == "otherwise_then" {
                let child = unit.children.get(kid).ok_or("if without its block")?;
                kid += 1;
                if op == "if_then" && last_if.is_none() { last_if = Some(frame.hidden(1)); }
                let li = last_if.ok_or("otherwise without an if in the same unit")?;
                let g = self.group(op, &unit.strings, cur, frame)?;
                self.setv(&g, "ifslot", li)?;
                self.body(child, frame)?;
                let here = self.code.len();
                self.setrel(&g, "blk", here)?;
            } else if op == "d_define" || op == "d_start" {
                return Err("nested define".into());
            } else {
                if let Some(k) = pairkey(op) { self.pend.entry(k.to_string()).or_insert(None); }
                if op == "bg_begin" {
                    let b = String::from_utf8_lossy(&unit.strings[cur]).into_owned();
                    if !self.bg.contains(&b) { self.bg.push(b); }
                }
                self.group(op, &unit.strings, cur, frame)?;
                if let Some(k) = pend_of(op) { self.pend.insert(k.to_string(), Some(String::from_utf8_lossy(&unit.strings[cur]).into_owned())); }
            }
            cur += o.nstr;
            if o.nchild > 0 && !(op == "repeat_while" || hidden_size(op).is_some() || op == "if_then" || op == "otherwise_then" || HANDLER_OPS.contains(&op)) {
                return Err(format!("op {op}: child unit not supported"));
            }
        }
        if let Some(li) = last_if { frame.give(li, 1); }
        Ok(())
    }

    fn color(&mut self, unit: &NUnit, frame: &mut Frame) {
        struct E { lo: i64, hi: i64, wr: bool, near: bool }
        let mut occ: Vec<(String, E)> = vec![];
        let mut at: HashMap<String, usize> = HashMap::new();
        let mut spans: Vec<(i64, i64)> = vec![];
        let mut t: i64 = 0;
        fn note(tgt: &Target, glob: &HashMap<String, usize>, occ: &mut Vec<(String, E)>, at: &mut HashMap<String, usize>, op: usize, u: &NUnit, cur: usize, tt: i64) {
            let name = nm(op);
            let Some(g) = tgt.groups.get(name) else { return };
            for (_, kind, si, _) in &g.offs {
                if kind == "slot" || kind == "slotq" {
                    let n = String::from_utf8_lossy(&u.strings[cur + si.unwrap()]).into_owned();
                    if glob.contains_key(&n) { continue; }
                    let writes = tgt.writes.contains(name);
                    let i = *at.entry(n.clone()).or_insert_with(|| { occ.push((n.clone(), E { lo: tt, hi: tt, wr: writes, near: false })); occ.len() - 1 });
                    let e = &mut occ[i].1;
                    e.hi = tt;
                    if kind == "slot" { e.near = true; }
                    if e.lo == tt && !writes { e.wr = false; }
                }
            }
        }
        #[allow(clippy::too_many_arguments)]
        fn walk(tgt: &Target, glob: &HashMap<String, usize>, occ: &mut Vec<(String, E)>, at: &mut HashMap<String, usize>, spans: &mut Vec<(i64, i64)>, t: &mut i64, u: &NUnit) {
            let (mut cur, mut kid) = (0, 0);
            for &op in &u.ops {
                let o = &OPS[op];
                *t += 1;
                let mut here = *t;
                if o.name == "repeat_while" {
                    let (cond, body) = (&u.children[kid], &u.children[kid + 1]);
                    kid += 2;
                    let a0 = *t;
                    walk(tgt, glob, occ, at, spans, t, cond);
                    here = *t;
                    note(tgt, glob, occ, at, op, u, cur, here);
                    walk(tgt, glob, occ, at, spans, t, body);
                    spans.push((a0, *t));
                } else if o.nchild > 0 {
                    note(tgt, glob, occ, at, op, u, cur, here);
                    let child = &u.children[kid];
                    kid += 1;
                    walk(tgt, glob, occ, at, spans, t, child);
                    if hidden_size(o.name).is_some() { spans.push((here, *t)); }
                } else {
                    note(tgt, glob, occ, at, op, u, cur, here);
                }
                cur += o.nstr;
            }
        }
        walk(self.tgt, &self.glob, &mut occ, &mut at, &mut spans, &mut t, unit);
        for (_, e) in occ.iter_mut() { if !e.wr { e.lo = 0; } }
        for _ in 0..8 {
            let mut moved = false;
            for &(a0, b0) in &spans {
                for (_, e) in occ.iter_mut() {
                    if e.hi >= a0 && e.lo <= b0 {
                        let (lo, hi) = (e.lo.min(a0), e.hi.max(b0));
                        if (lo, hi) != (e.lo, e.hi) { e.lo = lo; e.hi = hi; moved = true; }
                    }
                }
            }
            if !moved { break; }
        }
        let mut order: Vec<&(String, E)> = occ.iter().collect();
        order.sort_by_key(|x| x.1.lo);
        for want in [true, false] {
            let mut free: Vec<usize> = vec![];
            let mut busy: BinaryHeap<Reverse<(i64, usize)>> = BinaryHeap::new();
            for (name, e) in &order {
                if e.near != want || frame.n.contains_key(name) { continue; }
                while let Some(Reverse((h, i))) = busy.peek().copied() {
                    if h < e.lo { busy.pop(); free.push(i); } else { break; }
                }
                let idx = if free.is_empty() { frame.alloc(1) } else { free.remove(0) };
                frame.n.insert(name.clone(), idx);
                busy.push(Reverse((e.hi, idx)));
            }
            if want && frame.count + order.len() > 200 && frame.hid_end.is_none() {
                frame.hid_next = frame.count;
                frame.count += 48;
                frame.top = frame.top.max(frame.count);
                frame.hid_end = Some(frame.count);
            }
        }
    }

    pub fn top(&mut self, unit: &NUnit) -> R<()> {
        let first = nm(*unit.ops.first().ok_or("empty unit")?);
        if first != "d_define" && first != "d_start" { return Err(format!("top level op {first} is not linked here")); }
        let mut frame = Frame::new(self.glob.clone(), self.gb);
        let mut cur = 0;
        let mut name: Option<String> = None;
        for &op in &unit.ops {
            let o = &OPS[op];
            if o.name == "d_define" && name.is_none() { name = Some(String::from_utf8_lossy(&unit.strings[cur]).into_owned()); }
            if o.name == "d_param" {
                let p = String::from_utf8_lossy(&unit.strings[cur]).into_owned();
                frame.own.insert(p.clone());
                frame.slot(&p);
            }
            cur += o.nstr;
        }
        let child = unit.children.first().ok_or("define without a body")?;
        self.color(child, &mut frame);
        while self.code.len() % 4 != 0 { self.code.push(0); }
        let entry = self.code.len();
        match &name {
            Some(n) => { self.phr.insert(n.clone(), entry); self.arity.insert(n.clone(), unit.ops.iter().filter(|&&o| nm(o) == "d_param").count()); }
            None => { self.phr.insert("\0start".to_string(), entry); }
        }
        let mut cur = 0;
        let mut zinfo: Option<Info> = None;
        for &op in &unit.ops {
            let g = self.group(nm(op), &unit.strings, cur, &mut frame)?;
            if g.words.iter().any(|w| w.0 == "size") { zinfo = Some(g); }
            cur += OPS[op].nstr;
        }
        self.body(child, &mut frame)?;
        let eob = self.code.len();
        self.group("end_of_body", &[], 0, &mut frame)?;
        for pos in std::mem::take(&mut self.ends) { self.patch_rel(pos, if self.x86 { "rel32" } else { "b26" }, eob)?; }
        let z = zinfo.ok_or("no frame size word")?;
        self.setv(&z, "size", frame.size())?;
        self.pool()
    }

    fn pool(&mut self) -> R<()> {
        let tail: Vec<Fix> = self.fix.drain(self.mark..).collect();
        let (mine, rest): (Vec<Fix>, Vec<Fix>) = tail.into_iter().partition(|f| matches!(f, Fix::Text(..) | Fix::Numd(..)));
        self.fix.extend(rest);
        if !mine.is_empty() {
            while self.code.len() % 8 != 0 { self.code.push(0); }
            let mut put: HashMap<(bool, Vec<u8>), usize> = HashMap::new();
            let key = |f: &Fix| -> (bool, Vec<u8>) { match f { Fix::Text(_, w, _) => (true, w.clone()), Fix::Numd(_, v, _) => (false, v.to_le_bytes().to_vec()), _ => unreachable!() } };
            let mut sorted: Vec<&Fix> = mine.iter().collect();
            sorted.sort_by_key(|f| if let Fix::Text(_, w, _) = f { w.len() } else { 0 });
            for f in sorted {
                let k = key(f);
                if !put.contains_key(&k) {
                    put.insert(k.clone(), self.code.len());
                    if k.0 { self.code.extend((k.1.len() as u64).to_le_bytes()); }
                    self.code.extend_from_slice(&k.1);
                    while self.code.len() % 8 != 0 { self.code.push(0); }
                }
            }
            for f in &mine {
                let (pos, enc) = match f { Fix::Text(p, _, e) | Fix::Numd(p, _, e) => (*p, e.clone()), _ => unreachable!() };
                let at = put[&key(f)];
                self.patch_rel(pos, &enc, at).map_err(|e| format!("{e} (the phrase and its texts must be under 1 MB together)"))?;
            }
        }
        self.mark = self.fix.len();
        Ok(())
    }

    pub fn finish(&mut self) -> R<Vec<u8>> {
        let back: HashMap<&str, &str> = ["c_matches", "hash_as", "sign_token_as", "read_token_as", "join_as", "v_part", "v_position", "v_find_one_of", "v_find_not_one_of"].iter().map(|o| (phrase_name(o), *o)).collect();
        for f in self.fix.iter_mut() {
            if let Fix::Phrase(_, w, _) = f {
                if !self.phr.contains_key(w.as_str()) {
                    if let Some(b) = back.get(w.as_str()) { if self.phr.contains_key(*b) { *w = b.to_string(); } }
                }
            }
        }
        while self.code.len() % 8 != 0 { self.code.push(0); }
        let stub = self.code.len();
        let unresolved: std::collections::BTreeSet<&String> = self.fix.iter().filter_map(|f| if let Fix::Phrase(_, w, _) = f { if !self.phr.contains_key(w.as_str()) { Some(w) } else { None } } else { None }).collect();
        if !unresolved.is_empty() { return Err(format!("unresolved phrase calls: {}", unresolved.iter().map(|s| s.as_str()).collect::<Vec<_>>().join(", "))); }
        while self.code.len() % 8 != 0 { self.code.push(0); }
        let fixes = std::mem::take(&mut self.fix);
        for f in fixes {
            match f {
                Fix::Rel(p, t, e) => self.patch_rel(p, &e, t)?,
                Fix::Phrase(p, w, e) => { let t = self.phr[&w]; self.patch_rel(p, &e, t)?; }
                _ => {}
            }
        }
        let _ = stub;
        Ok(std::mem::take(&mut self.code))
    }
}

fn unit_of(ops: &[&str], strings: &[&[u8]], children: Vec<NUnit>) -> NUnit {
    NUnit { ops: ops.iter().map(|o| ix(o)).collect(), strings: strings.iter().map(|s| s.to_vec()).collect(), children }
}
fn def(name: &[u8], params: &[&str], body: NUnit) -> NUnit {
    let mut ops = vec!["d_define"];
    ops.extend(std::iter::repeat("d_param").take(params.len()));
    let mut strings: Vec<&[u8]> = vec![name];
    strings.extend(params.iter().map(|p| p.as_bytes()));
    unit_of(&ops, &strings, vec![body])
}

/// The route table, before table, error handler, run handler and run task phrases (link.py dispatch_source), written as units.
fn dispatch_units(hl: &[(&'static str, usize, Vec<String>)], bg: &[String], arity: &HashMap<String, usize>) -> R<Vec<NUnit>> {
    let q = |s: &str| s.replace('\\', "\\\\").replace('"', "\\\"");
    let method = |m: &str| match m { "GETs" => "GET", "POSTs" => "POST", "PUTs" => "PUT", "PATCHes" => "PATCH", "DELETEs" => "DELETE", o => o }.to_string();
    let routes: String = hl.iter().filter(|h| h.0 == "d_route").map(|(_, n, s)| q(&format!("{} {} {}", method(&s[0]), s[1], n)) + "\\n").collect();
    let befores: String = hl.iter().filter(|h| h.0 == "d_before_all" || h.0 == "d_before_path").map(|(_, n, s)| q(&format!("{} {}", s.first().map(|x| x.as_str()).unwrap_or("*"), n)) + "\\n").collect();
    let err = hl.iter().find(|h| h.0 == "d_on_error").map(|h| h.1).unwrap_or(0);
    let mut out = vec![
        def(b"route table", &[], unit_of(&["v_str", "give_back"], &[routes.as_bytes()], vec![])),
        def(b"before table", &[], unit_of(&["v_str", "give_back"], &[befores.as_bytes()], vec![])),
        def(b"error handler", &[], unit_of(&["v_num", "give_back"], &[err.to_string().as_bytes()], vec![])),
    ];
    let (mut ops, mut strs, mut kids): (Vec<&str>, Vec<Vec<u8>>, Vec<NUnit>) = (vec![], vec![], vec![]);
    for (_, n, _) in hl {
        ops.extend(["v_held", "v_num", "c_equal", "if_then"]);
        strs.push(b"n".to_vec());
        strs.push(n.to_string().into_bytes());
        kids.push(unit_of(&["do_begin", "do_end_as"], &[format!("route handler {n}").as_bytes(), b"r"], vec![]));
    }
    ops.extend(["v_num", "give_back"]);
    strs.push(b"0".to_vec());
    let sr: Vec<&[u8]> = strs.iter().map(|s| s.as_slice()).collect();
    out.push(def(b"run handler", &["n"], unit_of(&ops, &sr, kids)));
    let (mut ops, mut strs, mut kids): (Vec<&str>, Vec<Vec<u8>>, Vec<NUnit>) = (vec![], vec![], vec![]);
    for nmx in bg {
        let k = *arity.get(nmx).ok_or_else(|| format!("start {nmx} in the background: no such phrase"))?;
        if k > 4 { return Err(format!("start {nmx} in the background: more than 4 arguments")); }
        ops.extend(["v_held", "v_str", "c_equal", "if_then"]);
        strs.push(b"name".to_vec());
        strs.push(q(nmx).into_bytes());
        let mut o = vec!["do_begin"];
        let mut s: Vec<Vec<u8>> = vec![q(nmx).into_bytes()];
        for a in ["a1", "a2", "a3", "a4"].iter().take(k) { o.extend(["v_held", "do_with"]); s.push(a.as_bytes().to_vec()); }
        o.push("do_end_as");
        s.push(b"r".to_vec());
        let sr: Vec<&[u8]> = s.iter().map(|x| x.as_slice()).collect();
        kids.push(unit_of(&o, &sr, vec![]));
    }
    ops.extend(["v_num", "give_back"]);
    strs.push(b"0".to_vec());
    let sr: Vec<&[u8]> = strs.iter().map(|s| s.as_slice()).collect();
    out.push(def(b"run task", &["name", "a1", "a2", "a3", "a4"], unit_of(&ops, &sr, kids)));
    Ok(out)
}

/// link.py link(test=False): the ordered units -> the code blob and the linker (phrase table).
pub fn link<'a>(units: &[NUnit], target: &'a Target, mac: bool) -> R<(Linker<'a>, Vec<u8>)> {
    let is_def = |u: &NUnit| matches!(nm(u.ops[0]), "d_define" | "d_start");
    let phrases: Vec<&NUnit> = units.iter().filter(|u| is_def(u)).collect();
    let inits: Vec<&NUnit> = units.iter().filter(|u| !is_def(u)).collect();
    let mut glob: HashMap<String, usize> = HashMap::new();
    let mut seen = false;
    fn scan(u: &NUnit, glob: &mut HashMap<String, usize>, seen: &mut bool) {
        let mut cur = 0;
        for &op in &u.ops {
            let n = nm(op);
            if n == "d_remember" || n == "d_buffer" {
                let l = glob.len();
                glob.entry(String::from_utf8_lossy(&u.strings[cur + 1]).into_owned()).or_insert(l);
            }
            if RT_OPS.contains(&n) { *seen = true; }
            cur += OPS[op].nstr;
        }
        for k in &u.children { scan(k, glob, seen); }
    }
    for u in units { scan(u, &mut glob, &mut seen); }
    if seen { let l = glob.len(); glob.entry(RT_SLOT.to_string()).or_insert(l); }
    let gb = if glob.is_empty() { 0 } else { phrases.iter().map(|u| u.ops.iter().filter(|&&o| nm(o) == "d_param").count()).max().unwrap_or(0) };
    let glob = std::rc::Rc::new(glob);
    let mut l = Linker::new(target, mac, glob, gb);
    for u in &phrases { l.top(u)?; }
    let start = phrases.iter().any(|u| nm(u.ops[0]) == "d_start");
    let loop_ = phrases.iter().any(|u| nm(u.ops[0]) == "d_define" && u.strings[0] == b"run loop") && inits.iter().any(|u| u.ops.iter().any(|&o| HANDLER_OPS.contains(&nm(o)) || nm(o) == "d_port"));
    let mut tail: Vec<&[u8]> = vec![];
    if loop_ { tail.push(b"store start"); }
    if start { tail.push(b"\0start"); }
    if loop_ { tail.push(b"run loop"); }
    let mut ops: Vec<usize> = inits.iter().flat_map(|u| u.ops.iter().copied()).collect();
    let mut strings: Vec<Vec<u8>> = inits.iter().flat_map(|u| u.strings.iter().cloned()).collect();
    for t in &tail { ops.push(ix("do_begin")); ops.push(ix("do_end")); strings.push(t.to_vec()); }
    let children: Vec<NUnit> = inits.iter().flat_map(|u| u.children.iter().cloned()).collect();
    if !ops.is_empty() {
        l.top(&NUnit { ops: vec![ix("d_define")], strings: vec![b"\0main".to_vec()], children: vec![NUnit { ops, strings, children }] })?;
    }
    while !l.pending.is_empty() {
        let (n, child) = l.pending.remove(0);
        l.top(&NUnit { ops: vec![ix("d_define")], strings: vec![n.into_bytes()], children: vec![child] })?;
    }
    if !l.hl.is_empty() || loop_ {
        for u in dispatch_units(&l.hl.clone(), &l.bg.clone(), &l.arity.clone())? { l.top(&u)?; }
        while !l.pending.is_empty() {
            let (n, child) = l.pending.remove(0);
            l.top(&NUnit { ops: vec![ix("d_define")], strings: vec![n.into_bytes()], children: vec![child] })?;
        }
    }
    let blob = l.finish()?;
    Ok((l, blob))
}

// ---------------------------------------------------------------------------------------------------------------- the program

fn names_of_loop(d: &Data) -> HashSet<String> {
    d.runtime["loop"].iter().filter(|u| nm(u.ops[0]) == "d_define").filter_map(|u| String::from_utf8(u.strings[0].clone()).ok()).filter(|s| !s.is_empty() && s.chars().all(|c| matches!(c, 'a'..='z' | '_' | '0'..='9'))).collect()
}

/// check_native.build: the units of the program -> the ordered units with the runtime.
pub fn with_runtime(user: Vec<NUnit>) -> Vec<NUnit> {
    let d = data();
    let handler = |u: &NUnit| u.ops.iter().any(|&o| HANDLER_OPS.contains(&nm(o)) || nm(o) == "d_port");
    let has_handler = user.iter().any(handler);
    let mut units = user;
    if !has_handler {
        // with_exit: the exit call goes at the end of the last start block, or into a new one
        let exit = unit_of(&["sys_begin", "v_num", "sys_with", "sys_end_as"], &[b"94", b"0", b"ended"], vec![]);
        match units.iter().rposition(|u| nm(u.ops[0]) == "d_start") {
            None => units.push(NUnit { ops: vec![ix("d_start")], strings: vec![], children: vec![exit] }),
            Some(i) => {
                let st = units[i].clone();
                let b = &st.children[0];
                let mut nb = b.clone();
                nb.ops.extend(exit.ops.iter());
                nb.strings.extend(exit.strings.iter().cloned());
                units[i] = NUnit { ops: st.ops, strings: st.strings, children: vec![nb] };
            }
        }
    }
    let loop_names = names_of_loop(d);
    // the operations of the blocks inside a unit count too (a start block holds its operations as children), else a program with only a start block that uses a phrase of the loop (read the bytes of the file, write to the file, the setting, the argument) links without it
    fn uses_loop(u: &NUnit, names: &HashSet<String>) -> bool {
        u.ops.iter().any(|&o| names.contains(nm(o)) || HANDLER_OPS.contains(&nm(o)) || nm(o) == "d_port") || u.children.iter().any(|k| uses_loop(k, names))
    }
    let needs = units.iter().any(|u| uses_loop(u, &loop_names));
    let mut blocks = units;
    if needs {
        if !has_handler {
            blocks.extend([
                unit_of(&["d_port"], &[b"8080"], vec![]),
                NUnit { ops: vec![ix("d_route")], strings: vec![b"GETs".to_vec(), b"/neno-check".to_vec()], children: vec![unit_of(&["v_str", "reply_text"], &[b"x"], vec![])] },
            ]);
        }
        let mut l = d.runtime["loop"].clone();
        l.extend(blocks);
        blocks = l;
    }
    blocks.extend(d.runtime["values"].iter().cloned());
    let have: HashSet<Vec<u8>> = blocks.iter().filter(|u| nm(u.ops[0]) == "d_define").map(|u| u.strings[0].clone()).collect();
    blocks.extend(d.runtime["bytes"].iter().filter(|u| !have.contains(&u.strings[0])).cloned());
    let mut order: Vec<NUnit> = blocks.iter().filter(|u| nm(u.ops[0]) == "d_define").cloned().collect();
    order.extend(blocks.iter().filter(|u| !matches!(nm(u.ops[0]), "d_define" | "d_start")).cloned());
    order.extend(blocks.iter().filter(|u| nm(u.ops[0]) == "d_start").cloned());
    order
}

const PAGE_ELF: u64 = 0x4000;
const STUB: usize = 112;
const RESERVE_X86: &str = "48bb000000000010000031ff4889de31d241ba2240000049c7c0ffffffff4531c9b8090000000f05483d00f0ffff76154889d848c1e8034829c34889d848c1e81475c70f0b488944240848894424304801c348899c2410010000";
const RESERVE_ARM: &str = "0600c2d2e10306aa000080d2020080d24304885204008092050080d2c81b8052010000d41ffc3fb1a3000054c60c46cbc1fc54d381feffb5e00820d4e08302a90100068be18b00f9";

fn arm_stub(frame_off: i64, pad_off: i64) -> R<Vec<u8>> {
    let (page, jump) = (frame_off >> 12, (pad_off - 8) >> 2);
    if frame_off & 0xFFF != 0 || pad_off & 3 != 0 || !(-(1 << 20)..(1 << 20)).contains(&page) || !(-(1 << 25)..(1 << 25)).contains(&jump) { return Err("start stub: distance out of reach".into()); }
    let w = [0x90000009u32 | ((page as u32 & 3) << 29) | (((page >> 2) as u32 & 0x7FFFF) << 5), 0x9100013F, 0x14000000 | (jump as u32 & 0x3FFFFFF)];
    Ok(w.iter().flat_map(|x| x.to_le_bytes()).collect())
}

fn q(vals: &[u64]) -> Vec<u8> {
    vals.iter().flat_map(|v| v.to_le_bytes()).collect()
}

/// The make_stack_for group placed after the blob, with its calls pointing at the first phrase; returns (code, start of the group, place of its landing pad).
fn with_start_group(tgt: &Target, l: &Linker, blob: &[u8]) -> R<(Vec<u8>, usize, usize)> {
    let g = tgt.groups.get("make_stack_for").ok_or("no make_stack_for group")?;
    // the landing pad is the LAST occurrence of its first instructions (the group itself saves, never loads, in that order)
    let sig: &[u8] = if tgt.x86 { &[0x48, 0x8b, 0x04, 0x24, 0x48, 0x8b, 0x5c, 0x24, 0x08] } else { &[0xf3, 0x53, 0x40, 0xa9] };
    let pad = (0..=g.bytes.len() - sig.len()).rev().find(|&i| g.bytes[i..i + sig.len()] == *sig).ok_or("no landing pad in make_stack_for")?;
    let main = *l.phr.get("\0main").or_else(|| l.phr.get("\0start")).ok_or("the program has no start")?;
    let mut code = blob.to_vec();
    while code.len() % 16 != 0 { code.push(0); }
    let at = code.len();
    code.extend_from_slice(&g.bytes);
    let mut lk = Linker::new(tgt, false, std::rc::Rc::new(HashMap::new()), 0);
    lk.code = code;
    for (p, kind, _, enc) in &g.offs {
        if kind == "phrb" { lk.patch_rel(at + p, enc, main)?; }
    }
    let mut code = lk.code;
    while code.len() % 16 != 0 { code.push(0); }
    Ok((code, at, pad))
}

/// elfwrite.make for linux-arm64 and linux-x86 (the same file layout; the start stub and the fake saved frame differ).
pub fn elf_linux(tgt: &Target, l: &Linker, blob: &[u8]) -> R<Vec<u8>> {
    const BASE: u64 = 0x400000; const STK: u64 = 0x10000000; const STKSZ: u64 = 0x800000; const VS: u64 = 0x20000000; const VSSZ: u64 = 0x400000;
    const FR: u64 = 0x21000000; const FRSZ: u64 = 0x4000000; const MEM: u64 = 0x30000000; const MEMSZ: u64 = 0; const CODE_OFF: u64 = 0x1000;
    let (mut code, mfs_at, pad) = with_start_group(tgt, l, blob)?;
    let stub_at = code.len();
    code.extend(std::iter::repeat(0).take(STUB));
    let code_va = BASE + CODE_OFF;
    let frame_va = STK + STKSZ;
    let rec_va = frame_va + 0x100;
    let (frame, stub) = if tgt.x86 {
        // record, rbx, rbp, r8, r9, r10, r12, r13, r14, r15, continue; lea rsp, [rip+d] (48 8d 25 d32), the reserve code, jmp rel32 (e9 d32): both distances are measured by the file layout
        let frame = q(&[rec_va, MEM + MEMSZ, 1, 0, FR, 0, MEM, 0, FR, VS, 0]);
        let rs = unhex(RESERVE_X86);
        let d1 = frame_va as i64 - (code_va as i64 + stub_at as i64 + 7);
        let d2 = (mfs_at + pad) as i64 - (stub_at as i64 + 12 + rs.len() as i64);
        let mut stub = vec![0x48, 0x8d, 0x25];
        stub.extend((d1 as i32).to_le_bytes());
        stub.extend(rs);
        stub.push(0xe9);
        stub.extend((d2 as i32).to_le_bytes());
        (frame, stub)
    } else {
        // record x19, x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, continue
        let frame = q(&[rec_va, FR, 0, 1, 0, MEM + MEMSZ, MEM, 0, VS, FR, 0, 0, 0, 0]);
        let rs = unhex(RESERVE_ARM);
        let mut stub = arm_stub(frame_va as i64 - ((code_va as i64 + stub_at as i64) & !0xFFF), (mfs_at + pad) as i64 - stub_at as i64 - rs.len() as i64)?;
        stub.splice(8..8, rs);
        (frame, stub)
    };
    code[stub_at..stub_at + stub.len()].copy_from_slice(&stub);
    let entry = code_va + stub_at as u64;
    let mut ehdr = b"\x7fELF".to_vec();
    ehdr.extend([2, 1, 1, 0]);
    ehdr.extend([0u8; 8]);
    ehdr.extend(2u16.to_le_bytes()); ehdr.extend((if tgt.x86 { 62u16 } else { 183 }).to_le_bytes()); ehdr.extend(1u32.to_le_bytes());
    ehdr.extend(entry.to_le_bytes()); ehdr.extend(64u64.to_le_bytes()); ehdr.extend(0u64.to_le_bytes());
    ehdr.extend(0u32.to_le_bytes()); ehdr.extend(64u16.to_le_bytes()); ehdr.extend(56u16.to_le_bytes()); ehdr.extend(5u16.to_le_bytes());
    ehdr.extend(0u16.to_le_bytes()); ehdr.extend(0u16.to_le_bytes()); ehdr.extend(0u16.to_le_bytes());
    let code_end = CODE_OFF + code.len() as u64;
    let data_off = code_end.div_ceil(PAGE_ELF) * PAGE_ELF;
    let mut pad_data = frame.clone();
    pad_data.resize(0x100, 0);
    pad_data.extend(q(&[0, 0]));
    let ph = |fl: u32, off: u64, va: u64, fsz: u64, msz: u64| -> Vec<u8> {
        let mut v = 1u32.to_le_bytes().to_vec();
        v.extend(fl.to_le_bytes());
        v.extend(q(&[off, va, va, fsz, msz, PAGE_ELF]));
        v
    };
    let mut file = ehdr;
    for p in [ph(5, 0, BASE, code_end, code_end), ph(6, data_off, STK, 0, STKSZ), ph(6, data_off, frame_va, pad_data.len() as u64, PAGE_ELF), ph(6, data_off, VS, 0, VSSZ), ph(6, data_off, FR, 0, FRSZ)] { file.extend(p); }
    file.resize(CODE_OFF as usize, 0);
    file.extend(code);
    file.resize(data_off as usize, 0);
    file.extend(pad_data);
    Ok(file)
}

fn up(n: u64, a: u64) -> u64 { n.div_ceil(a) * a }

/// machwrite.make (macos-arm64): the file before signing.
pub fn macho_arm64(tgt: &Target, l: &Linker, blob: &[u8]) -> R<Vec<u8>> {
    const PAGE: u64 = 0x4000; const BASE: u64 = 0x100000000; const STKSZ: u64 = 0x800000; const VSSZ: u64 = 0x400000; const FRSZ: u64 = 0x4000000; const MEMSZ: u64 = 0;
    let reserve: Vec<u8> = [0xd2c02006u32, 0xaa0603e1, 0xd2800000, 0xd2800002, 0x52820843, 0x92800004, 0xd2800005, 0xd28018b0, 0xd4001001, 0x540000a3, 0xcb460cc6, 0xd354fcc1, 0xb5fffea1, 0xd42008e0, 0xa90283e0, 0x8b060001, 0xf9008be1].iter().flat_map(|x| x.to_le_bytes()).collect();
    let (mut code, at, pad) = with_start_group(tgt, l, blob)?;
    let stub = code.len();
    code.extend(std::iter::repeat(0).take(up(12 + reserve.len() as u64, 16) as usize));
    let text = up(PAGE + code.len() as u64, PAGE);
    let data = BASE + text;
    let (stk, data_va) = (data, data + STKSZ);
    let vs = data_va + PAGE;
    let fr = vs + VSSZ;
    let mem = fr + FRSZ;
    let rec = data_va + 0x100;
    let frame = [rec, fr, 0, 1, 0, mem, mem, 0, vs, fr, 0, 0, 0, 0];
    let code_va = BASE + PAGE;
    let mut s = arm_stub(data_va as i64 - ((code_va as i64 + stub as i64) & !0xFFF), (at + pad) as i64 - stub as i64 - reserve.len() as i64)?;
    s.splice(8..8, reserve.iter().copied());
    code[stub..stub + s.len()].copy_from_slice(&s);
    let mut page = q(&frame);
    page.resize(PAGE as usize, 0);
    let seg = |name: &str, va: u64, vsz: u64, off: u64, fsz: u64, prot: u32| -> Vec<u8> {
        let mut v = 0x19u32.to_le_bytes().to_vec();
        v.extend(72u32.to_le_bytes());
        let mut n = name.as_bytes().to_vec();
        n.resize(16, 0);
        v.extend(n);
        v.extend(q(&[va, vsz, off, fsz]));
        for x in [prot, prot, 0, 0] { v.extend(x.to_le_bytes()); }
        v
    };
    let segs = [("__PAGEZERO", 0, BASE, 0, 0, 0u32), ("__TEXT", BASE, text, 0, text, 5), ("__STACK", stk, STKSZ, 0, 0, 3), ("__DATA", data_va, PAGE, text, PAGE, 3), ("__MEMORY", vs, VSSZ + FRSZ, 0, 0, 3)];
    let mut reb = vec![0x11u8];
    for (i, v) in frame.iter().enumerate() {
        if *v > BASE { reb.extend([0x20 | 3, (i * 8) as u8, 0x51]); }
    }
    reb.push(0);
    while reb.len() % 8 != 0 { reb.push(0); }
    let (link_off, link_va) = (text + PAGE, mem + MEMSZ);
    let mut cmds: Vec<Vec<u8>> = segs.iter().map(|s| seg(s.0, s.1, s.2, s.3, s.4, s.5)).collect();
    cmds.push(seg("__LINKEDIT", link_va, PAGE, link_off, reb.len() as u64, 1));
    let u32s = |v: &[u32]| -> Vec<u8> { v.iter().flat_map(|x| x.to_le_bytes()).collect() };
    // struct "<II10I": cmd, size, then ten words: rebase_off, rebase_size, then eight zeros
    let mut c2 = u32s(&[0x80000022, 48, link_off as u32, reb.len() as u32]);
    c2.extend(u32s(&[0; 8]));
    cmds.push(c2);
    cmds.push(u32s(&[0x2, 24, (link_off + reb.len() as u64) as u32, 0, (link_off + reb.len() as u64) as u32, 0]));
    cmds.push(u32s(&[0xB, 80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]));
    let mut dy = u32s(&[0xE, 32, 12]);
    let mut dn = b"/usr/lib/dyld".to_vec();
    dn.resize(20, 0);
    dy.extend(dn);
    cmds.push(dy);
    let mut uu = u32s(&[0x1B, 24]);
    uu.extend(b"neno program 0.2".iter());
    cmds.push(uu);
    cmds.push(u32s(&[0x32, 24, 1, 11 << 16, 11 << 16, 0]));
    let mut m = u32s(&[0x80000028, 24]);
    m.extend(q(&[PAGE + stub as u64, 0]));
    cmds.push(m);
    let lib = b"/usr/lib/libSystem.B.dylib\0";
    let n = up(24 + lib.len() as u64, 8) as usize;
    let mut lc = u32s(&[0xC, n as u32, 24, 2, 1 << 16, 1 << 16]);
    lc.extend(lib);
    lc.resize(n, 0);
    cmds.push(lc);
    let body: Vec<u8> = cmds.concat();
    let mut f = u32s(&[0xFEEDFACF, 0x0100000C, 0, 2, cmds.len() as u32, body.len() as u32, 0x200085, 0]);
    f.extend(body);
    f.resize(PAGE as usize, 0);
    f.extend(code);
    f.resize(text as usize, 0);
    f.extend(page);
    f.extend(reb);
    Ok(f)
}

/// The whole 0.2 build: units (group bytes) -> program file bytes for the target ("linux-arm64", "macos-arm64" or "linux-x86"). No C compiler.
/// linux-x86 is the converter: the model's arm64 groups are read back into operations (decode), and the same operations are linked with the x86-64 groups (no operation is chosen or changed).
pub fn build_program(units: &[crate::abi::Unit], target: &str) -> R<Vec<u8>> {
    let d = data();
    let tgt = d.targets.get(target).ok_or_else(|| format!("unknown target {target}"))?;
    let lifted = units.iter().map(lift).collect::<R<Vec<_>>>()?;
    let order = with_runtime(lifted);
    let (l, blob) = link(&order, tgt, target == "macos-arm64")?;
    if !l.missing.is_empty() { return Err(format!("names that nothing defines: {:?}", l.missing)); }
    match target {
        "linux-arm64" | "linux-x86" => elf_linux(tgt, &l, &blob),
        "macos-arm64" => macho_arm64(tgt, &l, &blob),
        _ => Err(format!("target {target} is not supported by the 0.2 path")),
    }
}

/// The target this host builds for: macos-arm64 on a Mac, linux-x86 on an x86-64 Linux, linux-arm64 on an arm64 Linux
/// (NENO_TARGET=linux-arm64, linux-x86 or macos-arm64 overrides).
pub fn default_target() -> String {
    match std::env::var("NENO_TARGET") {
        Ok(t) if t == "linux-arm64" || t == "macos-arm64" || t == "linux-x86" => t,
        _ => if cfg!(target_os = "macos") { "macos-arm64".into() } else if cfg!(target_arch = "x86_64") { "linux-x86".into() } else { "linux-arm64".into() },
    }
}

/// Writes the program file: the ELF as it is, the Mach-O signed with `codesign -s -` (as machwrite.py does; the system signing tool, not a compiler).
pub fn write_program(units: &[crate::abi::Unit], target: &str, out: &std::path::Path) -> R<()> {
    use std::os::unix::fs::PermissionsExt;
    let bytes = build_program(units, target)?;
    let tmp = out.with_file_name(format!("{}.new", out.file_name().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default()));
    std::fs::write(&tmp, &bytes).map_err(|e| format!("{}: {e}", tmp.display()))?;
    std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o755)).map_err(|e| e.to_string())?;
    if target == "macos-arm64" {
        let name = out.file_name().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
        let r = std::process::Command::new("codesign").args(["-s", "-", "-f", "-i", &format!("neno.{name}")]).arg(&tmp).output().map_err(|e| format!("codesign: {e}"))?;
        if !r.status.success() { return Err(format!("codesign: {}", String::from_utf8_lossy(&r.stderr).trim())); }
    }
    std::fs::rename(&tmp, out).map_err(|e| format!("{}: {e}", out.display()))
}

/// `neno link02 TARGET OUT UNITS.txt`: links units that are already op level (the text format of assets/native02.txt, `R x N` then N units), without the model. For tests of the linker and the file writers.
pub fn link_text(target: &str, out: &std::path::Path, text: &str) -> R<()> {
    let mut it = text.lines();
    let head = it.next().ok_or("empty units file")?;
    let n: usize = head.split(' ').nth(2).and_then(|x| x.parse().ok()).ok_or("the first line must be `R name COUNT`")?;
    let units: Vec<NUnit> = (0..n).map(|_| read_unit(&mut it)).collect();
    let d = data();
    let tgt = d.targets.get(target).ok_or_else(|| format!("unknown target {target}"))?;
    let (l, blob) = link(&with_runtime(units), tgt, target == "macos-arm64")?;
    let bytes = match target { "linux-arm64" | "linux-x86" => elf_linux(tgt, &l, &blob)?, "macos-arm64" => macho_arm64(tgt, &l, &blob)?, _ => return Err(format!("target {target} is not supported")) };
    std::fs::write(out, bytes).map_err(|e| format!("{}: {e}", out.display()))
}
