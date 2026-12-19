/* ---- language v3, part 1 (M5): conditions, values, text and numbers, data operations, replies.
 * Included by runtime.c after m3.inc (it uses the table, row and held-value helpers there). Every op consumes its strings,
 * children and popped values even after a reply, then does nothing else (cursors stay right). A missing value is NULL. */

/* ---- conditions: and / or keep the flag of the left side on a small stack */
static void op_c_push(ctx *c) { if (c->nfs < 8) c->fst[c->nfs++] = c->flag; }
static void op_c_and(ctx *c) { int a = c->nfs > 0 ? c->fst[--c->nfs] : 0; c->flag = a && c->flag; }
static void op_c_or(ctx *c) { int a = c->nfs > 0 ? c->fst[--c->nfs] : 0; c->flag = a || c->flag; }
/* 0.2 chain: `A, c_or_next, B, c_or_next, C, if_then`. The op folds the join kept so far into the flag, keeps the flag and
 * the joiner; the next test sets a fresh flag; if_then (runtime.c) folds the last join. */
static void op_c_and_next(ctx *c) { fold_join(c); c->pend_flag = c->flag; c->pend_kind = 1; }
static void op_c_or_next(ctx *c) { fold_join(c); c->pend_flag = c->flag; c->pend_kind = 2; }
static void op_c_starts(ctx *c) { const char *b = pop(c), *a = pop(c); c->flag = a && b && !strncmp(a, b, strlen(b)); }
static void op_c_at_least(ctx *c) { const char *b = pop(c), *a = pop(c); double x, y; c->flag = numeric(a, &x) && numeric(b, &y) && x >= y; }
static void op_c_at_most(ctx *c) { const char *b = pop(c), *a = pop(c); double x, y; c->flag = numeric(a, &x) && numeric(b, &y) && x <= y; }

/* ---- JSON helpers over row and list text */
static const char *jend(const char *p) {                       /* p at { or [ ; just after the matching close, or NULL */
    int depth = 0;
    for (; *p; p++) {
        if (*p == '"') { const char *e = jstring_end(p); if (!e) return NULL; p = e - 1; }
        else if (*p == '{' || *p == '[') depth++;
        else if (*p == '}' || *p == ']') { if (--depth == 0) return p + 1; }
    }
    return NULL;
}
static int split_rows(const char *arr, const char **st, const char **en, int max) {
    int n = 0; const char *p = arr ? jskip(arr) : NULL;      /* st == NULL: only count the rows */
    if (!p || *p != '[') return 0;
    p = jskip(p + 1);
    while (*p && *p != ']' && n < max) {
        if (*p != '{') { p++; continue; }
        const char *e = jend(p); if (!e) break;
        if (st) { st[n] = p; en[n] = e; }
        n++;
        p = jskip(e); if (*p == ',') p = jskip(p + 1);
    }
    return n;
}
static const char *held_json(ctx *c, const char *name) { int k = get_held(c, name); return k >= 0 && c->held[k].found ? c->held[k].json : NULL; }

/* ---- values */
static void op_v_field(ctx *c) {
    const char *f = take_str(c), *h = take_str(c); char id[48]; ident(id, f);
    const char *j = held_json(c, h);
    push(c, j ? json_field_in(c, j, id) : NULL);
}
static void op_v_count(ctx *c) {
    const char *h = take_str(c); const char *j = held_json(c, h); int n = 0; char b[24];
    if (j) {
        const char *p = jskip(j);
        if (*p == '{') n = 1;
        else { int cap_ = split_rows(j, NULL, NULL, 1 << 30) + 1; const char **st = malloc((size_t)cap_ * sizeof *st), **en = malloc((size_t)cap_ * sizeof *en); n = split_rows(j, st, en, cap_); free(st); free(en); }
    }
    snprintf(b, sizeof b, "%d", n);
    push(c, own(c, strdup(b)));
}
static void op_v_env(ctx *c) { const char *e = getenv(unesc(c, take_str(c))); push(c, e); }
static void op_v_now(ctx *c) { char b[32]; now_iso(b); push(c, own(c, strdup(b))); }

