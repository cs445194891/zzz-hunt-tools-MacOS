// metal_probe_res.c v7 - controlled hunting mode (PlayCover).
//
// v7 changes (from v6) - PHASE 1 CONTROLLED HUNTING:
//   - Replaces the hardcoded skip target with a command-driven candidate pool.
//   - hent gains last_seen (seconds, from a volatile g_now_sec updated by the
//     watcher thread once/sec - no clock syscall on the draw hot path).
//   - /tmp/zzz_hunt_cmd commands: rescan / next / prev / sel:N / off.
//     rescan freezes candidates: DRAW_IDX entries with last_seen within 2s,
//     sorted by indexCount ascending. next/prev/sel:N choose g_hunt_target.
//   - /tmp/zzz_hunt_state written by watcher: ENABLED / SELECTED / UPDATED /
//     CAND <index> <indexCount> <recent_hits> - consumed by the Mac tool.
//   - /tmp/zzz_hunt_skip remains the master gate (first byte '1' = skip on).
//   - Protocol shared with MacTool/Sources/ZZZHuntTool/main.swift (Proto).
//
// v6 changes (from v5) - PHASE 0 HUNTING PROOF:
//   - Adds a GATED draw-skip: when /tmp/zzz_hunt_skip exists and its first
//     byte is '1', draw calls with indexCount == 62316 (Robin body, verified
//     present on iOS in v4/v5) are NOT forwarded to the original IMP.
//     Everything else is unchanged. Default = OFF (no file => no skip).
//   - A dedicated watcher thread polls the gate file once per second; the
//     draw hook only reads a volatile int (zero file I/O on hot path).
//   - Purpose: test whether suppressing the ObjC draw method actually makes
//     the mesh disappear. If yes, full hunting mode is feasible; if no, the
//     engine draws via a different path and this route is void.
//   - v5 changes (from v4):
//   - FULL histogram output: no more top12/top24 truncation. report_full()
//     prints every observed size >= 64KB (BUF_LEN) or >= 1000 (DRAW_IDX),
//     with exact count. TARGET whitelist removed entirely.
//   - CONTENT HASH capture (new): K3 hook on setVertexBuffer:offset:atIndex:
//     reads the bound MTLBuffer's contents() + length via objc_msgSend and
//     computes FNV-1a over a bounded window (first 4KB + last 4KB + length).
//     Purpose: give iOS its OWN content fingerprint, since PC hash is
//     byte-incompatible across platforms. Read-only; never writes bytes.
//   - K2 draw hook records indexBuffer identity+hash alongside indexCount,
//     so we can associate "indexCount <-> buffer hash <-> byte length".
//   - Safety preserved: class_copyMethodList + class_getSuperclass only
//     (never class_getInstanceMethod -> no +initialize crash).
//   - NO library replacement. Never touches newLibraryWithData:error:.
//
// Apple SDK facts verified 2026-12-08 (CLT MacOSX.sdk Metal headers):
//   MTLRenderCommandEncoder.h: -setVertexBuffer:offset:atIndex:  (3 args)
//   NO setIndexBuffer: selector exists - index buffer is drawIndexed's arg5.
//   MTLBuffer.h: -contents (void*) and -length (NSUInteger).
//
// Hooks:
//   K0 newBufferWithBytes:length:options:        -> len = arg 3
//   K1 newBufferWithLength:options:              -> len = arg 2
//   K2 drawIndexedPrimitives (5 variants)        -> indexCount = arg3, idxbuf = arg5
//   K3 setVertexBuffer:offset:atIndex:           -> buffer = arg3
// v8 changes (from v7): bind index buffer content hash + byte length into each
//   DRAW_IDX candidate. CAND lines now: "CAND n idx hits hash_first hash_last len"
//   (hash = 16-hex FNV-1a over first/last 4KB of the index buffer at draw time).
// v9 changes (from v8): add vertex count. scan the index buffer range actually
//   consumed by the draw ([indexBufferOffset, +indexCount], parsed per MTLIndexType
//   from a4) once per DRAW_IDX entry, vcount = max index + 1. CAND lines now:
//   "CAND n idx hits hash_first hash_last len vcount".
// Log: /tmp/metal_probe_res_v8.log + <dylib_dir>/metal_probe_res_v8.log

#include <time.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <unistd.h>
#include <stdarg.h>
#include <stdint.h>

typedef void *oid, *osel, *ocls, *ometh, *oimp;

