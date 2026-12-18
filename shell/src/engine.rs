//! Inference engine for the Neno model: the same decoder as the Neno training tools (not published), in plain Rust.
//!
//! Architecture (must match the trainer exactly): token embedding, then `layers` blocks of
//! RMSNorm -> fused qkv -> RoPE (interleaved pairs, base 10000) -> causal attention -> output projection,
//! RMSNorm -> SwiGLU (gate, up, down), residuals around both; final RMSNorm; the output head is the
//! embedding matrix (tied). Greedy decoding takes the lowest token id on ties.
//!
//! Weights file `.nmw` (little-endian): magic `NENOW1\n`, then u32 d, layers, heads, vocab, ctx_len,
//! then f32 tensors in this order: emb [vocab,d]; per layer n1 [d], qkv [3d,d], o [d,d], n2 [d],
//! gate [ff,d], up [ff,d], down [d,ff]; final norm [d]. Linear weights are [out,in], row-major.
//! ff = floor(d*8/3) rounded down to a multiple of 8.
//!
//! This is the float32 reference engine. The integer-only (8-bit) engine the plan names as first
//! choice comes after the sweep picks a size; it is checked against this one.

use std::fs;

const MAGIC: &[u8] = b"NENOW1\n";
/// Same layout; the model was trained on line format v2.1 naming (strings, numbers and paths named by the shell).
const MAGIC_V21: &[u8] = b"NENOW2\n";
/// Same layout; trained on line format v2.2 naming (v2.1 plus the user's identifiers named: request value names, must-have items).
const MAGIC_V22: &[u8] = b"NENOW3\n";
/// Same layout; trained on line format v2.3 naming (v2.2 plus the table, held and field names of the M3 sentences).
const MAGIC_V23: &[u8] = b"NENOW4\n";
/// Same layout; trained on line format v2.4 naming (v2.3 plus the names in the language v3 sentences).
const MAGIC_V24: &[u8] = b"NENOW5\n";
/// Same layout; trained on line format v2.5 naming (0.1.1: v2.4 plus the names in the 0.1.1 sentences, hex numbers named).
const MAGIC_V25: &[u8] = b"NENOW6\n";
/// Same layout; trained on line format v2.7 (v2.5 naming plus the context line `at the top of the file` on a top-level remember / make a buffer).
const MAGIC_V27: &[u8] = b"NENOW7\n";

/// The newest model file marker this shell reads (it also reads NENOW1 to NENOW6). `neno --version` prints it.
pub const NEWEST_MAGIC: &str = "NENOW7";

struct Layer {
    n1: Vec<f32>,
    qkv: Vec<f32>,
    o: Vec<f32>,
    n2: Vec<f32>,
    gate: Vec<f32>,
    up: Vec<f32>,
    down: Vec<f32>,
}

pub struct Model {
    /// Hash of the weights file: the line cache of this model is keyed by it.
    pub id: u64,
    /// 7 = v2.7 (v2.5 naming plus the top-level context line, magic NENOW7), 6 = v2.5 naming (magic NENOW6), 5 = v2.4 naming (magic NENOW5), 4 = v2.3 naming (magic NENOW4), 3 = v2.2 naming (magic NENOW3), 2 = v2.1 naming (magic NENOW2), 0 otherwise (block format or v2 naming)
    pub naming: u8,
    pub d: usize,
    pub layers: usize,
    pub heads: usize,
    pub vocab: usize,
    pub ctx_len: usize,
    ff: usize,
    emb: Vec<f32>,
    blocks: Vec<Layer>,
    norm: Vec<f32>,
    cos: Vec<f32>, // ctx_len x (head_dim/2)
    sin: Vec<f32>,
}

/// Per-run state: the key/value cache of every layer.
struct Cache {
    k: Vec<Vec<f32>>, // per layer: pos * d
    v: Vec<Vec<f32>>,
}

fn take(buf: &[u8], at: &mut usize, n: usize) -> Result<Vec<f32>, String> {
    let end = *at + 4 * n;
    if end > buf.len() {
        return Err("weights file is too short".into());
    }
    let v = buf[*at..end].chunks_exact(4).map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]])).collect();
    *at = end;
    Ok(v)
}

/// The line-naming level a model file's marker names: NENOW2 = 2 ... NENOW7 = 7 (the shell names literals as `ident = naming - 2`); 0 for NENOW1 or no marker.
fn naming_of(buf: &[u8]) -> u8 {
    [(MAGIC_V27, 7), (MAGIC_V25, 6), (MAGIC_V24, 5), (MAGIC_V23, 4), (MAGIC_V22, 3), (MAGIC_V21, 2)].iter().find(|(m, _)| buf.starts_with(m)).map_or(0, |&(_, n)| n)
}