/* ---- a further test the pending find must pass as well: its value is popped now, the field is the op's string; where_or before it joins it with or */
static void where_add(ctx *c, int mode) {
    const char *f = take_str(c), *v = pop(c);
    if (c->nwt >= c->cwt) {                       /* the list grows: a new array (owned, freed with the request) holds the old tests too */
        int nc = c->cwt ? c->cwt * 2 : 8; struct wtest *n = malloc(sizeof *n * (size_t)nc);
        if (!n) { c->failed = 1; return; }
        if (c->nwt) memcpy(n, c->wt, sizeof *n * (size_t)c->nwt);
        own(c, (char *)n); c->wt = n; c->cwt = nc;
    }
    struct wtest *w = &c->wt[c->nwt++];
    snprintf(w->field, sizeof w->field, "%s", f); w->val = v; w->mode = mode; w->join = c->wor; c->wor = 0;
}
static void op_where_also(ctx *c) { where_add(c, 0); }
static void op_where_also_less(ctx *c) { where_add(c, 1); }
static void op_where_also_more(ctx *c) { where_add(c, 2); }
static void op_where_also_has(ctx *c) { where_add(c, 3); }
static void op_where_or(ctx *c) { c->wor = 1; }

/* ---- 0.2 req: the first test of the pending find is less than, more than or contains instead of equals (select_rows in m3.inc reads the mode) */
static void op_where_less(ctx *c) { c->wmode = 1; }
static void op_where_more(ctx *c) { c->wmode = 2; }
static void op_where_has(ctx *c) { c->wmode = 3; }

/* ---- sort a held list */
static int sort_dir;
struct srow { const char *s, *e; char *key; double num; int isnum, idx; };
static int cmp_rows(const void *pa, const void *pb) {
    const struct srow *a = pa, *b = pb; int r;
    if (a->isnum && b->isnum) r = a->num < b->num ? -1 : a->num > b->num ? 1 : 0;
    else if (a->isnum != b->isnum) r = a->isnum ? -1 : 1;
    else r = strcmp(a->key ? a->key : "", b->key ? b->key : "");
    if (sort_dir) r = -r;
    return r ? r : a->idx - b->idx;
}
static void sort_impl(ctx *c, int desc) {
    const char *h = take_str(c), *f = take_str(c); char id[48]; ident(id, f);
    if (c->replied) return;
    int k = get_held(c, h);
    if (k < 0 || !c->held[k].found || !c->held[k].json) return;
    int cap_ = split_rows(c->held[k].json, NULL, NULL, 1 << 30) + 1; const char **st = malloc((size_t)cap_ * sizeof *st), **en = malloc((size_t)cap_ * sizeof *en);
    int n = split_rows(c->held[k].json, st, en, cap_);
    struct srow *rows = malloc((size_t)(n ? n : 1) * sizeof *rows);
    for (int i = 0; i < n; i++) {
        char *obj = malloc((size_t)(en[i] - st[i]) + 1); memcpy(obj, st[i], (size_t)(en[i] - st[i])); obj[en[i] - st[i]] = 0;
        rows[i].s = st[i]; rows[i].e = en[i]; rows[i].key = json_key(obj, id); rows[i].idx = i;
        rows[i].isnum = numeric(rows[i].key, &rows[i].num);
        free(obj);
    }
    sort_dir = desc; qsort(rows, (size_t)n, sizeof *rows, cmp_rows);
    sb b = {0}; sb_str(&b, "[");
    for (int i = 0; i < n; i++) { if (i) sb_str(&b, ","); sb_add(&b, rows[i].s, (size_t)(rows[i].e - rows[i].s)); free(rows[i].key); }
    sb_str(&b, "]");
    c->held[k].json = jval(c, &b);
    free(rows); free(st); free(en);
}
static void op_sort_by(ctx *c) { sort_impl(c, 0); }
static void op_sort_by_desc(ctx *c) { sort_impl(c, 1); }

