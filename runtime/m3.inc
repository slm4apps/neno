/* ---- M3: tables, find, add, update, remove, JSON replies (storage: SQLite; semantics as in the language guide).
 * Included by runtime.c after the M2 helpers. A row is a JSON object (id as a number, every field as text or null); a list of
 * rows is a JSON array. Row and list values are remembered in c->jv so reply_json sends them as they are and quotes any
 * other string. The database file is $NENO_DB, else neno.db in the working folder (":memory:" for a throw-away run). */
#include <sqlite3.h>

static sqlite3 *db;
/* No size limits: any number of tables and of fields per table, grown as they are declared. The only
   ceiling is SQLite's own 2000 columns per table, and reaching it is reported on stderr. */
static struct tbl { char name[48]; char (*fields)[48]; char *ftype; unsigned char *hasdef; char (*fdef)[64]; int nf, cap; } **tables;
static int ntables, tcap, cur_field = -1;                /* ftype: t text, n number, f true or false, d time */

static void ident(char *out, const char *s) {        /* names come from source: only letters, digits and _ reach the SQL */
    size_t k = 0;
    for (; s[k] && k < 47; k++) out[k] = isalnum((unsigned char)s[k]) ? s[k] : '_';
    out[k] = 0;
}
static int sql(const char *q);
static int dbopen(void) {
    if (db) return 1;
    const char *path = getenv("NENO_DB");
    int opened = sqlite3_open(path && *path ? path : "neno.db", &db) == SQLITE_OK;
    if (opened) { sqlite3_busy_timeout(db, (int)set_db_busy_ms); sqlite3_exec(db, "PRAGMA secure_delete=ON", 0, 0, 0); }   /* freed pages are wiped, old values do not linger in the file */
    if (opened) {   /* how a commit reaches the disk: unset keeps SQLite's own defaults (journal delete, sync full), the safest and the slowest */
        static const char *const jm[] = {"delete", "truncate", "persist", "memory", "wal", "off", 0};
        static const char *const sy[] = {"full", "normal", "off", 0};
        const char *names[2] = {"NENO_DB_JOURNAL", "NENO_DB_SYNC"}, *pragma[2] = {"journal_mode", "synchronous"};
        const char *const *allowed[2] = {jm, sy};
        for (int k = 0; k < 2; k++) {
            const char *v = getenv(names[k]);
            if (!v || !*v) continue;
            int ok = 0;
            for (int i = 0; allowed[k][i]; i++) if (!strcmp(v, allowed[k][i])) ok = 1;
            char q[64];
            if (ok) { snprintf(q, sizeof q, "PRAGMA %s=%s", pragma[k], v); sqlite3_exec(db, q, 0, 0, 0); }
            else fprintf(stderr, "neno: %s=\"%s\" is not one of %s, %s, ..., keeping the SQLite default\n", names[k], v, allowed[k][0], allowed[k][1]);
        }
    }
    if (!opened || !sql("CREATE TABLE IF NOT EXISTS neno_meta (k)")) {        /* a folder that cannot be written (a sandbox, a read-only disk) */
        if (db) sqlite3_close(db);
        db = NULL;
        if (sqlite3_open(":memory:", &db) != SQLITE_OK) { db = NULL; return 0; }
        fprintf(stderr, "neno: the database file cannot be written here, so the data is kept in memory only\n");
    }
    return 1;
}
static struct tbl *find_table(const char *name) {
    char id[48]; ident(id, name);
    for (int i = 0; i < ntables; i++) if (!strcmp(tables[i]->name, id)) return tables[i];
    return NULL;
}
static int sql(const char *q) { return db && sqlite3_exec(db, q, 0, 0, 0) == SQLITE_OK; }