impl Model {
    pub fn load(path: &str) -> Result<Model, String> {
        let buf = fs::read(path).map_err(|e| format!("the model file {path} could not be read: {e}"))?;
        let naming = naming_of(&buf);
        if naming == 0 && !buf.starts_with(MAGIC) {
            return Err(format!("{path}: not a Neno model file (it does not start with the Neno model marker)"));
        }
        let mut at = MAGIC.len();
        let mut hdr = [0usize; 5];
        for h in hdr.iter_mut() {
            if at + 4 > buf.len() {
                return Err(format!("{path}: not a Neno model file (the header is too short)"));
            }
            *h = u32::from_le_bytes([buf[at], buf[at + 1], buf[at + 2], buf[at + 3]]) as usize;
            at += 4;
        }
        let [d, layers, heads, vocab, ctx_len] = hdr;
        if d == 0 || layers == 0 || vocab == 0 || ctx_len == 0 || ctx_len > (1 << 20) || heads == 0 || d % heads != 0 || (d / heads) % 2 != 0 {
            return Err(format!("{path}: not a Neno model file (the model shape in the header is not valid)"));
        }
        let ff = (d as u128 * 8 / 3) / 8 * 8;
        // The header must describe exactly the bytes that follow. Checked before anything is allocated, so a damaged or
        // foreign file gives a message, never a panic or an enormous allocation.
        let (d128, l128, v128) = (d as u128, layers as u128, vocab as u128);
        let floats = v128 * d128 + d128 + l128 * (d128 + 3 * d128 * d128 + d128 * d128 + d128 + 3 * ff * d128);
        if (at as u128) + 4 * floats != buf.len() as u128 {
            return Err(format!("{path}: not a Neno model file (its size does not match its header; the file may be damaged or cut short)"));
        }
        let ff = ff as usize;
        let emb = take(&buf, &mut at, vocab * d)?;
        let mut blocks = Vec::with_capacity(layers);
        for _ in 0..layers {
            blocks.push(Layer {
                n1: take(&buf, &mut at, d)?,
                qkv: take(&buf, &mut at, 3 * d * d)?,
                o: take(&buf, &mut at, d * d)?,
                n2: take(&buf, &mut at, d)?,
                gate: take(&buf, &mut at, ff * d)?,
                up: take(&buf, &mut at, ff * d)?,
                down: take(&buf, &mut at, d * ff)?,
            });
        }
        let norm = take(&buf, &mut at, d)?;
        if at != buf.len() {
            return Err("weights file has extra bytes".into());
        }
        let hd = d / heads;
        let mut cos = vec![0f32; ctx_len * hd / 2];
        let mut sin = vec![0f32; ctx_len * hd / 2];
        for i in 0..hd / 2 {
            let inv = 1.0f32 / 10000f32.powf((2 * i) as f32 / hd as f32);
            for p in 0..ctx_len {
                let ang = p as f32 * inv;
                cos[p * (hd / 2) + i] = ang.cos();
                sin[p * (hd / 2) + i] = ang.sin();
            }
        }
        Ok(Model { id: crate::cache::fnv64(&[&buf]), naming, d, layers, heads, vocab, ctx_len, ff, emb, blocks, norm, cos, sin })
    }

    pub fn params(&self) -> usize {
        self.emb.len()
            + self.norm.len()
            + self.blocks.iter().map(|b| b.n1.len() + b.qkv.len() + b.o.len() + b.n2.len() + b.gate.len() + b.up.len() + b.down.len()).sum::<usize>()
    }

    fn new_cache(&self) -> Cache {
        Cache { k: vec![Vec::new(); self.layers], v: vec![Vec::new(); self.layers] }
    }