/* ---- data operations */
static void op_remove_all(ctx *c) {
    const char *tn = take_str(c);
    if (c->replied) return;
    struct tbl *t = find_table(tn);
    if (!t || !db) { c->failed = 1; return; }
    char q[120]; snprintf(q, sizeof q, "DELETE FROM \"%s\"", t->name); sql(q);
}
static void field_write_to(ctx *c, int mode, const char *f, const char *h, const char *v) {   /* 0 set, 1 increase, 2 decrease */
    char id[48]; ident(id, f);
    if (c->replied) return;
    int k = get_held(c, h);
    if (k < 0 || !c->held[k].found) return;
    struct tbl *t = find_table(c->held[k].table);
    if (!t || !db) { c->failed = 1; return; }
    int fi = -1; for (int i = 0; i < t->nf; i++) if (!strcmp(t->fields[i], id)) fi = i;
    if (fi < 0) { c->failed = 1; return; }
    double d = 0;
    if (mode == 0) { if (v && !valid_typed(t->ftype[fi], v)) { bad_field(c, id); return; } }
    else if (!v || !numeric(v, &d) || t->ftype[fi] != 'n') { bad_field(c, id); return; }
    char q[300];
    if (mode == 0) snprintf(q, sizeof q, "UPDATE \"%s\" SET \"%s\" = ? WHERE id = ?", t->name, id);
    else snprintf(q, sizeof q, "UPDATE \"%s\" SET \"%s\" = COALESCE(\"%s\",0) %c ? WHERE id = ?", t->name, id, id, mode == 1 ? '+' : '-');
    sqlite3_stmt *st;
    if (sqlite3_prepare_v2(db, q, -1, &st, 0) != SQLITE_OK) { c->failed = 1; return; }
    bind_soft(st, 1, mode == 0 ? t->ftype[fi] : 'n', mode == 0 ? v : v);
    sqlite3_bind_int64(st, 2, c->held[k].id);
    int rc = sqlite3_step(st); sqlite3_finalize(st);
    if (rc == SQLITE_CONSTRAINT) { c->status = 409; finish(c, "already exists", "text/plain; charset=utf-8"); return; }
    if (rc != SQLITE_DONE) { c->failed = 1; return; }
    c->held[k].json = fetch_row(c, t, c->held[k].id);
    if (!strcmp(h, "new")) c->last_new = c->held[k].json;
}
static void field_write(ctx *c, int mode) { const char *f = take_str(c), *h = take_str(c), *v = pop(c); field_write_to(c, mode, f, h, v); }
static void op_set_field(ctx *c) { field_write(c, 0); }
/* 0.2 prim: the field name is a value taken from the stack at run time (G21); the caller address is kept by the accept loop (G14) */
static void op_set_field_named(ctx *c) { const char *h = take_str(c), *v = pop(c), *f = pop(c); if (!f) return; field_write_to(c, 0, f, h, v); }
static void op_v_field_named(ctx *c) {
    const char *h = take_str(c), *f = pop(c); char id[48];
    const char *j = f ? held_json(c, h) : NULL;
    if (j) ident(id, f);
    push(c, j ? json_field_in(c, j, id) : NULL);
}
static void op_v_caller_address(ctx *c) { push(c, c->caddr[0] ? c->caddr : NULL); }
static void op_increase(ctx *c) { field_write(c, 1); }
static void op_decrease(ctx *c) { field_write(c, 2); }

static void op_find_among(ctx *c) {
    char hname[32]; snprintf(hname, sizeof hname, "%s", take_str(c));
    const char *tn = take_str(c), *field = take_str(c), *sf = take_str(c), *sl = take_str(c);
    char f[48], g[48]; ident(f, field); ident(g, sf);
    if (c->replied) return;
    struct tbl *t = find_table(tn);
    if (!t || !db) { c->failed = 1; return; }
    const char *j = held_json(c, sl);
    int cap_ = split_rows(j, NULL, NULL, 1 << 30) + 1; const char **st = malloc((size_t)cap_ * sizeof *st), **en = malloc((size_t)cap_ * sizeof *en);
    int n = split_rows(j, st, en, cap_), nv = 0; char **vals = malloc(((size_t)n + 1) * sizeof *vals);
    for (int i = 0; i < n; i++) {
        char *obj = malloc((size_t)(en[i] - st[i]) + 1); memcpy(obj, st[i], (size_t)(en[i] - st[i])); obj[en[i] - st[i]] = 0;
        char *v = json_key(obj, g); free(obj);
        if (v) vals[nv++] = v;
    }
    free(st); free(en);
    sb b = {0}; sb_str(&b, "[");
    if (nv > 30000) { c->status = 500; finish(c, "too many related rows for one query", "text/plain; charset=utf-8"); }   /* SQLite allows 32766 placeholders: say so, never cut the list */
    else if (nv) {
        size_t qn = 256 + 2 * (size_t)nv; char *q = malloc(qn);
        size_t k = (size_t)snprintf(q, qn, "SELECT * FROM \"%s\" WHERE \"%s\" IN (", t->name, f);
        for (int i = 0; i < nv; i++) k += (size_t)snprintf(q + k, qn - k, "%s?", i ? "," : "");
        snprintf(q + k, qn - k, ") ORDER BY id");
        sqlite3_stmt *s2; char ty = ftype_of(t, f); int cnt = 0;
        if (sqlite3_prepare_v2(db, q, -1, &s2, 0) == SQLITE_OK) {
            for (int i = 0; i < nv; i++) bind_soft(s2, i + 1, ty, vals[i]);
            while (sqlite3_step(s2) == SQLITE_ROW) { if (cnt++) sb_str(&b, ","); row_json(&b, s2); }
            sqlite3_finalize(s2);
        } else { c->status = 500; finish(c, "the related-rows query failed", "text/plain; charset=utf-8"); }
        free(q);
    }
    for (int i = 0; i < nv; i++) free(vals[i]);
    free(vals);
    sb_str(&b, "]");
    c->none = 0;
    set_held(c, hname, jval(c, &b), t->name, 0, 1);
}

