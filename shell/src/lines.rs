//! Format v2 in the shell: one unit per source line, quoted strings named by the shell.
//! The shell names each quoted string, puts the real text back, and joins the line units into the block's units.
//! It never chooses a chunk, a call or an order: those are the model's, in each line's unit.

use crate::abi::{self, Unit};

/// A number: ASCII digits with an optional `.digits` part ("7075", "12.50"; not "1.2.3", not ".5").
fn is_number(core: &[u8]) -> bool {
    let (head, tail) = match core.iter().position(|&c| c == b'.') {
        Some(p) => (&core[..p], Some(&core[p + 1..])),
        None => (core, None),
    };
    let digits = |x: &[u8]| !x.is_empty() && x.iter().all(|c| c.is_ascii_digit());
    digits(head) && tail.map_or(true, digits)
}

/// The shell's naming (checked against the golden files `shell/tests/fixtures/name_golden*.tsv`). Every literal piece of the user's own text gets the name byte 0x01 plus a number,
/// 1, 2, ... in order of appearance: quoted text (the quotes stay), a bare number and a bare path (starts with "/").
/// One leading "(" and any trailing , . ; : ! ? ) are punctuation, not part of the word. Backslash escapes in quotes
/// are honoured. Returns the named line and the literal values (raw, as written between the quotes; the runtime unescapes), value k-1 for name k.
#[allow(dead_code)]
pub fn name_literals(line: &str) -> (Vec<u8>, Vec<Vec<u8>>) {
    name_literals_v(line, 1)
}

/// The context line of a top-level `remember V as N` / `make a buffer of V bytes as N` (format v2.7, NENOW7 models); same text as lines.py TOP_CTX.
pub const TOP_CTX: &[u8] = b"at the top of the file";

/// The context bytes the model reads before a line: empty for every line except (naming level 7 = NENOW7 models) a depth-0 remember or
/// make a buffer. The same words inside a body are another unit, so the model is told which one. Same rule as lines.py `line_ctx`.
pub fn line_ctx(depth: usize, named: &[u8], naming: u8) -> &'static [u8] {
    if naming >= 7 && depth == 0 && (named.starts_with(b"remember ") || named.starts_with(b"make a buffer of ")) {
        TOP_CTX
    } else {
        b""
    }
}

/// The key a line reading is cached and locked under: the named text, and the context line first when there is one (an empty context
/// keeps the old key, so the caches and lock files of older models stay valid).
pub fn line_key(ctx: &[u8], named: &[u8]) -> Vec<u8> {
    if ctx.is_empty() {
        named.to_vec()
    } else {
        [ctx, b"\n", named].concat()
    }
}

/// Bare tokens (start, end), quoted text skipped; the same walk `name_literals_v` does.
fn bare_tokens(b: &[u8]) -> Vec<(usize, usize)> {
    let (mut out, mut i) = (Vec::new(), 0);
    while i < b.len() {
        match b[i] {
            b'"' => {
                i += 1;
                while i < b.len() && b[i] != b'"' {
                    i += if b[i] == b'\\' { 2 } else { 1 };
                }
                i += 1;
            }
            b' ' | b'\t' => i += 1,
            _ => {
                let mut j = i;
                while j < b.len() && !matches!(b[j], b' ' | b'\t' | b'"') {
                    j += 1;
                }
                out.push((i, j));
                i = j;
            }
        }
    }
    out
}

/// The core of a bare token: one leading "(" and trailing , . ; : ! ? ) removed.
fn core_of(tok: &[u8]) -> &[u8] {
    let rest = &tok[usize::from(tok.first() == Some(&b'('))..];
    let mut end = rest.len();
    while end > 0 && b",.;:!?)".contains(&rest[end - 1]) {
        end -= 1;
    }
    &rest[..end]
}

/// Format v2.5 (level 4, 0.1.1): a hex number `0x` plus hex digits that fits 64 bits; the shell places its decimal text.
fn hex_value(core: &[u8]) -> Option<u64> {
    if core.len() > 2 && core[0] == b'0' && core[1] == b'x' && core[2..].iter().all(|c| c.is_ascii_hexdigit()) {
        u64::from_str_radix(std::str::from_utf8(&core[2..]).ok()?, 16).ok()
    } else {
        None
    }
}

