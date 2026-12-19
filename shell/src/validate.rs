//! The validator (ships with the compiler): a unit is well formed and built only from known chunks.
//! Ported from tools/validate/validate.py. Returns findings that name what is wrong.

use crate::abi::{decode_code, op, Unit};

const MAX_STACK: usize = 8;
/// runtime/m6.inc MAX_DEF_PARAMS: parameters of a phrase and values of a call (python: MAX_DEF_PARAMS).
const MAX_DEF_PARAMS: usize = 64;
/// runtime.c fst[8]: unfinished tests of an old (ABI v1) chain (python: MAX_PUSH).
const MAX_PUSH: usize = 8;
/// SQLite SQLITE_MAX_COLUMN, runtime m3.inc (python: MAX_TABLE_FIELDS).
const MAX_TABLE_FIELDS: usize = 2000;

/// 0.2 chain: a joiner chunk is followed by a test (value pushes may come first); the chain ends with `if_then`.
fn is_joiner(name: &str) -> bool {
    matches!(name, "c_and_next" | "c_or_next")
}
fn is_test(name: &str) -> bool {
    name.starts_with("c_") && !is_joiner(name) && !matches!(name, "c_push" | "c_and" | "c_or")
}

/// 0.2 prim: strings of these chunks are names of held buffers: a plain word, no space, quote or backslash (python: NAME_STRINGS).
fn name_strings(name: &str) -> &'static [usize] {
    match name {
        "copy_bytes" => &[0, 1],
        "v_dot_sum" => &[0, 1],
        "v_field_named" | "set_field_named" => &[0],
        "sys_end_as" | "take_over" | "make_stack" => &[0],
        "switch_stack" => &[0, 1],
        "make_stack_for" => &[1], // 0.2 loop: the held name of the answer, the held name of the connection
        _ => &[],
    }
}
/// 0.2 limits: the longest name (bytes) the runtime keeps for each string of a chunk, 0 = text (python: NAME_LIMITS).
fn name_limits(name: &str) -> &'static [usize] {
    match name {
        "add_to" | "d_define" | "d_field" | "d_field_flag" | "d_field_num" | "d_field_time" | "d_table" | "d_table_memory" | "do_begin" | "remove_all" | "row_add" | "row_field" | "where_also" | "where_also_has" | "where_also_less" | "where_also_more" => &[47],
        "and_bits_as" | "d_param" | "divided_by_as" | "do_end_as" | "for_each_in" | "for_range" | "hash_as" | "join_as" | "lowercase_as" | "make_buffer" | "make_stack" | "minus_as" | "or_bits_as" | "plus_as" | "put_byte" | "read_file_as" | "read_token_as" | "remainder_as" | "remember_as" | "remove_held" | "set_field_named" | "shl_as" | "shr_as" | "sign_token_as" | "slug_as" | "times_as" | "update_begin" | "v_byte_at" | "v_count" | "v_field_named" | "v_held" | "xor_bits_as" => &[31],
        "copy_bytes" | "v_dot_sum" | "for_each" | "switch_stack" => &[31, 31],
        "d_buffer" | "d_remember" | "make_stack_for" | "paginate" | "random_as" | "round_as" => &[0, 31],
        "d_default" => &[63],
        "d_said" => &[95],
        "decrease" | "increase" | "set_field" | "v_field" => &[47, 31],
        "find_all" | "sort_by" | "sort_by_desc" => &[31, 47],
        "find_all_begin" | "find_one_begin" => &[31, 47, 47],
        "find_among" => &[31, 47, 47, 47, 31],
        _ => &[],
    }
}
fn bad_name(s: &[u8]) -> bool {
    s.is_empty() || s[0] == 1 || s.iter().any(|b| matches!(b, b' ' | b'\t' | b'\r' | b'\n' | b'"' | b'\\'))
}

pub fn validate(u: &Unit, top: bool, path: &str) -> Vec<String> {
    validate_in(u, top, path, false)
}