    /// One token at position `pos`; returns the logits for the next token.
    fn step(&self, cache: &mut Cache, tok: usize, pos: usize) -> Vec<f32> {
        let (d, h) = (self.d, self.heads);
        let hd = d / h;
        let mut x = self.emb[tok * d..(tok + 1) * d].to_vec();
        let mut hbuf = vec![0f32; d];
        for (li, b) in self.blocks.iter().enumerate() {
            rmsnorm(&x, &b.n1, &mut hbuf);
            let mut qkv = vec![0f32; 3 * d];
            matvec(&b.qkv, &hbuf, &mut qkv, 3 * d, d);
            let (q, rest) = qkv.split_at_mut(d);
            let (k, v) = rest.split_at_mut(d);
            for head in 0..h {
                rope(&mut q[head * hd..(head + 1) * hd], &self.cos, &self.sin, pos, hd);
                rope(&mut k[head * hd..(head + 1) * hd], &self.cos, &self.sin, pos, hd);
            }
            cache.k[li].extend_from_slice(k);
            cache.v[li].extend_from_slice(v);
            let n = pos + 1;
            let scale = 1.0 / (hd as f32).sqrt();
            let mut y = vec![0f32; d];
            let mut score = vec![0f32; n];
            for head in 0..h {
                let qh = &q[head * hd..(head + 1) * hd];
                for (t, s) in score.iter_mut().enumerate() {
                    let kh = &cache.k[li][t * d + head * hd..t * d + (head + 1) * hd];
                    *s = dot(qh, kh) * scale;
                }
                softmax(&mut score);
                let yh = &mut y[head * hd..(head + 1) * hd];
                for (t, s) in score.iter().enumerate() {
                    let vh = &cache.v[li][t * d + head * hd..t * d + (head + 1) * hd];
                    for (o, vv) in yh.iter_mut().zip(vh) {
                        *o += s * vv;
                    }
                }
            }
            let mut proj = vec![0f32; d];
            matvec(&b.o, &y, &mut proj, d, d);
            for (xi, p) in x.iter_mut().zip(&proj) {
                *xi += p;
            }
            rmsnorm(&x, &b.n2, &mut hbuf);
            let mut g = vec![0f32; self.ff];
            let mut u = vec![0f32; self.ff];
            matvec(&b.gate, &hbuf, &mut g, self.ff, d);
            matvec(&b.up, &hbuf, &mut u, self.ff, d);
            for (gi, ui) in g.iter_mut().zip(&u) {
                *gi = (*gi / (1.0 + (-*gi).exp())) * ui; // silu(gate) * up
            }
            let mut down = vec![0f32; d];
            matvec(&b.down, &g, &mut down, d, self.ff);
            for (xi, p) in x.iter_mut().zip(&down) {
                *xi += p;
            }
        }
        rmsnorm(&x, &self.norm, &mut hbuf);
        let mut logits = vec![0f32; self.vocab];
        matvec(&self.emb, &hbuf, &mut logits, self.vocab, d);
        logits
    }

    /// Greedy decode: lowest id on ties. Stops after `stop` is emitted, after `max_new` tokens, or at the
    /// context limit (same rule as the trainer's `greedy`). The stop token is included in the output.
    pub fn greedy(&self, prefix: &[usize], max_new: usize, stop: usize) -> Vec<usize> {
        self.greedy_scored(prefix, max_new, stop).0
    }

    /// Same decode as `greedy`, plus the model's probability (0 to 1) for each token it chose. Display only
    /// (`--explain`): the probabilities never decide a token.
    pub fn greedy_scored(&self, prefix: &[usize], max_new: usize, stop: usize) -> (Vec<usize>, Vec<f32>) {
        let mut cache = self.new_cache();
        let mut logits = Vec::new();
        for (pos, &t) in prefix.iter().enumerate() {
            logits = self.step(&mut cache, t, pos);
        }
        let mut out = Vec::new();
        let mut conf = Vec::new();
        for _ in 0..max_new {
            let t = argmax(&logits);
            conf.push(top_probability(&logits, t));
            out.push(t);
            if t == stop || prefix.len() + out.len() >= self.ctx_len {
                break;
            }
            logits = self.step(&mut cache, t, prefix.len() + out.len() - 1);
        }
        (out, conf)
    }
}

/// Softmax probability of token `t`.
fn top_probability(logits: &[f32], t: usize) -> f32 {
    let m = logits[t];
    let sum: f32 = logits.iter().map(|&x| (x - m).exp()).sum();
    1.0 / sum
}

fn argmax(v: &[f32]) -> usize {
    let mut best = 0;
    for (i, &x) in v.iter().enumerate() {
        if x > v[best] {
            best = i; // strict: the first maximum wins, i.e. the lowest id
        }
    }
    best
}

fn dot(a: &[f32], b: &[f32]) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

/// y[o] = sum_i w[o*cols+i] * x[i]   (w is [rows, cols], like nn.Linear's [out, in])
fn matvec(w: &[f32], x: &[f32], y: &mut [f32], rows: usize, cols: usize) {
    for o in 0..rows {
        y[o] = dot(&w[o * cols..(o + 1) * cols], x);
    }
}

fn rmsnorm(x: &[f32], w: &[f32], out: &mut [f32]) {
    let ms = x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32;
    let r = 1.0 / (ms + 1e-5).sqrt();
    for i in 0..x.len() {
        out[i] = x[i] * r * w[i];
    }
}

