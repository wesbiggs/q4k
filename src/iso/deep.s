; SPDX-License-Identifier: GPL-3.0-or-later
;
; Quest for the King -- owdeep's own assembly (src/owiso.c built with
; ISO_DEEP: the dungeons in the oblique view).
;
; void deep_stack(void) -- the C stack moved to cfg/c64-owdeep.cfg's
; DSTACK, down from the game block, as main()'s first call: MAIN has no
; room for it. Until it is called the stack is cc65's, at MAIN's top, where
; the startup has pushed main()'s argc and argv, the four bytes MAIN leaves
; it (__STACKSIZE__). (In assembly, as cc65's optimiser takes stores to sp
; in main() for dead.) Not anywhere in $8800-$9F4B: ow_back() loads OW-DATA
; there before it reads its argument, which is on the C stack.
;
; Squares here are the drawing's (0 to W-1 by 0 to H-1, the level a
; square in from the edge, PAD), but for what the party sees, which is
; the level's (0 to DUN_W-1 by 0 to DUN_H-1), as the game block keeps it.
;
; void deep_squares(void) -- each square's flags (sq[]) from the level the
; generator left in local[] (src/lib/dungeon.c) and what the party has
; seen of it (deep_fog): its glyph (deep_data.inc's DG_*) in the top four
; bits, DG_UNSEEN if it has not been seen (and round the level); bit 0 if
; it is walked on (floor, the stairs, a chest; not the keeper's square,
; whose tile is T_MONSTER), seen or not; and bits 1-2 which of the four
; masks hides a sprite on it (src/iso/deep_data.s's deep_masks): bit 2 if
; the square in front of it (x, y+1) stands up, bit 1 if the one in front
; and to the right (x+1, y+1) does (tools/mkdeep.py's masks()); off the
; level stands up.
;
; void deep_paint(void) -- the level's map (at $8080) painted from sq[]
; (tools/mkdeep.py, owiso.c's head): each character is deep_tab's for its
; parity, by the glyphs of the three squares that draw it, the one whose
; ground row it is on (x, y) and, for the first of the two characters a
; square has there, (x-1, y) and (x, y+1), for the second (x, y+1) and
; (x+1, y+1). Square (x, y) is depth d = H-1-y, its ground the map's row
; y+1, its two characters from column 2x+d. What no square draws, at the
; edges, is unseen, as the table has it. ga and gb are the glyphs of map
; row yy's two rows of squares, yy-1 and yy, square x at x+2, unseen
; beyond the level.
;
; What the party sees is the classic game's (its fov.c, Rogue's model), but
; wider along the corridors, which the generator cuts three wide: the squares round the hero (deep_near),
; straight along the corridors, the four ways, to the first wall or secret
; door, which is seen too, three rays each way and what is beside them
; (deep_ray), and the room they come into, walls and all (deep_room). A square seen has its bit set in deep_fog (a bit a square,
; DUN_W / 8 bytes a row) and in the level's in the game block's OWG_FOG
; (deep_fogat, under the KERNAL, where a write reaches the RAM), and the
; box round what is new from its source grows: one for the squares round
; the hero, one for each ray, two for rooms, in turn, so that what is seen
; far off and what is near are not one box with all between them drawn
; again. A box is drawn by making its squares' flags again, the masks of
; those behind and beside them, and painting again the characters they
; draw, a row at a time (piece), no character twice.
;
; The step has not the time for all of it (src/owiso.c, "the step"): as
; it sets out only the squares round the hero are seen and drawn
; (deep_near, deep_fix), for the step's screens to show. The rays, the
; room's squares, seen a row at a time (light), and the other boxes, drawn
; a row at a time, owiso.c's main loop does while it waits on the step
; playing (deep_ray, a way at a call, and deep_room, then deep_lit, a row at each call); a
; box grown while it is drawn is drawn again from its first row. Its
; pieces are some 2,000-12,000 cycles. deep_fogload() takes a level's bits
; out of OWG_FOG, as it is built.

; owiso.c has the sizes by number too (DEEP_W and the rest), and checks
; they agree.

        .export _deep_stack, _deep_squares, _deep_paint
        .export _deep_fogload, _deep_near, _deep_ray, _deep_room, _deep_light, _deep_lit
        .export _deep_fix, _deep_redo
        .export deep_sqlo, deep_sqhi    ; (deepfoe.s)
        .export _deep_fogat, _deep_ox, _deep_oy, _deep_fog
        .importzp sp, ptr1, ptr2, ptr3, ptr4, tmp1, tmp2, tmp3, tmp4
        .import _sq, _deep_tab
        .import _dun_rooms, _dun_rx, _dun_ry, _dun_rw, _dun_rh
        .import __ONCE_RUN__, __ONCE_SIZE__
        .import __DSTACK_START__, __DSTACK_SIZE__

        .include "q4k/tiles.inc"
        .include "deep_data.inc"

DEEP_STACK = __DSTACK_START__ + __DSTACK_SIZE__
LOCAL   = $9800                 ; (cfg/c64-owdeep.cfg's _local)
DUN_W   = 48                    ; (q4k/game.h's)
DUN_H   = 32
W       = DUN_W + 2             ; the squares: unseen round the level
H       = DUN_H + 2
MAPW    = 2 * (W - 1) + (H - 1) + 3
MAPH    = H + 1
MAP     = $8000 + $80           ; (owiso.c's map: ISO_AT, after the header)
UNSEEN3 = DG_N * DG_N * DG_UNSEEN + DG_N * DG_UNSEEN + DG_UNSEEN
FUNSEEN = DG_UNSEEN << 4
FOG_ROW = DUN_W / 8

        .assert __ONCE_RUN__ + __ONCE_SIZE__ <= $4000 - 4, lderror, "owdeep: MAIN runs into the four bytes cc65's startup pushes at its top"
        .assert MAPW < 256 - 3 && (MAPW & 1) = 0, error, "deep_paint counts a row's columns in a byte, two at a time"

        .segment "CODE"
_deep_stack:
        lda     #<DEEP_STACK
        sta     sp
        lda     #>DEEP_STACK
        sta     sp+1
        rts

        .segment "BSS"
deep_sqlo:
sqlo:   .res    H               ; sq's rows
deep_sqhi:
sqhi:   .res    H
mlo:    .res    MAPH            ; the map's
mhi:    .res    MAPH
_deep_fog:
deep_fog: .res  FOG_ROW * DUN_H ; what has been seen of the level
ga:     .res    W + 4
gb:     .res    W + 4
qx0:    .res    1               ; a box of squares to make the flags or
qy0:    .res    1               ; masks of
qx1:    .res    1
qy1:    .res    1
pr0:    .res    1               ; the map's rows to paint, and the squares
pr1:    .res    1               ; in them (+ 2: 1 to W + 2)
pi0:    .res    1
pi1:    .res    1
cc:     .res    1               ; the character's column + 2
yy:     .res    1
BOXES   = 7                     ; what is newly seen: round the hero, each
dx0:    .res    BOXES           ; ray, the room (two, in turn) (bi), a box
                                ; each ($FF: none),
dy0:    .res    BOXES           ; so that a corridor seen far off and the
dx1:    .res    BOXES           ; squares by the hero are not one box with
dy1:    .res    BOXES           ; all between them painted again
bi:     .res    1
rb:     .res    1               ; a ray's square: its fog byte and bit
rm:     .res    1
wb:     .res    1               ; the box being drawn a row at a time ($FF:
wj:     .res    1               ; none), and its row (piece)
wrow:   .res    1
wlast:  .res    1
fx:     .res    1               ; a square being seen
fy:     .res    1
ri:     .res    1               ; the ray
ki:     .res    1               ; and which of its three lines (koff)
lox:    .res    1               ; the square seen from before ($FF: none),
loy:    .res    1
mdx:    .res    1               ; and the step from it to this one
mdy:    .res    1
_deep_fogat: .res 2             ; this level's bits in OWG_FOG
_deep_ox: .res  1               ; where the hero sees from (the level's)
_deep_oy: .res  1
room:   .res    1               ; the room the hero is in ($FF: none)
lit_y:  .res    1               ; a room's row to see next ($FF: none), its
lit_b:  .res    1               ; box, and the room, walls and all (rx0-rx1
rx0:    .res    1               ; by lit_y-ry1)
rx1:    .res    1
ry1:    .res    1

        .segment "ISOHI"        ; (what a level's start does, and data:
                                ; what a step does is in MAIN, below)

; A tile's flags but the mask, from T_WALL (the dungeon's tiles are
; T_WALL to T_CHEST, T_MONSTER and owiso.c's T_CHESTOPEN); any other is
; rock.
FROCK   = DG_ROCK << 4
ftab:   .byte FROCK                             ; T_WALL
        .byte DG_FLOOR << 4 | 1                 ; T_FLOOR
        .byte FROCK
        .byte DG_DOWN << 4 | 1                  ; T_STAIRDN
        .byte DG_UP << 4 | 1                    ; T_STAIRUP
        .byte DG_CHEST << 4 | 1                 ; T_CHEST
FTAB_N  = * - ftab
T_CHESTOPEN = $95               ; (owiso.c's: a chest taken, DG_OPEN)
        .assert T_FLOOR = T_WALL + 1 && T_STAIRDN = T_WALL + 3 && T_STAIRUP = T_WALL + 4 && T_CHEST = T_WALL + 5, error, "deep.s: the dungeon's tiles have moved"

; Whether a glyph stands up (DG_TALL's bits), by glyph.
talltab:
        .repeat 16, i
        .byte   (DG_TALL >> i) & 1
        .endrepeat


; void deep_squares(void) -- every square's flags (above); nothing newly
; seen.
_deep_squares:
        lda     #0
        sta     qx0
        sta     qy0
        lda     #W - 1
        sta     qx1
        lda     #H - 1
        sta     qy1
        jsr     flags
        jsr     masks
        jmp     forget

; void deep_paint(void) -- the whole map painted: unseen, all of it, first
; (the table's for a character with unseen on all three squares, by its
; parity, (column - d) & 1, d = H - row), then every square's characters.
_deep_paint:
        lda     #0
        sta     yy
@frow:  ldx     yy
        lda     mlo,x
        sta     ptr1
        lda     mhi,x
        sta     ptr1+1
        lda     #H
        sec
        sbc     yy
        and     #1
        tax
        lda     _deep_tab + UNSEEN3
        ldy     _deep_tab + DG_N * DG_N * DG_N + UNSEEN3
        cpx     #0
        beq     :+
        sty     tmp3            ; (the second first)
        tay
        lda     tmp3
:       sta     tmp2            ; tmp2 at even columns, tmp4 at odd
        sty     tmp4
        ldy     #0
@fcol:  lda     tmp2
        sta     (ptr1),y
        iny
        lda     tmp4
        sta     (ptr1),y
        iny
        cpy     #MAPW
        bcc     @fcol
        inc     yy
        lda     yy
        cmp     #MAPH
        bne     @frow
        lda     #0
        sta     pr0
        lda     #H
        sta     pr1
        lda     #1
        sta     pi0
        lda     #W + 2
        sta     pi1
        jmp     paint

; void deep_fogload(void) -- a level's start: the row tables, this level's
; bits (deep_fogat) out of OWG_FOG, from under the KERNAL (the interrupts
; held off a moment), and nothing newly seen.
_deep_fogload:
        lda     #<_sq
        sta     ptr1
        lda     #>_sq
        sta     ptr1+1
        ldx     #0
:       lda     ptr1
        sta     sqlo,x
        lda     ptr1+1
        sta     sqhi,x
        clc
        lda     ptr1
        adc     #W
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       inx
        cpx     #H
        bne     :--
        lda     #<MAP
        sta     ptr1
        lda     #>MAP
        sta     ptr1+1
        ldx     #0
:       lda     ptr1
        sta     mlo,x
        lda     ptr1+1
        sta     mhi,x
        clc
        lda     ptr1
        adc     #MAPW
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       inx
        cpx     #MAPH
        bne     :--
        lda     _deep_fogat
        sta     ptr4
        lda     _deep_fogat+1
        sta     ptr4+1
        sei
        lda     $01
        pha
        lda     #$34
        sta     $01
        ldy     #FOG_ROW * DUN_H - 1
:       lda     (ptr4),y
        sta     deep_fog,y
        dey
        cpy     #$FF
        bne     :-
        pla
        sta     $01
        cli
        lda     #$FF            ; (in no room yet, nor come from a
        sta     room            ; square next to this)
        sta     lox
forget: lda     #$FF            ; (no box being drawn either, nor room
        sta     wb              ; being seen)
        sta     lit_y
        ldx     #BOXES - 1
:       lda     #$FF
        sta     dx0,x
        sta     dy0,x
        lda     #0
        sta     dx1,x
        sta     dy1,x
        dex
        bpl     :-
        rts

        .segment "CODE"         ; (HIGH has no room for it)

; Square (fx, fy)'s byte in deep_fog in Y, its bit in X and A. Clobbers
; tmp1.
bitof:  lda     fy              ; fy * 6 + fx / 8
        asl     a
        sta     tmp1
        asl     a
        adc     tmp1            ; (carry clear: fy < 64)
        sta     tmp1
        lda     fx
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     tmp1
        tay
        lda     fx
        and     #7
        tax
        lda     fbit,x
        tax
        rts
        .assert FOG_ROW = 6, error, "deep.s: bitof multiplies by 6"

; Square (fx, fy) seen (ptr4: deep_fogat), into the box of what is new if
; it was not; nothing off the level.
see:    lda     fx
        cmp     #DUN_W
        bcs     seeno
        lda     fy
        cmp     #DUN_H
        bcs     seeno
        jsr     bitof
        and     deep_fog,y
        bne     seeno             ; seen before
mark:   txa                     ; (Y, X: its byte and bit)
        ora     deep_fog,y
        sta     deep_fog,y
        sta     (ptr4),y        ; (OWG_FOG: a write reaches the RAM)
grown:  ldx     bi              ; (box bi grown to (fx, fy))
        cpx     wb              ; (a box being drawn, grown, is drawn
        bne     :+              ; again from its first row)
        lda     #0
        sta     wj
:        lda     fx
        cmp     dx0,x
        bcs     :+
        sta     dx0,x
:       cmp     dx1,x
        bcc     :+
        sta     dx1,x
:       lda     fy
        cmp     dy0,x
        bcs     :+
        sta     dy0,x
:       cmp     dy1,x
        bcc     seeno
        sta     dy1,x
seeno:    rts

at_fog: lda     _deep_fogat
        sta     ptr4
        lda     _deep_fogat+1
        sta     ptr4+1
        rts

; void deep_near(void) -- what the hero sees from (deep_ox, deep_oy) but
; their room and the corridors: the squares round them.
_deep_near:
        lda     _deep_ox        ; (the step: along, below)
        tax
        sec
        sbc     lox
        sta     mdx
        stx     lox
        lda     _deep_oy
        tax
        sec
        sbc     loy
        sta     mdy
        stx     loy
        jsr     at_fog
        lda     #0
        sta     bi
        ldx     _deep_oy
        dex
        stx     fy
@r:     ldx     _deep_ox
        dex
        stx     fx
@c:     jsr     see
        inc     fx
        lda     fx
        sec
        sbc     _deep_ox
        cmp     #2
        bne     @c
        inc     fy
        lda     fy
        sec
        sbc     _deep_oy
        cmp     #2
        bne     @r
        rts

; void __fastcall__ deep_ray(unsigned char ray) -- and straight along the
; corridors from there to the first wall or secret door, which is seen too
; (a box each way, east, west, south, north): three rays each way, from
; the hero and from the squares beside them across it, where those are
; open, each seeing the squares either side of it as well, so that a
; corridor three wide is seen whole, walls and all, from anywhere in it.
; A ray at a call, 0-11, the way's (ray / 3) line ray % 3 (koff): owiso.c's
; rays(), a piece of the main loop's at a time.
        .segment "ISOHI"        ; (nothing times it: owiso.c's fog_more)
_deep_ray:
        ldx     #0
:       cmp     #3
        bcc     :+
        sbc     #3              ; (carry set)
        inx
        bne     :-              ; (always)
:       sta     ki
        stx     ri
        inx
        stx     bi
        jsr     at_fog
        lda     _deep_ox        ; the line's first square: the hero's, or
        sta     fx              ; one to the side, across the way
        lda     _deep_oy
        sta     fy
        ldx     ki
        lda     koff,x
        ldx     ri
        cpx     #2
        bcs     :+
        adc     fy              ; (east, west: the line below or above;
        sta     fy              ; carry clear)
        jmp     @at
:       clc
        adc     fx              ; (south, north: right or left)
        sta     fx
@at:    jsr     bitof           ; its bit, and local[]'s byte
        sty     rb              ; (fy * 64 + fx), stepped along the ray,
        stx     rm              ; not worked out anew
        lda     fy
        lsr     a
        lsr     a
        clc
        adc     #>LOCAL
        sta     ptr1+1
        lda     fy
        lsr     a
        ror     a
        ror     a
        and     #$C0
        ora     fx
        sta     ptr1
        ldy     #0              ; a line beside the hero's only from open
        lda     (ptr1),y        ; ground (the hero's own always)
        cmp     #T_WALL
        beq     @out
        cmp     #T_SECRETDOOR
        beq     @out
        jsr     along
        bcc     @step
@out:   jmp     @end
@step:  ldx     ri
        lda     fx
        clc
        adc     rdx,x
        sta     fx
        cmp     #DUN_W
        bcs     @out
        lda     fy
        clc
        adc     rdy,x
        sta     fy
        cmp     #DUN_H
        bcs     @out
        lda     ptr1
        clc
        adc     rpl,x
        sta     ptr1
        lda     ptr1+1
        adc     rph,x
        sta     ptr1+1
        lda     rb
        clc
        adc     rby,x
        sta     rb
        cpx     #1
        beq     @w
        bcs     @look           ; (south, north)
        asl     rm              ; east
        bcc     @look
        rol     rm              ; (1, and carry clear)
        inc     rb
        bcc     @look           ; (always)
@w:     lsr     rm
        bcc     @look
        ror     rm              ; ($80)
        dec     rb
@look:  ldy     rb
        lda     rm
        and     deep_fog,y
        bne     @old
        ldx     rm
        jsr     mark
@old:   ldx     ri              ; and the squares either side of it, the
        cpx     #2              ; walls of a corridor, tested by their bit
        bcs     @ns             ; first, the cheap way, as most are seen
        ldy     rb
        lda     rm
        and     deep_fog+FOG_ROW,y
        bne     :+
        inc     fy
        jsr     see
        dec     fy
:       ldy     rb              ; (above row 0 or below the last, the byte
        lda     rm              ; read is not the fog's, and see() tests
        and     deep_fog-FOG_ROW,y      ; the square anyway)
        bne     @wall
        dec     fy
        jsr     see
        inc     fy
        jmp     @wall
@ns:    ldy     rb
        lda     rm
        asl     a
        beq     :+              ; (in the next byte: see() will tell)
        and     deep_fog,y
        bne     @e
:       inc     fx
        jsr     see
        dec     fx
@e:     ldy     rb
        lda     rm
        lsr     a
        beq     :+
        and     deep_fog,y
        bne     @wall
:       dec     fx
        jsr     see
        inc     fx
@wall:  ldy     #0
        lda     (ptr1),y
        cmp     #T_WALL
        beq     @end
        cmp     #T_SECRETDOOR
        beq     @end
        jmp     @step
@end:   rts
        .segment "CODE"         ; (and its tables: HIGH has no room)

; Carry set if the ray from here (fx, fy, ptr1 its byte of local[]) was
; cast from the square before, the step having been along its way (one
; square east or west for the rays east and west, south or north for the
; others): its line's square there was open, so the ray from it went
; through this one, and saw all this one would. (Back along it, the ray
; from here goes through that square, seen with those beside it -- the
; one beyond it across the way by the hero's ray that way from there --
; and on as that square's did.) An open square beside a closed one is
; cast from, a wall of a doorway left behind; a diagonal step, all.
along:  lda     ri
        cmp     #2
        bcs     @ns
        lda     mdy
        bne     @no
        lda     mdx
        cmp     #1
        beq     @e
        cmp     #$FF
        bne     @no
        ldy     #1              ; (west: the square before is east,
        bne     @t              ; never past the row's end)
@e:     dec     ptr1            ; (east: west of this, in the page: fx is
        ldy     #0              ; never 0)
        lda     (ptr1),y
        inc     ptr1
        jmp     @c
@ns:    lda     mdx
        bne     @no
        lda     mdy
        cmp     #1
        beq     @s
        cmp     #$FF
        bne     @no
        ldy     #64             ; (north: the square before is south)
        bne     @t
@s:     lda     ptr1            ; (south: north of this)
        sec
        sbc     #64
        sta     ptr2
        lda     ptr1+1
        sbc     #0
        sta     ptr2+1
        ldy     #0
        lda     (ptr2),y
        jmp     @c
@t:     lda     (ptr1),y
@c:     cmp     #T_WALL
        beq     @no
        cmp     #T_SECRETDOOR
        beq     @no
        sec
        rts
@no:    clc
        rts

koff:   .byte   0, 1, $FF       ; the hero's line, then either side
fbit:   .byte   1, 2, 4, 8, 16, 32, 64, 128
rdx:    .byte   1, $FF, 0, 0    ; the rays: east, west, south, north
rdy:    .byte   0, 0, 1, $FF
rpl:    .byte   1, $FF, 64, $C0 ; and local[]'s byte (+1, -1, +64, -64)
rph:    .byte   0, $FF, 0, $FF
rby:    .byte   0, 0, FOG_ROW, 256 - FOG_ROW    ; the fog's byte down, up

; The table's block for the first square's glyph, by parity (paint's
; lookups, which patch it in: DG_N cubed is past a byte's index), and the
; second's row in it.
t0lo:
        .repeat DG_N, i
        .byte   <(_deep_tab + DG_N * DG_N * i)
        .endrepeat
t0hi:
        .repeat DG_N, i
        .byte   >(_deep_tab + DG_N * DG_N * i)
        .endrepeat
t1lo:
        .repeat DG_N, i
        .byte   <(_deep_tab + DG_N * DG_N * (DG_N + i))
        .endrepeat
t1hi:
        .repeat DG_N, i
        .byte   >(_deep_tab + DG_N * DG_N * (DG_N + i))
        .endrepeat
mn:
        .repeat DG_N, i
        .byte   DG_N * i
        .endrepeat
        .assert DG_N * DG_N <= 256, error, "deep.s: a block of the table is past a byte's index"
        .assert <LOCAL = 0, error, "deep.s: deep_near takes local[] to start a page"

; void deep_room(void) -- the room the hero stands in (deep_ox, deep_oy),
; walls and all, to be seen a row at a time (deep_lit), if they have just
; come into it; in a box of its own,
; one of two, so that the last room's, not yet all drawn, need not be
; first (nor grow to hold all between them).
_deep_room:
        ldx     _dun_rooms      ; (the last that holds them, as the engine)
@r:     dex
        bmi     @none
        lda     _deep_ox
        sec
        sbc     _dun_rx,x
        cmp     _dun_rw,x
        bcs     @r
        lda     _deep_oy
        sec
        sbc     _dun_ry,x
        cmp     _dun_rh,x
        bcs     @r
        cpx     room
        beq     @same
        stx     room
        jsr     _deep_light     ; (the last room's seen, all of it)
        ldx     #BOXES - 2      ; the box: one that is empty, or the
        lda     dx0,x           ; first, drawn first
        cmp     #$FF
        beq     :+
        inx
        lda     dx0,x
        cmp     #$FF
        beq     :+
        jsr     drain
        ldx     #BOXES - 2
        lda     dx0,x
        cmp     #$FF
        beq     :+
        inx
:       stx     lit_b
        ldx     room            ; (no room touches the edge)
        lda     _dun_rx,x
        sec
        sbc     #1
        sta     rx0
        lda     _dun_rx,x
        clc
        adc     _dun_rw,x
        sta     rx1
        lda     _dun_ry,x
        clc
        adc     _dun_rh,x
        sta     ry1
        lda     _dun_ry,x
        sec
        sbc     #1
        sta     lit_y
@same:  rts
@none:  stx     room            ; ($FF)
        rts

; void deep_light(void) -- the room's rows not yet seen seen.
_deep_light:
        lda     lit_y
        cmp     #$FF
        beq     :+
        jsr     light
        jmp     _deep_light
:       rts

; The room's next row seen.
light:  jsr     at_fog
        lda     lit_b
        sta     bi
        lda     lit_y
        sta     fy
        lda     rx0
        sta     fx
:       jsr     see
        lda     fx
        inc     fx
        cmp     rx1
        bcc     :-
        lda     lit_y
        inc     lit_y
        cmp     ry1
        bcc     :+
        lda     #$FF
        sta     lit_y
:       rts

; unsigned char deep_lit(void) -- a row of the room seen, or else a row of
; what the rays or the room saw drawn (piece), for the main loop to call
; while it waits on the step playing: a step has not the time to do them as
; it sets out, which only the squares round the hero are (deep_fix). 0 if
; there was nothing left to do.
_deep_lit:
        lda     lit_y
        cmp     #$FF
        beq     :+
        jsr     light
        jmp     @did
:       ldx     wb
        bpl     @go
        ldx     #1              ; the next box to draw, if any
:       lda     dx0,x
        cmp     #$FF
        bne     :+
        inx
        cpx     #BOXES
        bcc     :-
        lda     #0              ; (nothing left)
        tax
        rts
:       stx     wb
        lda     #0
        sta     wj
@go:    jsr     piece
@did:   ldx     #0
        lda     #1
        rts

; What is left of the box being drawn drawn.
drain:  ldx     wb
        bmi     :+
        jsr     piece
        jmp     drain
:       rts

; void deep_redo(void) -- the hero's square (deep_ox, deep_oy) drawn
; again, as deep_fix() draws: what local[] has there changed (owiso.c: a
; chest emptied, now open).
        .segment "DEEPCODE"
_deep_redo:
        lda     wj              ; (box 0 drawn from its first row; a box
        pha                     ; being drawn carries on where it was)
        lda     _deep_ox
        sta     fx
        lda     _deep_oy
        sta     fy
        lda     #0
        sta     bi
        sta     wj
        jsr     grown
        jsr     _deep_fix
        pla
        sta     wj
        rts
        .segment "CODE"

; void deep_fix(void) -- the squares newly seen round the hero (box 0)
; drawn: their flags made again, the masks of the rows from the one behind
; them on, the characters they draw painted again.
_deep_fix:
        lda     dx0
        cmp     #$FF
        beq     @none
        lda     wb              ; (a box being drawn waits)
        pha
        lda     wj
        pha
:       ldx     #0
        stx     wb
        jsr     piece
        ldx     wb
        bpl     :-
        pla
        sta     wj
        pla
        sta     wb
@none:  rts

; Box X's (wb's) next row drawn, row wj of it: the flags of square row
; dy0 + 1 + wj, the masks of row dy0 + wj (the row behind the box's first
; to its last but for the rows past it), and the map's row dy0 + wj but
; the first time (rows dy0 + 1 to dy1 + 2), in the drawing's squares, west
; to east the squares dx0 to dx1 + 2 (+ 2): no character painted twice.
; Done, the box is emptied and wb is $FF.
piece:  stx     bi
        lda     dx1,x
        clc
        adc     #1
        sta     qx1
        adc     #3
        sta     pi1             ; (dx1 + 4)
        lda     dx0,x
        adc     #2
        sta     pi0
        lda     dy1,x
        adc     #1
        sta     wlast           ; dy1 + 1
        lda     dy0,x
        adc     wj
        sta     wrow            ; dy0 + wj
        tay
        iny
        cpy     wlast           ; flags, to row dy1 + 1
        beq     :+
        bcs     @nof
:       sty     qy0
        sty     qy1
        ldx     bi
        ldy     dx0,x
        iny
        sty     qx0
        jsr     flags
@nof:   ldy     wrow            ; masks, to row dy1 + 1
        cpy     wlast
        beq     :+
        bcs     @nom
:       sty     qy0
        sty     qy1
        ldx     bi
        lda     dx0,x
        sta     qx0
        jsr     masks
@nom:   lda     wj
        beq     :+
        lda     wrow
        sta     pr0
        sta     pr1
        jsr     paint
:       inc     wj
        ldx     bi
        lda     dy1,x           ; the last: dy1 + 2 - dy0
        clc
        adc     #2
        sec
        sbc     dy0,x
        cmp     wj
        bcs     @more
        lda     #$FF
        sta     dx0,x
        sta     dy0,x
        sta     wb
        lda     #0
        sta     dx1,x
        sta     dy1,x
@more:  rts

        .segment "ISOHI"        ; (the rest: HIGH has the room)

; The flags of the squares qx0-qx1 by qy0-qy1 but their masks (0).
flags:  lda     qy0
        sta     tmp3            ; y
@row:   ldx     tmp3
        lda     sqlo,x
        sta     ptr2
        lda     sqhi,x
        sta     ptr2+1
        dex                     ; ptr1: local[]'s row y - 1, less one, so
        txa                     ; that (ptr1),y is square y's
        lsr     a
        lsr     a
        clc
        adc     #>LOCAL
        sta     ptr1+1
        txa
        lsr     a
        ror     a
        ror     a
        and     #$C0
        sec
        sbc     #1
        sta     ptr1
        bcs     :+
        dec     ptr1+1
:       ldy     qx0
@col:   ldx     tmp3
        beq     @out            ; (round the level)
        cpx     #H - 1
        beq     @out
        cpy     #0
        beq     @out
        cpy     #W - 1
        beq     @out
        lda     (ptr1),y
        cmp     #T_MONSTER
        beq     @keeper
        cmp     #T_CHESTOPEN
        beq     @open
        sec
        sbc     #T_WALL
        cmp     #FTAB_N
        bcs     @rock
        tax
        lda     ftab,x
        bcc     @fog            ; (always: carry clear from the cmp)
@open:  lda     #DG_OPEN << 4 | 1
        bne     @fog
@keeper:
        lda     #DG_FLOOR << 4  ; (floor, which nobody walks onto)
        beq     @fog
@rock:  lda     #FROCK
@fog:   sta     tmp4            ; seen? (the level's square x-1, y-1)
        sty     tmp2
        ldx     tmp3
        dex
        stx     fy
        dey
        sty     fx
        jsr     bitof
        and     deep_fog,y
        beq     @dark
        lda     tmp4
        ldy     tmp2
        jmp     @put
@dark:  lda     tmp4            ; not: unseen, walked on as it is
        and     #1
        ora     #FUNSEEN
        ldy     tmp2
        jmp     @put
@out:   lda     #FUNSEEN
@put:   sta     (ptr2),y
        tya
        iny
        cmp     qx1
        bcc     @col
        lda     tmp3
        inc     tmp3
        cmp     qy1
        bcs     :+
        jmp     @row
:       rts

; The masks of the squares qx0-qx1 by qy0-qy1.
masks:  lda     qy0
        sta     tmp3            ; y
@row:   ldx     tmp3
        lda     sqlo,x
        sta     ptr2
        lda     sqhi,x
        sta     ptr2+1
        lda     sqlo+1,x        ; (past the last row: not read)
        sta     ptr3
        lda     sqhi+1,x
        sta     ptr3+1
        ldy     qx0
@col:   lda     #1              ; (x, y+1): off the level below
        ldx     tmp3
        cpx     #H - 1
        beq     :+
        lda     (ptr3),y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     talltab,x
:       sta     tmp2
        lda     #1              ; (x+1, y+1): off the level
        ldx     tmp3
        cpx     #H - 1
        beq     :+
        cpy     #W - 1
        beq     :+
        iny
        lda     (ptr3),y
        dey
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     talltab,x
:       sta     tmp4
        lda     tmp2
        asl     a
        ora     tmp4
        asl     a               ; (x, y+1) << 2 | (x+1, y+1) << 1
        sta     tmp4
        lda     (ptr2),y
        and     #$F9
        ora     tmp4
        sta     (ptr2),y
        tya
        iny
        cmp     qx1
        bcc     @col
        lda     tmp3
        inc     tmp3
        cmp     qy1
        bcc     @row
        rts

; Row y's glyphs (A) into the glyph row at ptr1 (ga or gb), square x at
; x + 2, as far as the squares being painted read (pi0 - 1 to pi1 + 1);
; unseen round the level, and the whole of it past the level's (y = H).
grow:   tax
        lda     sqlo,x
        sec
        sbc     #2              ; (ptr2),y: the square at y - 2
        sta     ptr2
        lda     sqhi,x
        sbc     #0
        sta     ptr2+1
        ldy     pi1
        iny
@g:     lda     #DG_UNSEEN
        cpx     #H
        bcs     @put            ; (row -1 is $FF)
        cpy     #2
        bcc     @put
        cpy     #W + 2
        bcs     @put
        lda     (ptr2),y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
@put:   sta     (ptr1),y
        dey
        cpy     pi0
        bcs     @g
        lda     #DG_UNSEEN      ; (and pi0 - 1: pi0 is 1 at least)
        cpx     #H
        bcs     :+
        cpy     #2
        bcc     :+
        lda     (ptr2),y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
:       sta     (ptr1),y
        rts

; The map's rows pr0-pr1 painted, the characters of squares pi0 - 2 to
; pi1 - 2 in each: map row yy has the ground of the squares' row yy - 1
; (ga), and row yy (gb) in front of it.
paint:  lda     pr0
        sta     yy
@prow:  lda     #<ga
        sta     ptr1
        lda     #>ga
        sta     ptr1+1
        lda     yy
        sec
        sbc     #1              ; (row -1: $FF, past the level)
        jsr     grow
        lda     #<gb
        sta     ptr1
        lda     #>gb
        sta     ptr1+1
        lda     yy
        jsr     grow
        lda     pi0             ; cc = H - yy + 2 * (pi0 - 1)
        sec
        sbc     #1
        asl     a
        clc
        adc     #H
        sec
        sbc     yy
        sta     cc
        ldx     yy              ; ptr3: the map's row + cc - 2
        clc
        adc     mlo,x
        sta     ptr3
        lda     mhi,x
        adc     #0
        sta     ptr3+1
        lda     ptr3
        sec
        sbc     #2
        sta     ptr3
        bcs     :+
        dec     ptr3+1
:       ldx     pi0
@cell:  lda     cc              ; the first, at column cc - 2
        cmp     #2
        bcc     @p1
        cmp     #MAPW + 2
        bcs     @p1
        ldy     ga - 1,x
        lda     t0lo,y
        sta     @t0 + 1
        lda     t0hi,y
        sta     @t0 + 2
        ldy     ga,x
        lda     mn,y
        clc
        adc     gb,x
        tay
@t0:    lda     _deep_tab,y     ; (its block patched in)
        ldy     #0
        sta     (ptr3),y
@p1:    lda     cc              ; the second, at cc - 1
        cmp     #1
        bcc     @next
        cmp     #MAPW + 1
        bcs     @next
        ldy     ga,x
        lda     t1lo,y
        sta     @t1 + 1
        lda     t1hi,y
        sta     @t1 + 2
        ldy     gb,x
        lda     mn,y
        clc
        adc     gb + 1,x
        tay
@t1:    lda     _deep_tab,y     ; (its block patched in)
        ldy     #1
        sta     (ptr3),y
@next:  clc
        lda     ptr3
        adc     #2
        sta     ptr3
        bcc     :+
        inc     ptr3+1
:       inc     cc
        inc     cc
        txa
        inx
        cmp     pi1
        bcc     @cell
        lda     yy
        inc     yy
        cmp     pr1
        bcs     :+
        jmp     @prow
:       rts

        .segment "LOADDR"       ; owdeep.lo's load address (cfg/c64-owdeep.cfg)
        .import __LOW_START__
        .addr   __LOW_START__
