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

static void register_m6(void) {
    optable[OP_hash_as] = op_hash_as; optable[OP_c_matches] = op_c_matches; optable[OP_sign_token_as] = op_sign_token_as;
    optable[OP_read_token_as] = op_read_token_as; optable[OP_random_as] = op_random_as; optable[OP_v_bearer] = op_v_bearer;
    optable[OP_d_cors] = op_d_cors; optable[OP_d_files] = op_d_files;
}