/// `cond`: the unit is the condition child of a `repeat_while`; it has no `if_then`, the runtime folds its last join when it ends.
fn validate_in(u: &Unit, top: bool, path: &str, cond: bool) -> Vec<String> {
    let ops = match decode_code(&u.code) {
        Ok(o) => o,
        Err(e) => return vec![format!("{path}: {e}")],
    };
    let mut f = Vec::new();
    let nstr: usize = ops.iter().map(|&k| op(k).nstr).sum();
    let nkid: usize = ops.iter().map(|&k| op(k).nchild).sum();
    if nstr != u.strings.len() {
        f.push(format!("{path}: the chunks take {nstr} strings but the list has {}", u.strings.len()));
    }
    if nkid != u.children.len() {
        f.push(format!("{path}: the chunks take {nkid} child units but there are {}", u.children.len()));
    }
    if u.strings.iter().any(|s| s.contains(&0)) {
        f.push(format!("{path}: a string contains a zero byte"));
    }
    let (mut depth, mut seen_if, mut table_open, mut define_open) = (0usize, false, false, false);
    let (mut find_open, mut where_mode) = (false, false); // 0.2 req: between a find begin and its end; a comparison seen in it
    let (mut n_also, mut n_or, mut or_pending) = (0usize, 0usize, false); // 0.2 where list: further tests, those joined with or, a where_or waiting for its test
    let (mut chain_open, mut need_test) = (false, false); // 0.2 chain: after a joiner until if_then; right after a joiner until its test
    let (mut n_params, mut n_with, mut n_push, mut n_fields) = (0usize, 0usize, 0usize, 0usize);
    let mut si = 0usize; // index of the next string (the chunks take theirs in order)
    let (mut call_open, mut call_n): (Option<&str>, usize) = (None, 0); // 0.2 loop: the begin chunk of the call being written and its values so far
    for (i, &k) in ops.iter().enumerate() {
        let o = op(k);
        let name = o.name;
        if name == "round_as" && si < u.strings.len() && !((u.strings[si].len() <= 2 && !u.strings[si].is_empty() && u.strings[si].iter().all(|b| b.is_ascii_digit()))
                || (u.strings[si].len() > 1 && u.strings[si][0] == 1 && u.strings[si][1..].iter().all(|b| b.is_ascii_digit()))) {
            f.push(format!("{path}: chunk {i} `round_as` takes its number of decimals as one or two digits (or the shell's name for them)"));
        }
        for &k2 in name_strings(name) {
            if let Some(s) = u.strings.get(si + k2) {
                if bad_name(s) {
                    f.push(format!("{path}: chunk {i} `{name}` needs the name of a buffer as its string {}, not {:?}", k2 + 1, String::from_utf8_lossy(s)));
                }
            }
        }
        for (k2, &lim) in name_limits(name).iter().enumerate() {
            if let Some(s) = u.strings.get(si + k2) {
                if lim > 0 && s.len() > lim {
                    f.push(format!("{path}: chunk {i} `{name}` string {} is {} bytes long; a name there can be at most {lim} bytes (the runtime would cut it)", k2 + 1, s.len()));
                }
            }
        }
        si += o.nstr;
        let decl = name.starts_with("d_");
        if top && !decl {
            f.push(format!("{path}: chunk {i} `{name}` is not allowed in a top-level unit"));
        }
        if !top && decl {
            f.push(format!("{path}: chunk {i} `{name}` is only allowed in a top-level unit"));
        }
        if o.pops > depth {
            f.push(format!("{path}: chunk {i} `{name}` pops {} value(s) but only {depth} are on the stack", o.pops));
        }
        depth = depth.saturating_sub(o.pops);
        if name.starts_with("v_") {
            depth += 1;
            if depth > MAX_STACK {
                f.push(format!("{path}: chunk {i} `{name}` makes the value stack deeper than {MAX_STACK}"));
            }
        }
        match name {
            "sys_begin" | "bg_begin" => {
                if let Some(c) = call_open {
                    f.push(format!("{path}: chunk {i} `{name}` starts a call inside the call `{c}`"));
                }
                call_open = Some(name);
                call_n = 0;
                if name == "sys_begin" {
                    if let Some(sn) = u.strings.get(si - o.nstr) {
                        let digits = |b: &[u8]| !b.is_empty() && b.iter().all(|x| x.is_ascii_digit());
                        if !((sn.len() <= 3 && digits(sn)) || (sn.len() > 1 && sn[0] == 1 && digits(&sn[1..]))) {
                            f.push(format!("{path}: chunk {i} `sys_begin` takes the call number as one to three digits (or the shell's name for them)"));
                        }
                    }
                }
            }
            "sys_with" | "bg_with" | "sys_end_as" | "bg_end" => {
                let want = if name.starts_with("sys") { "sys_begin" } else { "bg_begin" };
                if call_open != Some(want) {
                    f.push(format!("{path}: chunk {i} `{name}` has no `{want}` before it"));
                } else if name.ends_with("_with") {
                    call_n += 1;
                    let max = if want == "sys_begin" { 6 } else { 16 };
                    if call_n > max {
                        f.push(format!("{path}: chunk {i} `{name}` is value {call_n} but a call takes at most {max}"));
                    }
                } else {
                    call_open = None;
                }
            }
            _ if call_open.is_some() && !name.starts_with("v_") => {
                f.push(format!("{path}: chunk {i} `{name}` is inside the call `{}`; only values come between its begin and its end", call_open.unwrap_or("")));
            }
            _ => {}
        }
        match name {
            "find_one_begin" | "find_all_begin" => {
                find_open = true;
                where_mode = false;
                n_also = 0;
                n_or = 0;
                or_pending = false;
            }
            "where_less" | "where_more" | "where_has" => {
                if !find_open {
                    f.push(format!("{path}: chunk {i} `{name}` has no `find_one_begin` or `find_all_begin` before it"));
                } else if where_mode {
                    f.push(format!("{path}: chunk {i} `{name}` is a second comparison for one find"));
                } else if n_also > 0 {
                    f.push(format!("{path}: chunk {i} `{name}` comes after a further test; the first test's comparison comes right after the find begin"));
                }
                where_mode = true;
            }
            "where_also" | "where_also_less" | "where_also_more" | "where_also_has" | "where_or" => {
                if !find_open {
                    f.push(format!("{path}: chunk {i} `{name}` has no `find_one_begin` or `find_all_begin` before it"));
                } else if name == "where_or" {
                    if or_pending {
                        f.push(format!("{path}: chunk {i} `where_or` follows a `where_or` with no test between"));
                    }
                    or_pending = true;
                } else {
                    n_also += 1;
                    if or_pending {
                        n_or += 1;
                    }
                    or_pending = false;
                }
            }
            "find_one_end" | "find_all_end" => {
                if or_pending {
                    f.push(format!("{path}: chunk {i} `where_or` has no test after it"));
                }
                if n_or != 0 && n_or != n_also {
                    f.push(format!("{path}: chunk {i} a find joins its tests with `and` or with `or`, not both"));
                }
                find_open = false;
            }
            _ => {}
        }
        if is_joiner(name) {
            if need_test {
                f.push(format!("{path}: chunk {i} `{name}` follows a joiner with no test between"));
            }
            chain_open = true;
            need_test = true;
        } else if chain_open && is_test(name) {
            need_test = false;
        } else if chain_open && name != "if_then" && !name.starts_with("v_") && !matches!(name, "c_push" | "c_and" | "c_or") {
            f.push(format!("{path}: chunk {i} `{name}` is inside a condition chain; the chain ends with `if_then`"));
        }
        if name == "if_then" && chain_open {
            if need_test {
                f.push(format!("{path}: chunk {i} `if_then` comes right after a joiner with no test"));
            }
            chain_open = false;
            need_test = false;
        }
        if name == "if_then" {
            seen_if = true;
        } else if name == "otherwise_then" && !seen_if {
            f.push(format!("{path}: chunk {i} `otherwise_then` has no `if_then` before it"));
        }
        if name == "d_table" || name == "d_table_memory" {
            table_open = true;
        }
        if matches!(name, "d_field" | "d_field_num" | "d_field_flag" | "d_field_time" | "d_unique" | "d_default") && !table_open {
            f.push(format!("{path}: chunk {i} `{name}` has no `d_table` before it"));
        }
        if name == "d_define" {
            define_open = true;
            n_params = 0;
        }
        if matches!(name, "d_field" | "d_field_num" | "d_field_flag" | "d_field_time") {
            n_fields += 1;
            if n_fields == MAX_TABLE_FIELDS + 1 {
                f.push(format!("{path}: chunk {i} a table has at most {MAX_TABLE_FIELDS} fields (SQLite's own limit); this one has more"));
            }
        }
        if matches!(name, "d_table" | "d_table_memory") {
            n_fields = 0;
        }
        if name == "c_push" {
            n_push += 1;
            if n_push == MAX_PUSH + 1 {
                f.push(format!("{path}: chunk {i} `c_push` waits for more than {MAX_PUSH} unfinished tests (the runtime keeps {MAX_PUSH})"));
            }
        }
        if matches!(name, "c_and" | "c_or") {
            n_push = n_push.saturating_sub(1);
        }
        if name == "d_param" {
            n_params += 1;
            if n_params == MAX_DEF_PARAMS + 1 {
                f.push(format!("{path}: chunk {i} a phrase takes at most {MAX_DEF_PARAMS} parameters (the runtime keeps {MAX_DEF_PARAMS}); this one has more"));
            }
        }
        if name == "do_begin" {
            n_with = 0;
        }
        if name == "do_with" {
            n_with += 1;
            if n_with == MAX_DEF_PARAMS + 1 {
                f.push(format!("{path}: chunk {i} a call passes at most {MAX_DEF_PARAMS} values (the runtime keeps {MAX_DEF_PARAMS}); this one passes more"));
            }
        }
        if matches!(name, "d_said" | "d_param") && !define_open {
            f.push(format!("{path}: chunk {i} `{name}` has no `d_define` before it"));
        }
        if name == "d_route" && u.strings.len() < 2 {
            f.push(format!("{path}: chunk {i} `d_route` needs a method and a path"));
        }
    }
    if let Some(c) = call_open {
        f.push(format!("{path}: the call `{c}` is not ended"));
    }
    if chain_open && !cond {
        f.push(format!("{path}: a condition chain with joiner chunks does not end with `if_then`"));
    }
    // 0.2 lang: `repeat_while` takes two children, the condition then the body; the condition is only values and tests and ends in a test
    let mut kid = 0usize;
    for (i, &k) in ops.iter().enumerate() {
        if op(k).name == "repeat_while" {
            match u.children.get(kid).map(|c| decode_code(&c.code)) {
                Some(Ok(cops)) => {
                    let names: Vec<&str> = cops.iter().map(|&x| op(x).name).collect();
                    if names.iter().any(|n| !(n.starts_with("v_") || n.starts_with("c_"))) {
                        f.push(format!("{path}: chunk {i} `repeat_while`: its condition holds a chunk that is not a value or a test"));
                    } else if !names.last().map_or(false, |n| n.starts_with("c_") && *n != "c_push") {
                        f.push(format!("{path}: chunk {i} `repeat_while`: its condition does not end in a test"));
                    }
                }
                Some(Err(_)) => {} // reported when the child is validated
                None => f.push(format!("{path}: chunk {i} `repeat_while` has no condition unit")),
            }
        }
        kid += op(k).nchild;
    }
    if depth != 0 {
        f.push(format!("{path}: {depth} value(s) are left on the stack at the end"));
    }
    if top && ops.is_empty() {
        f.push(format!("{path}: a top-level unit has no declaration"));
    }
    let mut cond_kids = Vec::new();
    let mut kk = 0usize;
    for &k in ops.iter() {
        if op(k).name == "repeat_while" {
            cond_kids.push(kk);
        }
        kk += op(k).nchild;
    }
    for (j, c) in u.children.iter().enumerate() {
        f.extend(validate_in(c, false, &format!("{path}/child{j}"), cond_kids.contains(&j)));
    }
    f
}