static void op_d_table(ctx *c) {
    const char *n = take_str(c); (void)c; cur_field = -1;
    if (!dbopen()) return;
    struct tbl *t = find_table(n);
    if (!t) {
        if (ntables == tcap) {
            struct tbl **g = realloc(tables, sizeof *g * (size_t)(tcap ? tcap * 2 : 16));
            if (!g) { fprintf(stderr, "neno: out of memory declaring table %s\n", n); return; }
            tables = g; tcap = tcap ? tcap * 2 : 16;
        }
        t = calloc(1, sizeof *t);
        if (!t) { fprintf(stderr, "neno: out of memory declaring table %s\n", n); return; }
        tables[ntables++] = t; ident(t->name, n);
    }
    char q[256]; snprintf(q, sizeof q, "CREATE TABLE IF NOT EXISTS \"%s\" (id INTEGER PRIMARY KEY AUTOINCREMENT)", t->name);
    sql(q);
}
static void add_field(ctx *c, char type) {
    const char *f = take_str(c); (void)c;
    if (!ntables || !db) return;
    struct tbl *t = tables[ntables - 1];
    char id[48]; ident(id, f);
    for (int i = 0; i < t->nf; i++) if (!strcmp(t->fields[i], id)) { cur_field = i; return; }
    if (t->nf >= 2000) {
        fprintf(stderr, "neno: table %s has more fields than SQLite allows (2000); the field %s is ignored\n", t->name, id);
        cur_field = -1; return;
    }
    if (t->nf == t->cap) {
        int nc = t->cap ? t->cap * 2 : 8;
        char (*f2)[48] = realloc(t->fields, sizeof *f2 * (size_t)nc); if (f2) t->fields = f2;
        char *ft = realloc(t->ftype, (size_t)nc); if (ft) t->ftype = ft;
        unsigned char *hd = realloc(t->hasdef, (size_t)nc); if (hd) t->hasdef = hd;
        char (*fd)[64] = realloc(t->fdef, sizeof *fd * (size_t)nc); if (fd) t->fdef = fd;
        if (!f2 || !ft || !hd || !fd) { fprintf(stderr, "neno: out of memory adding field %s to table %s\n", id, t->name); cur_field = -1; return; }
        t->cap = nc;
    }
    cur_field = t->nf;
    snprintf(t->fields[t->nf], 48, "%s", id); t->ftype[t->nf] = type; t->hasdef[t->nf] = 0; t->nf++;
    char q[256]; snprintf(q, sizeof q, "ALTER TABLE \"%s\" ADD COLUMN \"%s\" %s", t->name, id,
                          type == 'n' ? "NUMERIC" : type == 'f' ? "BOOLEAN" : type == 'd' ? "TEXT_TIME" : "TEXT");
    sql(q);                                         /* fails harmlessly when the column is already in the file */
}
static void op_d_field(ctx *c) { add_field(c, 't'); }
static void op_d_field_num(ctx *c) { add_field(c, 'n'); }
static void op_d_field_flag(ctx *c) { add_field(c, 'f'); }
static void op_d_field_time(ctx *c) { add_field(c, 'd'); }
static void op_d_unique(ctx *c) {
    (void)c;
    if (!ntables || !db || cur_field < 0) return;
    struct tbl *t = tables[ntables - 1];
    char q[300]; snprintf(q, sizeof q, "CREATE UNIQUE INDEX IF NOT EXISTS \"u_%s_%s\" ON \"%s\"(\"%s\")", t->name, t->fields[cur_field], t->name, t->fields[cur_field]);
    sql(q);
}
static void op_d_default(ctx *c) {
    const char *v = unesc(c, take_str(c));
    if (!ntables || cur_field < 0) return;
    struct tbl *t = tables[ntables - 1];
    snprintf(t->fdef[cur_field], 64, "%s", v); t->hasdef[cur_field] = 1;
}