static osel (*p_sel_registerName)(const char *);
static ocls *(*p_objc_copyClassList)(unsigned int *);
static ocls (*p_class_getSuperclass)(ocls);
static const char *(*p_class_getName)(ocls);
static ometh *(*p_class_copyMethodList)(ocls, unsigned int *);
static osel (*p_method_getName)(ometh);
static oimp (*p_method_getImplementation)(ometh);
static int (*p_sel_isEqual)(osel, osel);
static oimp (*p_method_setImplementation)(ometh, oimp);
static void *(*p_objc_msgSend)(void *, osel, ...);

static int load_objc(void) {
    void *h = dlopen("/usr/lib/libobjc.A.dylib", RTLD_NOW | RTLD_GLOBAL);
    if (!h) return 0;
    p_sel_registerName          = (void *)dlsym(h, "sel_registerName");
    p_objc_copyClassList        = (void *)dlsym(h, "objc_copyClassList");
    p_class_getSuperclass       = (void *)dlsym(h, "class_getSuperclass");
    p_class_getName             = (void *)dlsym(h, "class_getName");
    p_class_copyMethodList      = (void *)dlsym(h, "class_copyMethodList");
    p_method_getName            = (void *)dlsym(h, "method_getName");
    p_method_getImplementation  = (void *)dlsym(h, "method_getImplementation");
    p_sel_isEqual               = (void *)dlsym(h, "sel_isEqual");
    p_method_setImplementation  = (void *)dlsym(h, "method_setImplementation");
    p_objc_msgSend              = (void *)dlsym(h, "objc_msgSend");
    return p_sel_registerName && p_objc_copyClassList && p_class_getSuperclass &&
           p_class_getName && p_class_copyMethodList && p_method_getName &&
           p_method_getImplementation && p_sel_isEqual && p_method_setImplementation &&
           p_objc_msgSend;
}

/* ---- logging ---- */
#define LOGCAP (1 << 23)
static char g_buf[LOGCAP];
static volatile long g_pos = 0;
static void memlog(const char *fmt, ...) {
    long p = g_pos;
    if (p < 0 || p > LOGCAP - 8192) return;
    va_list ap; va_start(ap, fmt);
    int n = vsnprintf(g_buf + p, LOGCAP - p, fmt, ap);
    va_end(ap);
    if (n > 0) g_pos = p + n;
}
static char g_logpath1[512] = "/tmp/metal_probe_res_v8.log";
static char g_logpath2[512] = "";
static char g_dylibdir[512] = "";

static void compute_paths(void) {
    Dl_info info;
    if (!dladdr((void *)&compute_paths, &info) || !info.dli_fname) return;
    const char *s = strrchr(info.dli_fname, '/');
    if (!s) return;
    size_t d = (size_t)(s - info.dli_fname);
    if (d + 80 < sizeof(g_logpath2)) {
        memcpy(g_logpath2, info.dli_fname, d);
        memcpy(g_logpath2 + d, "/metal_probe_res_v8.log", 23);
        g_logpath2[d + 22] = 0;
    }
    if (d + 8 < sizeof(g_dylibdir)) {
        memcpy(g_dylibdir, info.dli_fname, d);
        g_dylibdir[d] = 0;
    }
}
static void flush_one(const char *path, const char *b, size_t n) {
    if (!path || !path[0]) return;
    FILE *f = fopen(path, "a");
    if (f) { fwrite(b, 1, n, f); fclose(f); }
}
static void *flush_thread(void *arg) {
    (void)arg;
    for (;;) {
        sleep(1);
        long p = g_pos;
        if (p > 0) {
            flush_one(g_logpath1, g_buf, (size_t)p);
            flush_one(g_logpath2, g_buf, (size_t)p);
            g_pos = 0;
        }
    }
}

/* ---- size histogram: open addressing ---- */
#define HSIZE 16384
typedef struct {
    unsigned long size;
    long count;
    long last_seen;      // g_now_sec at last observation (v7, for rescan window)
    unsigned long ib_hash;      // v8: FNV-1a first-window hash of bound index buffer
    unsigned long ib_hash_last; // v8: FNV-1a last-window hash
    unsigned long ib_len;       // v8: index buffer byte length
    unsigned long vcount;       // v9: vertex count (max index + 1, parsed by indexType)
    unsigned char used;
    unsigned char vc_done;      // v9: vcount scanned once flag
} hent;
static hent g_ht[4][HSIZE];
extern volatile long g_now_sec;   // defined in the skip/control section below
static long g_calls[4] = {0,0,0,0};
static long g_zero[4] = {0,0,0,0};
static long g_nsz[4] = {0,0,0,0};
static long g_overflow[4] = {0,0,0,0};

