/* ---- language v3, part 2 (M6): passwords, signed tokens, random codes, the bearer token, CORS, method checks, embedded files.
 * Included by runtime.c after m5.inc. SHA-256, HMAC-SHA-256 and PBKDF2 are written here so the app links nothing else;
 * tests compare them with a reference implementation (the Neno training tools, not published). */

static int match(const char *pat, const char *path, ctx *c);

/* ---- SHA-256 */
typedef struct { unsigned int h[8]; unsigned long long len; unsigned char buf[64]; int n; } sha_t;
static const unsigned int K256[64] = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,
    0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,
    0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,
    0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2 };
#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
static void sha_block(sha_t *s, const unsigned char *p) {
    unsigned int w[64], a, b, c, d, e, f, g, h;
    for (int i = 0; i < 16; i++) w[i] = (unsigned)p[4*i] << 24 | (unsigned)p[4*i+1] << 16 | (unsigned)p[4*i+2] << 8 | p[4*i+3];
    for (int i = 16; i < 64; i++) {
        unsigned s0 = ROR(w[i-15], 7) ^ ROR(w[i-15], 18) ^ (w[i-15] >> 3), s1 = ROR(w[i-2], 17) ^ ROR(w[i-2], 19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    a = s->h[0]; b = s->h[1]; c = s->h[2]; d = s->h[3]; e = s->h[4]; f = s->h[5]; g = s->h[6]; h = s->h[7];
    for (int i = 0; i < 64; i++) {
        unsigned t1 = h + (ROR(e, 6) ^ ROR(e, 11) ^ ROR(e, 25)) + ((e & f) ^ (~e & g)) + K256[i] + w[i];
        unsigned t2 = (ROR(a, 2) ^ ROR(a, 13) ^ ROR(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    s->h[0] += a; s->h[1] += b; s->h[2] += c; s->h[3] += d; s->h[4] += e; s->h[5] += f; s->h[6] += g; s->h[7] += h;
}
static void sha_init(sha_t *s) {
    static const unsigned int iv[8] = { 0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19 };
    memcpy(s->h, iv, sizeof iv); s->len = 0; s->n = 0;
}
static void sha_add(sha_t *s, const void *data, size_t len) {
    const unsigned char *p = data; s->len += len;
    while (len) {
        size_t k = 64 - (size_t)s->n; if (k > len) k = len;
        memcpy(s->buf + s->n, p, k); s->n += (int)k; p += k; len -= k;
        if (s->n == 64) { sha_block(s, s->buf); s->n = 0; }
    }
}
static void sha_done(sha_t *s, unsigned char *out) {
    unsigned long long bits = s->len * 8; unsigned char pad = 0x80, z = 0;
    sha_add(s, &pad, 1);
    while (s->n != 56) sha_add(s, &z, 1);
    unsigned char l[8]; for (int i = 0; i < 8; i++) l[i] = (unsigned char)(bits >> (56 - 8 * i));
    sha_add(s, l, 8);
    for (int i = 0; i < 8; i++) { out[4*i] = (unsigned char)(s->h[i] >> 24); out[4*i+1] = (unsigned char)(s->h[i] >> 16); out[4*i+2] = (unsigned char)(s->h[i] >> 8); out[4*i+3] = (unsigned char)s->h[i]; }
}
static void hmac256(const unsigned char *key, size_t kl, const unsigned char *m1, size_t l1, const unsigned char *m2, size_t l2, unsigned char *out) {
    unsigned char k[64] = {0}, ip[64], op[64], in[32]; sha_t s;
    if (kl > 64) { sha_init(&s); sha_add(&s, key, kl); sha_done(&s, k); } else memcpy(k, key, kl);
    for (int i = 0; i < 64; i++) { ip[i] = k[i] ^ 0x36; op[i] = k[i] ^ 0x5c; }
    sha_init(&s); sha_add(&s, ip, 64); sha_add(&s, m1, l1); if (l2) sha_add(&s, m2, l2); sha_done(&s, in);
    sha_init(&s); sha_add(&s, op, 64); sha_add(&s, in, 32); sha_done(&s, out);
}
static void pbkdf2(const char *pw, const unsigned char *salt, size_t sl, int iters, unsigned char *out) {
    unsigned char u[32], blk[4] = {0, 0, 0, 1}, pre[32]; const unsigned char *key = (const unsigned char *)pw; size_t pl = strlen(pw);
    if (pl > 64) { sha_t s; sha_init(&s); sha_add(&s, key, pl); sha_done(&s, pre); key = pre; pl = 32; }   /* HMAC hashes a long key first: do it once, not every round */
    hmac256(key, pl, salt, sl, blk, 4, u);
    memcpy(out, u, 32);
    for (int i = 1; i < iters; i++) { hmac256(key, pl, u, 32, NULL, 0, u); for (int j = 0; j < 32; j++) out[j] ^= u[j]; }
}
static void rnd(unsigned char *b, size_t n) {          /* salts, token key, random codes: never a guessable fallback */
    size_t got = 0; int fd = open("/dev/urandom", O_RDONLY);
    if (fd >= 0) {
        while (got < n) { ssize_t r = read(fd, b + got, n - got); if (r < 0 && errno == EINTR) continue; if (r <= 0) break; got += (size_t)r; }
        close(fd);
    }
    if (got != n) { fprintf(stderr, "neno: cannot read /dev/urandom, so there is no safe random source: stopping (passwords and tokens must not use guessable values)\n"); _exit(75); }
}
static void hex(char *o, const unsigned char *b, size_t n) { for (size_t i = 0; i < n; i++) sprintf(o + 2 * i, "%02x", b[i]); }
static int unhex(unsigned char *o, const char *s, size_t n) {
    for (size_t i = 0; i < n; i++) { int a = hexv(s[2*i]), b = s[2*i] ? hexv(s[2*i+1]) : -1; if (a < 0 || b < 0) return 0; o[i] = (unsigned char)(a * 16 + b); }
    return 1;
}
static int ct_equal(const unsigned char *a, const unsigned char *b, size_t n) { unsigned char r = 0; for (size_t i = 0; i < n; i++) r |= a[i] ^ b[i]; return r == 0; }

/* ---- base64url (no padding) */
static const char B64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
static size_t b64enc(char *o, const unsigned char *d, size_t n) {
    size_t k = 0;
    for (size_t i = 0; i < n; i += 3) {
        unsigned v = (unsigned)d[i] << 16 | (i + 1 < n ? (unsigned)d[i+1] << 8 : 0) | (i + 2 < n ? d[i+2] : 0);
        o[k++] = B64[v >> 18 & 63]; o[k++] = B64[v >> 12 & 63];
        if (i + 1 < n) o[k++] = B64[v >> 6 & 63];
        if (i + 2 < n) o[k++] = B64[v & 63];
    }
    o[k] = 0; return k;
}
static int b64val(int ch) { const char *p = strchr(B64, ch); return ch && p ? (int)(p - B64) : -1; }
static int b64dec(unsigned char *o, size_t cap, size_t *on, const char *s, size_t n) {   /* cap = room in o; 0 (false) when the text would not fit */
    size_t k = 0; unsigned acc = 0; int bits = 0;
    for (size_t i = 0; i < n; i++) {
        int v = b64val(s[i]); if (v < 0) return 0;
        acc = acc << 6 | (unsigned)v; bits += 6;
        if (bits >= 8) { if (k >= cap) return 0; bits -= 8; o[k++] = (unsigned char)(acc >> bits); acc &= (1u << bits) - 1; }
    }
    *on = k; return 1;
}

/* ---- passwords (iterations: NENO_PBKDF_ITERATIONS, default 10000): pbkdf2$10000$<salt hex>$<hash hex> */
static void op_hash_as(ctx *c) {
    const char *name = take_str(c), *v = pop(c);
    if (c->replied) return;
    if (!v) { hold_text(c, name, NULL); return; }
    if (strlen(v) > (size_t)set_max_password) {
        char m[96]; snprintf(m, sizeof m, "the password is too long (over %ld bytes)", set_max_password);
        c->status = 422; finish(c, m, "text/plain; charset=utf-8"); return;
    }
    unsigned char salt[16], dk[32]; char out[160];
    rnd(salt, 16); pbkdf2(v, salt, 16, (int)set_pbkdf_iterations, dk);
    int n = snprintf(out, sizeof out, "pbkdf2$%ld$", set_pbkdf_iterations); hex(out + n, salt, 16); n += 32; out[n++] = '$'; hex(out + n, dk, 32);
    const char *h = own(c, strdup(out));
    c->hash_src = v; c->hash_out = h;          /* if this value is stored from the body, the hash is stored instead (add_row) */
    hold_text(c, name, h);
}
static void op_c_matches(ctx *c) {
    const char *stored = pop(c), *pw = pop(c); c->flag = 0;
    if (pw && strlen(pw) > (size_t)set_max_password) return;       /* longer than a password can be: no match, and no long hashing */
    unsigned char salt[16] = {0}, want[32], dk[32]; long it = set_pbkdf_iterations; int good = 0;
    if (stored && !strncmp(stored, "pbkdf2$", 7)) {
        char *end; long n = strtol(stored + 7, &end, 10);
        if (*end == '$' && n >= 1 && n <= 1000000 && strlen(end + 1) == 32 + 1 + 64 && end[33] == '$' && unhex(salt, end + 1, 16) && unhex(want, end + 34, 32)) { good = 1; it = n; }
    }
    /* Always do one hash, also for an unknown user or a broken stored value, so the answer takes the same time and
     * login does not tell which emails exist. */
    pbkdf2(pw ? pw : "", salt, 16, (int)it, dk);
    c->flag = good && pw && ct_equal(dk, want, 32);
}

/* ---- tokens: HS256 JWT with the subject, issued-at and an expiry of NENO_TOKEN_DAYS (30) days. Secret: $NENO_SECRET, else random for this run. */
static unsigned char *secret; static size_t secret_len;       /* up to NENO_MAX_SECRET (64) bytes of $NENO_SECRET */
static void check_secret(void) {         /* at start: a short NENO_SECRET is refused, a cut one is announced */
    const char *e = getenv("NENO_SECRET");
    if (!e || !*e) return;
    size_t n = strlen(e);
    if (n < (size_t)set_min_secret) {
        fprintf(stderr, "neno: NENO_SECRET is only %zu bytes; at least %ld are needed, because a short secret can be guessed and whoever guesses it can sign tokens for anyone. "
                "Use a long random secret (for example 32 random bytes as hex), or lower NENO_MIN_SECRET to accept this one. Stopping.\n", n, set_min_secret);
        _exit(77);
    }
    if (n > (size_t)set_max_secret)
        fprintf(stderr, "neno: NENO_SECRET is %zu bytes and only the first %ld are used (NENO_MAX_SECRET); raise NENO_MAX_SECRET to use all of it\n", n, set_max_secret);
}
static void need_secret(void) {
    if (secret_len) return;
    const char *e = getenv("NENO_SECRET");
    secret = malloc((size_t)set_max_secret > 32 ? (size_t)set_max_secret : 32);
    if (!secret) { fprintf(stderr, "neno: out of memory\n"); _exit(75); }
    if (e && *e) { secret_len = strlen(e) > (size_t)set_max_secret ? (size_t)set_max_secret : strlen(e); memcpy(secret, e, secret_len); }
    else {
        rnd(secret, 32); secret_len = 32;
        fprintf(stderr, "neno: NENO_SECRET is not set, so tokens are signed with a random key for this run only: everyone is logged out when the program restarts. Set NENO_SECRET for a real deployment.\n");
    }
}
#define JWT_HEAD "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"
static void op_sign_token_as(ctx *c) {
    const char *name = take_str(c), *v = pop(c);
    if (c->replied) return;
    if (!v) { hold_text(c, name, NULL); return; }
    need_secret();
    sb p = {0}; char num[48]; time_t now = time(NULL);
    sb_str(&p, "{\"sub\":"); sb_json(&p, v);
    snprintf(num, sizeof num, ",\"iat\":%lld,\"exp\":%lld}", (long long)now, (long long)now + (long long)set_token_days * 86400); sb_str(&p, num);
    size_t pl = (p.n + 2) / 3 * 4 + 4; char *pe = malloc(pl); b64enc(pe, (const unsigned char *)p.p, p.n);
    size_t hl = strlen(JWT_HEAD), el = strlen(pe); char *signing = malloc(hl + el + 2); memcpy(signing, JWT_HEAD, hl); signing[hl] = '.'; memcpy(signing + hl + 1, pe, el + 1);
    unsigned char sig[32]; hmac256(secret, secret_len, (const unsigned char *)signing, hl + 1 + el, NULL, 0, sig);
    char se[64]; b64enc(se, sig, 32);
    char *tok = malloc(hl + el + strlen(se) + 3); sprintf(tok, "%s.%s", signing, se);
    free(signing); free(pe); free(p.p);
    hold_text(c, name, own(c, tok));
}
static void op_read_token_as(ctx *c) {
    const char *name = take_str(c), *v = pop(c);
    if (c->replied) return;
    c->none = 1; hold_text(c, name, NULL);
    if (!v) return;
    need_secret();
    const char *d1 = strchr(v, '.'), *d2 = d1 ? strchr(d1 + 1, '.') : NULL;
    if (!d1 || !d2 || (size_t)(d1 - v) != strlen(JWT_HEAD) || strncmp(v, JWT_HEAD, strlen(JWT_HEAD)) || strchr(d2 + 1, '.')) return;
    unsigned char sig[32], got[64]; size_t gl;
    /* a signature is 32 bytes = 43 characters (44 with padding); anything longer would overflow got[] and is not ours */
    if (strlen(d2 + 1) > 44) return;
    hmac256(secret, secret_len, (const unsigned char *)v, (size_t)(d2 - v), NULL, 0, sig);
    if (!b64dec(got, sizeof got, &gl, d2 + 1, strlen(d2 + 1)) || gl != 32 || !ct_equal(sig, got, 32)) return;
    size_t pl = (size_t)(d2 - d1 - 1); unsigned char *pj = malloc(pl + 4); size_t jl;
    if (!b64dec(pj, pl + 3, &jl, d1 + 1, pl)) { free(pj); return; }
    pj[jl] = 0;
    char *sub = json_key((const char *)pj, "sub"), *exp = json_key((const char *)pj, "exp"); double ex;
    int ok = sub && (!exp || (numeric(exp, &ex) && ex > (double)time(NULL)));
    free(pj); free(exp);
    if (!ok) { free(sub); return; }
    c->none = 0; hold_text(c, name, own(c, sub));
}
static void op_random_as(ctx *c) {
    int n = atoi(take_str(c)); const char *name = take_str(c);
    if (c->replied) return;
    if (n < 1) n = 1;
    if (n > 64) n = 64;
    unsigned char r[64]; char o[65]; static const char al[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    size_t ri = sizeof r;
    for (int i = 0; i < n; i++) {                    /* 248 = 4 * 62: bytes from 248 up are thrown away so every character is equally likely */
        unsigned char x;
        do { if (ri >= sizeof r) { rnd(r, sizeof r); ri = 0; } x = r[ri++]; } while (x >= 248);
        o[i] = al[x % 62];
    }
    o[n] = 0;
    hold_text(c, name, own(c, strdup(o)));
}
static void op_v_bearer(ctx *c) {
    for (int k = 0; k < c->nhdrs; k++) if (!strcmp(c->hdrs[k].name, "authorization")) {
        const char *v = c->hdrs[k].value;
        if (!strncasecmp(v, "Bearer ", 7)) { push(c, v + 7); return; }
    }
    push(c, NULL);
}

/* ---- CORS, method checks, embedded files */
static char cors_none[1] = "", *cors_origin = cors_none;      /* up to NENO_MAX_CORS_ORIGIN (256) bytes */
static int files_on;
struct nfile { const char *path, *type; const unsigned char *data; unsigned long len; };
__attribute__((weak)) const long neno_file_count = 0;
__attribute__((weak)) const struct nfile neno_files[1] = { { 0, 0, 0, 0 } };
static void op_d_cors(ctx *c) {
    const char *o = unesc(c, take_str(c));
    if (cors_origin != cors_none) free(cors_origin);
    cors_origin = calloc((size_t)set_max_cors_origin, 1);
    if (!cors_origin) { cors_origin = cors_none; return; }
    snprintf(cors_origin, (size_t)set_max_cors_origin, "%s", o);
}
static void op_d_files(ctx *c) { (void)take_str(c); files_on = 1; }
static void cors_headers(ctx *c) {
    if (!*cors_origin) return;
    int w = snprintf(c->reply_hdrs + c->rhn, (size_t)set_max_reply_headers - c->rhn,
                     "Access-Control-Allow-Origin: %s\r\nAccess-Control-Allow-Headers: Content-Type, Authorization\r\nAccess-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS\r\n", cors_origin);
    if (w > 0 && c->rhn + (size_t)w < (size_t)set_max_reply_headers) c->rhn += (size_t)w;
}
static int try_files(ctx *c) {
    if (!files_on || strcmp(c->method, "GET")) return 0;
    const char *p = c->target; if (!strcmp(p, "/")) p = "/index.html";
    for (long i = 0; i < neno_file_count; i++) if (!strcmp(neno_files[i].path, p)) {
        /* files: no sniffing, and a cache rule (revalidate by default; NENO_STATIC_MAX_AGE seconds when set) */
        char h[128]; int w = set_static_max_age ? snprintf(h, sizeof h, "X-Content-Type-Options: nosniff\r\nCache-Control: public, max-age=%ld\r\n", set_static_max_age)
                                                : snprintf(h, sizeof h, "X-Content-Type-Options: nosniff\r\nCache-Control: no-cache\r\n");
        if (w > 0 && c->rhn + (size_t)w < (size_t)set_max_reply_headers) { memcpy(c->reply_hdrs + c->rhn, h, (size_t)w + 1); c->rhn += (size_t)w; }
        c->status = 200; finish_n(c, (const char *)neno_files[i].data, neno_files[i].len, neno_files[i].type); return 1;
    }
    return 0;
}
static int try_405(ctx *c) {
    char allow[128] = ""; int any = 0;
    for (int i = 0; i < nroutes; i++) if (strcmp(routes[i].method, c->method) && match(routes[i].path, c->target, c)) {
        if (!strstr(allow, routes[i].method)) { if (any++) strcat(allow, ", "); strncat(allow, routes[i].method, 8); }
    }
    if (!any) return 0;
    int w = snprintf(c->reply_hdrs + c->rhn, (size_t)set_max_reply_headers - c->rhn, "Allow: %s\r\n", allow);
    if (w > 0 && c->rhn + (size_t)w < (size_t)set_max_reply_headers) c->rhn += (size_t)w;
    c->status = 405; finish(c, "method not allowed", "text/plain; charset=utf-8"); return 1;
}

/* ---- language 0.1.1: variables, bit words, buffers, files, list and range loops, own phrases,
 * run once, program arguments. Appended ops only: the 85 older ops are unchanged. */
static long set_max_buffer = 64L << 20, set_max_loop = 1L << 24, set_max_depth = 64;
static const char *set_files = ".";
static int prog_argc; static char **prog_argv;
static ctx *boot_ctx;
static char bytestr[256][4];

static void fail_msg(ctx *c, const char *m) {
    fflush(stdout); fprintf(stderr, "neno: %s\n", m); fflush(stderr);
    c->failed = 1;
    if (c == boot_ctx) _exit(1);          /* the start step stops at the first failure */
    c->replied = 1;
}
/* buffers: a buffer is a held value whose pointer is in this registry with its length (zero bytes allowed) */
static void reg_buf(ctx *c, const char *p, size_t n) {
    if (c->nbufs == c->bcap) {
        int nc = c->bcap ? c->bcap * 2 : 8;
        void *g = realloc(c->bufs, sizeof *c->bufs * (size_t)nc);
        if (!g) { fprintf(stderr, "neno: out of memory\n"); _exit(75); }
        c->bufs = g; c->bcap = nc;
    }
    c->bufs[c->nbufs].p = p; c->bufs[c->nbufs].n = n; c->nbufs++;
}
static int buf_find(ctx *c, const char *p, size_t *n) {
    for (int i = 0; i < c->nbufs; i++) if (c->bufs[i].p == p) { *n = c->bufs[i].n; return 1; }
    return 0;
}
static size_t val_len(ctx *c, const char *v) { size_t n; return buf_find(c, v, &n) ? n : strlen(v); }
static const char *new_buffer(ctx *c, size_t n) {
    char *b = calloc(n + 1, 1);
    if (!b) { fprintf(stderr, "neno: out of memory\n"); _exit(75); }
    own(c, b); reg_buf(c, b, n);
    return b;
}
/* a whole number as 64 bits: digits, or a minus and digits (two's complement); 0 = not a whole number */
static int whole64(const char *s, unsigned long long *out) {
    if (!s || !*s) return 0;
    const char *p = s; int neg = 0;
    if (*p == '-') { neg = 1; p++; }
    if (!*p) return 0;
    for (const char *q = p; *q; q++) if (!isdigit((unsigned char)*q)) return 0;
    errno = 0;
    if (neg) { long long v = strtoll(s, NULL, 10); if (errno) return 0; *out = (unsigned long long)v; return 1; }
    unsigned long long v = strtoull(s, NULL, 10); if (errno) return 0;
    *out = v; return 1;
}
static int whole_signed(const char *s, long long *out) {          /* a whole number that fits a signed 64 bit value */
    if (!s || !*s) return 0;
    const char *p = s + (*s == '-');
    if (!*p) return 0;
    for (const char *q = p; *q; q++) if (!isdigit((unsigned char)*q)) return 0;
    errno = 0; long long v = strtoll(s, NULL, 10); if (errno) return 0;
    *out = v; return 1;
}
static const char *fmt_u64(ctx *c, unsigned long long v) { char b[24]; snprintf(b, sizeof b, "%llu", v); return own(c, strdup(b)); }
static const char *fmt_i64(ctx *c, long long v) { char b[24]; snprintf(b, sizeof b, "%lld", v); return own(c, strdup(b)); }

static void op_remember_as(ctx *c) { const char *name = take_str(c), *v = pop(c); if (c->replied) return; hold_text(c, name, v); }
static void bitop(ctx *c, int op) {
    const char *name = take_str(c), *b = pop(c), *a = pop(c); unsigned long long x, y;
    if (c->replied) return;
    if (!whole64(a, &x) || !whole64(b, &y)) { hold_text(c, name, NULL); return; }
    unsigned long long r;
    switch (op) {
    case 0: r = x & y; break;
    case 1: r = x | y; break;
    case 2: r = x ^ y; break;
    case 3: if (y > 63) { hold_text(c, name, NULL); return; } r = x << y; break;
    default: if (y > 63) { hold_text(c, name, NULL); return; } r = x >> y; break;
    }
    hold_text(c, name, fmt_u64(c, r));
}
static void op_and_bits_as(ctx *c) { bitop(c, 0); }
static void op_or_bits_as(ctx *c) { bitop(c, 1); }
static void op_xor_bits_as(ctx *c) { bitop(c, 2); }
static void op_shl_as(ctx *c) { bitop(c, 3); }
static void op_shr_as(ctx *c) { bitop(c, 4); }
static void op_divided_by_as(ctx *c) {
    const char *name = take_str(c), *b = pop(c), *a = pop(c); double x, y; long long i, j;
    if (c->replied) return;
    if (!numeric(a, &x) || !numeric(b, &y) || y == 0) { hold_text(c, name, NULL); return; }
    if (whole_signed(a, &i) && whole_signed(b, &j) && j != 0 && !(i == (-9223372036854775807LL - 1) && j == -1) && i % j == 0) { hold_text(c, name, fmt_i64(c, i / j)); return; }
    hold_text(c, name, fmt_num(c, x / y));
}
static void op_remainder_as(ctx *c) {
    const char *name = take_str(c), *b = pop(c), *a = pop(c); double x, y; long long i, j;
    if (c->replied) return;
    if (!numeric(a, &x) || !numeric(b, &y) || y == 0) { hold_text(c, name, NULL); return; }
    if (whole_signed(a, &i) && whole_signed(b, &j) && j != 0) { hold_text(c, name, j == -1 ? "0" : fmt_i64(c, i % j)); return; }
    hold_text(c, name, fmt_num(c, x - y * (double)(long long)(x / y)));
}

/* ---- buffers, bytes, files */
static void op_make_buffer(ctx *c) {
    const char *name = take_str(c), *n = pop(c); unsigned long long k;
    if (c->replied) return;
    if (!whole64(n, &k) || (long long)k < 0 || (long long)k > set_max_buffer) { fail_msg(c, "make a buffer: the size is not a whole number from 0 to NENO_MAX_BUFFER"); return; }
    hold_text(c, name, new_buffer(c, (size_t)k));
}
static void op_v_byte_at(ctx *c) {
    const char *name = take_str(c), *p = pop(c); unsigned long long i;
    int k = get_held(c, name);
    const char *v = k >= 0 && c->held[k].found ? c->held[k].json : NULL;
    if (!v || !whole64(p, &i) || i >= val_len(c, v)) { push(c, NULL); return; }
    unsigned char b = (unsigned char)v[i];
    if (!bytestr[b][0]) snprintf(bytestr[b], sizeof bytestr[b], "%d", b);
    push(c, bytestr[b]);
}
static void op_put_byte(ctx *c) {
    const char *name = take_str(c), *p = pop(c), *val = pop(c); unsigned long long i, b; size_t n;
    if (c->replied) return;
    int k = get_held(c, name);
    const char *v = k >= 0 && c->held[k].found ? c->held[k].json : NULL;
    if (!v || !buf_find(c, v, &n)) { fail_msg(c, "put the byte: the name is not a buffer"); return; }
    if (!whole64(p, &i) || i >= n) { fail_msg(c, "put the byte: the position is outside the buffer"); return; }
    if (!whole64(val, &b) || b > 255) { fail_msg(c, "put the byte: the byte is not a whole number from 0 to 255"); return; }
    ((char *)v)[i] = (char)b;
}
/* 0.2 prim: copy N bytes from P of A to Q of B. A may be a buffer or a text, B must be a buffer; both ranges must lie inside. */
static void op_copy_bytes(ctx *c) {
    const char *an = take_str(c), *bn = take_str(c), *q = pop(c), *p = pop(c), *n = pop(c); unsigned long long cnt, pos, to; size_t alen, blen;
    if (c->replied) return;
    int ka = get_held(c, an), kb = get_held(c, bn);
    const char *a = ka >= 0 && c->held[ka].found ? c->held[ka].json : NULL;
    const char *b = kb >= 0 && c->held[kb].found ? c->held[kb].json : NULL;
    if (!a) { fail_msg(c, "copy bytes: the source is missing"); return; }
    if (!b || !buf_find(c, b, &blen)) { fail_msg(c, "copy bytes: the target name is not a buffer"); return; }
    alen = val_len(c, a);
    if (!whole64(n, &cnt) || !whole64(p, &pos) || !whole64(q, &to)) { fail_msg(c, "copy bytes: the count and the positions must be whole numbers"); return; }
    if (cnt > alen || pos > alen - cnt) { fail_msg(c, "copy bytes: the range is outside the source"); return; }
    if (cnt > blen || to > blen - cnt) { fail_msg(c, "copy bytes: the range is outside the target buffer"); return; }
    memmove((char *)b + to, a + pos, (size_t)cnt);
}
/* 0.2 prim: positions and parts. A value is a buffer (known length, may hold zero bytes) or a text; missing is NULL. */
static void op_v_position(ctx *c) {
    const char *p = pop(c), *b = pop(c), *t = pop(c); unsigned long long from;
    if (!p || !b || !t || !whole64(p, &from)) { push(c, NULL); return; }
    size_t bl = val_len(c, b), tl = val_len(c, t);
    if (from > bl || tl > bl - from) { push(c, NULL); return; }
    for (size_t i = (size_t)from; i + tl <= bl; i++) if (!tl || !memcmp(b + i, t, tl)) { push(c, fmt_u64(c, i)); return; }
    push(c, NULL);
}
static void find_byte(ctx *c, int want_in) {
    const char *s = pop(c), *p = pop(c), *b = pop(c); unsigned long long from;
    if (!s || !p || !b || !whole64(p, &from)) { push(c, NULL); return; }
    size_t bl = val_len(c, b), sl = val_len(c, s);
    for (size_t i = (size_t)from; from <= bl && i < bl; i++) if ((memchr(s, b[i], sl) != NULL) == want_in) { push(c, fmt_u64(c, i)); return; }
    push(c, NULL);
}
static void op_v_find_one_of(ctx *c) { find_byte(c, 1); }
static void op_v_find_not_one_of(ctx *c) { find_byte(c, 0); }
static void op_v_part(ctx *c) {
    const char *q = pop(c), *p = pop(c), *b = pop(c); unsigned long long from, to;
    if (!q || !p || !b || !whole64(p, &from) || !whole64(q, &to) || from > to || to > val_len(c, b)) { push(c, NULL); return; }
    char *r = (char *)new_buffer(c, (size_t)(to - from));
    memcpy(r, b + from, (size_t)(to - from));
    push(c, r);
}
static void op_v_length(ctx *c) {
    const char *v = pop(c);
    push(c, v ? fmt_u64(c, val_len(c, v)) : "0");
}
/* a file path stays inside NENO_FILES: no leading slash, no .. part */
static char *file_path(ctx *c, const char *p, const char *what) {
    if (!p || !*p || *p == '/' || strstr(p, "//")) { fail_msg(c, what); return NULL; }
    for (const char *q = p; *q; ) {
        const char *e = strchr(q, '/'); size_t l = e ? (size_t)(e - q) : strlen(q);
        if (l == 2 && q[0] == '.' && q[1] == '.') { fail_msg(c, what); return NULL; }
        q = e ? e + 1 : q + l;
    }
    char *f = malloc(strlen(set_files) + strlen(p) + 2);
    sprintf(f, "%s/%s", set_files, p);
    return f;
}
static void op_read_file_as(ctx *c) {
    const char *name = take_str(c), *p = pop(c);
    if (c->replied) return;
    char *f = file_path(c, p, "read the bytes: the path must be inside the files folder (no leading / and no ..)");
    if (!f) return;
    FILE *fp = fopen(f, "rb"); free(f);
    if (!fp) { hold_text(c, name, NULL); return; }
    fseek(fp, 0, SEEK_END); long n = ftell(fp); fseek(fp, 0, SEEK_SET);
    if (n < 0 || n > set_max_buffer) { fclose(fp); hold_text(c, name, NULL); return; }
    char *b = (char *)new_buffer(c, (size_t)n);
    size_t got = n ? fread(b, 1, (size_t)n, fp) : 0; fclose(fp);
    if (got != (size_t)n) { hold_text(c, name, NULL); return; }
    hold_text(c, name, b);
}
static void write_bytes(ctx *c, const char *p, const char *v, long long limit) {
    if (c->replied) return;
    char *f = file_path(c, p, "write the file: the path must be inside the files folder (no leading / and no ..)");
    if (!f) return;
    size_t n = v ? val_len(c, v) : 0;
    if (limit >= 0) { if ((size_t)limit > n) { free(f); fail_msg(c, "write the first N bytes: N is more than the length"); return; } n = (size_t)limit; }
    FILE *fp = fopen(f, "wb");
    if (!fp || (n && fwrite(v, 1, n, fp) != n) || fclose(fp)) { fail_msg(c, "write the file: it could not be written"); }
    free(f);
}
static void op_write_file(ctx *c) { const char *p = pop(c), *v = pop(c); write_bytes(c, p, v, -1); }
static void op_write_file_part(ctx *c) {
    const char *p = pop(c), *v = pop(c), *k = pop(c); long long n;
    if (c->replied) return;
    if (!whole_signed(k, &n) || n < 0) { fail_msg(c, "write the first N bytes: N is not a whole number"); return; }
    write_bytes(c, p, v, n);
}

/* ---- loops */
static void loop_item(ctx *c, const char *item, const char *v) { set_held(c, item, v, "", 0, v != NULL); }
static void op_for_each_in(ctx *c) {
    char item[32]; snprintf(item, sizeof item, "%s", take_str(c));
    const char *list = pop(c); const unit *kid = take_kid(c); size_t n; long guard = 0;
    if (c->replied || !list) return;
    if (buf_find(c, list, &n)) {
        char *snap = malloc(n + 1); memcpy(snap, list, n);
        for (size_t i = 0; i < n && !c->replied; i++) {
            if (++guard > set_max_loop) { fail_msg(c, "a loop ran past NENO_MAX_LOOP passes"); break; }
            unsigned char b = (unsigned char)snap[i];
            if (!bytestr[b][0]) snprintf(bytestr[b], sizeof bytestr[b], "%d", b);
            loop_item(c, item, bytestr[b]);
            run_unit(c, kid);
        }
        free(snap); return;
    }
    const char *p = jskip(list);
    if (*p != '[') return;
    p = jskip(p + 1);
    char *snap = strdup(list); const char *q = jskip(snap); q = jskip(q + 1);   /* walk a private copy: the held text cannot change under the loop */
    (void)p;
    while (*q && *q != ']' && !c->replied) {
        const char *e; const char *val;
        if (++guard > set_max_loop) { fail_msg(c, "a loop ran past NENO_MAX_LOOP passes"); break; }
        if (*q == '"') {
            e = jstring_end(q); if (!e) break;
            val = own(c, junescape(q + 1, (size_t)(e - q - 2)));
        } else if (*q == '{' || *q == '[') {
            e = jend(q); if (!e) break;
            char *o = malloc((size_t)(e - q) + 1); memcpy(o, q, (size_t)(e - q)); o[e - q] = 0;
            val = own(c, o);
            jv_add(c, val);
        } else {
            e = q; while (*e && *e != ',' && *e != ']' && *e != ' ' && *e != '\n' && *e != '\r' && *e != '\t') e++;
            if (e == q) break;
            char *o = malloc((size_t)(e - q) + 1); memcpy(o, q, (size_t)(e - q)); o[e - q] = 0;
            val = own(c, o);
        }
        loop_item(c, item, val);
        run_unit(c, kid);
        q = jskip(e); if (*q == ',') q = jskip(q + 1);
    }
    free(snap);
}
static void op_for_range(ctx *c) {
    char item[32]; snprintf(item, sizeof item, "%s", take_str(c));
    const char *hi = pop(c), *lo = pop(c); const unit *kid = take_kid(c); long long a, b;
    if (c->replied) return;
    if (!whole_signed(lo, &a) || !whole_signed(hi, &b)) { fail_msg(c, "for each ... from A to B: A and B must be whole numbers"); return; }
    if (b >= a && (unsigned long long)(b - a) >= (unsigned long long)set_max_loop) { fail_msg(c, "a loop would run past NENO_MAX_LOOP passes"); return; }
    for (long long i = a; i <= b && !c->replied; i++) { loop_item(c, item, fmt_i64(c, i)); run_unit(c, kid); if (i == b) break; }
}

/* ---- own phrases */
#define MAX_DEF_PARAMS 64     /* a phrase takes and a `do` gives up to 64 values (0.2 data trains lists to 20 and holds out 21 to 30; 0.1.1 stopped silently at 16) */
struct defn { char name[48], said[96]; char params[MAX_DEF_PARAMS][32]; int np; const unit *body; int active; };
static struct defn **defs; static int ndefs, cdefs;      /* phrases and start blocks: both lists grow, there is no count limit */
static const unit **starts; static int nstarts, cstarts;
static void op_d_start(ctx *c) {
    const unit *k = take_kid(c);
    if (nstarts == cstarts) {
        int nc = cstarts ? cstarts * 2 : 16; const unit **g = realloc(starts, sizeof *g * (size_t)nc);
        if (!g) { fprintf(stderr, "neno: out of memory for the start blocks\n"); _exit(72); }
        starts = g; cstarts = nc;
    }
    starts[nstarts++] = k;
}
static void op_d_define(ctx *c) {
    const char *n = take_str(c); const unit *k = take_kid(c);
    if (ndefs == cdefs) {
        int nc = cdefs ? cdefs * 2 : 16; struct defn **g = realloc(defs, sizeof *g * (size_t)nc);
        if (!g) { fprintf(stderr, "neno: out of memory for the phrases\n"); _exit(72); }
        defs = g; cdefs = nc;
    }
    struct defn *d = calloc(1, sizeof *d);
    if (!d) { fprintf(stderr, "neno: out of memory for the phrase %s\n", n); _exit(72); }
    defs[ndefs++] = d;
    snprintf(d->name, sizeof d->name, "%s", n); d->body = k;
}
static void op_d_said(ctx *c) { const char *s = take_str(c); if (ndefs) snprintf(defs[ndefs - 1]->said, sizeof defs[0]->said, "%s", s); }
static void op_d_param(ctx *c) { const char *s = take_str(c); if (ndefs && defs[ndefs - 1]->np < MAX_DEF_PARAMS) snprintf(defs[ndefs - 1]->params[defs[ndefs - 1]->np++], 32, "%s", s); }
static void op_give_back(ctx *c) {
    const char *v = pop(c);
    if (c->replied || !c->indef) return;
    c->ret = v; c->returning = 1; c->replied = 1;
}
static void op_do_begin(ctx *c) { snprintf(c->callname, sizeof c->callname, "%s", take_str(c)); c->ncargs = 0; }
static void op_do_with(ctx *c) { const char *v = pop(c); if (c->ncargs < MAX_DEF_PARAMS) c->cargs[c->ncargs++] = v; }
static char (*shared_names)[32]; static int nshared, cshared;    /* program level names (d_remember, d_buffer): a phrase may change them, they are not put back */
static int is_shared(const char *n) { for (int i = 0; i < nshared; i++) if (!strcmp(shared_names[i], n)) return 1; return 0; }
static void add_shared(const char *n) {
    if (is_shared(n)) return;
    if (nshared == cshared) {
        int nc = cshared ? cshared * 2 : 16; char (*g)[32] = realloc(shared_names, sizeof *g * (size_t)nc);
        if (!g) { fprintf(stderr, "neno: out of memory for the program level names\n"); _exit(72); }
        shared_names = g; cshared = nc;
    }
    snprintf(shared_names[nshared++], 32, "%s", n);
}
static const char *do_call(ctx *c) {
    const char *args[MAX_DEF_PARAMS]; int na = c->ncargs; char name[48]; memcpy(args, c->cargs, sizeof args); snprintf(name, sizeof name, "%s", c->callname);
    if (c->replied) return NULL;
    struct defn *d = NULL;
    for (int i = 0; i < ndefs; i++) if (!strcmp(defs[i]->name, name)) { d = defs[i]; break; }
    if (!d) { fail_msg(c, "do: there is no phrase with that name (define it before it is used)"); return NULL; }
    int rec = c->depth >= 64 || c->depth >= set_max_depth;
    for (int k = 0; k < c->depth && !rec; k++) if (c->dact[k] == d) rec = 1;      /* 0.2 loop: per call chain, so two tasks can run one phrase at once */
    if (rec) { fail_msg(c, "do: a phrase cannot run itself (recursion is not in 0.1)"); return NULL; }
    /* A phrase has its own names: every name it sets (a loop name, a working name) is put back as the caller had it when the phrase ends, and names first made inside
     * it end with it. Only the program level names (d_remember, d_buffer: shared_names) keep what the phrase set; a buffer passed in is still changed in place. */
    int nheld0 = c->nheld;
    __typeof__(c->held) snap = nheld0 ? malloc(sizeof *snap * (size_t)nheld0) : NULL;
    if (nheld0 && !snap) { fail_msg(c, "do: out of memory"); return NULL; }
    if (nheld0) memcpy(snap, c->held, sizeof *snap * (size_t)nheld0);
    for (int i = 0; i < d->np; i++) loop_item(c, d->params[i], i < na ? args[i] : NULL);
    int nv0 = c->nv, indef0 = c->indef, returning0 = c->returning; const char *ret0 = c->ret;
    c->ret = NULL; c->returning = 0; c->indef = 1; c->dact[c->depth++] = d;
    run_unit(c, d->body);
    c->depth--; c->indef = indef0;
    const char *r = c->ret;
    if (c->returning) c->replied = 0;
    c->returning = returning0; c->ret = ret0; c->nv = nv0;
    for (int i = 0; i < nheld0 && i < c->nheld; i++) {
        int param = 0;
        for (int j = 0; j < d->np; j++) if (!strcmp(d->params[j], snap[i].name)) param = 1;
        if (param || !is_shared(snap[i].name)) c->held[i] = snap[i];
    }
    free(snap);
    if (c->nheld > nheld0) c->nheld = nheld0;
    return r;
}
static void op_do_end(ctx *c) { (void)do_call(c); }
static void op_do_end_as(ctx *c) { const char *name = take_str(c); const char *r = do_call(c); if (!c->replied) hold_text(c, name, r); }

/* ---- program level values, rows built from names, arguments, stop */
static void op_d_remember(ctx *c) { const char *v = take_str(c), *name = take_str(c); add_shared(name); hold_text(c, name, v); }
static void op_d_buffer(ctx *c) {
    const char *n = take_str(c), *name = take_str(c); long long k;
    if (!whole_signed(n, &k) || k < 0 || k > set_max_buffer) { fprintf(stderr, "neno: make a buffer: the size must be from 0 to NENO_MAX_BUFFER\n"); _exit(72); }
    add_shared(name); hold_text(c, name, new_buffer(c, (size_t)k));
}
static void op_row_begin(ctx *c) { sb *b = calloc(1, sizeof *b); free(c->rowb); c->rowb = b; sb_str(b, "{"); c->rown = 0; }
static void op_row_field(ctx *c) {
    const char *name = take_str(c), *v = pop(c); sb *b = c->rowb;
    if (!b) return;
    if (c->rown++) sb_str(b, ",");
    sb_json(b, name); sb_str(b, ":");
    if (!v) sb_str(b, "null"); else sb_json(b, v);
}
static void op_row_add(ctx *c) {
    const char *tn = take_str(c); sb *b = c->rowb;
    if (!b || c->replied) return;
    sb_str(b, "}"); c->rowb = NULL;
    const char *json = own(c, b->p); free(b);
    struct tbl *t = find_table(tn);
    if (!t || !db) { c->failed = 1; return; }
    char *sb_body = c->body; size_t sb_len = c->bodylen; int sb_n = c->nbf, sb_c = c->cbf; const char **sb_fn = c->bfn, **sb_fv = c->bfv;
    c->body = (char *)json; c->bodylen = strlen(json); c->nbf = 0; c->cbf = 0; c->bfn = NULL; c->bfv = NULL;
    size_t qn = 256 + (size_t)t->nf * 120; char *q = malloc(qn); const char **vals = malloc(sizeof *vals * ((size_t)t->nf + 1));
    if (q && vals) add_row(c, t, q, qn, vals); else c->failed = 1;
    free(q); free(vals);
    c->body = sb_body; c->bodylen = sb_len; free(c->bfn); free(c->bfv); c->nbf = sb_n; c->cbf = sb_c; c->bfn = sb_fn; c->bfv = sb_fv;
}
static void op_v_argument(ctx *c) {
    const char *n = pop(c); long long i;
    if (!whole_signed(n, &i) || i < 1 || i > prog_argc) { push(c, NULL); return; }
    push(c, prog_argv[i - 1]);
}
static void stop_now(ctx *c, const char *msg, long long status) {
    if (c == boot_ctx) {
        fflush(stdout); fprintf(stderr, "neno: %s\n", msg ? msg : ""); fflush(stderr);
        _exit(status >= 1 && status <= 255 ? (int)status : 1);
    }
    fprintf(stderr, "neno: stop with the error: %s\n", msg ? msg : ""); fflush(stderr);
    c->failed = 1;
}
static void op_stop_with(ctx *c) { const char *m = pop(c); if (c->replied) return; stop_now(c, m, 1); }
static void op_stop_with_status(ctx *c) {
    const char *s = pop(c), *m = pop(c); long long n = 1;
    if (c->replied) return;
    if (!whole_signed(s, &n)) n = 1;
    stop_now(c, m, n);
}
/* a request starts with the program level names (global values and buffers) the start step made; the values are not copied */
static void copy_globals(ctx *c) {
    if (!boot_ctx) return;
    for (int i = 0; i < boot_ctx->nheld; i++) if (boot_ctx->held[i].found) set_held(c, boot_ctx->held[i].name, boot_ctx->held[i].json, boot_ctx->held[i].table, boot_ctx->held[i].id, 1);
    for (int i = 0; i < boot_ctx->nbufs; i++) reg_buf(c, boot_ctx->bufs[i].p, boot_ctx->bufs[i].n);
}
static void load_settings_011(void) {
    set_max_buffer = cfg_num("NENO_MAX_BUFFER", set_max_buffer, 1L << 31);
    set_max_loop = cfg_num("NENO_MAX_LOOP", set_max_loop, 1L << 40);
    const char *f = getenv("NENO_FILES"); if (f && *f) set_files = f;
}
/* ---- 0.2 lang: `repeat while` and `, kept in memory` */
/* repeat_while: the first child is the condition (values and tests; it leaves the flag), the second the body. The loop ends when the flag
 * is not set, when the request or program is over (a `give back` or a failure), or past NENO_MAX_LOOP passes (the bound every loop has). */
static void op_repeat_while(ctx *c) {
    const unit *cond = take_kid(c), *body = take_kid(c); long guard = 0, waits0 = c->waits;
    while (!c->replied) {
        run_unit(c, cond); fold_join(c);     /* 0.2 chain: the condition ends without an if_then, so the last join is folded here */
        if (c->replied || !c->flag) break;
        if (++guard > set_max_loop) { fail_msg(c, "a repeat while ran past NENO_MAX_LOOP passes"); break; }
        run_unit(c, body);
        if (c->waits != waits0) { waits0 = c->waits; guard = 0; }      /* 0.2 loop: the pass count starts again after a wait */
    }
    c->flag = 0;
}
/* d_table_memory: the table lives in a SQLite TEMP table (memory only, searched before the file's tables, gone when the program ends) */
static void op_d_table_memory(ctx *c) {
    if (dbopen()) sql("PRAGMA temp_store=MEMORY");
    table_in_memory = 1; op_d_table(c); table_in_memory = 0;
}
static void register_lang02(void) { optable[OP_repeat_while] = op_repeat_while; optable[OP_d_table_memory] = op_d_table_memory; }

static void register_m7(void) {
    optable[OP_remember_as] = op_remember_as; optable[OP_divided_by_as] = op_divided_by_as; optable[OP_remainder_as] = op_remainder_as;
    optable[OP_and_bits_as] = op_and_bits_as; optable[OP_or_bits_as] = op_or_bits_as; optable[OP_xor_bits_as] = op_xor_bits_as;
    optable[OP_shl_as] = op_shl_as; optable[OP_shr_as] = op_shr_as; optable[OP_for_each_in] = op_for_each_in;
    optable[OP_make_buffer] = op_make_buffer; optable[OP_v_byte_at] = op_v_byte_at; optable[OP_put_byte] = op_put_byte;
    optable[OP_copy_bytes] = op_copy_bytes;   /* 0.2 prim */
    optable[OP_v_caller_address] = op_v_caller_address; optable[OP_v_field_named] = op_v_field_named; optable[OP_set_field_named] = op_set_field_named;   /* 0.2 prim */
    optable[OP_v_position] = op_v_position; optable[OP_v_find_one_of] = op_v_find_one_of; optable[OP_v_find_not_one_of] = op_v_find_not_one_of; optable[OP_v_part] = op_v_part;   /* 0.2 prim */
    optable[OP_v_length] = op_v_length; optable[OP_read_file_as] = op_read_file_as; optable[OP_write_file] = op_write_file;
    optable[OP_d_start] = op_d_start; optable[OP_d_define] = op_d_define; optable[OP_d_said] = op_d_said; optable[OP_d_param] = op_d_param;
    optable[OP_give_back] = op_give_back; optable[OP_do_begin] = op_do_begin; optable[OP_do_with] = op_do_with;
    optable[OP_do_end] = op_do_end; optable[OP_do_end_as] = op_do_end_as;
    optable[OP_v_argument] = op_v_argument; optable[OP_stop_with] = op_stop_with; optable[OP_stop_with_status] = op_stop_with_status;
    optable[OP_d_remember] = op_d_remember; optable[OP_d_buffer] = op_d_buffer; optable[OP_row_begin] = op_row_begin;
    optable[OP_row_field] = op_row_field; optable[OP_row_add] = op_row_add; optable[OP_for_range] = op_for_range;
    optable[OP_write_file_part] = op_write_file_part;
}

static void register_m6(void) {
    register_m7();
    register_lang02();
    optable[OP_hash_as] = op_hash_as; optable[OP_c_matches] = op_c_matches; optable[OP_sign_token_as] = op_sign_token_as;
    optable[OP_read_token_as] = op_read_token_as; optable[OP_random_as] = op_random_as; optable[OP_v_bearer] = op_v_bearer;
    optable[OP_d_cors] = op_d_cors; optable[OP_d_files] = op_d_files;
}
