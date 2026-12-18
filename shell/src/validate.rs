//! The validator (ships with the compiler): a unit is well formed and built only from known chunks.
//! Ported from tools/validate/validate.py. Returns findings that name what is wrong.

use crate::abi::{decode_code, op, Unit};

const MAX_STACK: usize = 8;

pub fn validate(u: &Unit, top: bool, path: &str) -> Vec<String> {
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
    for (i, &k) in ops.iter().enumerate() {
        let o = op(k);
        let name = o.name;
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
        if name == "if_then" {
            seen_if = true;
        } else if name == "otherwise_then" && !seen_if {
            f.push(format!("{path}: chunk {i} `otherwise_then` has no `if_then` before it"));
        }
        if name == "d_table" {
            table_open = true;
        }
        if matches!(name, "d_field" | "d_field_num" | "d_field_flag" | "d_field_time" | "d_unique" | "d_default") && !table_open {
            f.push(format!("{path}: chunk {i} `{name}` has no `d_table` before it"));
        }
        if name == "d_define" {
            define_open = true;
        }
        if matches!(name, "d_said" | "d_param") && !define_open {
            f.push(format!("{path}: chunk {i} `{name}` has no `d_define` before it"));
        }
        if name == "d_route" && u.strings.len() < 2 {
            f.push(format!("{path}: chunk {i} `d_route` needs a method and a path"));
        }
    }
    if depth != 0 {
        f.push(format!("{path}: {depth} value(s) are left on the stack at the end"));
    }
    if top && ops.is_empty() {
        f.push(format!("{path}: a top-level unit has no declaration"));
    }
    for (j, c) in u.children.iter().enumerate() {
        f.extend(validate(c, false, &format!("{path}/child{j}")));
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
        Err(e) => return vec![format!("{path}: {e}")],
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
    fn top_level_remember_and_buffer_are_the_d_chunks_only() {
        // the reference compiler (refc.top) emits d_remember (value, name) and d_buffer (size, name) for the three top-level sentences
        assert!(validate(&unit(&["d_remember"], &["hello", "greeting"], vec![]), true, "u").is_empty());
        assert!(validate(&unit(&["d_remember"], &["5", "limit"], vec![]), true, "u").is_empty());
        assert!(validate(&unit(&["d_buffer"], &["3", "shared"], vec![]), true, "u").is_empty());
        // the in-block form is not a top-level answer
        let bad = unit(&["v_str", "remember_as"], &["hello", "greeting"], vec![]);
        assert!(validate(&bad, true, "u").iter().any(|x| x.contains("not allowed in a top-level")));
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
}
