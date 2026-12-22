/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * isotown: the oblique (2.5D) town experiment, a program of its own
 * (src/isotown.c includes this with the town's data).
 *
 * Millford seen from above and to the south-east at 45 degrees, its houses
 * standing up off the ground (assets/iso.txt has the geometry and the art,
 * tools/mkiso.py draws it). Walk about it with W A S D, the cursor keys or
 * a joystick in port 2; held, they walk on, as in the game (held()).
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
 * eight (src/iso/isomux.s, which makes the plan too), always in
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
 * part of the town. The party's blocks are masked for the squares they
 * step from until half way, then for those they step onto (service()).
 *
 * The map is rows 0-21; rows 22-24 are the text window, as the engine's
 * (src/ow/stlow.s): the party's lines, or what is said over them until
 * the next step (say(), party_lines()). It has a character set of its own
 * at $C800 (TEXTCH: the engine's 96 letters, then the names, drawn in
 * Puyallup by mkiso.py), which isomux.s's split shows it in, so the map
 * has all 256 characters and the names need no letters put back.
 *
 * Moving is a square at a time, scrolled smoothly over eight frames, as
 * the engine's (src/ow/smooth.s): a step east is 16 pixels, two a frame,
 * one north 8 up and 8 right, a pixel a frame each way. The camera is in
 * pixels (cam_x, cam_y), the hero held at the window's middle (camera());
 * the fine scroll does the pixels and a flip to the other screen, drawn
 * whole, each character crossed. walk() writes a step as a script for
 * isomux.s's interrupt to play a frame at a time (the scroll, the camera's
 * move, the party's walks, the flips) with the plan for its first frame,
 * and queues the flips' screens; the main loop (service()) draws them,
 * each as soon as the one before is shown, half a screen at a time, and
 * changes the party's masks half way. A held key's next step is made
 * while this one plays, once its screens are drawn, so that it follows
 * with no frame between. A building's roof comes off or goes on with the
 * steps before it all shown, the screen redrawn whole at the step's start.
 *
 * Memory: one load from $0801 (cfg/c64-iso.cfg), the buffers in BSS below
 * $C000; the VIC in bank 3, two screens at $C000 and $C400 (drawn into the
 * hidden one, then flipped), the text window's letters at $C800, the
 * map's character set at $F000 and the sprites' blocks at $E000, in the
 * RAM under the KERNAL (256 characters,
 * unpacked with the ROMs banked out, as a copy reads what it wrote; not at
 * $D000, under the I/O, where VICE's VIC shows the character ROM).
 */

#include <c64.h>
#include <cbm.h>
#include <string.h>
#include <peekpoke.h>

#if ISO_S != 1
#error "isotown scrolls a step a character: scale 1 only"
#endif

#define SCR_A    ((unsigned char *)0xC000)
#define SCR_B    ((unsigned char *)0xC400)
#define CHARS    ((unsigned char *)0xF000)  /* RAM under the KERNAL */
#define SPRITES  ((unsigned char *)0xE000)  /* sixteen blocks */
#define SPRBLOCK 128                    /* ($E000 & $3FFF) / 64 */
#define NV       16                     /* people: sprites, multiplexed */
#define D018_A   0x0C                   /* screen +$0000, chars +$3000 */
#define D018_B   0x1C                   /* screen +$0400 */
#define TEXTCH   ((unsigned char *)0xC800)  /* the text window's letters */
#define MAPROWS  22                     /* the map's rows; then the window */
#define TEXT_A   (SCR_A + MAPROWS * 40)
#define TEXT_B   (SCR_B + MAPROWS * 40)
#define TEXT_C   ((unsigned char *)0xD800 + MAPROWS * 40)
#define EVLAST   0xD5                   /* isomux.s's: no event after it */
#define YMAX     0xCD                   /* and nobody below it */
#define STEPF    8                      /* frames a step */
#define PROBE ((unsigned char *)0xCF00)
#define JIFFY (*(unsigned char *)0xA2)

#define K_UP    0x91
#define K_DOWN  0x11
#define K_LEFT  0x9D
#define K_RIGHT 0x1D

extern unsigned char *bl_src, *bl_dst, *bl_cb, bl_stride, bl_rows;
extern unsigned char mx_cbuf[];
extern const unsigned char *lz_src;
extern unsigned char *lz_dst, *lz_end;
void iso_build(void);
void iso_mask(void);
extern const unsigned char *mk_src, *mk_mask;
extern unsigned char *mk_dst;
void iso_unpack(void);
void iso_unpack_ram(void);
void mx_start(void);
extern volatile unsigned char mx_pending, mx_ready, sc_f;
extern unsigned char mx_cur, mx_bg, mx_shown;
extern unsigned char p_x[32], p_xh[32], p_y[32], p_bit[32], p_num[32];
extern unsigned char p_ptr[32], p_col[32], p_mov[32], p_line[32];
extern unsigned char p_n[32], p_ena[32];
extern unsigned char sc_n[2], sc_d011[18], sc_d016[18], sc_dx[18];
extern unsigned char sc_dxh[18], sc_flip[18];
extern signed char sc_dy[18], mv_x[54], mv_y[54];
/* The script written, beside the one the interrupt plays: its frames at
   sb (0 or 9) of each table, the party's walks at mb (0 or 27), its
   length at sc_n[sn]; the plan at mx_cur ^ 16 has it. */
static unsigned char sb, mb, sn;

unsigned char iso_ccol[256];            /* the characters' own colours */

static unsigned char map[ISO_MAPBUF], sq[ISO_SQBUF];
static unsigned char mr[ISO_SQBUF], mo[ISO_SQBUF];
static unsigned char patch[ISO_PATCHBUF], saved[ISO_PATCHBUF];
static unsigned char open_b;            /* the building open, 0 none */
/* The people: 0 the hero, 1 and 2 the party following him (1 the nearer
   to him), then the town's; their squares, sprites (iso_spr[64 * n]) and
   colours. */
static unsigned char wx[NV], wy[NV], shape[NV];
unsigned char wcol[NV], npeople;        /* (isomux.s's mx_plan() reads */
void mx_plan(void);                     /* these, mp_x, mp_y and seen) */
static unsigned char marked;            /* the marker is up (it blinks) */
static unsigned char blank;             /* and blinked off */
unsigned char mx_drops;                 /* left out of the last plan */
static unsigned char blink;             /* the jiffy it last blinked */
static unsigned char front;             /* the screen shown, 0 A, 1 B */
int cam_x, cam_y;                /* the camera, in pixels */
static unsigned char ox[ISO_PARTY], oy[ISO_PARTY];   /* where they were */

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

/* Where square (x, y) is, in the map's pixels: the left of its ground
   (sx) and the character row of its ground (sy). */
static int sx, sy;
static void at_square(unsigned char x, unsigned char y)
{
    unsigned char d = iso_h - 1 - y;

    sx = 8 * (2 * x + d);
    sy = 8 * (iso_y0 - d);
}

/* The camera (the map's pixel at the window's top left) for the hero at
   (hx, hy) in the map's pixels: him in the middle, the window kept on the
   map (isomux.s's mx_script() the same, CAM_X and CAM_Y). At rest the
   camera is 3 into a character across and 4 down: a step north or south
   (a pixel a frame each way) crosses a character both ways on the same
   frame, the fifth or fourth, so it flips once; east (two a frame) on the
   third and seventh, west on the second and sixth. */
#define CAM_X 149
#define CAM_Y 92
static unsigned int cx, cy;
extern unsigned int cx_max, cy_max;     /* (isomux.s's, set by main()) */
static void camera(unsigned int hx, unsigned int hy)
{
    cx = 0;
    if (hx >= CAM_X) {
        cx = hx - CAM_X;
        if (cx > cx_max) {
            cx = cx_max;
        }
    }
    cy = 0;
    if (hy >= CAM_Y) {
        cy = hy - CAM_Y;
        if (cy > cy_max) {
            cy = cy_max;
        }
    }
}

/* The window at the camera (cx, cy)'s character to be drawn into screen
   scr (0 A, 1 B), and its colours into mx_cbuf, for the next flip: by
   iso_build(), half at a time (bl_left rows left). */
static unsigned char bl_left;
static void build(int x, int y, unsigned char scr)
{
    bl_src = map + (y >> 3) * iso_mapw + (x >> 3);
    bl_stride = iso_mapw;
    bl_dst = scr ? SCR_B : SCR_A;
    bl_cb = mx_cbuf;
    bl_left = MAPROWS;
}

/* Person i's block, as it stands on (x, y): its shape masked as the
   square says (mr[], or mo[] in the building open; the hero's marker where
   the square's hid bit says), or nothing in a roofed building. 0 then. */
static unsigned char dress(unsigned char i, unsigned char x, unsigned char y)
{
    unsigned int at = y * iso_w + x;
    unsigned char f = sq[at];
    unsigned char b = ISO_BLD(f);
    const unsigned char *src = iso_spr + 64 * shape[i];
    const unsigned char *mask;
    unsigned char *blk = SPRITES + 64 * i;
    unsigned char hid;

    if (b == 0) {
        mask = iso_masks + 16 * mr[at];
        hid = f & ISO_HID_ROOFED;
    } else if (b == open_b) {
        mask = iso_masks + 16 * mo[at];
        hid = f & ISO_HID_OPEN;
    } else {
        memset(blk, 0, 48);             /* under its roof */
        return 0;
    }
    if (i == 0) {
        marked = 0;
        if (hid) {
            src = iso_spr + 64 * ISO_MARKER;    /* unmasked */
            mask = iso_masks;
            marked = 1;
            blank = 0;
        }
    }
    mk_src = src;
    mk_mask = mask;
    mk_dst = blk;
    iso_mask();
    return 1;
}

/* Person i, standing on (x, y): its sprite's place with the camera at 0
   (mkiso.py's sprite_xy()), the town's people's once. */
int mp_x[NV], mp_y[NV];
unsigned char byy[NV];                  /* the town's people by y, x; the party */
static void place(unsigned char i, unsigned char x, unsigned char y)
{
    at_square(x, y);
    mp_x[i] = sx + 35;
    mp_y[i] = sy + 44;
}

/* The flips to draw, in order (a ring of eight): each one's camera and
   the screen it goes to (0 A, 1 B). front is the screen in front once all
   of them are shown. */
static unsigned char fq_n, fq_i;
static int fq_x[8], fq_y[8];
static unsigned char fq_s[8];

/* A flip at the script's frame f, to the camera (cx, cy)'s window, drawn
   into the screen behind the last one queued. */
static void add_flip(unsigned char f)
{
    unsigned char k = fq_n & 7;

    front ^= 1;
    fq_x[k] = cx;
    fq_y[k] = cy;
    fq_s[k] = front;
    ++fq_n;
    sc_flip[sb + f] = front ? D018_B : D018_A;
}

/* The party's masks for where they now stand, due when the plan at
   due_cur is on show and its script at frame STEPF / 2 (or its last);
   party_ok while their blocks are for where they stand (wx, wy). */
static unsigned char due, due_cur, party_ok;

/* What the main loop does while a step plays: the next flip's screen
   drawn as soon as the one before it is shown (mx_ready clear), and the
   party's masks changed when due. */
static void service(void)
{
    unsigned char k;

    if (bl_left) {
        bl_rows = MAPROWS / 2;
        iso_build();
        bl_left -= MAPROWS / 2;
        if (!bl_left) {
            mx_ready = 1;
        }
    } else if (fq_i != fq_n && !mx_ready) {
        k = fq_i & 7;
        build(fq_x[k], fq_y[k], fq_s[k]);
        ++fq_i;
    }
    if (!due || mx_pending) {
        return;
    }
    if (mx_cur != due_cur) {
        return;
    }
    k = sc_f;
    if (k < STEPF / 2) {
        if (k < sc_n[sn]) {
            return;
        }
    }
    for (k = 0; k < ISO_PARTY; ++k) {
        dress(k, wx[k], wy[k]);
    }
    due = 0;
    party_ok = 1;
}

/* Nothing left to draw, show or play */
static unsigned char idle(void)
{
    if (fq_i != fq_n) {
        return 0;
    }
    if (bl_left) {
        return 0;
    }
    if (mx_ready) {
        return 0;
    }
    if (mx_pending) {
        return 0;
    }
    if (due) {
        return 0;
    }
    return sc_f >= sc_n[sn];
}

static void finish(void)
{
    while (!idle()) {
        service();
    }
}

/* The party's walk (ox, oy to wx, wy) as a script of STEPF frames from
   the camera at (cam_x, cam_y), or none (steps 0), and its plan, for the
   interrupt to take up when the one playing is done: the screen redrawn
   whole at frame 0 if redraw (a roof on or off: the last step finished
   first). Its flips are queued for service() to draw. mp_x, mp_y have the
   party where they were (ox, oy); then where they go. */
static unsigned char shown_b = 0xFF;   /* the building open when the
                                           town's people were dressed */
unsigned char seen[NV];                 /* and which of them show */

void mx_script(void);
extern unsigned char ms_n, ms_sb, ms_mb, ms_flip[9];
extern unsigned int ms_hx, ms_hy;
extern signed char ms_pvx[ISO_PARTY], ms_pvy[ISO_PARTY];

static void walk(unsigned char steps, unsigned char redraw)
{
    int gx[ISO_PARTY], gy[ISO_PARTY];
    unsigned char f, i;

    sn = (mx_cur ^ 16) ? 1 : 0;
    sb = sn ? 9 : 0;
    mb = sn ? 27 : 0;
    memset(sc_flip + sb, 0, 9);
    if (shown_b != open_b) {            /* the town's people in a building */
        for (i = ISO_PARTY; i < npeople; ++i) {     /* whose roof has */
            f = ISO_BLD(sq[wy[i] * iso_w + wx[i]]); /* come off or gone */
            if (shown_b != 0xFF) {                  /* on (all, at first) */
                if (!f) {
                    continue;
                }
                if (f != open_b) {
                    if (f != shown_b) {
                        continue;
                    }
                }
            }
            seen[i] = dress(i, wx[i], wy[i]);
        }
        shown_b = open_b;
    }
    for (i = 0; i < ISO_PARTY; ++i) {
        if (!party_ok) {
            dress(i, ox[i], oy[i]);
        }
        at_square(wx[i], wy[i]);        /* a frame's walk: -2 to 2 */
        gx[i] = sx + 35;
        gy[i] = sy + 44;
        ms_pvx[i] = (signed char)((gx[i] - mp_x[i]) >> 3);
        ms_pvy[i] = (signed char)((gy[i] - mp_y[i]) >> 3);
        seen[i] = 1;
    }
    party_ok = 0;
    ms_hx = mp_x[0] - 35;               /* the hero, in the map's pixels */
    ms_hy = mp_y[0] - 44;
    ms_n = steps;
    ms_sb = sb;
    ms_mb = mb;
    mx_script();
    cx = cam_x;
    cy = cam_y;
    if (redraw) {
        add_flip(0);
    }
    for (f = 1; f <= steps; ++f) {      /* the camera's at each flip */
        if (ms_flip[f]) {
            cx = cam_x + (sc_dx[sb + f] | (sc_dxh[sb + f] << 8));
            cy = cam_y + sc_dy[sb + f];
            add_flip(f);
        }
    }
    cx = cam_x + (sc_dx[sb + steps] | (sc_dxh[sb + steps] << 8));
    cy = cam_y + sc_dy[sb + steps];
    sc_n[sn] = steps;
    mx_plan();
    for (i = 0; i < ISO_PARTY; ++i) {
        mp_x[i] = gx[i];
        mp_y[i] = gy[i];
    }
    due_cur = mx_cur ^ 16;
    due = 1;
    mx_pending = 1;
    cam_x = cx;
    cam_y = cy;
    blink = JIFFY;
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

/* A way held down, as the engine's held() (src/ow/engine.c): the stick
   in port 2, or a key still down in the keyboard's matrix (W 9, S 13,
   A 10, D 18, the cursor keys 7 and 2 with or without shift), as the key
   it would type; 0 for none. */
static unsigned char held(void)
{
    unsigned char k = PEEK(0xCB), shift = PEEK(0x28D) & 1;
    unsigned char j = ~PEEK(0xDC00) & 0x0F;

    if ((j & 1) || k == 9) return 'w';
    if ((j & 2) || k == 13) return 's';
    if ((j & 4) || k == 10) return 'a';
    if ((j & 8) || k == 18) return 'd';
    if (k == 7) return shift ? 'w' : 's';
    if (k == 2) return shift ? 'a' : 'd';
    return 0;
}

int main(void)
{
    unsigned char k, nx, ny, i, b, redraw;

    VIC.spr_ena = 0;
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0 = iso_pal[0];
    VIC.bgcolor1 = iso_pal[1];
    VIC.bgcolor2 = iso_pal[2];
    memset(SCR_A, 0, 0x800);
    memset(SPRITES, 0, 0x400);          /* (rows 16-20 are never written) */
    VIC.spr_mcolor = 0xFF;
    VIC.spr_bg_prio = 0;
    VIC.spr_mcolor0 = COLOR_BLACK;
    VIC.spr_mcolor1 = COLOR_LIGHTRED;
    VIC.ctrl2 |= 0x10;                  /* multicolour characters */
    VIC.addr = D018_B;                  /* (a blank screen) */
    CIA2.pra &= 0xFC;                   /* bank 3: $C000-$FFFF */
    front = 1;
    mx_shown = D018_B;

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
    for (i = 0; i < npeople; ++i) {
        place(i, wx[i], wy[i]);
    }
    for (i = ISO_PARTY; i < npeople; ++i) {     /* (once: they stand still) */
        k = i;
        for (b = i - ISO_PARTY; b; --b) {
            nx = byy[b - 1];
            if (mp_y[nx] < mp_y[k]) {
                break;
            }
            if (mp_y[nx] == mp_y[k]) {
                if (mp_x[nx] <= mp_x[k]) {
                    break;
                }
            }
            byy[b] = nx;
        }
        byy[b] = k;
    }
    for (i = 0; i < ISO_PARTY; ++i) {
        byy[npeople - ISO_PARTY + i] = i;
    }
    cx_max = (iso_mapw - 40) * 8;
    cy_max = (iso_maph - MAPROWS) * 8;
    load_town();
    unpack(iso_text, TEXTCH, ISO_TEXTLEN);
    mx_bg = iso_pal[0];
    say("Millford. WASD or the cursor keys to walk.", COLOR_YELLOW);
    mx_start();
    for (i = 0; i < ISO_PARTY; ++i) {
        ox[i] = wx[i];
        oy[i] = wy[i];
    }
    at_square(wx[0], wy[0]);
    camera(sx, sy);
    cam_x = cx;
    cam_y = cy;
    walk(0, 1);
    finish();
    PROBE[2] = 1;
    PROBE[1] = 0x34;
    PROBE[0] = 0x51;

    for (;;) {
        service();
        if (due) {
            continue;                   /* no next step yet, */
        }
        if (mx_pending) {
            continue;
        }
        if (bl_left) {
            continue;                   /* nor before this one's screens */
        }
        if (fq_i != fq_n) {
            continue;
        }
        k = held();
        if (k) {
            POKE(0xC6, 0);              /* a tap is a step, not two */
        } else {
            k = cbm_k_getin();
        }
        if (!k) {
            if (!marked) {
                continue;
            }
            if (!idle()) {
                continue;
            }
            if ((unsigned char)(JIFFY - blink) >= 15) {
                blink = JIFFY;          /* four times a second */
                if (blank) {
                    dress(0, wx[0], wy[0]);
                } else {
                    memset(SPRITES, 0, 48);
                    blank = 1;
                    party_ok = 0;
                }
            }
            continue;
        }
        nx = wx[0];
        ny = wy[0];
        if (k == K_UP || k == 'w') {
            --ny;
        } else if (k == K_DOWN || k == 's') {
            ++ny;
        } else if (k == K_LEFT || k == 'a') {
            --nx;
        } else if (k == K_RIGHT || k == 'd') {
            ++nx;
        } else {
            continue;
        }
        if (sq[ny * iso_w + nx] & ISO_WALK) {
            b = ISO_BLD(sq[ny * iso_w + nx]);
            redraw = 0;
            if (b && b != open_b) {     /* the roof off as he steps in, */
                finish();               /* the steps before all shown */
                open_building(b);
                party_ok = 0;
                redraw = 1;
            }
            for (i = 0; i < ISO_PARTY; ++i) {
                ox[i] = wx[i];
                oy[i] = wy[i];
            }
            step(nx, ny);
            walk(STEPF, redraw);
            if (b != open_b) {          /* and on as he is out */
                finish();
                open_building(b);
                party_ok = 0;
                for (i = 0; i < ISO_PARTY; ++i) {
                    ox[i] = wx[i];
                    oy[i] = wy[i];
                }
                walk(0, 1);
            }
            if (msg_up) {
                party_lines();
            }
            ++PROBE[3];
        }
    }
    return 0;
}
