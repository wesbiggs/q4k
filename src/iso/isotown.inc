/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * isotown and isotown2: the oblique (2.5D) town experiment, a program of
 * its own (two: src/isotown.c includes this with the town at scale 1,
 * src/isotown2.c at scale 2, every square twice the size each way).
 *
 * Millford seen from above and to the south-east at 45 degrees, its houses
 * standing up off the ground (assets/iso.txt has the geometry and the art,
 * tools/mkiso.py draws it). Walk about it with W A S D, or the cursor keys
 * up and down; the cursor keys left and right turn the town a quarter, to
 * see it from another side; R takes the roofs off (they come off by
 * themselves in a building).
 *
 * What it shows, as a feasibility test, is that such a view is still the
 * open world's kind of screen: a multicolour character map which a window
 * is copied out of. The town is drawn once, offline, roofed and open, from
 * each of its four sides (eight maps, the sides' sizes in iso_mapw[] and
 * the rest), and packed; the side shown is unpacked into roofed[] and
 * opened[], its squares into sq[], when the town turns. The hero and the
 * five people are hardware sprites, each in front of the town or behind its
 * pens b and c as the square it stands on says (sq[], worked out by the
 * tool).
 *
 * The cutaway: where something nearer would hide the hero, a patch of the
 * screen round him (CUT_W by CUT_H characters, from 2.5S to his left and
 * 2S above his feet) is copied from the open map, every column cut down to
 * a level, over the roofed one, and he goes in front. It is a hole in the
 * town, square-edged, as Fallout's round its player is round; the open map
 * lines up with the roofed one character for character, so it costs a
 * patch's copy a step and no characters.
 *
 * Moving is a square at a time, the camera following in characters:
 * a step north is S characters up and S right, one east 2S right. Smooth
 * scrolling is the engine's (src/ow/smooth.s) and is not attempted here.
 *
 * Turning: side k is the map turned k quarters clockwise (mkiso.py's
 * rotate()), so the projection never changes, only which map is shown.
 * The hero's square is kept in the shown side's terms and turned with it:
 * a quarter clockwise takes (x, y) to (h-1-y, x), h the side's height, and
 * back is (x, y) to (y, h-1-x), h the height of the side turned back to. Up
 * is always away from the viewer, whichever side that is. The probe's
 * scratch byte 0 is how many jiffies the last turn's unpacking took.
 *
 * Memory: one load from $0801 (cfg/c64-iso.cfg), the buffers in BSS below
 * $C000; the VIC in bank 3, two screens at $C000 and $C400 (drawn into the
 * hidden one, then flipped), the character set at $C800 (up to 192
 * characters: mkiso.py checks), sprites at $CE00.
 */

#include <c64.h>
#include <cbm.h>
#include <string.h>

#define SCR_A    ((unsigned char *)0xC000)
#define SCR_B    ((unsigned char *)0xC400)
#define CHARS    ((unsigned char *)0xC800)
#define SPRITES  ((unsigned char *)0xCE00)
#define SPRBLOCK 56                     /* ($CE00 & $3FFF) / 64 */
#define D018_A   0x02                   /* screen +$0000, chars +$0800 */
#define D018_B   0x12                   /* screen +$0400 */
#define SPR_X(i)   (*(unsigned char *)(0xD000 + 2 * (i)))
#define SPR_Y(i)   (*(unsigned char *)(0xD001 + 2 * (i)))
#define SPR_COL(i) (*(unsigned char *)(0xD027 + (i)))
#define PROBE ((unsigned char *)0xCF00)
#define JIFFY (*(unsigned char *)0xA2)

#define K_UP    0x91
#define K_DOWN  0x11
#define K_LEFT  0x9D
#define K_RIGHT 0x1D

#define CUT_W (7 * ISO_S)              /* the cutaway's patch */
#define CUT_H (4 * ISO_S + 1)

extern unsigned char *bl_src, *bl_dst, bl_stride, bl_rows, bl_cols;
extern const unsigned char *lz_src;
extern unsigned char *lz_dst, *lz_end;
void iso_blit(void);
void iso_colour(void);
void iso_unpack(void);