/* growing text buffer, owned by the request */
typedef struct { char *p; size_t n, cap; } sb;
static void sb_add(sb *b, const char *s, size_t n) {
    if (b->n + n + 1 > b->cap) { b->cap = (b->n + n + 1) * 2; b->p = realloc(b->p, b->cap); }
    memcpy(b->p + b->n, s, n); b->n += n; b->p[b->n] = 0;
}
static void sb_str(sb *b, const char *s) { sb_add(b, s, strlen(s)); }
static void sb_json(sb *b, const char *s) {
    sb_str(b, "\"");
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        char u[8];
        if (*p == '"' || *p == '\\') { u[0] = '\\'; u[1] = (char)*p; sb_add(b, u, 2); }
        else if (*p == '\n') sb_str(b, "\\n");
        else if (*p == '\r') sb_str(b, "\\r");
        else if (*p == '\t') sb_str(b, "\\t");
        else if (*p < 0x20) { snprintf(u, sizeof u, "\\u%04x", *p); sb_str(b, u); }
        else sb_add(b, (const char *)p, 1);
    }
    sb_str(b, "\"");
}
static void row_json(sb *b, sqlite3_stmt *st) {
    sb_str(b, "{");
    for (int i = 0, n = sqlite3_column_count(st); i < n; i++) {
        if (i) sb_str(b, ",");
        sb_json(b, sqlite3_column_name(st, i)); sb_str(b, ":");
        int ty = sqlite3_column_type(st, i); const char *dt = sqlite3_column_decltype(st, i); char u[48];
        if (ty == SQLITE_NULL) sb_str(b, "null");
        else if (!strcmp(sqlite3_column_name(st, i), "id")) { snprintf(u, sizeof u, "%lld", sqlite3_column_int64(st, i)); sb_str(b, u); }
        else if (dt && !strcmp(dt, "BOOLEAN") && ty == SQLITE_INTEGER) sb_str(b, sqlite3_column_int(st, i) ? "true" : "false");
        else if (dt && !strcmp(dt, "NUMERIC") && ty == SQLITE_INTEGER) { snprintf(u, sizeof u, "%lld", sqlite3_column_int64(st, i)); sb_str(b, u); }
        else if (dt && !strcmp(dt, "NUMERIC") && ty == SQLITE_FLOAT) { snprintf(u, sizeof u, "%.15g", sqlite3_column_double(st, i)); sb_str(b, u); }
        else sb_json(b, (const char *)sqlite3_column_text(st, i));
    }
    sb_str(b, "}");
}
/* typed values: bind_soft converts for a comparison or a store, valid_typed says whether a store is allowed */
static char ftype_of(struct tbl *t, const char *field) {
    char id[48]; ident(id, field);
    if (!strcmp(id, "id")) return 'n';
    for (int i = 0; i < t->nf; i++) if (!strcmp(t->fields[i], id)) return t->ftype[i];
    return 't';
}
static void bind_soft(sqlite3_stmt *st, int i, char type, const char *v) {
    double d;
    if (!v) { sqlite3_bind_null(st, i); return; }
    if (type == 'f') {
        if (!strcmp(v, "true") || !strcmp(v, "1")) { sqlite3_bind_int(st, i, 1); return; }
        if (!strcmp(v, "false") || !strcmp(v, "0")) { sqlite3_bind_int(st, i, 0); return; }
    } else if (type == 'n' && numeric(v, &d)) {
        if (d == (double)(long long)d && d > -9e15 && d < 9e15) sqlite3_bind_int64(st, i, (long long)d); else sqlite3_bind_double(st, i, d);
        return;
    }
    sqlite3_bind_text(st, i, v, -1, SQLITE_TRANSIENT);
}
static int valid_typed(char type, const char *v) {
    double d;
    if (type == 'n') return numeric(v, &d);
    if (type == 'f') return !strcmp(v, "true") || !strcmp(v, "false");
    if (type == 'd') return isdigit((unsigned char)v[0]) && isdigit((unsigned char)v[1]) && isdigit((unsigned char)v[2]) && isdigit((unsigned char)v[3]) && v[4] == '-'
                         && isdigit((unsigned char)v[5]) && isdigit((unsigned char)v[6]) && v[7] == '-' && isdigit((unsigned char)v[8]) && isdigit((unsigned char)v[9]);
    return 1;
}
static void bad_field(ctx *c, const char *name) {
    char m[120]; snprintf(m, sizeof m, "invalid field: %s", name);
    if (c->replied) return;
    c->status = 400; finish(c, m, "text/plain; charset=utf-8");
}
static void now_iso(char *o) { time_t t = time(NULL); struct tm g; gmtime_r(&t, &g); strftime(o, 32, "%Y-%m-%dT%H:%M:%SZ", &g); }
static const char *jval(ctx *c, sb *b) {              /* hand a built JSON text to the request and remember it is JSON */
    const char *s = own(c, b->p);
    if (c->njv < set_max_json_values) c->jv[c->njv++] = s;
    return s;
}
static int is_jv(ctx *c, const char *v) { for (int i = 0; i < c->njv; i++) if (c->jv[i] == v) return 1; return 0; }

