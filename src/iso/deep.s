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
; void deep_squares(void) -- each square's flags (sq[]) from the level the
; generator left in local[] (src/lib/dungeon.c), a square of rock round
; it: its glyph (deep_data.inc's DG_*) in the top four bits, bit 0 if it
; is walked on (floor, the stairs, a chest; not the keeper's square, whose
; tile is T_MONSTER), and bits 1-2 which of the four masks hides a sprite
; on it (src/iso/deep_data.s's deep_masks): bit 2 if the square in front
; of it (x, y+1) stands up, bit 1 if the one in front and to the right
; (x+1, y+1) does (tools/mkdeep.py's masks()); off the level stands up.
;
; void deep_paint(void) -- the level's map (at $8080) painted from sq[]
; (tools/mkdeep.py, owiso.c's head): each character is deep_tab's for its
; parity, by the glyphs of the three squares that draw it, the one whose
; ground row it is on (x, y) and, for the first of the two characters a
; square has there, (x-1, y) and (x, y+1), for the second (x, y+1) and
; (x+1, y+1). Square (x, y) is depth d = H-1-y, its ground the map's row
; y+1, its two characters from column 2x+d. What no square draws, at the
; edges, is rock, as the table has it. ga and gb are the glyphs of rows
; y and y+1, square x at x+2, rock beyond the level.
;
; owiso.c has the sizes by number too (DEEP_W and the rest), and checks
; they agree.

        .export _deep_stack, _deep_squares, _deep_paint
        .importzp sp, ptr1, ptr2, ptr3, tmp1, tmp2, tmp3, tmp4
        .import _sq, _deep_tab
        .import __ONCE_RUN__, __ONCE_SIZE__
        .import __DSTACK_START__, __DSTACK_SIZE__

        .include "q4k/tiles.inc"
        .include "deep_data.inc"

DEEP_STACK = __DSTACK_START__ + __DSTACK_SIZE__
LOCAL   = $9800                 ; (cfg/c64-owdeep.cfg's _local)
DUN_W   = 48                    ; (q4k/game.h's)
DUN_H   = 32
W       = DUN_W + 2             ; the squares: a square of rock round
H       = DUN_H + 2
MAPW    = 2 * (W - 1) + (H - 1) + 3
MAPH    = H + 1
MAP     = $8000 + $80           ; (owiso.c's map: ISO_AT, after the header)
ROCK3   = 36 * DG_ROCK + 6 * DG_ROCK + DG_ROCK

        .assert __ONCE_RUN__ + __ONCE_SIZE__ <= $4000 - 4, lderror, "owdeep: MAIN runs into the four bytes cc65's startup pushes at its top"
        .assert MAPW < 256 - 3 && (MAPW & 1) = 0, error, "deep_paint counts a row's columns in a byte, two at a time"

        .segment "CODE"
_deep_stack:
        lda     #<DEEP_STACK
        sta     sp
        lda     #>DEEP_STACK
        sta     sp+1
        rts

        .segment "ISOHI"        ; (a level's start: nothing times)

; A tile's flags but the mask, from T_WALL (the dungeon's tiles are
; T_WALL to T_CHEST, and T_MONSTER); any other is rock.
FROCK   = DG_ROCK << 4
ftab:   .byte FROCK                             ; T_WALL
        .byte DG_FLOOR << 4 | 1                 ; T_FLOOR
        .byte FROCK
        .byte DG_DOWN << 4 | 1                  ; T_STAIRDN
        .byte DG_UP << 4 | 1                    ; T_STAIRUP
        .byte DG_CHEST << 4 | 1                 ; T_CHEST
FTAB_N  = * - ftab
        .assert T_FLOOR = T_WALL + 1 && T_STAIRDN = T_WALL + 3 && T_STAIRUP = T_WALL + 4 && T_CHEST = T_WALL + 5, error, "deep.s: the dungeon's tiles have moved"

; Whether a glyph stands up (DG_TALL's bits), by glyph.
talltab:
        .repeat 16, i
        .byte   (DG_TALL >> i) & 1
        .endrepeat

_deep_squares:
        lda     #<_sq           ; ptr2: sq's row y
        sta     ptr2
        lda     #>_sq
        sta     ptr2+1
        lda     #<(LOCAL - 64 - 1)  ; ptr1: local[]'s row y-1, less one,
        sta     ptr1                ; so that (ptr1),y is square y's
        lda     #>(LOCAL - 64 - 1)
        sta     ptr1+1
        lda     #0
        sta     tmp1            ; y
@row:   ldy     #W - 1
@col:   ldx     tmp1
        beq     @rock           ; (the rock round the level)
        cpx     #H - 1
        beq     @rock
        cpy     #0
        beq     @rock
        cpy     #W - 1
        beq     @rock
        lda     (ptr1),y
        cmp     #T_MONSTER
        beq     @keeper
        sec
        sbc     #T_WALL
        cmp     #FTAB_N
        bcs     @rock
        tax
        lda     ftab,x
        bcc     @put            ; (always: carry clear from the cmp)
@keeper:
        lda     #DG_FLOOR << 4  ; (floor, which nobody walks onto)
        beq     @put
@rock:  lda     #FROCK
@put:   sta     (ptr2),y
        dey
        bpl     @col
        jsr     next2
        clc
        lda     ptr1
        adc     #64
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       inc     tmp1
        lda     tmp1
        cmp     #H
        bne     @row

        ; The masks: ptr2 row y again, ptr3 row y+1.
        lda     #<_sq
        sta     ptr2
        lda     #>_sq
        sta     ptr2+1
        lda     #0
        sta     tmp1            ; y
@row2:  clc
        lda     ptr2
        adc     #W
        sta     ptr3
        lda     ptr2+1
        adc     #0
        sta     ptr3+1
        lda     #1
        sta     tmp2            ; (x+1, y+1) stands up: off the level
        ldy     #W - 1
@col2:  lda     #1              ; (x, y+1): off the level below
        ldx     tmp1
        cpx     #H - 1
        beq     :+
        lda     (ptr3),y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     talltab,x
:       sta     tmp3
        asl     a
        ora     tmp2
        asl     a               ; (x, y+1) << 2 | (x+1, y+1) << 1
        ora     (ptr2),y
        sta     (ptr2),y
        lda     tmp3            ; the next one west's (x+1, y+1)
        sta     tmp2
        dey
        bpl     @col2
        jsr     next2
        inc     tmp1
        lda     tmp1
        cmp     #H
        bne     @row2
        rts

next2:  clc                     ; ptr2 to sq's next row
        lda     ptr2
        adc     #W
        sta     ptr2
        bcc     :+
        inc     ptr2+1
:       rts

        .segment "BSS"
ga:     .res    W + 4
gb:     .res    W + 4
cc:     .res    1               ; the character's column + 2
yy:     .res    1               ; the map's row: squares' row yy - 1

        .segment "ISOHI"

m36:    .byte   0, 36, 72, 108, 144, 180
m6:     .byte   0, 6, 12, 18, 24, 30
        .assert DG_N = 6, error, "deep.s: m36 and m6 are for six glyphs"

_deep_paint:
        ; Rock, all of it: the table's for a character with rock on all
        ; three squares, by its parity, (column - d) & 1, d = H - row.
        lda     #<MAP
        sta     ptr1
        lda     #>MAP
        sta     ptr1+1
        lda     #0
        sta     yy
@frow:  lda     #H
        sec
        sbc     yy
        and     #1
        tax
        lda     _deep_tab + ROCK3
        ldy     _deep_tab + DG_N * DG_N * DG_N + ROCK3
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
        jsr     nextrow
        inc     yy
        lda     yy
        cmp     #MAPH
        bne     @frow

        ; The squares: row yy of the map has the characters of squares'
        ; row yy - 1, ga, below which is row yy, gb.
        lda     #DG_ROCK
        ldx     #W + 3
:       sta     gb,x
        dex
        bpl     :-
        lda     #<MAP
        sta     ptr1
        lda     #>MAP
        sta     ptr1+1
        lda     #<_sq
        sta     ptr2
        lda     #>_sq
        sta     ptr2+1
        lda     #0
        sta     yy
@prow:  ldx     #W + 3          ; ga = gb
:       lda     gb,x
        sta     ga,x
        dex
        bpl     :-
        lda     yy
        cmp     #H
        bcs     @rockrow
        ldy     #W - 1          ; gb = row yy's glyphs
:       lda     (ptr2),y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     gb + 2,y
        dey
        bpl     :-
        jsr     next2
        jmp     @cells
@rockrow:
        lda     #DG_ROCK        ; (below the level)
        ldx     #W + 3
:       sta     gb,x
        dex
        bpl     :-
@cells: lda     #H              ; square -1's column + 2: cc = H - yy
        sec
        sbc     yy
        sta     cc
        clc                     ; ptr3: its column, the map's row + cc - 2
        adc     ptr1
        sta     ptr3
        lda     ptr1+1
        adc     #0
        sta     ptr3+1
        lda     ptr3
        sec
        sbc     #2
        sta     ptr3
        bcs     :+
        dec     ptr3+1
:       ldx     #1              ; square x - 2 (from -1 to W)
@cell:  lda     cc              ; the first, at column cc - 2
        cmp     #2
        bcc     @p1
        cmp     #MAPW + 2
        bcs     @p1
        ldy     ga - 1,x
        lda     m36,y
        ldy     ga,x
        clc
        adc     m6,y
        adc     gb,x
        tay
        lda     _deep_tab,y
        ldy     #0
        sta     (ptr3),y
@p1:    lda     cc              ; the second, at cc - 1
        cmp     #1
        bcc     @next
        cmp     #MAPW + 1
        bcs     @next
        ldy     ga,x
        lda     m36,y
        ldy     gb,x
        clc
        adc     m6,y
        adc     gb + 1,x
        tay
        lda     _deep_tab + DG_N * DG_N * DG_N,y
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
        inx
        cpx     #W + 3
        bne     @cell
        jsr     nextrow
        inc     yy
        lda     yy
        cmp     #MAPH
        beq     :+
        jmp     @prow
:       rts

nextrow:
        clc                     ; ptr1 to the map's next row
        lda     ptr1
        adc     #MAPW
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       rts