static unsigned char roofed[ISO_MAPBUF], opened[ISO_MAPBUF], sq[ISO_SQBUF];
static unsigned char side;              /* which side the town is seen from */
static unsigned char hx, hy;            /* the hero's square, on that side */
static unsigned char xray;              /* R: no roofs anywhere */
static unsigned char front;             /* 0: screen A is shown */
static int cam_c, cam_r;                /* the window's top left */
static unsigned char sx[8], sy[8];      /* the sprites, as the VIC wants */
static unsigned char hi, ena, prio;

static void unpack(const unsigned char *src, unsigned char *dst,
                   unsigned int n)
{
    lz_src = src;
    lz_dst = dst;
    lz_end = dst + n;
    iso_unpack();
}

/* The side shown: its maps and squares out of their packing. */
static void load_side(void)
{
    unsigned int n = iso_mapw[side] * iso_maph[side];
    unsigned char t = JIFFY;

    unpack(iso_roofed[side], roofed, n);
    unpack(iso_open[side], opened, n);
    unpack(iso_sq[side], sq, iso_w[side] * iso_h[side]);
    PROBE[4] = JIFFY - t;
}

/* A sprite on square (x, y): where it is in the window (mkiso.py's
   sprite_xy()), and whether it goes behind the town there. */
static void place(unsigned char n, unsigned char x, unsigned char y,
                  unsigned char hide)
{
    unsigned char d = iso_h[side] - 1 - y;
    int c0 = ISO_S * (2 * x + d);
    int px = (c0 - cam_c) * 8 + 12 * ISO_S - 8 + 24;
    int py = (iso_y0[side] - ISO_S * d - cam_r) * 8 - 6 - 4 * ISO_S + 50;
    unsigned char bit = 1 << n;

    if (px < 0 || px > 343 || py < 30 || py > 250) {
        return;
    }
    sx[n] = (unsigned char)px;
    sy[n] = (unsigned char)py;
    if (px > 255) {
        hi |= bit;
    }
    ena |= bit;
    if (sq[y * iso_w[side] + x] & hide) {
        prio |= bit;
    }
}

/* The cutaway (above): the patch of the open map round the hero at
   (hc, hr), his square's left and its ground's row on the screen, into the
   back screen. */
static void cutaway(unsigned char *back, int hc, int hr)
{
    int left = hc - (5 * ISO_S) / 2;
    int top = hr - 2 * ISO_S;
    int w = CUT_W, h = CUT_H;

    if (left < 0) {
        w += left;
        left = 0;
    }
    if (left + w > 40) {
        w = 40 - left;
    }
    if (top < 0) {
        h += top;
        top = 0;
    }
    if (top + h > 25) {
        h = 25 - top;
    }
    if (w <= 0 || h <= 0) {
        return;
    }
    bl_src = opened + (cam_r + top) * iso_mapw[side] + cam_c + left;
    bl_dst = back + top * 40 + left;
    bl_rows = h;
    bl_cols = w;
    iso_blit();
}