/// Format v2.2 (v2.3 with level 2): the start offsets of the user's own identifiers, the W of `the W in the body|query|path` and every
/// item of a `must have` list (words other than a, an, and). Same rule as `identifier_starts` in the Neno training tools (not published).
fn identifier_starts(b: &[u8], level: u8) -> std::collections::HashSet<usize> {
    let toks = bare_tokens(b);
    let cores: Vec<&[u8]> = toks.iter().map(|&(a, e)| core_of(&b[a..e])).collect();
    let mut ids = std::collections::HashSet::new();
    for k in 0..toks.len().saturating_sub(4) {
        if cores[k] == b"the" && cores[k + 2] == b"in" && cores[k + 3] == b"the"
            && matches!(cores[k + 4], b"body" | b"query" | b"path")
        {
            ids.insert(toks[k + 1].0);
        }
    }
    for k in 0..toks.len().saturating_sub(1) {
        if cores[k] == b"must" && cores[k + 1] == b"have" {
            for m in k + 2..toks.len() {
                if !matches!(cores[m], b"a" | b"an" | b"and") {
                    ids.insert(toks[m].0);
                }
            }
        }
    }
    if level >= 2 && !cores.is_empty() {
        // v2.3: the names in the M3 sentences
        if toks.len() > 4 && cores[..4] == [&b"there"[..], b"is", b"a", b"table"] {
            ids.insert(toks[4].0);
            if cores.len() > 5 && cores[5] == b"with" {
                for m in 6..toks.len() {
                    let skip = if level >= 3 {
                        matches!(cores[m], b"a" | b"an" | b"and" | b"as" | b"number" | b"true" | b"false" | b"or" | b"time" | b"unique" | b"defaulting" | b"to")
                            || cores[m].first().map_or(false, |c| c.is_ascii_digit())
                    } else {
                        matches!(cores[m], b"a" | b"an" | b"and")
                    };
                    if !skip {
                        ids.insert(toks[m].0);
                    }
                }
            }
        }
        if cores[0] == b"find" {
            for k in 1..toks.len().saturating_sub(1) {
                if cores[k] == b"the" && (cores[k - 1] == b"find" || cores[k - 1] == b"all") {
                    ids.insert(toks[k + 1].0);
                    if k + 3 < toks.len() && cores[k + 2] == b"in" {
                        ids.insert(toks[k + 3].0);
                    }
                }
            }
            for k in 0..toks.len().saturating_sub(1) {
                if cores[k] == b"whose" || cores[k] == b"where" {
                    ids.insert(toks[k + 1].0);
                }
            }
        }
        if cores[0] == b"add" {
            if let Some(k) = (1..toks.len()).find(|&k| cores[k] == b"to") {
                if k + 1 < toks.len() {
                    ids.insert(toks[k + 1].0);
                }
            }
        }
        if (cores[0] == b"update" || cores[0] == b"remove") && toks.len() > 2 && cores[1] == b"the" {
            ids.insert(toks[2].0);
        }
        for k in 0..toks.len().saturating_sub(1) {
            if cores[k] == b"the" {
                if cores[k + 1] == b"new" {
                    if k + 2 < toks.len() {
                        ids.insert(toks[k + 2].0);
                    }
                } else if !matches!(cores[k + 1], b"body" | b"header" | b"query" | b"path" | b"current")
                    && !(level >= 3 && matches!(cores[k + 1], b"number" | b"bearer" | b"setting" | b"error" | b"files" | b"token"))
                    && !(level >= 4 && matches!(cores[k + 1], b"program" | b"argument" | b"byte" | b"bytes" | b"length" | b"first" | b"file"))
                {
                    ids.insert(toks[k + 1].0);
                }
            }
        }
    }
    if level >= 3 && !cores.is_empty() {
        // v2.4: the names in the language v3 sentences
        let n = toks.len();
        if matches!(cores[0], b"set" | b"increase" | b"decrease") && n > 3 && cores[2] == b"of" {
            ids.insert(toks[1].0);
        }
        if cores[0] == b"sort" {
            if let Some(k) = (1..n).find(|&k| cores[k] == b"by") {
                if k + 1 < n {
                    ids.insert(toks[k + 1].0);
                }
            }
        }
        if matches!(cores[0], b"join" | b"lowercase" | b"calculate" | b"hash" | b"sign" | b"make" | b"read") && n > 2 && cores[n - 2] == b"as" {
            ids.insert(toks[n - 1].0);
        }
        if cores[0] == b"for" && n > 4 && cores[1] == b"each" {
            ids.insert(toks[2].0);
            if cores[3] == b"in" && !(level >= 4 && cores[4] == b"the") {
                ids.insert(toks[4].0);
            }
        }
        if cores[0] == b"find" {
            for k in 1..n.saturating_sub(2) {
                if cores[k] == b"and" && cores[k + 2] == b"is" && cores[..k].contains(&&b"whose"[..]) {
                    ids.insert(toks[k + 1].0);
                }
            }
        }
        for k in 0..n.saturating_sub(3) {
            if cores[k] == b"the" && cores[k + 1] == b"number" && cores[k + 2] == b"of" {
                ids.insert(toks[k + 3].0);
            }
        }
        if n > 3 && cores[0] == b"remove" && cores[1] == b"everything" && cores[2] == b"from" {
            ids.insert(toks[3].0);
        }
        if cores[0] == b"show" {
            for k in 1..n.saturating_sub(1) {
                if cores[k] == b"of" {
                    ids.insert(toks[k + 1].0);
                }
            }
        }
    }
    if level >= 4 && !cores.is_empty() {
        // v2.5: the names in the 0.1.1 sentences
        let n = toks.len();
        if matches!(cores[0], b"remember" | b"do") && n > 2 && cores[n - 2] == b"as" {
            ids.insert(toks[n - 1].0);
        }
        if cores[0] == b"put" && n > 3 {
            ids.insert(toks[n - 1].0);
        }
        for k in 0..n.saturating_sub(2) {
            if cores[k] == b"byte" && cores[k + 1] == b"at" {
                if let Some(o) = (k + 2..n).find(|&m| cores[m] == b"of") {
                    if o + 1 < n {
                        ids.insert(toks[o + 1].0);
                    }
                }
            }
        }
        if cores[0] == b"define" {
            if let Some(t) = (0..n).find(|&m| cores[m] == b"taking") {
                for m in t + 1..n {
                    if cores[m] != b"and" && cores[m] != b"," {
                        ids.insert(toks[m].0);
                    }
                }
            }
        }
        if cores[0] == b"add" {
            if let Some(w) = (0..n).find(|&m| cores[m] == b"with") {
                for m in w + 1..n.saturating_sub(1) {
                    if cores[m + 1] == b"as" {
                        ids.insert(toks[m].0);
                    }
                }
            }
        }
        // v2.6: the action after `if COND,` or `otherwise` is named like the same action on its own line
        if matches!(cores[0], b"if" | b"otherwise") {
            if let Ok(line) = std::str::from_utf8(b) {
                let lead = line.len() - line.trim_start().len();
                let o = if cores[0] == b"otherwise" {
                    Some(lead + "otherwise".len())
                } else {
                    let first = split_outside_quotes(&line[lead..], ",")[0];
                    (first.len() < line.len() - lead).then(|| lead + first.len() + 1)
                };
                if let Some(o) = o {
                    let act = &line[o..];
                    if let Some(w) = act.split_whitespace().next() {
                        if w != "if" && w != "otherwise" {
                            ids.extend(identifier_starts(act.as_bytes(), level).into_iter().map(|x| o + x));
                        }
                    }
                }
            }
        }
    }
    ids
}

