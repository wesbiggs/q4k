/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * isotown: the oblique (2.5D) town experiment, a program of its own
 * (src/isotown.c includes this with the town's data).
 *
 * Millford seen from above and to the south-east at 45 degrees, its houses
 * standing up off the ground (assets/iso.txt has the geometry and the art,
 * tools/mkiso.py draws it). Walk about it with W A S D, or the cursor keys
 * up and down.
 *
 * What it shows, as a feasibility test, is that such a view is still the
 * open world's kind of screen: a multicolour character map which a window
 * is copied out of. The town is drawn once, offline, from the south, every
 * house roofed, and packed, with its squares (sq[]: walkable, inside, and
 * whose building) and their masks. Unpacked into map[] at the start.
 *
 * Roofs come off as in the game's towns (src/ow/town.c): only the building
 * you step into. For each building mkiso.py draws the town again with that
 * one open (its roof off, its walls cut down to a level, so its floor
 * shows), and keeps the rectangle of characters that changed, a patch.
 * Stepping in unpacks its patch into patch[], keeps what it covers in
 * saved[] and copies it over map[]; stepping out copies saved[] back. The
 * probe's scratch byte 1 is how many jiffies the last of those took.
 *
 * The people are the party's three (the hero, and two who follow him:
 * step()), the town's own and the experiment's crowd (mkiso.py), up to
 * sixteen, each a sprite with its own block, multiplexed onto the VIC's
 * eight (src/iso/isomux.s; mx_plan() here makes its plan), always in
 * front of the town. What is nearer the viewer hides them through a mask:
 * each square has the number of one, roofed (mr[]) and with its building
 * open (mo[]), of iso_masks[]'s, which says which of a sprite's pixels
 * something nearer covers there (mkiso.py's mask_of()). The sprite is
 * copied with those pixels cleared, and the town's own pixels show
 * through: a head over a hedge, a body through a tree, a shoulder out
 * from behind a wall, and what is behind someone stays behind him. People
 * in a building that is roofed are not shown, as in the game. Where too
 * little of the hero would show (ISO_HID_*), a marker is shown instead, a
 * white arrow pointing down at him, blinking so that it is not taken for
 * part of the town. Each screen has its own sixteen sprite blocks ($E000
 * and $E400), so the masked sprites flip with the screen: isomux.s's
 * interrupt does the flip, with the plan made for it.
 *
 * The map is rows 0-21; rows 22-24 are the text window, as the engine's
 * (src/ow/stlow.s): the party's lines, or what is said over them until
 * the next step (say(), party_lines()). It has a character set of its own
 * at $C800 (TEXTCH: the engine's 96 letters, then the names, drawn in
 * Puyallup by mkiso.py), which isomux.s's split shows it in, so the map
 * has all 256 characters and the names need no letters put back.
 *
 * Moving is a square at a time, the camera following in characters:
 * a step north is S characters up and S right, one east 2S right. Smooth
 * scrolling is the engine's (src/ow/smooth.s) and is not attempted here.
 *
 * Memory: one load from $0801 (cfg/c64-iso.cfg), the buffers in BSS below
 * $C000; the VIC in bank 3, two screens at $C000 and $C400 (drawn into the
 * hidden one, then flipped), the text window's letters at $C800, the
 * map's character set at $F000 and the sprites
 * at $E000 and $E400, in the RAM under the KERNAL (256 characters,
 * unpacked with the ROMs banked out, as a copy reads what it wrote; not at
 * $D000, under the I/O, where VICE's VIC shows the character ROM).
 */

#include <c64.h>
#include <cbm.h>
#include <string.h>

#define SCR_A    ((unsigned char *)0xC000)
#define SCR_B    ((unsigned char *)0xC400)
#define CHARS    ((unsigned char *)0xF000)  /* RAM under the KERNAL */
#define SPRITES  ((unsigned char *)0xE000)  /* sixteen blocks a screen */
#define SPRBLOCK 128                    /* ($E000 & $3FFF) / 64 */
#define NV       16                     /* people: sprites, multiplexed */
#define D018_A   0x0C                   /* screen +$0000, chars +$3000 */
#define D018_B   0x1C                   /* screen +$0400 */
#define TEXTCH   ((unsigned char *)0xC800)  /* the text window's letters */
#define MAPROWS  22                     /* the map's rows; then the window */
#define TEXT_A   (SCR_A + MAPROWS * 40)
#define TEXT_B   (SCR_B + MAPROWS * 40)
#define TEXT_C   ((unsigned char *)0xD800 + MAPROWS * 40)
#define EVLAST   0xDC                   /* isomux.s's: no event after it */
#define PROBE ((unsigned char *)0xCF00)
#define JIFFY (*(unsigned char *)0xA2)

#define K_UP    0x91
#define K_DOWN  0x11

extern unsigned char *bl_src, *bl_dst, bl_stride;
extern const unsigned char *lz_src;
extern unsigned char *lz_dst, *lz_end;
void iso_blit(void);
void iso_colour(void);
void iso_unpack(void);
void iso_unpack_ram(void);
void mx_start(void);
extern unsigned char mx_pending, mx_cur, mx_bg;
extern unsigned char p_x[32], p_y[32], p_bit[32], p_msb[32], p_num[32];
extern unsigned char p_ptr[32], p_col[32], p_line[32];
extern unsigned char p_n[32], p_ena[32], p_d018[32];

unsigned char iso_ccol[256];            /* the characters' own colours */

static unsigned char map[ISO_MAPBUF], sq[ISO_SQBUF];
static unsigned char mr[ISO_SQBUF], mo[ISO_SQBUF];
static unsigned char patch[ISO_PATCHBUF], saved[ISO_PATCHBUF];
static unsigned char open_b;            /* the building open, 0 none */
static const unsigned char wide[16] = {     /* a mask's 4 pixels as 8 bits */
    0x00, 0x03, 0x0C, 0x0F, 0x30, 0x33, 0x3C, 0x3F,
    0xC0, 0xC3, 0xCC, 0xCF, 0xF0, 0xF3, 0xFC, 0xFF
};
/* The people: 0 the hero, 1 and 2 the party following him (1 the nearer
   to him), then the town's; their squares, sprites (iso_spr[64 * n]) and
   colours. */
static unsigned char wx[NV], wy[NV], shape[NV], wcol[NV];
static unsigned char npeople;
/* Each person's sprite as isomux.s wants it: y 0 for none shown */
static unsigned int vs_x[NV];
static unsigned char vs_y[NV], vs_ptr[NV];
static unsigned char order[NV];         /* by y, for the plan */
static unsigned char marked;            /* the marker is up (it blinks) */
static unsigned char hero_y;            /* the hero's sprite's y */
static unsigned char shown;             /* the screen shown: its $D018 */
unsigned char mx_drops;                 /* left out of the last plan */
static unsigned char blink;             /* the jiffy it last blinked */
static unsigned char front;             /* 0: screen A is shown */
static int cam_c, cam_r;                /* the window's top left */

static void unpack(const unsigned char *src, unsigned char *dst,
                   unsigned int n)
{
    lz_src = src;
    lz_dst = dst;
    lz_end = dst + n;
    iso_unpack();
}

/* The town: its character set and their colours, its map, its squares
   and their masks. */
static void load_town(void)
{
    lz_src = iso_chars;
    lz_dst = CHARS;
    lz_end = CHARS + 0x800;
    iso_unpack_ram();
    unpack(iso_ccols, iso_ccol, 256);
    unpack(iso_map, map, ISO_MAPBUF);
    unpack(iso_sq, sq, ISO_SQBUF);
    unpack(iso_mr, mr, ISO_SQBUF);
    unpack(iso_mo, mo, ISO_SQBUF);
}

/* Building b's patch over the map (swap 1: saved[] keeps what it covers),
   or what it covered back (0). */
static void patch_rows(unsigned char b, unsigned char swap)
{
    unsigned char w = iso_pw[b - 1], h = iso_ph[b - 1], r;
    unsigned char *m = map + iso_pr[b - 1] * iso_mapw + iso_pc[b - 1];
    unsigned char *p = patch, *k = saved;

    for (r = 0; r < h; ++r) {
        if (swap) {
            memcpy(k, m, w);
            memcpy(m, p, w);
        } else {
            memcpy(m, k, w);
        }
        m += iso_mapw;
        p += w;
        k += w;
    }
}

/* Building b open, the one open before roofed again (b 0: none open). */
static void open_building(unsigned char b)
{
    unsigned char t = JIFFY;

    if (b == open_b) {
        return;
    }
    if (open_b) {
        patch_rows(open_b, 0);
    }
    if (b) {
        unpack(iso_patch[b - 1], patch, iso_pw[b - 1] * iso_ph[b - 1]);
        patch_rows(b, 1);
    }
    open_b = b;
    PROBE[5] = JIFFY - t;
}

/* Person i: where its sprite is in the window (mkiso.py's sprite_xy()),
   and its shape, masked as its square says (mr[], or mo[] in the building
   open; the hero's marker where the square's hid bit says), into its block
   for the back screen (blk, block number ptr). Nobody shows in a roofed
   building. */
static void place(unsigned char i, unsigned char *blk, unsigned char ptr)
{
    unsigned char x = wx[i], y = wy[i];
    unsigned char d = iso_h - 1 - y;
    int c0 = ISO_S * (2 * x + d);
    int px = (c0 - cam_c) * 8 + 4 * ISO_S + 24;
    int py = (iso_y0 - ISO_S * d - cam_r) * 8 - 6 - 4 * ISO_S
             - 16 * (ISO_S - 1) + 50;
    unsigned int at = y * iso_w + x;
    unsigned char f = sq[at];
    unsigned char b = ISO_BLD(f);
    const unsigned char *src = iso_spr + 64 * shape[i];
    const unsigned char *mask;
    unsigned char hid, r, k;

    vs_y[i] = 0;
    if (px < 0 || px > 343 || py < 30 - 21 * ISO_S || py > EVLAST) {
        return;
    }
    if (b == 0) {
        mask = iso_masks + 16 * mr[at];
        hid = f & ISO_HID_ROOFED;
    } else if (b == open_b) {
        mask = iso_masks + 16 * mo[at];
        hid = f & ISO_HID_OPEN;
    } else {
        return;                         /* under its roof */
    }
    if (i == 0) {
        hero_y = (unsigned char)py;
        if (hid) {
            src = iso_spr + 64 * ISO_MARKER;    /* unmasked */
            mask = iso_masks;
            marked = 1;
        }
    }
    blk += 64 * i;
    for (r = 0; r < 16; ++r) {
        k = mask[r];
        blk[0] = *src++ & ~wide[k >> 4];
        blk[1] = *src++ & ~wide[k & 15];
        blk[2] = 0;
        ++src;
        blk += 3;
    }
    vs_x[i] = px;
    vs_y[i] = (unsigned char)py;
    vs_ptr[i] = ptr + i;
}

/* The plan for isomux.s, into the one not on show, for the screen d018:
   the people shown sorted by y (west first where level: the east one is
   nearer, so it is drawn in front, with the lower sprite), each given real
   sprite 7, 6 ... 0 and round again, the ninth on taking the eighth before
   it's 22 lines after that one's y, if it stands 3 lines below that. */
static void mx_plan(unsigned char d018)
{
    unsigned char n = 0, i, j, a, b, k, r, y, line, e, base;
    static unsigned char last_y[8];

    while (mx_pending) {
    }
    for (i = 0; i < npeople; ++i) {
        if (vs_y[i]) {
            order[n++] = i;
        }
    }
    for (i = 1; i < n; ++i) {
        a = order[i];
        j = i;
        while (j) {
            b = order[j - 1];
            if (vs_y[b] < vs_y[a]) {
                break;
            }
            if (vs_y[b] == vs_y[a] && vs_x[b] <= vs_x[a]) {
                break;
            }
            order[j] = b;
            --j;
        }
        order[j] = a;
    }
    base = mx_cur ^ 16;
    k = 0;
    mx_drops = 0;
    for (i = 0; i < n; ++i) {
        a = order[i];
        y = vs_y[a];
        r = 7 - (k & 7);
        line = 0;
        if (k >= 8) {
            line = last_y[r] + 22;
            if (line > EVLAST || y < line + 3) {
                ++mx_drops;             /* no room for it this frame */
                continue;
            }
        }
        e = base + k;
        p_x[e] = (unsigned char)vs_x[a];
        p_y[e] = y;
        p_num[e] = r;
        p_bit[e] = 1 << r;
        p_msb[e] = vs_x[a] > 255 ? p_bit[e] : 0;
        p_ptr[e] = vs_ptr[a];
        p_col[e] = wcol[a];
        p_line[e] = line;
        last_y[r] = y;
        ++k;
    }
    p_n[base] = k;
    p_ena[base] = k >= 8 ? 0xFF : (unsigned char)(0xFF00 >> k);
    p_d018[base] = d018;
    mx_pending = 1;
}

static void show(void)
{
    unsigned char hx = wx[0], hy = wy[0];
    unsigned char d = iso_h - 1 - hy;
    unsigned char mapw = iso_mapw;
    unsigned char maph = iso_maph;
    unsigned char *back;
    unsigned char *blk;
    unsigned char i;

    /* the hero's middle, 1.5S characters into his square, mid-screen */
    cam_c = ISO_S * (2 * hx + d) + (3 * ISO_S) / 2 - 20;
    if (cam_c < 0) {
        cam_c = 0;
    }
    if (cam_c > mapw - 40) {
        cam_c = mapw - 40;
    }
    cam_r = (int)(iso_y0 - ISO_S * d) - 12;
    if (cam_r < 0) {
        cam_r = 0;
    }
    if (cam_r > maph - MAPROWS) {
        cam_r = maph - MAPROWS;
    }
    open_building(ISO_BLD(sq[hy * iso_w + hx]));
    back = front ? SCR_A : SCR_B;
    bl_src = map + cam_r * mapw + cam_c;
    bl_stride = mapw;
    bl_dst = back;
    iso_blit();

    marked = 0;
    blk = SPRITES + (front ? 0 : 0x400);
    for (i = 0; i < npeople; ++i) {
        place(i, blk, SPRBLOCK + (front ? 0 : NV));
    }

    shown = front ? D018_A : D018_B;    /* flipped to at the frame's top */
    mx_plan(shown);
    front ^= 1;
    while (mx_pending) {
    }
    blink = JIFFY;
    iso_colour();
}

/* The text window, rows 22-24 of both screens (isomux.s's split shows them
   in a character set of their own, TEXTCH): what is said, or the party's
   lines, laid out as the engine's (src/ow/stlow.s's st_draw). tpos is
   where out() writes, 0-39 row 22 and 40-79 row 23, in tink. */
static unsigned char tpos, tink, msg_up;
/* The party's numbers, the experiment's own (the game's are its block's) */
static const unsigned char hp[ISO_PARTY] = { 24, 18, 12 };
static const unsigned char mp[ISO_PARTY] = { 0, 0, 9 };
static const unsigned char food = 20, potions = 1, arrows = 12;
static const unsigned int gold = 9;

static void put(unsigned char c)        /* a screen code */
{
    TEXT_A[tpos] = c;
    TEXT_B[tpos] = c;
    TEXT_C[tpos] = tink;
    ++tpos;
}

static void out(unsigned char c)        /* PETSCII, as cc65 has it */
{
    if (c >= 0xC0) {
        c &= 0x7F;                      /* A-Z */
    } else if (c >= 0x40) {
        c &= 0x1F;                      /* a-z */
    }
    put(c);
}

static unsigned char dbuf[5];

static unsigned char digits(unsigned int v)
{
    unsigned char n = 0;

    do {
        dbuf[n++] = 0x30 + v % 10;
        v /= 10;
    } while (v);
    return n;
}

static void num(unsigned int v)         /* from tpos */
{
    unsigned char n = digits(v);

    while (n) {
        put(dbuf[--n]);
    }
}

static void numr(unsigned int v)        /* ending just before tpos */
{
    unsigned char n = digits(v);

    tpos -= n;
    num(v);
}

static void at(unsigned char pos, unsigned char ink)
{
    tpos = pos;
    tink = ink;
}

static void text_clear(void)
{
    memset(TEXT_A, 0x20, 120);
    memset(TEXT_B, 0x20, 120);
    memset(TEXT_C, 0, 120);
}

/* Something said: up to two lines, broken at a space. */
static void say(const char *s, unsigned char ink)
{
    unsigned char n, cut, i;

    text_clear();
    at(1, ink);
    n = strlen(s);
    cut = n;
    if (n > 38) {
        for (cut = 38; cut && s[cut] != ' '; --cut) {
        }
    }
    for (i = 0; i < cut; ++i) {
        out(s[i]);
    }
    if (cut < n) {
        at(41, ink);
        for (i = cut + 1; i < n; ++i) {
            out(s[i]);
        }
    }
    msg_up = 1;
}

/* The party's lines: each member's health (green over half, as all are
   here) and a wizard's magic (cyan) on row 22, the name under it, drawn in
   its characters (the even one on row 23, the odd under it); and the
   draughts, arrows, food and gold in the last columns. */
static void party_lines(void)
{
    unsigned char m, c, col, ch;

    text_clear();
    for (m = 0; m < ISO_PARTY; ++m) {
        col = 9 * m;
        at(col + 1, COLOR_GREEN);
        num(hp[m]);
        out('/');
        num(hp[m]);
        if (mp[m]) {
            at(col + 7, COLOR_CYAN);
            num(mp[m]);
        }
        ch = ISO_NAME_CH + 2 * ISO_NAME_SLOT * m;
        for (c = 0; c < ISO_NAME_SLOT; ++c) {
            at(41 + col + c, COLOR_WHITE);
            put(ch);
            TEXT_A[tpos + 39] = ch + 1;
            TEXT_B[tpos + 39] = ch + 1;
            TEXT_C[tpos + 39] = COLOR_WHITE;
            ch += 2;
        }
    }
    at(30, COLOR_PURPLE);
    put(0x5E);                          /* a draught */
    at(34, COLOR_WHITE);
    numr(potions);
    at(35, COLOR_RED);
    put(0x5F);                          /* an arrow */
    at(39, COLOR_WHITE);
    numr(arrows);
    at(70, COLOR_GREEN);
    put(0x5C);                          /* an apple */
    at(73, COLOR_WHITE);
    numr(food);
    at(74, COLOR_YELLOW);
    put(0x5D);                          /* a coin */
    at(79, COLOR_WHITE);
    numr(gold);
    msg_up = 0;
}

/* The hero steps from his square to (x, y), and the party follows: onto
   one of theirs, that one takes his place (they swap) and the other
   stays; otherwise each takes the square of the one ahead of it, so they
   come along in his footsteps, each beside the one ahead. */
static void step(unsigned char x, unsigned char y)
{
    unsigned char t;

    if (x == wx[1] && y == wy[1]) {
        wx[1] = wx[0];
        wy[1] = wy[0];
    } else if (x == wx[2] && y == wy[2]) {
        wx[2] = wx[0];                  /* and it is the nearer now */
        wy[2] = wy[0];
        t = wx[1]; wx[1] = wx[2]; wx[2] = t;
        t = wy[1]; wy[1] = wy[2]; wy[2] = t;
        t = shape[1]; shape[1] = shape[2]; shape[2] = t;
        t = wcol[1]; wcol[1] = wcol[2]; wcol[2] = t;
    } else {
        wx[2] = wx[1];
        wy[2] = wy[1];
        wx[1] = wx[0];
        wy[1] = wy[0];
    }
    wx[0] = x;
    wy[0] = y;
}

int main(void)
{
    unsigned char k, nx, ny, i;

    VIC.spr_ena = 0;
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0 = iso_pal[0];
    VIC.bgcolor1 = iso_pal[1];
    VIC.bgcolor2 = iso_pal[2];
    memset(SCR_A, 0, 0x800);
    memset(SPRITES, 0, 0x800);          /* (rows 16-20 are never written) */
    VIC.spr_mcolor = 0xFF;
    VIC.spr_bg_prio = 0;
#if ISO_S == 2
    VIC.spr_exp_x = VIC.spr_exp_y = 0xFF;
#endif
    VIC.spr_mcolor0 = COLOR_BLACK;
    VIC.spr_mcolor1 = COLOR_LIGHTRED;
    VIC.ctrl2 |= 0x10;                  /* multicolour characters */
    VIC.addr = D018_B;                  /* (a blank screen) */
    CIA2.pra &= 0xFC;                   /* bank 3: $C000-$FFFF */
    front = 1;

    for (i = 0; i < ISO_PARTY; ++i) {   /* the party all on his square */
        wx[i] = iso_start_x;
        wy[i] = iso_start_y;
        shape[i] = i;
        wcol[i] = iso_party_col[i];
    }
    for (i = 0; i < iso_npc_n; ++i) {
        wx[ISO_PARTY + i] = iso_npc_x[i];
        wy[ISO_PARTY + i] = iso_npc_y[i];
        shape[ISO_PARTY + i] = ISO_VILLAGER;
        wcol[ISO_PARTY + i] = iso_npc_col[i];
    }
    npeople = ISO_PARTY + iso_npc_n;
    load_town();
    unpack(iso_text, TEXTCH, ISO_TEXTLEN);
    mx_bg = iso_pal[0];
    say("Millford. WASD or the cursor keys to walk.", COLOR_YELLOW);
    mx_start();
    show();
    PROBE[2] = 1;
    PROBE[1] = 0x34;
    PROBE[0] = 0x51;

    for (;;) {
        k = cbm_k_getin();
        if (!k) {
            if (marked && (unsigned char)(JIFFY - blink) >= 15) {
                blink = JIFFY;          /* four times a second */
                vs_y[0] = vs_y[0] ? 0 : hero_y;
                mx_plan(shown);
            }
            continue;
        }
        nx = wx[0];
        ny = wy[0];
        if (k == K_UP || k == 'w') {
            --ny;
        } else if (k == K_DOWN || k == 's') {
            ++ny;
        } else if (k == 'a') {
            --nx;
        } else if (k == 'd') {
            ++nx;
        } else {
            continue;
        }
        if (sq[ny * iso_w + nx] & ISO_WALK) {
            step(nx, ny);
            if (msg_up) {
                party_lines();
            }
            ++PROBE[3];
            show();
        }
    }
    return 0;
}