/* ---- text and numbers held under a name */
static void hold_text(ctx *c, const char *name, const char *v) { set_held(c, name, v, "", 0, v != NULL); }
static const char *fmt_num(ctx *c, double d) {
    char b[40];
    if (d == (double)(long long)d && d > -1e15 && d < 1e15) snprintf(b, sizeof b, "%lld", (long long)d); else snprintf(b, sizeof b, "%.15g", d);
    return own(c, strdup(b));
}
static void op_join_as(ctx *c) {
    const char *name = take_str(c), *b = pop(c), *a = pop(c); a = a ? a : ""; b = b ? b : "";
    if (c->replied) return;
    char *o = malloc(strlen(a) + strlen(b) + 1); strcpy(o, a); strcat(o, b);
    hold_text(c, name, own(c, o));
}
static void op_lowercase_as(ctx *c) {
    const char *name = take_str(c), *a = pop(c);
    if (c->replied) return;
    if (!a) { hold_text(c, name, NULL); return; }
    char *o = strdup(a); for (char *q = o; *q; q++) *q = (char)tolower((unsigned char)*q);
    hold_text(c, name, own(c, o));
}
static int whole_signed(const char *s, long long *out);       /* m6.inc (0.1.1) */
static const char *fmt_i64(ctx *c, long long v);
static void calc(ctx *c, int op) {
    const char *name = take_str(c), *b = pop(c), *a = pop(c); double x, y; long long i, j, r;
    if (c->replied) return;
    /* 0.1.1: whole numbers are exact up to 64 bits (0.1 printed them rounded past 10^15); same text below that */
    if (whole_signed(a, &i) && whole_signed(b, &j) &&
        !(op == 0 ? __builtin_add_overflow(i, j, &r) : op == 1 ? __builtin_sub_overflow(i, j, &r) : __builtin_mul_overflow(i, j, &r))) {
        hold_text(c, name, fmt_i64(c, r)); return;
    }
    if (!numeric(a, &x) || !numeric(b, &y)) { hold_text(c, name, NULL); return; }
    hold_text(c, name, fmt_num(c, op == 0 ? x + y : op == 1 ? x - y : x * y));
}
/* 0.2 req: `round V to N decimals as NAME`. The number is rounded as written (decimal digits, half away from zero, so 1.005 to 2 decimals
 * is 1.01 and -2.5 to 0 decimals is -3) and held as text with exactly N places; none when it is not a plain number. */