/// `ident` 0 = format v2.1 (models with magic NENOW2), 1 = v2.2 (NENOW3: identifiers named too), 2 = v2.3 (NENOW4: the
/// table, held and field names of the M3 sentences named too).
pub fn name_literals_v(line: &str, ident: u8) -> (Vec<u8>, Vec<Vec<u8>>) {
    let b = line.as_bytes();
    let ids = if ident > 0 { identifier_starts(b, ident) } else { Default::default() };
    let (mut out, mut lits, mut i) = (Vec::new(), Vec::new(), 0);
    let push_name = |out: &mut Vec<u8>, k: usize| {
        out.push(1);
        out.extend(k.to_string().bytes());
    };
    while i < b.len() {
        let c = b[i];
        if c == b'"' {
            out.push(c);
            i += 1;
            let start = i;
            while i < b.len() && b[i] != b'"' {
                i += if b[i] == b'\\' { 2 } else { 1 };
            }
            lits.push(b[start..i.min(b.len())].to_vec());   // raw, like the Neno training tools (not published): the runtime unescapes once, at run time
            push_name(&mut out, lits.len());
            if i < b.len() {
                out.push(b'"');
                i += 1;
            }
        } else if c == b' ' || c == b'\t' {
            out.push(c);
            i += 1;
        } else {
            let mut j = i;
            while j < b.len() && !matches!(b[j], b' ' | b'\t' | b'"') {
                j += 1;
            }
            let tok = &b[i..j];
            let lead = usize::from(tok[0] == b'(');
            let rest = &tok[lead..];
            let mut end = rest.len();
            while end > 0 && b",.;:!?)".contains(&rest[end - 1]) {
                end -= 1;
            }
            let core = &rest[..end];
            let hex = if ident >= 4 { hex_value(core) } else { None };
            if !core.is_empty() && (is_number(core) || hex.is_some() || core[0] == b'/' || ids.contains(&i)) {
                lits.push(match hex { Some(h) => h.to_string().into_bytes(), None => core.to_vec() });
                out.extend(&tok[..lead]);
                push_name(&mut out, lits.len());
                out.extend(&rest[end..]);
            } else {
                out.extend(tok);
            }
            i = j;
        }
    }
    (out, lits)
}

/// The model's name for string k, as it appears in a unit's string list.
fn name_number(s: &[u8]) -> Option<usize> {
    if s.len() >= 2 && s[0] == 1 && s[1..].iter().all(|c| c.is_ascii_digit()) {
        std::str::from_utf8(&s[1..]).ok()?.parse().ok()
    } else {
        None
    }
}

/// The names in a unit, in the order the unit lists its strings (own strings first, then each child's).
fn names_in(u: &Unit, out: &mut Vec<usize>) {
    for s in &u.strings {
        if let Some(n) = name_number(s) {
            out.push(n);
        }
    }
    for c in &u.children {
        names_in(c, out);
    }
}

