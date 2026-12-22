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
 * the rest), and packed; the side shown has its squares unpacked into
 * sq[] and mr[] and mo[] when the town turns, and one of its maps, roofed
 * or open, into map[]: the other when the view wants it (going in or out
 * of a building, or R), which costs a fifth of a second or so at scale 2;
 * both at once did not fit.
 *
 * The hero and the five people are hardware sprites, doubled each way at
 * scale 2 (a person two levels tall), always in front of the town. What is
 * nearer the viewer hides them through a mask: each square has the number
 * of one, roofed (mr[]) and open (mo[]), of iso_masks[]'s, which says
 * which of a sprite's pixels something nearer covers there (mkiso.py's
 * mask_of()). The sprite is copied with those pixels cleared, and the
 * town's own pixels show through: a head over a hedge, a body through a
 * tree, a shoulder out from behind a wall, and what is behind someone
 * stays behind him. Where too little of the hero would show (ISO_HID_*),
 * a marker is shown instead, a white arrow pointing down at him. Each
 * screen has its own sprite blocks ($E000 and $E180, RAM under the
 * KERNAL, which the VIC reads in bank 3), so the masked sprites flip with
 * the screen.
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
 * scratch bytes 0 and 1 are how many jiffies the last unpacking of the
 * squares (on a turn) and of a map took.
 *
 * Memory: one load from $0801 (cfg/c64-iso.cfg), the buffers in BSS below
 * $C000; the VIC in bank 3, two screens at $C000 and $C400 (drawn into the
 * hidden one, then flipped), the character set at $F000 and the sprites
 * at $E000 and $E180, in the RAM under the KERNAL (256 characters a side,
 * unpacked with the ROMs banked out, as a copy reads what it wrote; not at
 * $D000, under the I/O, where VICE's VIC shows the character ROM).
 */

#include <c64.h>
#include <cbm.h>
#include <string.h>

#define SCR_A    ((unsigned char *)0xC000)
#define SCR_B    ((unsigned char *)0xC400)
#define CHARS    ((unsigned char *)0xF000)  /* RAM under the KERNAL */
#define SPRITES  ((unsigned char *)0xE000)  /* six blocks a screen */
#define SPRBLOCK 128                    /* ($E000 & $3FFF) / 64 */
#define D018_A   0x0C                   /* screen +$0000, chars +$3000 */
#define D018_B   0x1C                   /* screen +$0400 */
#define SPR_X(i)   (*(unsigned char *)(0xD000 + 2 * (i)))
#define SPR_Y(i)   (*(unsigned char *)(0xD001 + 2 * (i)))
#define SPR_COL(i) (*(unsigned char *)(0xD027 + (i)))
#define PROBE ((unsigned char *)0xCF00)
#define JIFFY (*(unsigned char *)0xA2)

#define K_UP    0x91
#define K_DOWN  0x11
#define K_LEFT  0x9D
#define K_RIGHT 0x1D

extern unsigned char *bl_src, *bl_dst, bl_stride;
extern const unsigned char *lz_src;
extern unsigned char *lz_dst, *lz_end;
void iso_blit(void);
void iso_colour(void);
void iso_unpack(void);
void iso_unpack_ram(void);

unsigned char iso_ccol[256];            /* the side's characters' colours */

static unsigned char map[ISO_MAPBUF], sq[ISO_SQBUF];
static unsigned char map_open = 0xFF;   /* which is in map[]: 0 roofed */
static unsigned char mr[ISO_SQBUF], mo[ISO_SQBUF];
static const unsigned char wide[16] = {     /* a mask's 4 pixels as 8 bits */
    0x00, 0x03, 0x0C, 0x0F, 0x30, 0x33, 0x3C, 0x3F,
    0xC0, 0xC3, 0xCC, 0xCF, 0xF0, 0xF3, 0xFC, 0xFF
};
static unsigned char side;              /* which side the town is seen from */
static unsigned char hx, hy;            /* the hero's square, on that side */
static unsigned char xray;              /* R: no roofs anywhere */
static unsigned char front;             /* 0: screen A is shown */
static int cam_c, cam_r;                /* the window's top left */
static unsigned char sx[8], sy[8];      /* the sprites, as the VIC wants */
static unsigned char hi, ena;

static void unpack(const unsigned char *src, unsigned char *dst,
                   unsigned int n)
{
    lz_src = src;
    lz_dst = dst;
    lz_end = dst + n;
    iso_unpack();
}

/* The side shown: its character set and their colours (each side has its
   own: the four together would be too many) and its squares out of their
   packing (its map when it is shown: load_map()). */
static void load_side(void)
{
    unsigned char t = JIFFY;

    VIC.ctrl1 &= 0xEF;                  /* blank till show() */
    map_open = 0xFF;
    lz_src = iso_chars[side];
    lz_dst = CHARS;
    lz_end = CHARS + 0x800;
    iso_unpack_ram();
    unpack(iso_ccols[side], iso_ccol, 256);
    unpack(iso_sq[side], sq, iso_w[side] * iso_h[side]);
    unpack(iso_mr[side], mr, iso_w[side] * iso_h[side]);
    unpack(iso_mo[side], mo, iso_w[side] * iso_h[side]);
    PROBE[4] = JIFFY - t;
}

/* Its map, roofed (0) or open (1), if that is not the one in map[]. */
static void load_map(unsigned char open)
{
    unsigned char t = JIFFY;

    if (open == map_open) {
        return;
    }
    unpack(open ? iso_open[side] : iso_roofed[side], map,
           iso_mapw[side] * iso_maph[side]);
    map_open = open;
    PROBE[5] = JIFFY - t;
}

/* A sprite on square (x, y): where it is in the window (mkiso.py's
   sprite_xy()), and its shape, masked as the square says (m[], mr[] or
   mo[]; the hero's marker where the square's hid bit says), into its
   block for the back screen (blk). */
static void place(unsigned char n, unsigned char x, unsigned char y,
                  const unsigned char *m, unsigned char hid,
                  unsigned char *blk)
{
    unsigned char d = iso_h[side] - 1 - y;
    int c0 = ISO_S * (2 * x + d);
    int px = (c0 - cam_c) * 8 + 4 * ISO_S + 24;
    int py = (iso_y0[side] - ISO_S * d - cam_r) * 8 - 6 - 4 * ISO_S
             - 16 * (ISO_S - 1) + 50;
    unsigned char bit = 1 << n;
    unsigned int at = y * iso_w[side] + x;
    const unsigned char *src = iso_spr + (n ? 64 : 0);
    const unsigned char *mask = iso_masks + 16 * m[at];
    unsigned char r, k;

    if (px < 0 || px > 343 || py < 30 - 21 * ISO_S || py > 250) {
        return;
    }
    if (n == 0 && (sq[at] & hid)) {
        src = iso_spr + 128;            /* the marker, unmasked */
        mask = iso_masks;
    }
    blk += 64 * n;
    for (r = 0; r < 16; ++r) {
        k = mask[r];
        blk[0] = *src++ & ~wide[k >> 4];
        blk[1] = *src++ & ~wide[k & 15];
        blk[2] = 0;
        ++src;
        blk += 3;
    }
    sx[n] = (unsigned char)px;
    sy[n] = (unsigned char)py;
    if (px > 255) {
        hi |= bit;
    }
    ena |= bit;
}

static void show(void)
{
    unsigned char d = iso_h[side] - 1 - hy;
    unsigned char inside = sq[hy * iso_w[side] + hx] & ISO_INSIDE;
    unsigned char mapw = iso_mapw[side];
    unsigned char maph = iso_maph[side];
    unsigned char n = iso_npc_n;
    const unsigned char *v;
    unsigned char hid;
    unsigned char *back;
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
        load_map(1);
        v = mo;
        hid = ISO_HID_OPEN;
    } else {
        load_map(0);
        v = mr;
        hid = ISO_HID_ROOFED;
    }
    back = front ? SCR_A : SCR_B;
    bl_src = map + cam_r * mapw + cam_c;
    bl_stride = mapw;
    bl_dst = back;
    iso_blit();

    hi = ena = 0;
    place(0, hx, hy, v, hid, SPRITES + (front ? 0 : 0x180));
    for (i = 0; i < n; ++i) {
        place(i + 1, iso_npc_x[side * n + i], iso_npc_y[side * n + i], v,
              0, SPRITES + (front ? 0 : 0x180));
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
    VIC.spr_ena = ena;
    iso_colour();
    VIC.ctrl1 |= 0x10;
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
    memset(SPRITES, 0, 0x300);          /* (rows 16-20 are never written) */
    for (i = 0; i < 8; ++i) {
        SCR_A[0x3F8 + i] = SPRBLOCK + i;        /* $E000 with screen A */
        SCR_B[0x3F8 + i] = SPRBLOCK + 6 + i;    /* $E180 with B */
        SPR_COL(i) = i ? iso_npc_col[i - 1] : COLOR_WHITE;
    }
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