static unsigned long hash64(unsigned long x) {
    x ^= x >> 33; x *= 0xff51afd7ed558ccdULL;
    x ^= x >> 33; x *= 0xc4ceb9fe1a85ec53ULL;
    x ^= x >> 33; return x;
}
static void record_size(int kind, unsigned long sz) {
    __sync_fetch_and_add(&g_calls[kind], 1);
    if (sz == 0) { __sync_fetch_and_add(&g_zero[kind], 1); return; }
    unsigned long h = hash64(sz) & (HSIZE - 1);
    for (unsigned long probe = 0; probe < HSIZE; probe++) {
        unsigned long idx = (h + probe) & (HSIZE - 1);
        hent *e = &g_ht[kind][idx];
        if (!e->used) {
            e->size = sz; e->count = 1; e->last_seen = g_now_sec; e->used = 1;
            __sync_fetch_and_add(&g_nsz[kind], 1);
            return;
        }
        if (e->size == sz) {
            e->last_seen = g_now_sec;
            __sync_fetch_and_add(&e->count, 1);
            return;
        }
    }
    __sync_fetch_and_add(&g_overflow[kind], 1);
}

/* ---- content hash table (per-buffer, keyed by pointer) ---- */
// We hash a bounded window to bound per-frame cost: first 4KB, last 4KB,
// plus full length. FNV-1a 64-bit. Table maps buffer pointer -> one record.
#define CHSIZE 8192
#define HASH_WIN 4096
typedef struct {
    void *ptr;
    unsigned long len;
    unsigned long h_first;   // FNV-1a over first HASH_WIN bytes
    unsigned long h_last;    // FNV-1a over last HASH_WIN bytes
    long seen;               // number of times observed
    unsigned char used;
    unsigned char kind_mask; // bit k set if seen in kind k
} chent;
static chent g_ch[CHSIZE];
static long g_ch_calls = 0, g_ch_new = 0, g_ch_fail = 0;
static osel sel_contents = NULL, sel_length = NULL;

static unsigned long fnv1a(const unsigned char *p, unsigned long n) {
    unsigned long h = 1469598103934665603UL;
    for (unsigned long i = 0; i < n; i++) {
        h ^= (unsigned long)p[i];
        h *= 1099511628211UL;
    }
    return h;
}

static void record_content(int kind, void *buf) {
    if (!buf) return;
    __sync_fetch_and_add(&g_ch_calls, 1);
    unsigned long h = hash64((unsigned long)(uintptr_t)buf) & (CHSIZE - 1);
    for (unsigned long probe = 0; probe < CHSIZE; probe++) {
        unsigned long idx = (h + probe) & (CHSIZE - 1);
        chent *e = &g_ch[idx];
        if (!e->used) {
            // New buffer: read contents/length once. objc_msgSend on an
            // existing instance never triggers +initialize.
            unsigned long len = (unsigned long)(uintptr_t)p_objc_msgSend((void *)buf, sel_length);
            if (len == 0) { __sync_fetch_and_add(&g_ch_fail, 1); return; }
            void *contents = (void *)p_objc_msgSend((void *)buf, sel_contents);
            if (!contents) { __sync_fetch_and_add(&g_ch_fail, 1); return; }
            const unsigned char *b = (const unsigned char *)contents;
            unsigned long n = len < HASH_WIN ? len : HASH_WIN;
            unsigned long hf = fnv1a(b, n);
            unsigned long hl = 0;
            if (len > HASH_WIN) {
                unsigned long start = len - (len < HASH_WIN ? len : HASH_WIN);
                hl = fnv1a(b + start, len - start);
            }
            e->ptr = buf; e->len = len; e->h_first = hf; e->h_last = hl;
            e->seen = 1; e->kind_mask = (unsigned char)(1u << kind); e->used = 1;
            __sync_fetch_and_add(&g_ch_new, 1);
            return;
        }
        if (e->ptr == buf) {
            __sync_fetch_and_add(&e->seen, 1);
            e->kind_mask |= (unsigned char)(1u << kind);
            return;
        }
    }
}