/// Every text or number the shell named (1..=k) must be used by the unit exactly once, in order. This chooses no
/// byte: it only refuses a unit that dropped, repeated or reordered a piece of the user's own text. It is only valid for
/// table lines (the caller checks); other shapes name context words that the unit may skip or reorder. A model that loses
/// count of a long field list breaks it while the validator and the copy check still pass (seen on conduit's `bio, image`).
pub fn check_names_used(u: &Unit, k: usize) -> Result<(), String> {
    let mut seen = Vec::new();
    names_in(u, &mut seen);
    let want: Vec<usize> = (1..=k).collect();
    if seen == want {
        Ok(())
    } else {
        Err(format!(
            "the model did not use each of the {k} quoted texts and numbers of this line exactly once, in order (it used {seen:?}); did you mean a shorter line, or the same line split in two?"
        ))
    }
}

/// Weaker than `check_names_used`, for every other line shape: each name 1..=k must appear in the unit at least once, in any
/// order, repeats allowed. A model that drops a condition drops its named text too (an earlier model left out `the amount in the body is empty`
/// but kept the rest). It chooses no byte and needs no knowledge of condition phrases. Not valid for `set X of the new Y to Z`,
/// where the unit skips a context word (the caller leaves that shape out).
pub fn check_names_at_least_once(u: &Unit, k: usize) -> Result<(), String> {
    let mut seen = Vec::new();
    names_in(u, &mut seen);
    let missing: Vec<usize> = (1..=k).filter(|n| !seen.contains(n)).collect();
    if missing.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "the model left out part of this line (its quoted texts or numbers {missing:?} are not used); did you mean a shorter line, or the same line split in two?"
        ))
    }
}

/// Puts the real text where the model wrote a name. A name with no such string in the line is an error.
pub fn resolve(u: &mut Unit, lits: &[Vec<u8>]) -> Result<(), String> {
    for s in u.strings.iter_mut() {
        if let Some(n) = name_number(s) {
            *s = lits.get(n.wrapping_sub(1)).ok_or(format!("the model used string ^A{n}, but the line has {}", lits.len()))?.clone();
        }
    }
    for c in u.children.iter_mut() {
        resolve(c, lits)?;
    }
    Ok(())
}

fn code_of(ops: &[usize]) -> Vec<u8> {
    let mut c = abi::prologue();
    for &k in ops {
        c.extend(abi::chunk(k));
    }
    c.extend(abi::epilogue());
    c
}

fn need_children(u: &Unit) -> Result<usize, String> {
    Ok(abi::decode_code(&u.code)?.iter().map(|&k| abi::op(k).nchild).sum())
}

/// One body unit from the statement units of an indented group: chunks, strings and child units in order.
fn join_body(units: &[Unit]) -> Result<Unit, String> {
    let mut ops = Vec::new();
    let (mut strings, mut children) = (Vec::new(), Vec::new());
    for u in units {
        ops.extend(abi::decode_code(&u.code)?);
        strings.extend(u.strings.iter().cloned());
        children.extend(u.children.iter().cloned());
    }
    Ok(Unit { code: code_of(&ops), strings, children })
}

fn group(it: &mut Vec<(usize, Option<Unit>)>, i: &mut usize, depth: usize) -> Result<Vec<Unit>, String> {
    let mut out = Vec::new();
    while *i < it.len() && it[*i].0 == depth {
        let mut u = it[*i].1.take().ok_or("internal: line used twice")?;
        *i += 1;
        let kids = group(it, i, depth + 1)?;
        if !kids.is_empty() {
            if need_children(&u)? != u.children.len() + 1 {
                return Err("a line with an indented body does not take one".into());
            }
            u.children.push(join_body(&kids)?);
        }
        out.push(u);
    }
    Ok(out)
}

/// Line units with their depth, in source order -> the top-level units with their bodies attached.
pub fn assemble(items: Vec<(usize, Unit)>) -> Result<Vec<Unit>, String> {
    let mut it: Vec<(usize, Option<Unit>)> = items.into_iter().map(|(d, u)| (d, Some(u))).collect();
    let mut i = 0;
    let out = group(&mut it, &mut i, 0)?;
    if i != it.len() {
        return Err("indentation jumps a level".into());
    }
    Ok(out)
}

/// Cuts `s` at every `sep` that is outside double quotes.
fn split_outside_quotes<'a>(s: &'a str, sep: &str) -> Vec<&'a str> {
    let b = s.as_bytes();
    let (mut out, mut start, mut i, mut in_q) = (Vec::new(), 0, 0, false);
    while i < b.len() {
        if in_q && b[i] == b'\\' && i + 1 < b.len() {
            i += 2; // a backslash inside a string: the next byte is part of it
            continue;
        }
        if b[i] == b'"' {
            in_q = !in_q;
        }
        if !in_q && s[i..].starts_with(sep) {
            out.push(&s[start..i]);
            i += sep.len();
            start = i;
            continue;
        }
        i += 1;
    }
    out.push(&s[start..]);
    out
}