static void set_held(ctx *c, const char *name, const char *json, const char *table, long long id, int found) {
    int k = -1;
    for (int i = 0; i < c->nheld; i++) if (!strcmp(c->held[i].name, name)) k = i;
    if (k < 0) { if (c->nheld >= (c->maxheld ? c->maxheld : set_max_held)) { c->failed = 1; return; } k = c->nheld++; snprintf(c->held[k].name, sizeof c->held[k].name, "%s", name); }
    c->held[k].json = json; c->held[k].found = found; c->held[k].id = id;
    snprintf(c->held[k].table, sizeof c->held[k].table, "%s", table);
}
static int get_held(ctx *c, const char *name) { for (int i = 0; i < c->nheld; i++) if (!strcmp(c->held[i].name, name)) return i; return -1; }

/* one row of `table` by id as JSON, or NULL */
static const char *fetch_row(ctx *c, struct tbl *t, long long id) {
    char q[200]; sqlite3_stmt *st; const char *out = NULL;
    snprintf(q, sizeof q, "SELECT * FROM \"%s\" WHERE id = ?", t->name);
    if (sqlite3_prepare_v2(db, q, -1, &st, 0) != SQLITE_OK) return NULL;
    sqlite3_bind_int64(st, 1, id);
    if (sqlite3_step(st) == SQLITE_ROW) { sb b = {0}; row_json(&b, st); out = jval(c, &b); }
    sqlite3_finalize(st);
    return out;
}
/* rows of `table` where field = value (field NULL = all rows); one = stop after the first. Result: JSON text, *first = id of the first row */
static const char *select_rows(ctx *c, struct tbl *t, const char *field, const char *value, int one, long long *first, int *count) {
    char q[400], f[48]; sqlite3_stmt *st; sb b = {0};
    *first = 0; *count = 0;
    size_t k = (size_t)snprintf(q, sizeof q, "SELECT * FROM \"%s\"", t->name);
    if (field) { ident(f, field); k += (size_t)snprintf(q + k, sizeof q - k, " WHERE \"%s\" = ?", f); }
    if (field && c->has2) { char g[48]; ident(g, c->f2field); k += (size_t)snprintf(q + k, sizeof q - k, " AND \"%s\" = ?", g); }
    k += (size_t)snprintf(q + k, sizeof q - k, " ORDER BY id%s", one ? " LIMIT 1" : "");
    if (!one && set_max_rows > 0) snprintf(q + k, sizeof q - k, " LIMIT %ld", set_max_rows);      /* NENO_MAX_ROWS: unset = no cap */
    if (sqlite3_prepare_v2(db, q, -1, &st, 0) != SQLITE_OK) { free(b.p); return NULL; }
    if (field) {
        bind_soft(st, 1, ftype_of(t, field), value);
        if (c->has2) bind_soft(st, 2, ftype_of(t, c->f2field), c->f2val);
    }
    if (!one) sb_str(&b, "[");
    while (sqlite3_step(st) == SQLITE_ROW) {
        if (*count) sb_str(&b, ",");
        if (!*count) *first = sqlite3_column_int64(st, 0);
        row_json(&b, st); (*count)++;
    }
    sqlite3_finalize(st);
    if (!one) sb_str(&b, "]");
    if (one && !*count) { free(b.p); return NULL; }
    return jval(c, &b);
}

static void op_v_held(ctx *c) {
    const char *n = take_str(c); int k = get_held(c, n);
    push(c, k >= 0 && c->held[k].found ? c->held[k].json : NULL);
}
static void op_v_new(ctx *c) { (void)take_str(c); push(c, c->last_new); }
static void op_v_it(ctx *c) { push(c, c->body && c->bodylen ? c->body : NULL); }
static void op_c_none(ctx *c) { c->flag = c->none; }