// v9: parse index buffer contents to estimate vertex count = max index + 1.
// Metal MTLIndexType: 0 = UInt16, 1 = UInt32.  We scan at most the number of
// indices the draw actually consumes (bounded) so this stays cheap; done once
// per hent (vc_done).  Returns 0 if unusable.
static unsigned long scan_vcount(void *ibuf, unsigned long index_type,
                                 unsigned long idx_count, unsigned long ib_offset) {
    if (!ibuf || !sel_contents || !sel_length) return 0;
    unsigned long byte_len = (unsigned long)(uintptr_t)p_objc_msgSend((void *)ibuf, sel_length);
    void *contents = (void *)p_objc_msgSend((void *)ibuf, sel_contents);
    if (!contents || !byte_len) return 0;
    unsigned long mx = 0;
    unsigned long n = idx_count;
    if (n > 4000000) n = 4000000; // sanity bound
    if (index_type == 1) { // UInt32: 4 bytes/index
        unsigned long avail = (byte_len > ib_offset) ? (byte_len - ib_offset) / 4 : 0;
        if (n > avail) n = avail;
        const unsigned int *p = (const unsigned int *)((const unsigned char *)contents + ib_offset);
        for (unsigned long i = 0; i < n; i++) if (p[i] > mx) mx = p[i];
    } else {              // UInt16: 2 bytes/index (default)
        unsigned long avail = (byte_len > ib_offset) ? (byte_len - ib_offset) / 2 : 0;
        if (n > avail) n = avail;
        const unsigned short *p = (const unsigned short *)((const unsigned char *)contents + ib_offset);
        for (unsigned long i = 0; i < n; i++) if (p[i] > mx) mx = p[i];
    }
    return mx ? mx + 1 : 0;
}

// v8: associate the index buffer's content hash with the DRAW_IDX entry for
// this indexCount. Called from the draw hook with (indexCount, indexBuffer).
// Looks up the chent by pointer (no objc_msgSend, table already populated by
// record_content), then writes hash/len into the matching g_ht[2] entry.
// v9: also receives indexType from a4 and indexBufferOffset from a6, fills vcount once.
static void link_ib_to_draw(unsigned long idx_count, void *ibuf,
                            unsigned long index_type, unsigned long ib_offset) {
    if (!ibuf || !idx_count) return;
    unsigned long hh = hash64((unsigned long)(uintptr_t)ibuf) & (CHSIZE - 1);
    for (unsigned long probe = 0; probe < CHSIZE; probe++) {
        chent *c = &g_ch[(hh + probe) & (CHSIZE - 1)];
        if (!c->used) break;
        if (c->ptr != ibuf) continue;
        unsigned long h = hash64(idx_count) & (HSIZE - 1);
        for (unsigned long p = 0; p < HSIZE; p++) {
            hent *e = &g_ht[2][(h + p) & (HSIZE - 1)];
            if (!e->used) break;
            if (e->size == idx_count) {
                e->ib_hash = c->h_first;
                e->ib_hash_last = c->h_last;
                e->ib_len = c->len;
                if (!e->vc_done) {
                    e->vcount = scan_vcount(ibuf, index_type, idx_count, ib_offset);
                    e->vc_done = 1;
                }
                return;
            }
        }
        return;
    }
}

/* ---- Phase 1 control layer ---- */
// Monotonic seconds, refreshed once/sec by the control thread. The draw hook
// reads this volatile (no clock syscall on the hot path) when stamping last_seen.
volatile long g_now_sec = 0;

static volatile int g_skip_enabled = 0;   // master gate from /tmp/zzz_hunt_skip
static long g_skip_candidates = 0;        // draws suppressed (cumulative)
static volatile unsigned long g_hunt_target = 0;  // current selected indexCount

#define HUNT_WINDOW_SEC 2
#define MAXCANDS 256
typedef struct {
    unsigned long idx_count; long hits;
    unsigned long ib_hash; unsigned long ib_hash_last; unsigned long ib_len;
    unsigned long vcount;   // v9: vertex count
} cand;
static cand g_cands[MAXCANDS];
static int g_ncands = 0;
static volatile int g_cand_sel = 0;       // selected slot (0-based) in g_cands

static const char *CMD_PATH   = "/tmp/zzz_hunt_cmd";
static const char *STATE_PATH = "/tmp/zzz_hunt_state";
static const char *GATE_PATH  = "/tmp/zzz_hunt_skip";

// rescan: freeze candidates from DRAW_IDX histogram with last_seen inside window.
static int do_rescan(void) {
    cand tmp[MAXCANDS]; int n = 0;
    long now = g_now_sec;
    for (unsigned long i = 0; i < HSIZE; i++) {
        hent *e = &g_ht[2][i];
        if (!e->used || e->size < 2) continue;
        if (now - e->last_seen > HUNT_WINDOW_SEC) continue;
        if (n < MAXCANDS) {
            tmp[n].idx_count = e->size;
            tmp[n].hits = e->count;
            tmp[n].ib_hash = e->ib_hash;
            tmp[n].ib_hash_last = e->ib_hash_last;
            tmp[n].ib_len = e->ib_len;
            tmp[n].vcount = e->vcount;
            n++;
        }
    }
    // sort by indexCount ascending
    for (int i = 0; i < n; i++)
        for (int j = i + 1; j < n; j++)
            if (tmp[j].idx_count < tmp[i].idx_count) {
                cand t = tmp[i]; tmp[i] = tmp[j]; tmp[j] = t;
            }
    for (int i = 0; i < n; i++) g_cands[i] = tmp[i];
    g_ncands = n;
    g_cand_sel = 0;
    g_hunt_target = (n > 0) ? g_cands[0].idx_count : 0;
    return n;
}