/// A condition chain (`if A or B or C, reply ...`) is cut into one ordinary single-condition line per condition
/// (`if A, reply ...`, `if B, reply ...`): a model miscounts a long run of look-alike conditions (one model wrote `or` for `and`
/// on 4 and 5 way chains) but reads a one-condition line right. The shell only cuts the user's text and joins the model's
/// units again (`join_chain`), adding the small joining chunks (push, and or or, then); the model writes every other chunk. Returns (true when the chain is `or`, the lines), or
/// None for a line that is not an `if`, has one condition, or has both `and` and `or` outside quotes.
pub fn split_chain_line(text: &str) -> Option<(bool, Vec<String>)> {
    let rest = text.strip_prefix("if ")?;
    let (conds, tail) = match split_outside_quotes(rest, ",").as_slice() {
        [only] => (*only, String::new()),
        [first, ..] => (*first, rest[first.len()..].to_string()),
        [] => return None,
    };
    let ands = split_outside_quotes(conds, " and ");
    let ors = split_outside_quotes(conds, " or ");
    let (is_or, parts) = match (ands.len() > 1, ors.len() > 1) {
        (true, false) => (false, ands),
        (false, true) => (true, ors),
        _ => return None,
    };
    if parts.iter().any(|c| c.trim().is_empty()) {
        return None;
    }
    Some((is_or, parts.iter().map(|c| format!("if {}{}", c.trim(), tail)).collect()))
}

fn op_index(name: &str) -> usize {
    (0..crate::abi_table::OPS.len()).find(|&k| abi::op(k).name == name).expect("op in the table")
}

/// The units the model wrote for the pieces of one chain -> the unit of the whole line: the first test, then for each
/// further one `c_push`, the test, `c_and` or `c_or`, and one `if_then`. Every piece must end in `if_then` and carry the
/// same action (children and strings); a piece read differently is an error, so it is caught, never silent.
pub fn join_chain(is_or: bool, parts: Vec<Unit>) -> Result<Unit, String> {
    let (then, push, joiner) = (op_index("if_then"), op_index("c_push"), op_index(if is_or { "c_or" } else { "c_and" }));
    let mut code = abi::prologue();
    let mut strings: Vec<Vec<u8>> = Vec::new();
    for (i, u) in parts.iter().enumerate() {
        let ops = abi::decode_code(&u.code)?;
        if ops.last() != Some(&then) || ops.iter().filter(|&&k| k == then).count() != 1 {
            return Err(format!("condition {} was not read as a single `if`", i + 1));
        }
        if u.children != parts[0].children {
            return Err(format!("condition {} was read with a different action than condition 1", i + 1));
        }
        if i > 0 {
            code.extend(abi::chunk(push));
        }
        for &k in &ops[..ops.len() - 1] {
            code.extend(abi::chunk(k));
        }
        if i > 0 {
            code.extend(abi::chunk(joiner));
        }
        strings.extend(u.strings.iter().cloned());
    }
    code.extend(abi::chunk(then));
    code.extend(abi::epilogue());
    Ok(Unit { code, strings, children: parts[0].children.clone() })
}

/// A table line with several clauses (`there is a table T with a, b as unique and c as a number`) means the same as one
/// line per clause (`there is a table T with a`, ...): the runtime picks the table again by name and adds the field. A small
/// model cannot reliably count a long run of look-alike field ops, but it reads a one-clause line right every time (measured
/// on the five example apps with three models), so the shell cuts the line before the model sees it. The shell only splits
/// the user's text; the model still writes every chunk. A line that is not a table line, or has one clause, comes back as is.
pub fn split_table_line(text: &str) -> Vec<String> {
    let one = || vec![text.to_string()];
    let Some(rest) = text.strip_prefix("there is a table ") else { return one() };
    let Some(sp) = rest.find(' ') else { return one() };
    let (table, after) = rest.split_at(sp);
    let Some(tail) = after.strip_prefix(" with ") else { return one() };
    let (tail, dot) = match tail.strip_suffix('.') {
        Some(t) => (t, "."),
        None => (tail, ""),
    };
    let mut clauses: Vec<String> = Vec::new();
    for piece in split_outside_quotes(tail, ",") {
        let piece = piece.trim();
        let piece = piece.strip_prefix("and ").unwrap_or(piece);
        for c in split_outside_quotes(piece, " and ") {
            let c = c.trim();
            if c.is_empty() {
                return one();
            }
            clauses.push(c.to_string());
        }
    }
    if clauses.len() < 2 {
        return one();
    }
    clauses.into_iter().map(|c| format!("there is a table {table} with {c}{dot}")).collect()
}