static void op_round_as(ctx *c) {
    const char *nd = take_str(c), *name = take_str(c), *a = pop(c); double d;
    if (c->replied) return;
    if (!a || !numeric(a, &d)) { hold_text(c, name, NULL); return; }
    size_t n = (size_t)atoi(nd); if (n > 15) n = 15;
    int neg = a[0] == '-'; const char *q = a + neg, *dot = strchr(q, '.');
    size_t il = dot ? (size_t)(dot - q) : strlen(q), fl = dot ? strlen(dot + 1) : 0, k = 0, i;
    char *o = malloc(il + n + 4);                                   /* a leading 0 takes a carry; then the whole part, then n places */
    o[k++] = '0'; memcpy(o + k, q, il); k += il;
    for (i = 0; i < n; i++) o[k++] = i < fl ? dot[1 + i] : '0';
    if (n < fl && dot[1 + n] >= '5') for (i = k; i > 0; i--) { if (o[i - 1] == '9') o[i - 1] = '0'; else { o[i - 1]++; break; } }
    size_t s0 = 0, nz = 0; while (s0 < il && o[s0] == '0') s0++;     /* skip the zeros in front of the whole part, keep one digit */
    for (i = 0; i < k; i++) if (o[i] != '0') nz = 1;
    char *r = malloc(k + 4); size_t m = 0;
    if (neg && nz) r[m++] = '-';
    if (s0 > il) s0 = il;
    for (i = s0; i <= il; i++) r[m++] = o[i];                       /* whole part (o[1..il]) */
    if (n) { r[m++] = '.'; for (i = 0; i < n; i++) r[m++] = o[il + 1 + i]; }
    r[m] = 0; free(o);
    hold_text(c, name, own(c, r));
}
static void op_plus_as(ctx *c) { calc(c, 0); }
static void op_minus_as(ctx *c) { calc(c, 1); }
static void op_times_as(ctx *c) { calc(c, 2); }
static void op_slug_as(ctx *c) {
    const char *name = take_str(c), *a = pop(c);
    if (c->replied) return;
    if (!a) { hold_text(c, name, NULL); return; }
    char *o = malloc(strlen(a) + 1); size_t k = 0; int dash = 0;
    for (const char *p = a; *p; p++) {
        if (isalnum((unsigned char)*p)) { if (dash && k) o[k++] = '-'; dash = 0; o[k++] = (char)tolower((unsigned char)*p); }
        else dash = 1;
    }
    o[k] = 0;
    hold_text(c, name, own(c, o));
}

/* ---- paginate: keep one page of a held list (name, per-page digits; the page number is popped) */
static void op_paginate(ctx *c) {
    const char *h = take_str(c), *per = take_str(c), *pg = pop(c); double d = 1; int page = 1, n_per = atoi(per);
    if (c->replied) return;
    if (numeric(pg, &d) && d >= 1) page = (int)d;
    if (n_per < 1) n_per = 1;
    int k = get_held(c, h);
    if (k < 0 || !c->held[k].found || !c->held[k].json) return;
    int cap_ = split_rows(c->held[k].json, NULL, NULL, 1 << 30) + 1; const char **st = malloc((size_t)cap_ * sizeof *st), **en = malloc((size_t)cap_ * sizeof *en);
    int n = split_rows(c->held[k].json, st, en, cap_);
    sb b = {0}; sb_str(&b, "["); int first = (page - 1) * n_per, cnt = 0;
    for (int i = first; i < n && i < first + n_per; i++) { if (cnt++) sb_str(&b, ","); sb_add(&b, st[i], (size_t)(en[i] - st[i])); }
    sb_str(&b, "]");
    c->held[k].json = jval(c, &b);
    free(st); free(en);
}

/* ---- for each: bind the first name to every row of the second and run the child */
static void op_for_each(ctx *c) {
    char item[32]; snprintf(item, sizeof item, "%s", take_str(c));
    const char *list = take_str(c); const unit *kid = take_kid(c);
    int k = get_held(c, list);
    if (c->replied || k < 0 || !c->held[k].found || !c->held[k].json) return;
    char table[48]; snprintf(table, sizeof table, "%s", c->held[k].table);
    int cap_ = split_rows(c->held[k].json, NULL, NULL, 1 << 30) + 1; const char **st = malloc((size_t)cap_ * sizeof *st), **en = malloc((size_t)cap_ * sizeof *en);
    int n = split_rows(c->held[k].json, st, en, cap_);
    for (int i = 0; i < n && !c->replied; i++) {
        char *obj = malloc((size_t)(en[i] - st[i]) + 1); memcpy(obj, st[i], (size_t)(en[i] - st[i])); obj[en[i] - st[i]] = 0;
        const char *row = own(c, obj); char *idt = json_key(row, "id");
        jv_add(c, row);
        set_held(c, item, row, table, idt ? atoll(idt) : 0, 1); free(idt);
        run_unit(c, kid);
    }
    free(st); free(en);
}

