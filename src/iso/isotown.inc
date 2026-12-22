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
 * The hero and the five people are hardware sprites, always in front of
 * the town. What is nearer the viewer hides them through a mask: each
 * square has the number of one, roofed (mr[]) and with its building open
 * (mo[]), of iso_masks[]'s, which says which of a sprite's pixels
 * something nearer covers there (mkiso.py's mask_of()). The sprite is
 * copied with those pixels cleared, and the town's own pixels show
 * through: a head over a hedge, a body through a tree, a shoulder out
 * from behind a wall, and what is behind someone stays behind him. People
 * in a building that is roofed are not shown, as in the game. Where too
 * little of the hero would show (ISO_HID_*), a marker is shown instead, a
 * white arrow pointing down at him, blinking so that it is not taken for
 * part of the town. Each screen has its own sprite blocks ($E000 and
 * $E180), so the masked sprites flip with the screen.
 *
 * Moving is a square at a time, the camera following in characters:
 * a step north is S characters up and S right, one east 2S right. Smooth
 * scrolling is the engine's (src/ow/smooth.s) and is not attempted here.
 *
 * Memory: one load from $0801 (cfg/c64-iso.cfg), the buffers in BSS below
 * $C000; the VIC in bank 3, two screens at $C000 and $C400 (drawn into the
 * hidden one, then flipped), the character set at $F000 and the sprites
 * at $E000 and $E180, in the RAM under the KERNAL (256 characters,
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

extern unsigned char *bl_src, *bl_dst, bl_stride;
extern const unsigned char *lz_src;
extern unsigned char *lz_dst, *lz_end;
void iso_blit(void);
void iso_colour(void);
void iso_unpack(void);
void iso_unpack_ram(void);

unsigned char iso_ccol[256];            /* the characters' own colours */

static unsigned char map[ISO_MAPBUF], sq[ISO_SQBUF];
static unsigned char mr[ISO_SQBUF], mo[ISO_SQBUF];
static unsigned char patch[ISO_PATCHBUF], saved[ISO_PATCHBUF];
static unsigned char open_b;            /* the building open, 0 none */
static const unsigned char wide[16] = {     /* a mask's 4 pixels as 8 bits */
    0x00, 0x03, 0x0C, 0x0F, 0x30, 0x33, 0x3C, 0x3F,
    0xC0, 0xC3, 0xCC, 0xCF, 0xF0, 0xF3, 0xFC, 0xFF
};
static unsigned char hx, hy;            /* the hero's square */
static unsigned char marked;            /* the marker is up (it blinks) */
static unsigned char blink;             /* the jiffy it last blinked */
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

/* A sprite on square (x, y): where it is in the window (mkiso.py's
   sprite_xy()), and its shape, masked as the square says (mr[], or mo[]
   in the building open; the hero's marker where the square's hid bit
   says), into its block for the back screen (blk). Nobody shows in a
   roofed building. */
static void place(unsigned char n, unsigned char x, unsigned char y,
                  unsigned char *blk)
{
    unsigned char d = iso_h - 1 - y;
    int c0 = ISO_S * (2 * x + d);
    int px = (c0 - cam_c) * 8 + 4 * ISO_S + 24;
    int py = (iso_y0 - ISO_S * d - cam_r) * 8 - 6 - 4 * ISO_S
             - 16 * (ISO_S - 1) + 50;
    unsigned char bit = 1 << n;
    unsigned int at = y * iso_w + x;
    unsigned char f = sq[at];
    unsigned char b = ISO_BLD(f);
    const unsigned char *src = iso_spr + (n ? 64 : 0);
    const unsigned char *mask;
    unsigned char hid, r, k;

    if (px < 0 || px > 343 || py < 30 - 21 * ISO_S || py > 250) {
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
    if (n == 0 && hid) {
        src = iso_spr + 128;            /* the marker, unmasked */
        mask = iso_masks;
        marked = 1;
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
    unsigned char d = iso_h - 1 - hy;
    unsigned char mapw = iso_mapw;
    unsigned char maph = iso_maph;
    unsigned char n = iso_npc_n;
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
    cam_r = (int)(iso_y0 - ISO_S * d) - 14;
    if (cam_r < 0) {
        cam_r = 0;
    }
    if (cam_r > maph - 25) {
        cam_r = maph - 25;
    }
    open_building(ISO_BLD(sq[hy * iso_w + hx]));
    back = front ? SCR_A : SCR_B;
    bl_src = map + cam_r * mapw + cam_c;
    bl_stride = mapw;
    bl_dst = back;
    iso_blit();

    hi = ena = marked = 0;
    place(0, hx, hy, SPRITES + (front ? 0 : 0x180));
    for (i = 0; i < n; ++i) {
        place(i + 1, iso_npc_x[i], iso_npc_y[i],
              SPRITES + (front ? 0 : 0x180));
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
    blink = JIFFY;
    iso_colour();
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
    load_town();
    show();
    PROBE[2] = 1;
    PROBE[1] = 0x34;
    PROBE[0] = 0x51;

    for (;;) {
        k = cbm_k_getin();
        if (!k) {
            if (marked && (unsigned char)(JIFFY - blink) >= 15) {
                blink = JIFFY;          /* four times a second */
                VIC.spr_ena ^= 1;
            }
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
        } else {
            continue;
        }
        if (sq[ny * iso_w + nx] & ISO_WALK) {
            hx = nx;
            hy = ny;
            ++PROBE[3];
            show();
        }
    }
    return 0;
}