static void select_slot(int slot) {
    if (g_ncands <= 0) return;
    if (slot < 0) slot = 0;
    if (slot >= g_ncands) slot = g_ncands - 1;
    g_cand_sel = slot;
    g_hunt_target = g_cands[slot].idx_count;
}

// One command per second is enough. Read then truncate so it is not replayed.
static void process_command(void) {
    FILE *f = fopen(CMD_PATH, "r");
    if (!f) return;
    char line[128] = {0};
    if (!fgets(line, sizeof(line), f)) { fclose(f); return; }
    fclose(f);
    if (line[0]) line[strcspn(line, "\r\n")] = 0;
    // consume the command regardless of validity
    FILE *w = fopen(CMD_PATH, "w"); if (w) fclose(w);

    if (!strcmp(line, "rescan")) {
        int n = do_rescan();
        memlog("HUNT rescan cands=%d target=%lu\n", n, g_hunt_target);
    } else if (!strcmp(line, "next")) {
        select_slot(g_cand_sel + 1);
        memlog("HUNT next slot=%d target=%lu\n", g_cand_sel, g_hunt_target);
    } else if (!strcmp(line, "prev")) {
        select_slot(g_cand_sel - 1);
        memlog("HUNT prev slot=%d target=%lu\n", g_cand_sel, g_hunt_target);
    } else if (!strncmp(line, "sel:", 4)) {
        int slot = atoi(line + 4) - 1;
        select_slot(slot);
        memlog("HUNT sel slot=%d target=%lu\n", g_cand_sel, g_hunt_target);
    } else if (!strcmp(line, "off")) {
        g_hunt_target = 0;
        memlog("HUNT off target=0\n");
    } else if (line[0]) {
        memlog("HUNT unknown cmd=%s\n", line);
    }
}

static void write_state(void) {
    FILE *f = fopen(STATE_PATH, "w");
    if (!f) return;
    time_t t = time(NULL);
    struct tm tm; localtime_r(&t, &tm);
    char ts[32];
    strftime(ts, sizeof(ts), "%H:%M:%S", &tm);
    fprintf(f, "ENABLED %d\n", g_skip_enabled ? 1 : 0);
    fprintf(f, "SELECTED %lu\n", g_hunt_target);
    fprintf(f, "UPDATED %s\n", ts);
    fprintf(f, "CANDCOUNT %d\n", g_ncands);
    for (int i = 0; i < g_ncands; i++)
        fprintf(f, "CAND %d %lu %ld %016lx %016lx %lu %lu\n", i + 1,
                g_cands[i].idx_count, g_cands[i].hits,
                g_cands[i].ib_hash, g_cands[i].ib_hash_last, g_cands[i].ib_len,
                g_cands[i].vcount);
    fclose(f);
}

static void *control_thread(void *arg) {
    (void)arg;
    struct timespec ts = {1, 0};
    for (;;) {
        nanosleep(&ts, NULL);
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        g_now_sec = now.tv_sec;

        int on = 0;
        FILE *f = fopen(GATE_PATH, "r");
        if (f) { int c = fgetc(f); on = (c == '1'); fclose(f); }
        g_skip_enabled = on;

        process_command();
        write_state();
    }
}

/* ---- hook slots ---- */
#define MAXH 40
static oimp g_orig[4][MAXH];
static ometh g_methods[4][MAXH];
static int g_nh[4] = {0, 0, 0, 0};

typedef void *(*fn_len)(void *s, void *c, const void *b, unsigned long len, unsigned long opt);
typedef void *(*fn_len2)(void *s, void *c, unsigned long len, unsigned long opt);
typedef void *(*fn_draw)(void *s, void *c, unsigned long a2, unsigned long a3,
                         unsigned long a4, void *a5, unsigned long a6,
                         unsigned long a7, unsigned long a8,
                         unsigned long a9, unsigned long a10);
typedef void (*fn_vtx)(void *s, void *c, void *buf, unsigned long off, unsigned long idx);