/// Checks one line's own unit before the shell merges it with anything (a condition chain joins several line units, so an
/// extra string in one piece and a missing string in another would cancel out in the merged unit). The unit must decode, its
/// strings must match what its chunks take, nothing may pop from an empty stack, and the stack must end empty. Children are
/// attached later, so they are not counted here.
pub fn line_findings(u: &Unit, path: &str) -> Vec<String> {
    let ops = match decode_code(&u.code) {
        Ok(o) => o,
        // the model's reading of this line is not made of chunks the shell knows (a line in a wording it was not taught): say so plainly
        Err(e) => return vec![format!("{path}: I could not understand this line (the model wrote bytes that are no known chunk: {e}); did you mean a different wording?")],
    };
    let mut f = Vec::new();
    let nstr: usize = ops.iter().map(|&k| op(k).nstr).sum();
    if nstr != u.strings.len() {
        f.push(format!("{path}: the chunks take {nstr} strings but the line has {}", u.strings.len()));
    }
    if u.strings.iter().any(|s| s.contains(&0)) {
        f.push(format!("{path}: a string contains a zero byte"));
    }
    let mut depth = 0usize;
    for (i, &k) in ops.iter().enumerate() {
        let o = op(k);
        if o.pops > depth {
            f.push(format!("{path}: chunk {i} `{}` pops {} value(s) but only {depth} are on the stack", o.name, o.pops));
        }
        depth = depth.saturating_sub(o.pops);
        if o.name.starts_with("v_") {
            depth += 1;
        }
    }
    if depth != 0 {
        f.push(format!("{path}: {depth} value(s) are left on the stack at the end of the line"));
    }
    f
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::abi::{chunk, epilogue, prologue};

    fn index(name: &str) -> usize {
        crate::abi_table::OPS.iter().position(|o| o.name == name).unwrap()
    }

    fn unit(ops: &[&str], strings: &[&str], kids: Vec<Unit>) -> Unit {
        let mut code = prologue();
        for o in ops {
            code.extend(chunk(index(o)));
        }
        code.extend(epilogue());
        Unit { code, strings: strings.iter().map(|s| s.as_bytes().to_vec()).collect(), children: kids }
    }

    #[test]
    fn good_handler_has_no_findings() {
        let u = unit(&["status", "v_str", "reply_text"], &["404", "x"], vec![]);
        assert!(validate(&u, false, "u").is_empty());
    }

    #[test]
    fn catches_the_python_selftest_cases() {
        let good = unit(&["status", "v_str", "reply_text"], &["404", "x"], vec![]);
        assert!(validate(&unit(&["status", "v_str", "reply_text"], &["404"], vec![]), false, "u")[0].contains("take 2 strings"));
        assert!(validate(&unit(&["reply_text"], &[], vec![]), false, "u")[0].contains("pops 1"));
        assert!(validate(&unit(&["v_str"], &["x"], vec![]), false, "u")[0].contains("left on the stack"));
        assert!(validate(&unit(&["d_port"], &["80"], vec![]), false, "u")[0].contains("only allowed in a top-level"));
        assert!(validate(&good, true, "u").iter().any(|x| x.contains("not allowed in a top-level")));
        assert!(validate(&unit(&["status", "v_str", "reply_text"], &["404", "a\0b"], vec![]), false, "u").iter().any(|x| x.contains("zero byte")));
    }

    #[test]
    fn route_with_handler_child_is_a_good_top_unit() {
        let h = unit(&["v_str", "reply_text"], &["Hello"], vec![]);
        let r = unit(&["d_route"], &["GETs", "/"], vec![h]);
        assert!(validate(&r, true, "u").is_empty());
    }

    #[test]
    fn repeat_while_needs_a_condition_that_ends_in_a_test() {
        let good_cond = unit(&["v_held", "v_num", "c_less"], &["i", "5"], vec![]);
        let body = unit(&["v_str", "log_pop"], &["x"], vec![]);
        assert!(validate(&unit(&["repeat_while"], &[], vec![good_cond.clone(), body.clone()]), false, "u").is_empty());
        let stmt_cond = unit(&["v_str", "reply_text"], &["x"], vec![]);
        assert!(validate(&unit(&["repeat_while"], &[], vec![stmt_cond, body.clone()]), false, "u")[0].contains("not a value or a test"));
        let no_test = unit(&["v_num", "c_push"], &["1"], vec![]);
        assert!(validate(&unit(&["repeat_while"], &[], vec![no_test, body]), false, "u").iter().any(|x| x.contains("does not end in a test")));
        let table = unit(&["d_table_memory", "d_field"], &["t", "f"], vec![]);
        assert!(validate(&table, true, "u").is_empty());
    }

    #[test]
    fn line_findings_catch_what_a_merge_would_hide() {
        let ok = unit(&["status", "v_str", "reply_text"], &["404", "x"], vec![]);
        assert!(line_findings(&ok, "line 1").is_empty());
        let extra = unit(&["status", "v_str", "reply_text"], &["404", "x", "y"], vec![]);
        assert!(line_findings(&extra, "line 2")[0].contains("take 2 strings but the line has 3"));
        let short = unit(&["status", "v_str", "reply_text"], &["404"], vec![]);
        assert!(line_findings(&short, "line 3")[0].contains("take 2 strings but the line has 1"));
        assert!(line_findings(&unit(&["reply_text"], &[], vec![]), "line 4")[0].contains("pops 1"));
        assert!(line_findings(&unit(&["v_str"], &["x"], vec![]), "line 5")[0].contains("left on the stack"));
    }

    #[test]
    fn buffer_name_rule() {
        let ok = unit(&["v_num", "v_num", "v_num", "copy_bytes"], &["1", "2", "3", "src", "dst"], vec![]);
        assert!(validate(&ok, false, "u").is_empty());
        let spaced = unit(&["v_num", "v_num", "v_num", "copy_bytes"], &["1", "2", "3", "a b", "dst"], vec![]);
        assert!(validate(&spaced, false, "u").iter().any(|x| x.contains("name of a buffer")));
        let lit = unit(&["v_num", "v_num", "v_num", "copy_bytes"], &["1", "2", "3", "src", "\u{1}1"], vec![]);
        assert!(validate(&lit, false, "u").iter().any(|x| x.contains("name of a buffer")));
    }

    #[test]
    fn part_and_position_pop_three() {
        let ok = unit(&["v_str", "v_num", "v_num", "v_part", "reply_text"], &["abc", "0", "2"], vec![]);
        assert!(validate(&ok, false, "u").is_empty());
        let short = unit(&["v_str", "v_num", "v_part", "reply_text"], &["abc", "0"], vec![]);
        assert!(validate(&short, false, "u").iter().any(|x| x.contains("pops 3")));
        let find = unit(&["v_str", "v_num", "v_str", "v_find_not_one_of", "reply_text"], &["abc", "0", " "], vec![]);
        assert!(validate(&find, false, "u").is_empty());
    }

    #[test]
    fn field_named_name_rule() {
        let ok = unit(&["v_str", "v_field_named", "reply_text"], &["name", "pet"], vec![]);
        assert!(validate(&ok, false, "u").is_empty());
        let spaced = unit(&["v_str", "v_field_named", "reply_text"], &["name", "my pet"], vec![]);
        assert!(validate(&spaced, false, "u").iter().any(|x| x.contains("name of a buffer")));
        let set = unit(&["v_str", "v_str", "set_field_named"], &["f", "v", "pet"], vec![]);
        assert!(validate(&set, false, "u").is_empty());
    }

    /// 0.2 limits (17 Dec 2026): each is tested at the limit (no finding) and one over (a finding that names it).
    #[test]
    fn runtime_limits_are_build_errors() {
        let has = |u: &Unit, top: bool, pat: &str| validate(u, top, "u").iter().any(|x| x.contains(pat));
        for (name, lims) in [("v_held", vec![31usize]), ("d_table", vec![47]), ("v_field", vec![47, 31]), ("find_one_begin", vec![31, 47, 47]), ("d_default", vec![63]), ("d_said", vec![95])] {
            for (k, &lim) in lims.iter().enumerate() {
                for (n, want) in [(lim, false), (lim + 1, true)] {
                    let mut strings = vec!["a".to_string(); lims.len()];
                    strings[k] = "q".repeat(n);
                    let refs: Vec<&str> = strings.iter().map(|x| x.as_str()).collect();
                    let u = unit(&[name], &refs, vec![]);
                    assert_eq!(has(&u, name.starts_with("d_"), "bytes long"), want, "{name} string {k} at {n} bytes");
                }
            }
        }
        for (n, want) in [(64usize, false), (65, true)] {
            let mut ops = vec!["d_define"]; ops.extend(std::iter::repeat("d_param").take(n));
            let mut strs = vec!["p"]; strs.extend(std::iter::repeat("x").take(n));
            assert_eq!(has(&unit(&ops, &strs, vec![]), true, "at most 64 parameters"), want, "{n} d_param");
            let mut ops = vec!["do_begin"]; for _ in 0..n { ops.push("v_num"); ops.push("do_with"); } ops.push("do_end_as");
            let mut strs = vec!["p"]; strs.extend(std::iter::repeat("1").take(n)); strs.push("r");
            assert_eq!(has(&unit(&ops, &strs, vec![]), false, "at most 64 values"), want, "{n} do_with");
        }
        for (n, want) in [(2000usize, false), (2001, true)] {
            let mut ops = vec!["d_table"]; ops.extend(std::iter::repeat("d_field").take(n));
            let mut strs = vec!["t"]; strs.extend(std::iter::repeat("f").take(n));
            assert_eq!(has(&unit(&ops, &strs, vec![]), true, "at most 2000 fields"), want, "{n} fields");
        }
        for (n, want) in [(8usize, false), (9, true)] {
            let ops: Vec<&str> = std::iter::repeat("c_push").take(n).collect();
            assert_eq!(has(&unit(&ops, &[], vec![]), false, "unfinished tests"), want, "{n} c_push");
        }
    }

    #[test]
    fn comparison_rules() {
        let ok = unit(&["find_all_begin", "where_less", "v_num", "find_all_end"], &["hits", "items", "price", "50"], vec![]);
        assert!(validate(&ok, false, "u").is_empty());
        let lone = unit(&["where_has", "v_str", "c_empty"], &["x"], vec![]);
        assert!(validate(&lone, false, "u").iter().any(|x| x.contains("no `find_one_begin`")));
        let twice = unit(&["find_all_begin", "where_less", "where_more", "v_num", "find_all_end"], &["a", "b", "c", "5"], vec![]);
        assert!(validate(&twice, false, "u").iter().any(|x| x.contains("second comparison")));
        let after = unit(&["find_all_begin", "v_num", "v_num", "where_also", "where_has", "find_all_end"], &["a", "b", "c", "5", "6", "d"], vec![]);
        assert!(validate(&after, false, "u").iter().any(|x| x.contains("comes after a further test")));
        let lone2 = unit(&["v_num", "where_also_more"], &["5", "d"], vec![]);
        assert!(validate(&lone2, false, "u").iter().any(|x| x.contains("no `find_one_begin`")));
        let mixed = unit(&["find_all_begin", "v_num", "v_num", "where_also", "v_num", "where_or", "where_also_has", "find_all_end"], &["a", "b", "c", "5", "6", "d", "7", "e"], vec![]);
        assert!(validate(&mixed, false, "u").iter().any(|x| x.contains("not both")));
        let or_twice = unit(&["find_all_begin", "v_num", "v_num", "where_or", "where_or", "where_also", "find_all_end"], &["a", "b", "c", "5", "6", "d"], vec![]);
        assert!(validate(&or_twice, false, "u").iter().any(|x| x.contains("no test between")));
        let or_dangling = unit(&["find_all_begin", "v_num", "where_or", "find_all_end"], &["a", "b", "c", "5"], vec![]);
        assert!(validate(&or_dangling, false, "u").iter().any(|x| x.contains("no test after it")));
        let list = unit(&["find_all_begin", "where_less", "v_num", "v_num", "where_also_more", "v_num", "where_also_has", "v_num", "where_also", "find_all_end"], &["a", "b", "c", "5", "6", "d", "7", "e", "8", "f"], vec![]);
        assert!(validate(&list, false, "u").is_empty());
    }

    #[test]
    fn loop_call_rules() {
        let ok = unit(&["sys_begin", "v_num", "sys_with", "v_num", "sys_with", "sys_end_as"], &["64", "1", "2", "r"], vec![]);
        assert!(validate(&ok, false, "u").is_empty());
        let named = unit(&["sys_begin", "sys_end_as"], &["\u{1}1", "r"], vec![]);
        assert!(validate(&named, false, "u").is_empty());
        let word = unit(&["sys_begin", "sys_end_as"], &["abc", "r"], vec![]);
        assert!(validate(&word, false, "u").iter().any(|x| x.contains("one to three digits")));
        let mut ops = vec!["sys_begin"];
        let mut strs = vec!["172".to_string()];
        for _ in 0..7 { ops.push("v_num"); ops.push("sys_with"); strs.push("1".into()); }
        ops.push("sys_end_as"); strs.push("r".into());
        let refs: Vec<&str> = strs.iter().map(|x| x.as_str()).collect();
        assert!(validate(&unit(&ops, &refs, vec![]), false, "u").iter().any(|x| x.contains("at most 6")));
        assert!(validate(&unit(&["v_num", "sys_with"], &["1"], vec![]), false, "u").iter().any(|x| x.contains("no `sys_begin`")));
        assert!(validate(&unit(&["sys_begin", "bg_end"], &["172"], vec![]), false, "u").iter().any(|x| x.contains("no `bg_begin`")));
        assert!(validate(&unit(&["bg_begin"], &["p"], vec![]), false, "u").iter().any(|x| x.contains("is not ended")));
        assert!(validate(&unit(&["bg_begin", "reply_empty", "bg_end"], &["p"], vec![]), false, "u").iter().any(|x| x.contains("only values come between")));
        assert!(validate(&unit(&["sys_begin", "sys_end_as"], &["172", "\u{1}1"], vec![]), false, "u").iter().any(|x| x.contains("name of a buffer")));
        assert!(validate(&unit(&["take_over"], &["a b"], vec![]), false, "u").iter().any(|x| x.contains("name of a buffer")));
        assert!(validate(&unit(&["switch_stack"], &["a", "b c"], vec![]), false, "u").iter().any(|x| x.contains("name of a buffer")));
        assert!(validate(&unit(&["v_num", "make_stack_for"], &["65536", "p", "a b"], vec![]), false, "u").iter().any(|x| x.contains("name of a buffer")));
        assert!(validate(&unit(&["v_num", "make_stack"], &["0", "home"], vec![]), false, "u").is_empty());
        assert!(validate(&unit(&["v_str", "fail_with"], &["boom"], vec![]), false, "u").is_empty()); // 0.2 loop: fail with the message V
        assert!(validate(&unit(&["wait_seconds"], &[], vec![]), false, "u").iter().any(|x| x.contains("pops 1")));
        assert!(validate(&unit(&["v_num", "wait_read"], &["1"], vec![]), false, "u").iter().any(|x| x.contains("pops 2")));
        let w = unit(&["v_held", "v_num", "wait_write", "v_num", "wait_seconds", "bg_begin", "v_num", "bg_with", "bg_end", "take_over"], &["c", "5", "1", "p", "2", "c"], vec![]);
        assert!(validate(&w, false, "u").is_empty());
    }

    #[test]
    fn round_rules() {
        let ok = unit(&["v_num", "round_as"], &["5", "2", "r"], vec![]);
        assert!(validate(&ok, false, "u").is_empty());
        let named = unit(&["v_num", "round_as"], &["\u{1}1", "\u{1}2", "r"], vec![]);
        assert!(validate(&named, false, "u").is_empty());
        let words = unit(&["v_num", "round_as"], &["5", "two", "r"], vec![]);
        assert!(validate(&words, false, "u").iter().any(|x| x.contains("one or two digits")));
    }

    #[test]
    fn chain_joiner_rules() {
        let h = unit(&["status", "v_str", "reply_text"], &["404", "x"], vec![]);
        let two = unit(&["v_str", "v_str", "c_equal", "c_or_next", "v_str", "v_str", "c_equal", "if_then"], &["a", "b", "c", "d"], vec![h.clone()]);
        assert!(validate(&two, false, "u").is_empty());
        let no_test = unit(&["v_str", "v_str", "c_equal", "c_or_next", "if_then"], &["a", "b"], vec![h.clone()]);
        assert!(validate(&no_test, false, "u").iter().any(|x| x.contains("right after a joiner")));
        let twice = unit(&["v_str", "v_str", "c_equal", "c_or_next", "c_and_next", "if_then"], &["a", "b"], vec![h.clone()]);
        assert!(validate(&twice, false, "u").iter().any(|x| x.contains("no test between")));
        let open = unit(&["v_str", "v_str", "c_equal", "c_or_next", "v_str", "v_str", "c_equal"], &["a", "b", "c", "d"], vec![]);
        assert!(validate(&open, false, "u").iter().any(|x| x.contains("does not end with")));
        let broken = unit(&["v_str", "v_str", "c_equal", "c_or_next", "reply_empty", "if_then"], &["a", "b"], vec![h]);
        assert!(validate(&broken, false, "u").iter().any(|x| x.contains("inside a condition chain")));
    }
}