static void op_reply_json(ctx *c) {
    const char *v = pop(c); sb b = {0};
    if (c->replied) return;
    if (!v) sb_str(&b, "null");
    else if (is_jv(c, v)) sb_str(&b, v);
    else { double d; char *e; d = strtod(v, &e); (void)d; if (*v && !*e) sb_str(&b, v); else sb_json(&b, v); }
    finish(c, b.p, "application/json");
    free(b.p);
}

static void op_find_one_begin(ctx *c) {
    c->has2 = 0;
    snprintf(c->fheld, sizeof c->fheld, "%s", take_str(c));
    snprintf(c->ftable, sizeof c->ftable, "%s", take_str(c));
    snprintf(c->ffield, sizeof c->ffield, "%s", take_str(c));
}
static void op_find_one_end(ctx *c) {
    const char *v = pop(c);
    if (c->replied) return;
    struct tbl *t = find_table(c->ftable);
    if (!t || !db) { c->failed = 1; return; }
    long long id; int n = 0;
    const char *row = v ? select_rows(c, t, c->ffield, v, 1, &id, &n) : NULL;
    c->none = row == NULL;
    set_held(c, c->fheld, row, t->name, row ? id : 0, row != NULL);
}
static void op_find_all(ctx *c) {
    char name[32]; snprintf(name, sizeof name, "%s", take_str(c));
    const char *tn = take_str(c);
    if (c->replied) return;
    struct tbl *t = find_table(tn);
    if (!t || !db) { c->failed = 1; return; }
    long long id; int n;
    const char *rows = select_rows(c, t, NULL, NULL, 0, &id, &n);
    c->none = n == 0;   /* 0.1.1: "if there is none" is true after find all on an empty result */
    set_held(c, name, rows, t->name, 0, rows != NULL);
}
static void op_find_all_begin(ctx *c) { op_find_one_begin(c); }
static void op_find_all_end(ctx *c) {
    const char *v = pop(c);
    if (c->replied) return;
    struct tbl *t = find_table(c->ftable);
    if (!t || !db) { c->failed = 1; return; }
    long long id; int n = 0;
    const char *rows = v ? select_rows(c, t, c->ffield, v, 0, &id, &n) : NULL;
    if (!rows) { sb b = {0}; sb_str(&b, "[]"); rows = jval(c, &b); }
    c->none = n == 0;
    set_held(c, c->fheld, rows, t->name, 0, 1);
}