/* ---- replies */
static void json_value(sb *b, ctx *c, const char *v) {
    if (!v) sb_str(b, "null");
    else if (is_jv(c, v)) sb_str(b, v);
    else { double d; if (numeric(v, &d) || !strcmp(v, "true") || !strcmp(v, "false")) sb_str(b, v); else sb_json(b, v); }
}
static void op_reply_json_in(ctx *c) {
    const char *key = unesc(c, take_str(c)), *v = pop(c); sb b = {0};
    if (c->replied) return;
    sb_str(&b, "{"); sb_json(&b, key); sb_str(&b, ":"); json_value(&b, c, v); sb_str(&b, "}");
    finish(c, b.p, "application/json"); free(b.p);
}
static void op_reply_error(ctx *c) {
    const char *m = unesc(c, take_str(c)), *f = unesc(c, take_str(c)); sb b = {0};
    if (c->replied) return;
    sb_str(&b, "{\"errors\":{"); sb_json(&b, f); sb_str(&b, ":["); sb_json(&b, m); sb_str(&b, "]}}");
    finish(c, b.p, "application/json"); free(b.p);
}
static void op_redirect(ctx *c) {
    const char *v = pop(c); char *val;
    if (c->replied) return;
    if (c->status < 300 || c->status > 399) c->status = 302;
    val = strdup(v ? v : "/"); if (!val) return;
    for (char *q = val; *q; q++) if (*q == '\r' || *q == '\n') *q = ' ';
    int w = snprintf(c->reply_hdrs + c->rhn, (size_t)set_max_reply_headers - c->rhn, "Location: %s\r\n", val);
    if (w > 0 && c->rhn + (size_t)w < (size_t)set_max_reply_headers) c->rhn += (size_t)w;
    free(val);
    finish(c, "", "text/plain; charset=utf-8");
}

static void register_m5(void) {
    optable[OP_d_field_num] = op_d_field_num; optable[OP_d_field_flag] = op_d_field_flag; optable[OP_d_field_time] = op_d_field_time;
    optable[OP_d_unique] = op_d_unique; optable[OP_d_default] = op_d_default;
    optable[OP_v_env] = op_v_env; optable[OP_v_field] = op_v_field; optable[OP_v_count] = op_v_count; optable[OP_v_now] = op_v_now;
    optable[OP_c_push] = op_c_push; optable[OP_c_and] = op_c_and; optable[OP_c_or] = op_c_or; optable[OP_c_starts] = op_c_starts;
    optable[OP_round_as] = op_round_as;   /* 0.2 req */
    optable[OP_where_less] = op_where_less; optable[OP_where_more] = op_where_more; optable[OP_where_has] = op_where_has;   /* 0.2 req */
    optable[OP_c_and_next] = op_c_and_next; optable[OP_c_or_next] = op_c_or_next;   /* 0.2 chain */
    optable[OP_c_at_least] = op_c_at_least; optable[OP_c_at_most] = op_c_at_most;
    optable[OP_reply_json_in] = op_reply_json_in; optable[OP_reply_error] = op_reply_error; optable[OP_redirect] = op_redirect;
    optable[OP_remove_all] = op_remove_all; optable[OP_set_field] = op_set_field; optable[OP_increase] = op_increase; optable[OP_decrease] = op_decrease;
    optable[OP_join_as] = op_join_as; optable[OP_lowercase_as] = op_lowercase_as;
    optable[OP_plus_as] = op_plus_as; optable[OP_minus_as] = op_minus_as; optable[OP_times_as] = op_times_as;
    optable[OP_sort_by] = op_sort_by; optable[OP_sort_by_desc] = op_sort_by_desc; optable[OP_find_among] = op_find_among;
    optable[OP_where_also] = op_where_also; optable[OP_where_also_less] = op_where_also_less; optable[OP_where_also_more] = op_where_also_more;
    optable[OP_where_also_has] = op_where_also_has; optable[OP_where_or] = op_where_or;   /* 0.2 where list */
    optable[OP_slug_as] = op_slug_as; optable[OP_paginate] = op_paginate; optable[OP_for_each] = op_for_each;
}