#define DEFH_K0(N) \
static void *h0_##N(void *s, void *c, const void *b, unsigned long len, unsigned long opt) { \
    record_size(0, len); \
    if (g_orig[0][N]) return ((fn_len)g_orig[0][N])(s, c, b, len, opt); \
    return NULL; \
}
#define DEFH_K1(N) \
static void *h1_##N(void *s, void *c, unsigned long len, unsigned long opt) { \
    record_size(1, len); \
    if (g_orig[1][N]) return ((fn_len2)g_orig[1][N])(s, c, len, opt); \
    return NULL; \
}
#define DEFH_K2(N) \
static void *h2_##N(void *s, void *c, unsigned long a2, unsigned long a3, \
                    unsigned long a4, void *a5, unsigned long a6, \
                    unsigned long a7, unsigned long a8, \
                    unsigned long a9, unsigned long a10) { \
    record_size(2, a3); \
    record_content(2, a5); \
    link_ib_to_draw(a3, a5, a4, a6); \
    unsigned long tgt = g_hunt_target; \
    if (g_skip_enabled && tgt && a3 == tgt) { \
        __sync_fetch_and_add(&g_skip_candidates, 1); \
        return NULL; \
    } \
    if (g_orig[2][N]) return ((fn_draw)g_orig[2][N])(s,c,a2,a3,a4,a5,a6,a7,a8,a9,a10); \
    return NULL; \
}
#define DEFH_K3(N) \
static void h3_##N(void *s, void *c, void *buf, unsigned long off, unsigned long idx) { \
    record_content(3, buf); \
    if (g_orig[3][N]) ((fn_vtx)g_orig[3][N])(s,c,buf,off,idx); \
}
DEFH_K0(0) DEFH_K0(1) DEFH_K0(2) DEFH_K0(3) DEFH_K0(4) DEFH_K0(5) DEFH_K0(6) DEFH_K0(7)
DEFH_K0(8) DEFH_K0(9) DEFH_K0(10) DEFH_K0(11) DEFH_K0(12) DEFH_K0(13) DEFH_K0(14) DEFH_K0(15)
DEFH_K0(16) DEFH_K0(17) DEFH_K0(18) DEFH_K0(19) DEFH_K0(20) DEFH_K0(21) DEFH_K0(22) DEFH_K0(23)
DEFH_K0(24) DEFH_K0(25) DEFH_K0(26) DEFH_K0(27) DEFH_K0(28) DEFH_K0(29) DEFH_K0(30) DEFH_K0(31)
DEFH_K0(32) DEFH_K0(33) DEFH_K0(34) DEFH_K0(35) DEFH_K0(36) DEFH_K0(37) DEFH_K0(38) DEFH_K0(39)
DEFH_K1(0) DEFH_K1(1) DEFH_K1(2) DEFH_K1(3) DEFH_K1(4) DEFH_K1(5) DEFH_K1(6) DEFH_K1(7)
DEFH_K1(8) DEFH_K1(9) DEFH_K1(10) DEFH_K1(11) DEFH_K1(12) DEFH_K1(13) DEFH_K1(14) DEFH_K1(15)
DEFH_K1(16) DEFH_K1(17) DEFH_K1(18) DEFH_K1(19) DEFH_K1(20) DEFH_K1(21) DEFH_K1(22) DEFH_K1(23)
DEFH_K1(24) DEFH_K1(25) DEFH_K1(26) DEFH_K1(27) DEFH_K1(28) DEFH_K1(29) DEFH_K1(30) DEFH_K1(31)
DEFH_K1(32) DEFH_K1(33) DEFH_K1(34) DEFH_K1(35) DEFH_K1(36) DEFH_K1(37) DEFH_K1(38) DEFH_K1(39)
DEFH_K2(0) DEFH_K2(1) DEFH_K2(2) DEFH_K2(3) DEFH_K2(4) DEFH_K2(5) DEFH_K2(6) DEFH_K2(7)
DEFH_K2(8) DEFH_K2(9) DEFH_K2(10) DEFH_K2(11) DEFH_K2(12) DEFH_K2(13) DEFH_K2(14) DEFH_K2(15)
DEFH_K2(16) DEFH_K2(17) DEFH_K2(18) DEFH_K2(19) DEFH_K2(20) DEFH_K2(21) DEFH_K2(22) DEFH_K2(23)
DEFH_K2(24) DEFH_K2(25) DEFH_K2(26) DEFH_K2(27) DEFH_K2(28) DEFH_K2(29) DEFH_K2(30) DEFH_K2(31)
DEFH_K2(32) DEFH_K2(33) DEFH_K2(34) DEFH_K2(35) DEFH_K2(36) DEFH_K2(37) DEFH_K2(38) DEFH_K2(39)
DEFH_K3(0) DEFH_K3(1) DEFH_K3(2) DEFH_K3(3) DEFH_K3(4) DEFH_K3(5) DEFH_K3(6) DEFH_K3(7)
DEFH_K3(8) DEFH_K3(9) DEFH_K3(10) DEFH_K3(11) DEFH_K3(12) DEFH_K3(13) DEFH_K3(14) DEFH_K3(15)
DEFH_K3(16) DEFH_K3(17) DEFH_K3(18) DEFH_K3(19) DEFH_K3(20) DEFH_K3(21) DEFH_K3(22) DEFH_K3(23)
DEFH_K3(24) DEFH_K3(25) DEFH_K3(26) DEFH_K3(27) DEFH_K3(28) DEFH_K3(29) DEFH_K3(30) DEFH_K3(31)
DEFH_K3(32) DEFH_K3(33) DEFH_K3(34) DEFH_K3(35) DEFH_K3(36) DEFH_K3(37) DEFH_K3(38) DEFH_K3(39)