static void show(void)
{
    unsigned char d = iso_h[side] - 1 - hy;
    unsigned char inside = sq[hy * iso_w[side] + hx] & ISO_INSIDE;
    unsigned char mapw = iso_mapw[side];
    unsigned char maph = iso_maph[side];
    unsigned char n = iso_npc_n;
    unsigned char hide;
    unsigned char *back;
    const unsigned char *map;
    unsigned char i;

    /* the hero's middle, 1.5S characters into his square, mid-screen */
    cam_c = ISO_S * (2 * hx + d) + (3 * ISO_S) / 2 - 20;
    if (cam_c < 0) {
        cam_c = 0;
    }
    if (cam_c > mapw - 40) {
        cam_c = mapw - 40;
    }
    cam_r = (int)(iso_y0[side] - ISO_S * d) - 14;
    if (cam_r < 0) {
        cam_r = 0;
    }
    if (cam_r > maph - 25) {
        cam_r = maph - 25;
    }
    if (inside || xray) {
        map = opened;
        hide = ISO_HIDE_OPEN;
    } else {
        map = roofed;
        hide = ISO_HIDE_ROOFED;
    }
    back = front ? SCR_A : SCR_B;
    bl_src = (unsigned char *)map + cam_r * mapw + cam_c;
    bl_stride = mapw;
    bl_dst = back;
    bl_rows = 25;
    bl_cols = 40;
    iso_blit();

    hi = ena = prio = 0;
    place(0, hx, hy, hide);
    for (i = 0; i < n; ++i) {
        place(i + 1, iso_npc_x[side * n + i], iso_npc_y[side * n + i], hide);
    }
    if (prio & 1) {                     /* hidden: the cutaway */
        if (map == roofed) {
            cutaway(back, ISO_S * (2 * hx + d) - cam_c,
                    (int)(iso_y0[side] - ISO_S * d) - cam_r);
            prio &= 0xFE;
            bl_dst = back;              /* (iso_colour()'s screen) */
        }
    }

    while (VIC.rasterline != 251) {
    }
    VIC.addr = front ? D018_A : D018_B;
    front ^= 1;
    for (i = 0; i < 8; ++i) {
        SPR_X(i) = sx[i];
        SPR_Y(i) = sy[i];
    }
    VIC.spr_hi_x = hi;
    VIC.spr_bg_prio = prio;
    VIC.spr_ena = ena;
    iso_colour();
}

int main(void)
{
    unsigned char k, nx, ny, i, t;

    VIC.spr_ena = 0;
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0 = iso_pal[0];
    VIC.bgcolor1 = iso_pal[1];
    VIC.bgcolor2 = iso_pal[2];
    memset(SCR_A, 0, 0x800);
    memcpy(CHARS, iso_chars, iso_nchars * 8);
    memcpy(SPRITES, iso_spr, 128);
    for (i = 0; i < 8; ++i) {
        SCR_A[0x3F8 + i] = SCR_B[0x3F8 + i] = SPRBLOCK + (i != 0);
        SPR_COL(i) = i ? iso_npc_col[i - 1] : COLOR_WHITE;
    }
    VIC.spr_mcolor = 0xFF;
    VIC.spr_mcolor0 = COLOR_BLACK;
    VIC.spr_mcolor1 = COLOR_LIGHTRED;
    VIC.ctrl2 |= 0x10;                  /* multicolour characters */
    VIC.addr = D018_B;                  /* (a blank screen) */
    CIA2.pra &= 0xFC;                   /* bank 3: $C000-$FFFF */
    front = 1;

    hx = iso_start_x;
    hy = iso_start_y;
    load_side();
    show();
    PROBE[2] = 1;
    PROBE[1] = 0x34;
    PROBE[0] = 0x51;

    for (;;) {
        k = cbm_k_getin();
        if (!k) {
            continue;
        }
        nx = hx;
        ny = hy;
        if (k == K_UP || k == 'w') {
            --ny;
        } else if (k == K_DOWN || k == 's') {
            ++ny;
        } else if (k == 'a') {
            --nx;
        } else if (k == 'd') {
            ++nx;
        } else if (k == K_RIGHT) {      /* the town a quarter clockwise */
            t = hx;
            hx = iso_h[side] - 1 - hy;
            hy = t;
            side = (side + 1) & 3;
            load_side();
            show();
            continue;
        } else if (k == K_LEFT) {       /* and back */
            side = (side - 1) & 3;
            t = hy;
            hy = iso_h[side] - 1 - hx;
            hx = t;
            load_side();
            show();
            continue;
        } else if (k == 'r') {
            xray ^= 1;
            show();
            continue;
        } else {
            continue;
        }
        if (sq[ny * iso_w[side] + nx] & ISO_WALK) {
            hx = nx;
            hy = ny;
            ++PROBE[3];
            show();
        }
    }
    return 0;
}
