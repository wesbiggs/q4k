; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the fight's field in the oblique view: its picture,
; and the sprites cut where something stands in front of them.
;
; A field is painted as owdeep paints a dungeon level (src/iso/deep.s,
; tools/mkdeep.py): nothing on it stands more than a level, so each
; character of the picture is painted by three squares at most -- for an
; even one (counting from the square's own first column) the square west of
; the one whose ground the row is, that one and the one in front of it; for
; an odd one, that one, the one in front and the one in front and east --
; and a table, by the three squares' classes, gives the character. A field
; has up to six classes (what a square looks like: grass, a tree, a
; boulder, the black beyond the field), so each table is 216 entries, the
; classes a number in base G (their count) by FI_MGG and FI_MG. Everything
; but the code is the field's file's (tools/mkfields.py, which paints the
; same way in paint() and checks it against tools/mkiso.py's drawing):
;
;   FI_GRID   each square's class, a row of F_GW from x = -2, from y = -1,
;             0 (black) round the field. The fight's scatter changes it
;             before the picture is painted (fight.c's put()).
;   FI_POOLB  the blocks sprites are cut into (below)
;   FI_KEEP   which of a multicolour byte's bits a mask's nybble keeps
;   FI_MASKS  four masks, 16 bytes each (mkdeep.py's masks())
;   FI_MGG    a * G * G, by class;  FI_MG  b * G
;   FI_TA     2 if the class stands up, else 0;  FI_TB  1 or 0
;   FI_TAB0   the even characters' table;  FI_TAB1  the odd's
;
; The picture is 10 rows (a row above the back squares, for what stands up
; there, and the nine) of 39 characters from row F_OY, column F_OX; a
; character further west or east than any square reaches is character 0,
; solid black. Some 50,000 cycles, once a fight.
;
; The masks. A sprite on a square is hidden only by the two squares in front
; of it, (0,1) and (1,1), and only by whether each stands up: so one of
; four masks (0: nothing hidden) cuts it. Every plan (mux.s's mx_plan()),
; each of the party, their skins and the monsters that has something in
; front of it is copied, cut, into one of the POOL blocks, which the plan
; shows in its place; its own block is put back after (fp_back), so the
; fight never sees the copies. Its square is worked out from where it is,
; the nearest square while it steps. There are eleven blocks: one more
; wanting a mask is shown whole. The table's room is part of the pool, so
; nothing may be cut before the field is painted (fp_on).

        .export _fp_paint, _fp_skip, fp_cut, fp_back
        .import _vs_x, _vs_xh, _vs_y, _vs_ptr
        .importzp ptr1, ptr2, ptr3, tmp1, tmp2, tmp3, tmp4

FW      = 15                    ; include/q4k/fight.h's
FH      = 9
F_OY    = 4
F_OX    = 1
F_GW    = FW + 4
F_X0    = 24 + 8 * F_OX + 8 * (FH - 1) + 4
F_Y0    = 50 + 8 * F_OY - 2
INFO    = $4400
POOL    = INFO + 19             ; FI_POOLB ... (tools/mkfields.py's)
GRID    = INFO + 256
KEEP    = INFO + 465
MASKS   = INFO + 481
MGG     = INFO + 545
MG      = INFO + 551
TA      = INFO + 557
TB      = INFO + 563
TAB0    = INFO + 592
TAB1    = INFO + 808
PROWS   = FH + 1
PCOLS   = 2 * (FW - 1) + (FH - 1) + 3
        .assert F_OX + PCOLS <= 40, error, "paint.s: the picture is too wide"
NPOOL   = 11
V_FOE   = 4                     ; fight.c's V_*: the monsters' first,
V_SHOT  = 10                    ; the shot and the cursor (never cut),
V_SKIN  = 12                    ; the skins

        .segment "BSS"

_fp_skip: .res 1
fp_on:  .res 1                  ; painted: the pool is free
row:    .res 1
col:    .res 1
cut_n:  .res 1                  ; how many cut this plan, and who:
cut_v:  .res NPOOL
cut_src: .res NPOOL             ; ... and their own blocks

        .segment "CODE"

; ---------------------------------------------------------------------------
; void fp_paint(void) -- the picture, from FI_GRID.

_fp_paint:
        lda     #<($4000 + F_OY * 40 + F_OX)
        sta     ptr1
        lda     #>($4000 + F_OY * 40 + F_OX)
        sta     ptr1+1
        lda     #<GRID          ; the row's squares (y = row - 1) ...
        sta     ptr2
        lda     #>GRID
        sta     ptr2+1
        lda     #0
        sta     row
@row:   lda     row
        sec                     ; u = col + row - 5: the square's x + 2 is
        sbc     #5              ; u / 2, the parity u's lowest bit
        sta     tmp2
        lda     #0
        sta     col
@col:   lda     tmp2
        cmp     #2              ; (unsigned: west of x = -1 wraps high)
        bcc     @zero
        cmp     #2 * (FW + 2) + 2
        bcs     @zero
        lsr     a
        tay                     ; Y: x + 2
        bcs     @odd
        dey                     ; even: (x-1, y), (x, y), (x, y+1)
        lda     (ptr2),y
        tax
        lda     MGG,x
        sta     tmp1
        iny
        lda     (ptr2),y
        tax
        lda     MG,x
        clc
        adc     tmp1
        sta     tmp1
        tya
        adc     #F_GW
        tay
        lda     (ptr2),y
        adc     tmp1
        tax
        lda     TAB0,x
        jmp     @put
@odd:   lda     (ptr2),y        ; odd: (x, y), (x, y+1), (x+1, y+1)
        tax
        lda     MGG,x
        sta     tmp1
        tya
        clc
        adc     #F_GW
        tay
        lda     (ptr2),y
        tax
        lda     MG,x
        adc     tmp1
        sta     tmp1
        iny
        lda     (ptr2),y
        adc     tmp1
        tax
        lda     TAB1,x
        jmp     @put
@zero:  lda     #0
@put:   ldy     col
        sta     (ptr1),y
        inc     tmp2
        iny
        sty     col
        cpy     #PCOLS
        bne     @col
        lda     ptr1            ; the next row
        clc
        adc     #40
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       lda     ptr2
        clc
        adc     #F_GW
        sta     ptr2
        bcc     :+
        inc     ptr2+1
:       inc     row
        lda     row
        cmp     #PROWS
        beq     :+
        jmp     @row
:       sta     fp_on           ; (not 0)
        rts

; ---------------------------------------------------------------------------
; fp_cut -- mux.s's mx_plan(), first: each of the party, the monsters and
; the skins with something standing in front of it shown cut, from a pool
; block, as far as the pool goes. Uses everything.

fp_cut: lda     #0
        sta     cut_n
        lda     fp_on
        beq     @done
        ldx     #V_SKIN + 3
@v:     cpx     #V_SKIN - 1     ; (the cursor and the shot are never cut)
        bne     :+
        ldx     #V_SHOT - 1
:       txa
        sec
        sbc     #V_FOE
        cmp     _fp_skip        ; a big monster's top two
        bcc     @next
        lda     _vs_y,x
        beq     @next
        jsr     square
        bcs     @next
        tay
        lda     GRID + F_GW,y   ; (x, y+1) and (x+1, y+1)
        tay
        lda     TA,y
        sta     tmp1
        lda     tmp4
        tay
        lda     GRID + F_GW + 1,y
        tay
        lda     TB,y
        ora     tmp1
        beq     @next
        jsr     cut
        lda     cut_n
        cmp     #NPOOL
        beq     @done
@next:  dex
        bpl     @v
@done:  rts

; fp_back -- and last: their own blocks back.
fp_back:
        ldy     cut_n
        beq     @done
@b:     dey
        ldx     cut_v,y
        lda     cut_src,y
        sta     _vs_ptr,x
        tya
        bne     @b
@done:  rts

; The square sprite X stands on, nearest, as its place in FI_GRID: in A and
; tmp4, carry clear; carry set if it is off the field. X kept.
square: lda     _vs_y,x         ; y = (vs_y - F_Y0 + 4) / 8
        sec
        sbc     #F_Y0 - 4
        cmp     #FH * 8
        bcs     @off            ; (above the field wraps high)
        lsr     a
        lsr     a
        lsr     a
        sta     tmp3            ; y
        asl     a
        asl     a
        asl     a               ; x = (vs_x + 256 vs_xh - F_X0 + 8y + 8) / 16
        clc
        adc     _vs_x,x
        sta     tmp1
        lda     _vs_xh,x
        adc     #0
        sta     tmp2
        lda     tmp1
        sec
        sbc     #<(F_X0 - 8)
        sta     tmp1
        lda     tmp2
        sbc     #>(F_X0 - 8)
        bcc     @off            ; west of x = 0
        lsr     a
        ror     tmp1
        lsr     a
        ror     tmp1
        lsr     a
        ror     tmp1
        lsr     a
        bne     @off
        lda     tmp1
        ror     a               ; x
        cmp     #FW + 1         ; (x = 15: a side's way out, stepping off)
        bcs     @off
        sta     tmp1
        lda     tmp3            ; y * 19 + x + 2, from (-2, -1): y * 16 +
        asl     a               ; y * 2 + y + x + F_GW + 2
        asl     a
        asl     a
        asl     a
        adc     tmp3
        adc     tmp3
        adc     tmp3
        adc     tmp1
        adc     #F_GW + 2
        sta     tmp4
        clc
        rts
@off:   sec
        rts

; Sprite X cut by mask A (1-3) into the next pool block. X kept.
cut:    asl     a               ; the mask: MASKS + 16 A
        asl     a
        asl     a
        asl     a
        adc     #<MASKS
        sta     ptr3
        lda     #>MASKS
        adc     #0
        sta     ptr3+1
        ldy     cut_n
        txa
        sta     cut_v,y
        lda     _vs_ptr,x
        sta     cut_src,y
        jsr     block           ; from: ptr1
        sta     ptr1
        sty     ptr1+1
        ldy     cut_n
        lda     POOL,y
        sta     _vs_ptr,x
        jsr     block           ; to: ptr2
        sta     ptr2
        sty     ptr2+1
        inc     cut_n
        stx     tmp4
        ldx     #0              ; X: the mask's row; Y: the byte
        ldy     #0
@row:   stx     tmp3
        txa
        tay                     ; (ptr3),y: the row's mask
        lda     (ptr3),y
        sta     tmp1
        txa                     ; Y = 3 * row
        asl     a
        adc     tmp3
        tay
        lda     tmp1
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     (ptr1),y
        and     KEEP,x
        sta     (ptr2),y
        iny
        lda     tmp1
        and     #15
        tax
        lda     (ptr1),y
        and     KEEP,x
        sta     (ptr2),y
        iny
        lda     (ptr1),y
        sta     (ptr2),y
        ldx     tmp3
        inx
        cpx     #16
        bne     @row
        ldy     #48             ; the rows below the mask's, as they are
:       lda     (ptr1),y
        sta     (ptr2),y
        iny
        cpy     #63
        bne     :-
        ldx     tmp4
        rts

; Block A's address in bank 1: A low, Y high.
block:  pha
        lsr     a
        lsr     a
        ora     #$40
        tay
        pla
        ror     a               ; (bit 1 into the carry, then bits 0-1 up)
        ror     a
        ror     a
        and     #$C0
        rts