#define L0(N) (oimp)h0_##N,
#define L1(N) (oimp)h1_##N,
#define L2(N) (oimp)h2_##N,
#define L3(N) (oimp)h3_##N,
#define ROW(F) F(0)F(1)F(2)F(3)F(4)F(5)F(6)F(7)F(8)F(9)F(10)F(11)F(12)F(13)F(14)F(15) \
               F(16)F(17)F(18)F(19)F(20)F(21)F(22)F(23)F(24)F(25)F(26)F(27)F(28)F(29)F(30)F(31) \
               F(32)F(33)F(34)F(35)F(36)F(37)F(38)F(39)
static oimp TBL[4][MAXH] = {
    { ROW(L0) }, { ROW(L1) }, { ROW(L2) }, { ROW(L3) }
};

static int is_ours(oimp imp) {
    for (int k = 0; k < 4; k++)
        for (int j = 0; j < MAXH; j++)
            if (TBL[k][j] == imp) return 1;
    return 0;
}
static int is_wrapper_class(const char *n) {
    if (!n) return 1;
    const char *bad[] = {"Tools", "Debug", "Telemetry", "Counters", "LegacySV", "GPUDebug"};
    for (unsigned i = 0; i < sizeof(bad)/sizeof(bad[0]); i++)
        if (strstr(n, bad[i])) return 1;
    return 0;
}

// Inheritance-chain walk with class_copyMethodList + class_getSuperclass.
// Neither triggers +initialize (class_getInstanceMethod does -> crash).
static ometh find_in_chain(ocls cls, osel sel, const char **owner_out) {
    ocls c = cls;
    int guard = 0;
    while (c && guard++ < 32) {
        unsigned int nm = 0;
        ometh *ms = p_class_copyMethodList(c, &nm);
        ometh found = NULL;
        if (ms) {
            for (unsigned int j = 0; j < nm; j++) {
                if (p_sel_isEqual(p_method_getName(ms[j]), sel)) { found = ms[j]; break; }
            }
            free(ms);
        }
        if (found) { if (owner_out) *owner_out = p_class_getName(c); return found; }
        c = p_class_getSuperclass(c);
    }
    return NULL;
}

static int install_one(int kind, osel sel, const char *tag) {
    unsigned int nc = 0;
    ocls *cls = p_objc_copyClassList(&nc);
    if (!cls) return 0;
    int added = 0, real_added = 0;
    for (unsigned int i = 0; i < nc; i++) {
        const char *owner = NULL;
        ometh m = find_in_chain(cls[i], sel, &owner);
        if (!m) continue;
        oimp o = p_method_getImplementation(m);
        if (!o || is_ours(o)) continue;
        int dup = 0;
        for (int k = 0; k < g_nh[kind]; k++) if (g_methods[kind][k] == m) { dup = 1; break; }
        if (dup || g_nh[kind] >= MAXH) continue;
        int slot = g_nh[kind]++;
        g_orig[kind][slot] = o;
        g_methods[kind][slot] = m;
        p_method_setImplementation(m, TBL[kind][slot]);
        int real = !is_wrapper_class(owner);
        if (real) real_added++;
        memlog("HOOK %s kind=%d slot=%d owner=%s queried=%s real=%d imp=%p\n",
               tag, kind, slot, owner ? owner : "?", p_class_getName(cls[i]), real, (void *)o);
        added++;
    }
    free(cls);
    memlog("INSTALL %s kind=%d added=%d real=%d total=%d\n", tag, kind, added, real_added, g_nh[kind]);
    return added;
}