/// Two routes with the same method and path: the runtime tries them in source order and the first one that replies wins, so
/// the later one never answers. Returns (later line, earlier line, "METHOD /path") for every such repeat; the build only warns.
pub fn duplicate_routes(lines: &[(usize, usize, &str)]) -> Vec<(usize, usize, String)> {
    let mut seen: std::collections::HashMap<String, usize> = Default::default();
    let mut out = Vec::new();
    for &(lineno, depth, text) in lines {
        if depth != 0 {
            continue;
        }
        let w: Vec<&str> = text.split_whitespace().collect();
        if w.len() >= 4 && w[0] == "when" && w[1] == "someone" {
            let key = format!("{} {}", w[2].trim_end_matches(|c| c == 's').trim_end_matches("e"), w[3].trim_end_matches('/'));
            match seen.get(&key) {
                Some(&first) => out.push((lineno, first, format!("{} {}", w[2], w[3]))),
                None => {
                    seen.insert(key, lineno);
                }
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_each_quoted_string_and_keeps_the_quotes() {
        let (n, l) = name_literals(r#"set the header "X-A" to "say \"hi\"""#);
        assert_eq!(n, b"set the header \"\x011\" to \"\x012\"".to_vec());
        assert_eq!(l, vec![b"X-A".to_vec(), b"say \\\"hi\\\"".to_vec()]);   // raw: the runtime unescapes once
    }

    #[test]
    fn at_least_once_allows_repeats_and_any_order_but_not_a_gap() {
        let mk = |n: &[&str]| Unit { code: vec![], strings: n.iter().map(|x| x.as_bytes().to_vec()).collect(), children: vec![] };
        assert!(check_names_at_least_once(&mk(&["\u{1}2", "\u{1}1", "\u{1}2"]), 2).is_ok());
        assert!(check_names_at_least_once(&mk(&["\u{1}1", "\u{1}3"]), 3).is_err());
        assert!(check_names_at_least_once(&mk(&[]), 0).is_ok());
    }

    #[test]
    fn a_line_without_literals_is_unchanged() {
        let (n, l) = name_literals("when someone is nice, reply with the name");
        assert_eq!(n, b"when someone is nice, reply with the name".to_vec());
        assert!(l.is_empty());
    }

    #[test]
    fn resolves_names_and_rejects_unknown_ones() {
        let mk = |s: &[u8]| Unit { code: code_of(&[]), strings: vec![s.to_vec()], children: vec![] };
        let mut u = mk(b"\x011");
        resolve(&mut u, &[b"Hello, world".to_vec()]).unwrap();
        assert_eq!(u.strings[0], b"Hello, world".to_vec());
        let mut v = mk(b"\x013");
        assert!(resolve(&mut v, &[b"x".to_vec()]).is_err());
        let mut w = mk(b"GETs");
        resolve(&mut w, &[]).unwrap();
        assert_eq!(w.strings[0], b"GETs".to_vec());
    }

    fn idx(name: &str) -> usize {
        (0..50).find(|&i| abi::op(i).name == name).unwrap()
    }

    fn unit(ops: &[&str], strings: &[&str]) -> Unit {
        let ops: Vec<usize> = ops.iter().map(|n| idx(n)).collect();
        Unit { code: code_of(&ops), strings: strings.iter().map(|s| s.as_bytes().to_vec()).collect(), children: vec![] }
    }

    #[test]
    fn a_body_attaches_to_its_header_as_one_joined_child() {
        let header = unit(&["d_route"], &["GETs", "/"]);
        let a = unit(&["v_str"], &["Hello, world"]);
        let b = unit(&["reply_text"], &[]);
        let out = assemble(vec![(0, header), (1, a), (1, b)]).unwrap();
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].children.len(), 1);
        let body = &out[0].children[0];
        let ops = abi::decode_code(&body.code).unwrap();
        assert_eq!(ops, vec![idx("v_str"), idx("reply_text")]);
        assert_eq!(body.strings, vec![b"Hello, world".to_vec()]);
    }

    #[test]
    fn top_level_lines_stay_separate_units() {
        let out = assemble(vec![(0, unit(&["d_port"], &["8080"])), (0, unit(&["d_route"], &["GETs", "/"]))]).unwrap();
        assert_eq!(out.len(), 2);
    }

    #[test]
    fn a_body_under_a_line_that_takes_none_is_an_error() {
        let r = assemble(vec![(0, unit(&["d_port"], &["8080"])), (1, unit(&["reply_text"], &[]))]);
        assert!(r.is_err());
    }

    #[test]
    fn skipping_an_indent_level_is_an_error() {
        let r = assemble(vec![(0, unit(&["d_route"], &["GETs", "/"])), (2, unit(&["reply_text"], &[]))]);
        assert!(r.is_err());
    }

    fn check_golden(golden: &str, ident: u8) {
        let mut n = 0;
        for row in golden.lines() {
            let (line, want) = row.split_once('\t').unwrap();
            let (named, _) = name_literals_v(line, ident);
            let got = String::from_utf8_lossy(&named).replace('\u{1}', "^A");
            assert_eq!(got, want, "line {line:?}");
            n += 1;
        }
        assert!(n >= 1000, "golden file too small: {n}");
    }

    #[test]
    fn naming_v21_matches_the_python_golden_file() {
        check_golden(include_str!("../tests/fixtures/name_golden_v21.tsv"), 0);
    }

    #[test]
    fn naming_v22_matches_the_python_golden_file() {
        check_golden(include_str!("../tests/fixtures/name_golden.tsv"), 1);
    }

    #[test]
    fn naming_v23_matches_the_python_golden_file() {
        check_golden(include_str!("../tests/fixtures/name_golden_v23.tsv"), 2);
    }

    #[test]
    fn naming_v24_matches_the_python_golden_file() {
        check_golden(include_str!("../tests/fixtures/name_golden_v24.tsv"), 3);
    }

    #[test]
    fn naming_v25_matches_the_python_golden_file() {
        check_golden(include_str!("../tests/fixtures/name_golden_v25.tsv"), 4);
    }

    #[test]
    fn naming_v26_inline_if_and_otherwise_actions_match_python() {
        // lines.py v2.6: the action after `if COND,` and `otherwise` is named like the same action on its own line.
        // The golden rows are made by `lines.name_line(line, ident=4)`; this test is not size-checked like the others.
        for row in include_str!("../tests/fixtures/name_golden_v26_inline.tsv").lines() {
            let (line, want) = row.split_once('\t').unwrap();
            let (named, _) = name_literals_v(line, 4);
            assert_eq!(String::from_utf8_lossy(&named).replace('\u{1}', "^A"), want, "line {line:?}");
        }
        let (named, _) = name_literals_v("if the op is 3, remember 8 as mod", 4);
        assert_eq!(String::from_utf8_lossy(&named), "if the \u{1}1 is \u{1}2, remember \u{1}3 as \u{1}4");
        // below level 4 the action's `as NAME` is not named (`mod` stays)
        let (named, _) = name_literals_v("if the op is 3, remember 8 as mod", 3);
        assert_eq!(String::from_utf8_lossy(&named), "if the \u{1}1 is \u{1}2, remember \u{1}3 as mod"); // Python level 3 gives the same
    }

    #[test]
    fn line_ctx_v27_matches_python() {
        // tools/format/make_golden_ctx.py: depth, source line, context, named line, for every line of tools/tests/lang011 (b_global.neno), examples and a hand list.
        let (mut n, mut with_ctx) = (0, 0);
        for row in include_str!("../tests/fixtures/line_ctx_v27.tsv").lines() {
            let f: Vec<&str> = row.split('\t').collect();
            assert_eq!(f.len(), 4, "{row:?}");
            let depth: usize = f[0].parse().unwrap();
            let (named, _) = name_literals_v(f[1], 5);
            assert_eq!(String::from_utf8_lossy(&named).replace('\u{1}', "^A"), f[3], "line {:?}", f[1]);
            let ctx = line_ctx(depth, &named, 7);
            assert_eq!(String::from_utf8_lossy(ctx), f[2], "context of {:?} at depth {depth}", f[1]);
            // the model input is the context bytes between the CTX and SRC markers: identical to what the Python pair format prints
            let input = crate::format::input_tokens(ctx, &named);
            assert_eq!(input.len(), 2 + ctx.len() + named.len());
            // a model below NENOW7 never sees a context line
            assert!(line_ctx(depth, &named, 6).is_empty());
            n += 1;
            with_ctx += !ctx.is_empty() as usize;
        }
        assert!(n >= 500 && with_ctx >= 10, "golden file too small: {n} rows, {with_ctx} with a context line");
        // in a body the same words have no context line; the cache key keeps the two apart
        let (named, _) = name_literals_v("remember \"hi\" as greeting", 5);
        assert!(line_ctx(1, &named, 7).is_empty() && line_ctx(0, &named, 7) == TOP_CTX);
        assert_ne!(line_key(TOP_CTX, &named), line_key(b"", &named));
        assert_eq!(line_key(b"", &named), named);
    }

    #[test]
    fn chain_pieces_name_the_action_like_the_whole_line() {
        // `if A and B, ACT` is cut into `if A, ACT` and `if B, ACT`; the names inside ACT must be the same in each piece
        // (as many names before ACT as in the piece) as the Python tools give.
        let (_, pieces) = split_chain_line("if the code is at least 2 and the code is at most 5, remember 1 as mod").unwrap();
        let names: Vec<String> = pieces.iter().map(|p| String::from_utf8_lossy(&name_literals_v(p, 4).0).replace('\u{1}', "^A")).collect();
        assert_eq!(names, ["if the ^A1 is at least ^A2, remember ^A3 as ^A4", "if the ^A1 is at most ^A2, remember ^A3 as ^A4"]);
    }

    #[test]
    fn every_named_text_is_used_once_in_order() {
        let mk = |names: &[&str]| Unit { code: vec![], strings: names.iter().map(|n| n.as_bytes().to_vec()).collect(), children: vec![] };
        assert!(check_names_used(&mk(&["\u{1}1", "\u{1}2", "\u{1}3"]), 3).is_ok());
        assert!(check_names_used(&mk(&["\u{1}1", "word", "\u{1}2"]), 2).is_ok());   // copied words are not names
        assert!(check_names_used(&mk(&["\u{1}1", "\u{1}2"]), 3).is_err());          // one left out
        assert!(check_names_used(&mk(&["\u{1}1", "\u{1}1", "\u{1}2"]), 2).is_err()); // one used twice
        assert!(check_names_used(&mk(&["\u{1}2", "\u{1}1"]), 2).is_err());          // out of order
        assert!(check_names_used(&mk(&[]), 0).is_ok());
    }

    #[test]
    fn bare_numbers_and_paths_are_named_and_resolve_back() {
        let (named, lits) = name_literals("reply 503 with 7075000000");
        assert_eq!(named, b"reply \x011 with \x012");
        assert_eq!(lits, vec![b"503".to_vec(), b"7075000000".to_vec()]);
        let (_, lits) = name_literals("when someone GETs /");
        assert_eq!(lits, vec![b"/".to_vec()]);
    }

    #[test]
    fn splits_condition_chains_into_one_condition_each() {
        let (or, v) = split_chain_line("if the a in the query is at least 8 or the b in the path is missing or the c in the body is \"x or y\", reply 501 with the id").unwrap();
        assert!(or);
        assert_eq!(v.len(), 3);
        assert_eq!(v[0], "if the a in the query is at least 8, reply 501 with the id");
        assert_eq!(v[2], "if the c in the body is \"x or y\", reply 501 with the id");
        let (or, v) = split_chain_line("if the a is missing and the b is missing").unwrap();
        assert!(!or);
        assert_eq!(v, vec!["if the a is missing", "if the b is missing"]);
        assert!(split_chain_line("if the a is missing, reply 400").is_none());
        assert!(split_chain_line("if the a is missing and the b is empty or the c is empty, reply 400").is_none());
        assert!(split_chain_line("reply 200 with the a and the b").is_none());
    }

    #[test]
    fn splits_wide_table_lines_into_one_clause_each() {
        let l = "there is a table articles with slug as unique, title, author as a number, favorites as a number defaulting to 0 and created as a time";
        let v = split_table_line(l);
        assert_eq!(v.len(), 5);
        assert_eq!(v[0], "there is a table articles with slug as unique");
        assert_eq!(v[3], "there is a table articles with favorites as a number defaulting to 0");
        assert_eq!(v[4], "there is a table articles with created as a time");
        assert_eq!(split_table_line("there is a table t with a, and b."), vec!["there is a table t with a.", "there is a table t with b."]);
        // quoted text is never cut, one-clause and other lines come back unchanged
        let q = "there is a table t with note defaulting to \"a, b and c\", n as a number";
        assert_eq!(split_table_line(q).len(), 2);
        assert_eq!(split_table_line("there is a table t with title"), vec!["there is a table t with title"]);
        assert_eq!(split_table_line("find all the todos"), vec!["find all the todos"]);
        assert_eq!(split_table_line("there is a table t with a,, b").len(), 1);
    }

    #[test]
    fn backslash_quote_inside_a_string_does_not_end_it() {
        let l = "if the gune45 in the path is at most 182 or the hanhan in the body starts with \"OeTl bone+\\\" , WpBY\", reply with the body";
        let (or, v) = split_chain_line(l).unwrap();
        assert!(or);
        assert_eq!(v, vec![
            "if the gune45 in the path is at most 182, reply with the body",
            "if the hanhan in the body starts with \"OeTl bone+\\\" , WpBY\", reply with the body",
        ]);
        let t = split_table_line("there is a table t with note defaulting to \"a\\\", b and c\", n as a number");
        assert_eq!(t, vec!["there is a table t with note defaulting to \"a\\\", b and c\"", "there is a table t with n as a number"]);
        // a trailing backslash must not run past the end
        assert_eq!(split_outside_quotes("\"a\\", ","), vec!["\"a\\"]);
    }

    #[test]
    fn finds_duplicate_routes() {
        let l = [(1, 0, "serve on port 8080"), (3, 0, "when someone GETs /api/a"), (5, 0, "when someone POSTs /api/a"),
                 (8, 0, "when someone GETs /api/a/"), (9, 1, "when someone GETs /api/a"), (12, 0, "when someone GETs /api/b")];
        let d = duplicate_routes(&l);
        assert_eq!(d, vec![(8, 3, "GETs /api/a/".to_string())]);
    }
}