fn rope(x: &mut [f32], cos: &[f32], sin: &[f32], pos: usize, hd: usize) {
    let half = hd / 2;
    for i in 0..half {
        let (c, s) = (cos[pos * half + i], sin[pos * half + i]);
        let (x1, x2) = (x[2 * i], x[2 * i + 1]);
        x[2 * i] = x1 * c - x2 * s;
        x[2 * i + 1] = x1 * s + x2 * c;
    }
}

fn softmax(s: &mut [f32]) {
    let m = s.iter().cloned().fold(f32::NEG_INFINITY, f32::max);
    let mut sum = 0.0;
    for v in s.iter_mut() {
        *v = (*v - m).exp();
        sum += *v;
    }
    for v in s.iter_mut() {
        *v /= sum;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_new_magic_maps_to_naming_level_4_and_the_old_ones_are_unchanged() {
        for (magic, want) in [("NENOW1\n", 0u8), ("NENOW2\n", 2), ("NENOW3\n", 3), ("NENOW4\n", 4), ("NENOW5\n", 5), ("NENOW6\n", 6), ("NENOW7\n", 7)] {
            assert_eq!(naming_of(magic.as_bytes()), want, "{magic}");
        }
        assert_eq!(naming_of(b"NENOW8\n"), 0);
        assert_eq!(6u8.saturating_sub(2), 4, "NENOW6 names literals at level 4");
        assert_eq!(7u8.saturating_sub(2), 5, "NENOW7 names literals at level 5 (the level 4 naming plus the top-level context line)");
        assert_eq!(NEWEST_MAGIC, "NENOW7");
    }

    #[test]
    fn probability_of_a_clear_winner_is_near_one() {
        let l = [10.0f32, 0.0, 0.0];
        assert!(top_probability(&l, 0) > 0.999);
        let even = [1.0f32, 1.0];
        assert!((top_probability(&even, 0) - 0.5).abs() < 1e-6);
    }

    #[test]
    fn argmax_takes_lowest_id_on_ties() {
        assert_eq!(argmax(&[1.0, 3.0, 3.0, 2.0]), 1);
        assert_eq!(argmax(&[5.0, 5.0]), 0);
    }

    #[test]
    fn softmax_sums_to_one() {
        let mut s = vec![0.5f32, 1.5, -2.0, 3.0];
        softmax(&mut s);
        assert!((s.iter().sum::<f32>() - 1.0).abs() < 1e-6);
    }

    #[test]
    fn rope_at_position_zero_is_identity() {
        let hd = 8;
        let cos = vec![1.0f32; hd / 2];
        let sin = vec![0.0f32; hd / 2];
        let mut x: Vec<f32> = (0..hd).map(|i| i as f32).collect();
        let before = x.clone();
        rope(&mut x, &cos, &sin, 0, hd);
        assert_eq!(x, before);
    }

    #[test]
    fn rmsnorm_of_constant_vector() {
        let x = vec![2.0f32; 4];
        let w = vec![1.0f32; 4];
        let mut o = vec![0f32; 4];
        rmsnorm(&x, &w, &mut o);
        assert!((o[0] - 1.0).abs() < 1e-3);
    }

    fn temp_file(name: &str, bytes: &[u8]) -> String {
        let p = std::env::temp_dir().join(format!("neno-test-{}-{name}", std::process::id()));
        fs::write(&p, bytes).unwrap();
        p.to_string_lossy().into_owned()
    }

    #[test]
    fn a_damaged_model_file_gives_a_message_not_a_panic() {
        let mut hdr = MAGIC.to_vec();
        for v in [64u32, 2, 4, 265, 128] {
            hdr.extend_from_slice(&v.to_le_bytes());
        }
        let mut short = hdr.clone();
        short.extend_from_slice(&[0u8; 100]);
        let mut huge = MAGIC.to_vec();
        for v in [u32::MAX, u32::MAX, 2, u32::MAX, u32::MAX] {
            huge.extend_from_slice(&v.to_le_bytes());
        }
        let cases: Vec<(&str, Vec<u8>)> =
            vec![("empty", vec![]), ("marker", MAGIC.to_vec()), ("cut-header", hdr[..12].to_vec()), ("short", short), ("huge", huge), ("text", b"hello, this is not a model".to_vec())];
        for (name, bytes) in cases {
            let path = temp_file(name, &bytes);
            let r = Model::load(&path);
            let _ = fs::remove_file(&path);
            match r {
                Err(e) => assert!(e.contains("not a Neno model file"), "{name}: {e}"),
                Ok(_) => panic!("{name}: loaded"),
            }
        }
    }
}