/* ---- reporting: full, no truncation ---- */
static void report_full(int kind, const char *label, unsigned long threshold) {
    memlog("HIST %s calls=%ld zero=%ld uniq=%ld overflow=%ld threshold=%lu\n",
           label, g_calls[kind], g_zero[kind], g_nsz[kind], g_overflow[kind], threshold);
    // Full dump of every size >= threshold. Sorted insertion by size (descending),
    // capped at 4096 entries to bound log size; overflow counted separately.
    #define CAP 4096
    unsigned long sizes[CAP]; long counts[CAP]; int n = 0;
    for (unsigned long i = 0; i < HSIZE; i++) {
        hent *e = &g_ht[kind][i];
        if (!e->used || e->size < threshold) continue;
        if (n < CAP) {
            int pos = n++;
            while (pos > 0 && e->size > sizes[pos-1]) {
                sizes[pos] = sizes[pos-1]; counts[pos] = counts[pos-1]; pos--;
            }
            sizes[pos] = e->size; counts[pos] = e->count;
        }
    }
    for (int i = 0; i < n; i++)
        memlog("  %s size=%lu count=%ld\n", label, sizes[i], counts[i]);
    memlog("HISTEND %s printed=%d\n", label, n);
    #undef CAP
}

static void report_content(void) {
    memlog("CHASH calls=%ld new=%ld fail=%ld\n", g_ch_calls, g_ch_new, g_ch_fail);
    for (unsigned long i = 0; i < CHSIZE; i++) {
        chent *e = &g_ch[i];
        if (!e->used) continue;
        memlog("  CBUF ptr=%p len=%lu hf=%016lx hl=%016lx seen=%ld mask=%u\n",
               e->ptr, e->len, e->h_first, e->h_last, e->seen, (unsigned)e->kind_mask);
    }
    memlog("CHASHEND\n");
}

static void install_all_selectors(void) {
    osel s0 = p_sel_registerName("newBufferWithBytes:length:options:");
    osel s1 = p_sel_registerName("newBufferWithLength:options:");
    osel s2 = p_sel_registerName("drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:");
    osel s3 = p_sel_registerName("drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:");
    osel s4 = p_sel_registerName("drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:");
    osel s5 = p_sel_registerName("drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:baseVertex:instanceCount:");
    osel s6 = p_sel_registerName("setVertexBuffer:offset:atIndex:");
    sel_contents = p_sel_registerName("contents");
    sel_length   = p_sel_registerName("length");
    if (s0) install_one(0, s0, "BUF_BYTES");
    if (s1) install_one(1, s1, "BUF_LEN");
    if (s2) install_one(2, s2, "DRAW5");
    if (s3) install_one(2, s3, "DRAW6");
    if (s4) install_one(2, s4, "DRAW9a");
    if (s5) install_one(2, s5, "DRAW9b");
    if (s6) install_one(3, s6, "VTXBUF");
}

static void *work(void *arg) {
    (void)arg;
    memlog("=== metal_probe_res v8 (hash-linked hunt) pid=%d primary=%s secondary=%s dir=%s ===\n",
           getpid(), g_logpath1, g_logpath2, g_dylibdir);
    memlog("HUNT cmd=%s state=%s gate=%s window=%ds (default OFF)\n",
           CMD_PATH, STATE_PATH, GATE_PATH, HUNT_WINDOW_SEC);
    dlopen("/System/Library/Frameworks/Metal.framework/Metal", RTLD_NOW | RTLD_GLOBAL);
    if (!load_objc()) { memlog("LOAD OBJC FAILED\n"); return NULL; }

    memlog("objc loaded; class_copyMethodList=%p objc_msgSend=%p (no class_getInstanceMethod)\n",
           (void *)p_class_copyMethodList, (void *)p_objc_msgSend);

    for (int attempt = 0; attempt < 20; attempt++) {
        memlog("=== install attempt=%d ===\n", attempt);
        install_all_selectors();
        memlog("attempt=%d done total=%d/%d/%d/%d\n", attempt,
               g_nh[0], g_nh[1], g_nh[2], g_nh[3]);
        sleep(1);
    }
    memlog("install done k0=%d k1=%d k2=%d k3=%d\n", g_nh[0], g_nh[1], g_nh[2], g_nh[3]);
    int ticks = 0;
    for (;;) {
        sleep(10);
        ticks++;
        if (ticks % 6 == 0) install_all_selectors();
        report_full(1, "BUF_LEN", 65536UL);      // all sizes >= 64KB
        report_full(2, "DRAW_IDX", 1000UL);      // all index counts >= 1000
        report_content();
        memlog("HUNT enabled=%d target=%lu cands=%d suppressed=%ld\n",
               g_skip_enabled, g_hunt_target, g_ncands, g_skip_candidates);
        memlog("---\n");
    }
}

__attribute__((constructor)) static void onload(void) {
    compute_paths();
    pthread_t f, t, w;
    pthread_create(&f, NULL, flush_thread, NULL); pthread_detach(f);
    pthread_create(&w, NULL, control_thread, NULL); pthread_detach(w);
    pthread_create(&t, NULL, work, NULL); pthread_detach(t);
}