static void add_row(ctx *c, struct tbl *t, char *q, size_t qn, const char **vals) {
    size_t k = 0; sqlite3_stmt *st; char nowbuf[32];
    for (int i = 0; i < t->nf; i++) {
        const char *v = json_field(c, t->fields[i]);
        if (v && v == c->hash_src) v = c->hash_out;          /* this body field was hashed in this request: store the hash, never the plain text */
        if (!v && t->ftype[i] == 'd') { now_iso(nowbuf); v = own(c, strdup(nowbuf)); }
        if (!v && t->hasdef[i]) v = t->fdef[i];
        if (v && !valid_typed(t->ftype[i], v)) { bad_field(c, t->fields[i]); return; }
        vals[i] = v;
    }
    if (t->nf == 0) k = (size_t)snprintf(q, qn, "INSERT INTO \"%s\" DEFAULT VALUES", t->name);
    else {
        k = (size_t)snprintf(q, qn, "INSERT INTO \"%s\" (", t->name);
        for (int i = 0; i < t->nf; i++) k += (size_t)snprintf(q + k, qn - k, "%s\"%s\"", i ? "," : "", t->fields[i]);
        k += (size_t)snprintf(q + k, qn - k, ") VALUES (");
        for (int i = 0; i < t->nf; i++) k += (size_t)snprintf(q + k, qn - k, "%s?", i ? "," : "");
        snprintf(q + k, qn - k, ")");
    }
    if (sqlite3_prepare_v2(db, q, -1, &st, 0) != SQLITE_OK) { c->failed = 1; return; }
    for (int i = 0; i < t->nf; i++) bind_soft(st, i + 1, t->ftype[i], vals[i]);
    int rc = sqlite3_step(st); sqlite3_finalize(st);
    if (rc == SQLITE_CONSTRAINT) { c->status = 409; finish(c, "already exists", "text/plain; charset=utf-8"); return; }
    if (rc != SQLITE_DONE) { c->failed = 1; return; }
    c->last_new = fetch_row(c, t, sqlite3_last_insert_rowid(db));
    set_held(c, "new", c->last_new, t->name, sqlite3_last_insert_rowid(db), c->last_new != NULL);
}
static void op_add_to(ctx *c) {
    const char *tn = take_str(c); (void)pop(c);
    if (c->replied) return;
    struct tbl *t = find_table(tn);
    if (!t || !db) { c->failed = 1; return; }
    size_t qn = 256 + (size_t)t->nf * 120;           /* name, quotes, comma, placeholder per field, with room to spare */
    char *q = malloc(qn); const char **vals = malloc(sizeof *vals * ((size_t)t->nf + 1));
    if (!q || !vals) { free(q); free(vals); c->failed = 1; return; }
    add_row(c, t, q, qn, vals);
    free(q); free(vals);
}
static void op_update_begin(ctx *c) { snprintf(c->fheld, sizeof c->fheld, "%s", take_str(c)); }
static void update_row(ctx *c, struct tbl *t, int k, char *q, size_t qn, const char **vals, char *types) {
    size_t n = 0; int nv = 0;
    n = (size_t)snprintf(q, qn, "UPDATE \"%s\" SET ", t->name);
    for (int i = 0; i < t->nf; i++) {
        const char *v = json_field(c, t->fields[i]);
        if (!v) continue;
        if (!valid_typed(t->ftype[i], v)) { bad_field(c, t->fields[i]); return; }
        n += (size_t)snprintf(q + n, qn - n, "%s\"%s\" = ?", nv ? "," : "", t->fields[i]);
        types[nv] = t->ftype[i]; vals[nv++] = v;
    }
    if (nv) {
        sqlite3_stmt *st; snprintf(q + n, qn - n, " WHERE id = ?");
        if (sqlite3_prepare_v2(db, q, -1, &st, 0) != SQLITE_OK) { c->failed = 1; return; }
        for (int i = 0; i < nv; i++) bind_soft(st, i + 1, types[i], vals[i]);
        sqlite3_bind_int64(st, nv + 1, c->held[k].id);
        int rc = sqlite3_step(st); sqlite3_finalize(st);
        if (rc == SQLITE_CONSTRAINT) { c->status = 409; finish(c, "already exists", "text/plain; charset=utf-8"); return; }
        if (rc != SQLITE_DONE) { c->failed = 1; return; }
    }
    c->held[k].json = fetch_row(c, t, c->held[k].id);
}
static void op_update_end(ctx *c) {
    (void)pop(c);
    if (c->replied) return;
    int k = get_held(c, c->fheld);
    if (k < 0 || !c->held[k].found) return;
    struct tbl *t = find_table(c->held[k].table);
    if (!t || !db) { c->failed = 1; return; }
    size_t qn = 256 + (size_t)t->nf * 120;
    char *q = malloc(qn), *types = malloc((size_t)t->nf + 1); const char **vals = malloc(sizeof *vals * ((size_t)t->nf + 1));
    if (!q || !types || !vals) { free(q); free(types); free(vals); c->failed = 1; return; }
    update_row(c, t, k, q, qn, vals, types);
    free(q); free(types); free(vals);
}
static void op_remove_held(ctx *c) {
    const char *name = take_str(c);
    if (c->replied) return;
    int k = get_held(c, name);
    if (k < 0 || !c->held[k].found) return;
    struct tbl *t = find_table(c->held[k].table);
    if (!t || !db) { c->failed = 1; return; }
    char q[200]; sqlite3_stmt *st;
    snprintf(q, sizeof q, "DELETE FROM \"%s\" WHERE id = ?", t->name);
    if (sqlite3_prepare_v2(db, q, -1, &st, 0) != SQLITE_OK) { c->failed = 1; return; }
    sqlite3_bind_int64(st, 1, c->held[k].id);
    sqlite3_step(st); sqlite3_finalize(st);
    c->held[k].found = 0; c->held[k].json = NULL;
}
