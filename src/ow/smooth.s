; SPDX-License-Identifier: GPL-3.0-or-later
; q4k -- smooth scrolling over a multicolour tile map, double buffered.
;
; The open world (src/ow/engine.c) walks Keldmarch and sails the sea with the
; camera moving a pixel or two a frame instead of a square at a time. This
; is its engine, assembled twice: OW_REU = 1 for OW-REU, which scrolls
; through the REU, and 0 for OW-CPU, which does it all with the CPU.
;
; VIC bank 1 ($4000-$7FFF), which has no character ROM image in it:
;
;   $4000  screen A          $4800  the character set (multicolour)
;   $4400  screen B          $5000  sprite blocks 64-73 (the hero as each
;                                   class, the villager, the ship)
;
; The map is a square's tile code per byte, 64 by 64, at WORLD (the
; generator's home, copied out of the vault). Every square is a metatile of
; 2x2 characters (src/lib/ow_data.s, from assets/overworld.txt), so the
; screen's 40x25 characters are 20x12.5 squares. World coordinates in
; characters are biased by 64 -- the map's 128 characters sit at 64-191 --
; so that the sea around it is still a byte, and anything outside is sea.
;
; Edges, where one terrain meets another. SHORE, beside WORLD, has a byte
; for each square: a bit for each of its eight neighbours that gives it an
; edge (sm_shores works it out when the land is built: bit 0 north, then
; clockwise). Water's edges are beaches, where land is; grass's only a
; headland, a quarter with sea beside and above (or below) it rounding its
; corner off with sand; and sand, forest, mountain and swamp fray where they
; meet open ground (assets/overworld.txt says which). Each quarter of a
; water square looks only at the three neighbours on its own corner -- the
; one beside it, the one above or below, and the diagonal -- and, through
; ow_qvar, picks an edge: a strip, an inside corner where both sides are
; edges, or a small outside corner where only the diagonal is; ow_blend
; has the character for each metatile, quarter and edge. So an edge of any
; shape is a few characters, and costs a lookup more.
;
; How a scroll works. The VIC's fine scroll ($D016/$D011 bits 0-2) moves the
; picture up to seven pixels; past that, every character has to move one
; place. That is a thousand bytes of screen and a thousand of colour RAM,
; more than a frame can rewrite without the beam catching it half done. So:
;
;  - The screen is double buffered. While the front one is shown, the back
;    one is built as the front moved a character in the direction of travel
;    (sm_build: a straight copy, then the one new row or column from the map).
;    The C side does that in the frames between, well ahead of need.
;  - On the frame the fine scroll wraps, the raster interrupt (line 252, in
;    the bottom border) sets the new fine scroll, points $D018 at the other
;    screen, and rewrites colour RAM top down from the new screen. Colour RAM
;    cannot be double buffered -- there is one, at $D800 -- but it does not
;    have to be: each character has its own colour (ow_chcol), so colour RAM
;    is a function of the screen, and the copy, started in the border, stays
;    ahead of the beam all the way down (about 570 cycles a row against the
;    beam's 504; it starts some twelve rows ahead).
;  - Nothing is ever drawn into the screen being shown.
;
; Movement is a square at a time, as in the game, so the direction of each
; character shift is known when the step begins. At rest the camera sits four
; pixels into a character (fine scroll 3, the VIC's default), so that a step
; either way reaches its first wrap two frames in at two pixels a frame: time
; enough to build the back screen first.
;
; The interrupt chains to the KERNAL's ($EA31) for the keyboard and the clock,
; with the CIA's timer interrupt turned off: one interrupt a frame, at a
; known line. It uses no zero page.

        .export _sm_init, _sm_draw_all, _sm_shores, _sm_build, _sm_shift, _sm_edge, _sm_edge_row, _sm_edge_col, _sm_commit
        .export _sm_sprite, _sm_animate, _sm_show
        .export _sm_shores_rect
        .export _sm_vcopy, _vc_src, _vc_dst, _vc_n, _vc_sstep, _vc_dstep
        .import vault_enter, vault_leave
        .import ow_tune_irq, gen_on, gen_preempt
        .export _sm_sh_x0, _sm_sh_y0, _sm_sh_x1, _sm_sh_y1
        .export _sm_mk_x0, _sm_mk_x1, _sm_mk_y, _sm_mk_n, _sm_marked
        .export _sm_mark, _sm_unmark, _sm_patch
        .export _sm_ox, _sm_oy, _sm_fx, _sm_fy, _sm_front, _sm_frame
        .export _sm_colend, _sm_irqline, _sm_irqend, _sm_splitline
        .export _sm_say_raw, _sm_ink, _sm_text_clear, _sm_guard, sm_guard
        .export _sm_rows, _sm_npclim, _sm_scdir     ; (stlow.s: the window)
        .export _sm_quit

        .import ow_qvar, ow_rnd, ow_sprites, ow_nsprites, ow_font
        .import _ow_spr1, _ow_spr2
        .export _sm_tileset, _sm_blank
        .export _sm_npcs, _sm_npc_n, _sm_npc_x, _sm_npc_y, _sm_tunic, _sm_skin
        .export _sm_npc_ox, _sm_npc_oy, _sm_npc_ptr, _sm_npc_col, _sm_sproff
        .export _sm_vx, _sm_vxh, _sm_vy, _sm_mxdrops   ; (for tests)
        .export _sm_mxwant
        .importzp ptr1, ptr2, ptr3, ptr4, sp, sreg, tmp1, tmp2, tmp3, tmp4
        .export _sm_stack

SCRA     = $4000
SCRB     = $4400
CHARS    = $4800
SPRITES  = $5000
SPRBLOCK = (SPRITES & $3FFF) / 64
SKINS    = $7E80                ; the leader's skin, two frames (engine.c
SKINBLOCK = (SKINS & $3FFF) / 64 ; copies them from ow_skins): sprite 7
WORLD    = $B000                ; 64x64, page aligned
SHORE    = $A000                ; the same, for water: land round it (below)
; sm_shores_rect's rises, in cc65's scratch (the caller is C): a code at
; or past thr is lower; the square's column and those either side; and the
; rise's mask as it is made
thr      = sreg
ycol     = tmp2
yl       = tmp3
yr       = tmp4
rmask    = tmp1
D018_A   = ((SCRA & $3FFF) / $400) * 16 + ((CHARS & $3FFF) / $800) * 2
D018_B   = ((SCRB & $3FFF) / $400) * 16 + ((CHARS & $3FFF) / $800) * 2
IRQLINE  = 252
; The text window (sm_say): the map is rows 0-21 of the screens, and rows
; 22 and 23 are two lines of text that stay put while the map scrolls. See
; "The text window", below the interrupt. Or, with the window hidden (SPACE,
; stlow.s), no split and the map on all 25 rows: _sm_rows says which, and
; everything that draws, shifts or colours the map reads it. MAPROWS is the
; window's; the unrolled copies are the window's too, and the full screen's
; last three rows are a loop after them (colour_tail) or patched in (the
; shift's).
MAPROWS  = 22
ALLROWS  = 25
MAPLEN   = MAPROWS * 40
TEXTROW  = 22
SPLITLINE = $DC                 ; ECM on, fine scroll 7: the map ends
SPLIT_YS  = (SPLITLINE + 1) & 7 ; the fine scroll whose bad line is that write
SPLIT_BAD = SPLITLINE & 7       ; and the one whose bad line is the split's
SPLIT_EARLY = 3                 ; the split is asked for this early, and
SPLIT_DLY  = 8                  ; waits to the end of SPLITLINE:
SPLIT_DBAD = 1                  ; the bad line's stolen cycles are most of it
        .assert (SPLIT_YS & 2) = 0, error, "irq_text tells SPLIT_YS from 7 by bit 1"
TEXTLINE  = $E3                 ; the text's interrupt: three lines early,
TEXTWAIT  = $E5                 ; since it takes most of a line to get to
                                ; its write, which waits for $E5 to pass
FONT     = $A0                  ; the text's characters: screen codes 0-$5F

; The REU (a 1700/1750, or one emulated: VICE's, a TeensyROM's), at $DF00.
REU_STATUS = $DF00
REU_CMD    = $DF01              ; $90 + type: execute now, no $FF00 trigger
REU_C64    = $DF02              ; and $DF03
REU_ADDR   = $DF04              ; and $DF05, $DF06 the bank
REU_LEN    = $DF07              ; and $DF08
REU_IMASK  = $DF09
REU_ACTL   = $DF0A
STASH      = $90                ; C64 to REU
FETCH      = $91                ; REU to C64
REU_SCREEN = $0000              ; where a front screen is stashed to shift
REU_COLOUR = $0400              ; and its colour RAM
TBASE    = $60
        .assert (TBASE & 63) = 32, error, "loadrow's quick way needs it"
BIAS     = 64                   ; world characters: the map is 64-191

; Each character's colour RAM value, which the flip's colour copy looks up a
; thousand times: on a page of its own, or most of those cross one, which
; is a cycle each and more than NTSC has to spare. (Not cleared: the tile
; set writes it.)
        .segment "ALIGNBSS"
        .align  256
ow_chcol:   .res 256

        .segment "BSS"

; The tile set in use: what sm_tileset() unpacks from a set's blob (see
; tools/mkoverworld.py). Everything that draws reads these.
ts_bg:      .res 1              ; the three shared colours
ts_mc1:     .res 1
ts_mc2:     .res 1
ts_nchars:  .res 1              ; 0 is 256
ow_nwater:  .res 1              ; water character pairs to animate
ts_nmt:     .res 1              ; metatiles
ow_water:   .res 16             ; those pairs
ow_mt0:     .res 64             ; each tile code's metatile ($60 + index) ...
ow_mt1:     .res 64             ; ... and its variant's
        .export ow_nflag, ow_bsel, ow_binv   ; (for tests)
ow_nflag:   .res 64             ; what it is to its neighbours
ow_bsel:    .res 64             ; which of their flags give it an edge ...
ow_binv:    .res 64             ; ... set or clear
ow_chq:     .res 128            ; each metatile's characters, 32 a quarter
ow_blend:   .res 512            ; and its edges', 16 a metatile
den:        .res 1              ; $10, or 0 while the screen is blanked

; People: up to seven over the map, at squares (biased, like the hero's),
; placed from the camera the next frame shows (sm_npcs) and given the VIC's
; sprites 3-6 by the multiplexer ("The viewport's corners", by the
; interrupt), so they move with the map. Sprite 7 is the hero's skin,
; hi-res, standing on the hero (sprite 0) while on foot.
_sm_tunic:  .res 1              ; the hero's colour: the leader's (G->tunic)
_sm_skin:   .res 1              ; and their skin's
skin_on:    .res 1              ; $80 while sprite 7 is shown, or 0
_sm_npc_n:  .res 1
_sm_npc_x:  .res 7
_sm_npc_y:  .res 7
_sm_npc_ox: .res 7              ; and pixels from there, signed (a roaming
_sm_npc_oy: .res 7              ; monster gliding from square to square)
spr_ready:  .res 1              ; a new plan for the interrupt to take up
camx:       .res 2              ; the camera, in pixels
camy:       .res 2
cnlo:       .res 1              ; copyn's count
cnhi:       .res 1

_sm_ox:     .res 1              ; the front screen's top left, in characters
_sm_oy:     .res 1
_sm_fx:     .res 1              ; how far into it the camera is, 0-7
_sm_fy:     .res 1
_sm_front:  .res 1              ; 0: screen A is shown, 1: B
_sm_frame:  .res 1              ; counts the interrupts
_sm_colend: .res 1              ; the raster line the last colour copy ended on
_sm_irqline: .res 1             ; the line the interrupt began on
_sm_irqend: .res 1              ; and ended on
_sm_splitline: .res 1           ; the latest line a split's write came in
irqstep:    .res 1              ; 0 the flip's next, 1 the split's, 2 the
                                ; text's, 3 the events'
_sm_ink:    .res 1              ; sm_say's colour

built_dir:  .res 1              ; the way the back screen was built
.if OW_REU
built_reu:  .res 1              ; the back screen was built through it
sm_fromreu = built_reu
.else
sm_fromreu: .res 1              ; (nothing reads it)
.endif
.if OW_REU
r_c64:      .res 2              ; reu_go's arguments
r_addr:     .res 2
r_len:      .res 2
pendreu:    .res 1              ; the flip's colour comes from the REU
.endif
pend16:     .res 1              ; what the interrupt writes next
pend11:     .res 1
pend18:     .res 1
pendswap:   .res 1

cx:         .res 1              ; char_at's arguments and workings
cy:         .res 1
sm_cx       = cx
sm_cy       = cy
tx:         .res 1
ty:         .res 1
qofs:       .res 1
vtmp:       .res 1
bmask:      .res 1
mtv:        .res 1
sy:         .res 1              ; sm_shores' workings
dmask:      .res 1
inv:        .res 1
sel:        .res 1
_sm_sh_x0:  .res 1              ; the squares sm_shores_rect does
_sm_sh_y0:  .res 1
_sm_sh_x1:  .res 1
_sm_sh_y1:  .res 1
xend:       .res 1              ; sm_shores_rect's last flag index
_vc_src:    .res 2              ; sm_vcopy's arguments
_vc_dst:    .res 2
_vc_n:      .res 1
_vc_sstep:  .res 1
_vc_dstep:  .res 1
_sm_mk_x0:  .res 1              ; sm_mark's squares
_sm_mk_x1:  .res 1
_sm_mk_y:   .res 1
_sm_mk_n:   .res 1
_sm_marked: .res 1              ; how many rows have squares marked
mk_lo:      .res 64             ; each of the window's rows' marked squares,
mk_hi:      .res 64             ; from one to another ($FF: none)
mk_row:     .res 1              ; the row sm_patch did last
pt_r:       .res 1              ; its workings: the character row,
pt_c0:      .res 1              ; the columns,
pt_c1:      .res 1
pt_n:       .res 1              ; how many squares,
pt_ox:      .res 1              ; the screen's top left,
pt_oy:      .res 1
pt_back:    .res 1              ; and which screen (sm_patch's argument)
pt_two:     .res 1
pt_col:     .res 40             ; a row's colours, for the back screen
above:      .res 66             ; sm_shores' rows of flags
cur:        .res 66
below:      .res 66
cnt:        .res 1
dir:        .res 1
sc_front:   .res 1              ; what shiftcopy is patched for, with ...
backhi:     .res 1

        .segment "CODE"

; ---------------------------------------------------------------------------
; The character at world position (cx, cy), in A. Clobbers X, Y, ptr2.

char_at:
sm_char_at:
        lda     cy
        lsr     a
        sta     ty
        lda     #0
        rol     a               ; the row within the square
        sta     qofs
        lda     cx
        lsr     a
        sta     tx
        lda     qofs
        rol     a               ; quadrant: row * 2 + column
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        sta     qofs            ; * 32, the quadrant's table in ow_chq

        lda     ty              ; WORLD is a window that wraps: no edge
        and     #63
        tay
        lda     tx
        and     #63
        ora     rowlo,y
        sta     ptr2
        lda     rowhi,y
        sta     ptr2+1
        ldy     #0
        lda     (ptr2),y
        tax
        lda     ptr2+1          ; and what is round it, from SHORE
        sec
        sbc     #>(WORLD - SHORE)
        sta     ptr2+1
        lda     (ptr2),y
        sta     bmask
        txa
        sec
        sbc     #TBASE
        and     #63
        tax

        ldy     ty              ; the variant, from a hash of the square
        lda     ow_rnd,y
        clc
        adc     tx
        tay
        lda     ow_rnd,y
        lsr     a
        bcs     @v1
        lda     ow_mt0,x
        bcc     @mt             ; always
@v1:    lda     ow_mt1,x
@mt:    sta     mtv

        ldy     bmask           ; an edge on this quarter's corner?
        beq     @plain
        lda     qofs
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     #>ow_qvar
        sta     ptr2+1
        lda     #<ow_qvar
        sta     ptr2
        lda     (ptr2),y        ; which edge, 1-4, from ow_qvar[q][mask]
        beq     @plain
        tax
        tya                     ; a rise's (all four diagonals set, and
        and     #$AA            ; more: sm_shores_rect)? The set's last
        cmp     #$AA            ; metatile's edges, but plain where only
        bne     @edge           ; the diagonal is lower
        cpy     #$AA
        beq     @edge
        cpx     #4
        beq     @plain
        ldy     ts_nmt
        dey
        sty     mtv
@edge:  txa
        sec
        sbc     #1
        sta     vtmp
        lda     qofs
        lsr     a
        lsr     a
        lsr     a               ; quarter * 4
        ora     vtmp
        tay
        lda     mtv             ; ow_blend + metatile * 16
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     vtmp            ; (its high byte's part)
        lda     mtv
        asl     a
        asl     a
        asl     a
        asl     a
        clc
        adc     #<ow_blend
        sta     ptr2
        lda     vtmp
        adc     #>ow_blend
        sta     ptr2+1
        lda     (ptr2),y
        rts

@plain: lda     mtv
        ora     qofs
        tax
        lda     ow_chq,x
        rts

; ---------------------------------------------------------------------------
; void sm_shores(void) -- SHORE from WORLD (see the top): for each square
; that takes edges (ow_bsel), a bit for each neighbour that makes one,
; north first and then clockwise. Three rows of neighbour flags (ow_nflag)
; roll down the map, so every neighbour is a load, a mask and a rotate.
; WORLD is a window that wraps both ways, row 63 beside row 0 and column 63
; beside column 0, so the flags wrap too. Only the columns asked for, and one either side, are read.

; Row A of the map as flags into `below`, columns sm_sh_x0 - 1 to sm_sh_x1
; + 1 (at index column + 1). A is $FF for the row above row 0 and 64 for
; the one below row 63: rows 63 and 0.
loadrow:
        and     #63
        tay
        lda     rowlo,y
        sta     ptr3
        lda     rowhi,y
        sta     ptr3+1
        ldy     _sm_sh_x0       ; no column wrapped: the
        beq     @slow           ; quick way, with the column in Y and
        lda     xend            ; the index (the column + 1) from it
        cmp     #65
        bcs     @slow
        dey
@fast:  lda     (ptr3),y
        eor     #TBASE & $3F    ; = (code - TBASE) & 63, since TBASE is
        and     #63             ; 32 more than a multiple of 64
        tax
        lda     ow_nflag,x
        sta     below+1,y
        iny
        cpy     xend
        bne     @fast
        rts
@slow:  ldx     _sm_sh_x0       ; the index: the column + 1
@col:   txa
        sec
        sbc     #1              ; the column: -1 ($FF) to 64,
        and     #63             ; wrapped
        tay
        lda     (ptr3),y
        sec
        sbc     #TBASE
        and     #63
        tay
        lda     ow_nflag,y
        sta     below,x
        cpx     xend
        beq     @done
        inx
        jmp     @col
@done:  rts

; above = cur, cur = below, for the columns in hand.
roll:   ldx     _sm_sh_x0
:       lda     cur,x
        sta     above,x
        lda     below,x
        sta     cur,x
        cpx     xend
        beq     :+
        inx
        bne     :-
:       rts

_sm_shores:
        lda     #0              ; all of it
        sta     _sm_sh_x0
        sta     _sm_sh_y0
        lda     #63
        sta     _sm_sh_x1
        sta     _sm_sh_y1
; void sm_shores_rect(void) -- the same for the squares sm_sh_x0-x1 by
; sm_sh_y0-y1 only (x0 <= x1, y0 <= y1): a column or row the overworld's
; window has just taken in, and a square round it. The rest is left as it was.
_sm_shores_rect:
        lda     _sm_sh_x1
        clc
        adc     #2
        sta     xend
        lda     _sm_sh_y0       ; the row above the first ...
        sec
        sbc     #1
        jsr     loadrow
        jsr     roll            ; ... into `cur`, to move up into `above`
        lda     _sm_sh_y0       ; and the first, to move up into `cur`
        sta     sy
        jsr     loadrow

@row:   jsr     roll
        lda     sy              ; the row below, into `below`
        clc
        adc     #1
        jsr     loadrow
        ldy     sy              ; the row above's, for the rises
        dey                     ; (wrapped; ptr3 is the row below's, from
        tya                     ; loadrow)
        and     #63
        tay
        lda     rowlo,y
        sta     ptr4
        lda     rowhi,y
        sta     ptr4+1
        ldy     sy              ; this row's: WORLD and SHORE + y * 64
        lda     rowlo,y
        sta     ptr1
        sta     ptr2
        lda     rowhi,y
        sta     ptr1+1
        sec
        sbc     #>(WORLD - SHORE)
        sta     ptr2+1

        ldy     _sm_sh_x1
@col:   lda     (ptr1),y        ; what makes an edge on this square
        cmp     #$E0            ; a rise? Not on the lowest level, ...
        bcs     @code
        tax
        and     #$3E            ; ... only on grass and forest ($60, $61
        cmp     #$20            ; and a level's, src/lib/elev.s) ...
        bne     @nat
        txa                     ; Lower is a code at or past the next
        and     #$C0            ; level's: $A0 for the highest, $E0 for
        adc     #$5F            ; the middle (C is set: + $60)
        sta     thr
        sty     ycol
        iny
        tya
        and     #63
        sta     yr
        dey
        dey
        tya
        and     #63
        sta     yl
        ldy     ycol            ; the mask's bits as an edge's, north first
        lda     (ptr4),y        ; and clockwise, but each diagonal set:
        cmp     thr             ; a rise's corner never needs it (it is
        ror     rmask           ; plain where only the diagonal is lower),
        sec                     ; and so char_at tells a rise's from an
        ror     rmask           ; edge's (whose are made never all set,
        ldy     yr              ; below, but for one of only diagonals,
        lda     (ptr1),y        ; which a rise's with none lower is, and
        cmp     thr             ; which goes the edge's way)
        ror     rmask
        sec
        ror     rmask
        ldy     ycol
        lda     (ptr3),y
        cmp     thr
        ror     rmask
        sec
        ror     rmask
        ldy     yl
        lda     (ptr1),y
        cmp     thr
        ror     rmask
        sec
        ror     rmask
        ldy     ycol
        lda     rmask
        cmp     #$AA
        beq     @nat
        jmp     @store
@nat:   lda     (ptr1),y
@code:  eor     #TBASE & $3F    ; (code - TBASE) & 63
        and     #63
        tax
        lda     ow_bsel,x
        bne     :+
        jmp     @store          ; nothing does (A is 0)
:       sta     sel             ; which of a neighbour's flags ...
        lda     ow_binv,x
        sta     inv             ; ... and whether set or clear
        tya
        tax
        inx                     ; the flags' index for this square
        lda     inv             ; most squares have no edge: all eight
        bne     @all            ; neighbours at once first
        lda     above-1,x       ; (an edge where a flag is set: none is?)
        ora     above,x
        ora     above+1,x
        ora     cur-1,x
        ora     cur+1,x
        ora     below-1,x
        ora     below,x
        ora     below+1,x
        and     sel
        bne     @each
        jmp     @store          ; (A is 0)
@all:   lda     above-1,x       ; (an edge where one is clear: all set?)
        and     above,x
        and     above+1,x
        and     cur-1,x
        and     cur+1,x
        and     below-1,x
        and     below,x
        and     below+1,x
        and     sel
        beq     @each
        lda     #0
        jmp     @store
@each:  lda     above,x         ; north
        and     sel
        cmp     #1
        ror     dmask
        lda     above+1,x       ; north east
        and     sel
        cmp     #1
        ror     dmask
        lda     cur+1,x         ; east
        and     sel
        cmp     #1
        ror     dmask
        lda     below+1,x       ; south east
        and     sel
        cmp     #1
        ror     dmask
        lda     below,x         ; south
        and     sel
        cmp     #1
        ror     dmask
        lda     below-1,x       ; south west
        and     sel
        cmp     #1
        ror     dmask
        lda     cur-1,x         ; west
        and     sel
        cmp     #1
        ror     dmask
        lda     above-1,x       ; north west
        and     sel
        cmp     #1
        ror     dmask
        lda     dmask
        eor     inv
        sta     dmask           ; no diagonal where a side beside it is
        and     #$55            ; set, which makes no difference to the
        asl     a               ; edge (ow_qvar) but that no edge's has
        eor     #$FF            ; all four, as a rise's has (above)
        and     dmask
@store: sta     (ptr2),y
        cpy     _sm_sh_x0
        beq     :+
        dey
        jmp     @col
:       lda     sy              ; the last row?
        cmp     _sm_sh_y1
        bne     :+
        rts
:       inc     sy
        jmp     @row

; void sm_stack(void) -- the C stack to the tape buffer, down from $0400:
; MAIN, at whose top cc65 starts it, is full. Called first thing.
; Until it does, the stack is cc65's, at MAIN's top, where the startup has
; already pushed main()'s argc and argv (four bytes below $4000): MAIN must
; stop short of them, or they land on its last code. (The linker says so.)
        .import __MAIN_LAST__
        .assert __MAIN_LAST__ < $4000 - 4, lderror, "MAIN runs into the four bytes cc65's startup pushes at its top (sm_stack)"
_sm_stack:
        lda     #<$0400
        sta     sp
        lda     #>$0400
        sta     sp+1
        rts

; A row of 40 from (cx, cy) into ptr1.
fill_row:
        lda     #0
        sta     cnt
@l:     jsr     char_at
        ldy     cnt
        sta     (ptr1),y
        inc     cx
        iny
        sty     cnt
        cpy     #40
        bne     @l
        rts

; A column of the map's rows from (cx, cy) down into ptr1.
fill_col:
        lda     _sm_rows
        sta     cnt
@l:     jsr     char_at
        ldy     #0
        sta     (ptr1),y
        inc     cy
        lda     ptr1
        clc
        adc     #40
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       dec     cnt
        bne     @l
        rts

; ---------------------------------------------------------------------------
; Colour RAM from a screen: four bytes a pass, ten passes a row, row by row
; from the top so the beam never overtakes it. About 570 cycles a row. The
; map's rows only: the text's colours are its own (sm_say).

.macro COLCOPY scr
        .local row
        .repeat MAPROWS, R
        ldx     #9
:
        .repeat 4, K
        ldy     scr + R*40 + K*10, x
        lda     ow_chcol, y
        sta     $D800 + R*40 + K*10, x
        .endrep
        dex
        bpl     :-
        .endrep
.endmacro

.if !OW_REU
colour_a:
        COLCOPY SCRA
        jmp     colour_tail_a
colour_b:
        COLCOPY SCRB
        jmp     colour_tail_b

; The full screen's last three rows, after the window's: a loop, nothing
; in a hurry, for either screen. Nothing with the window up.
        .segment "HICODE"
colour_tail_a:
        ldy     #>SCRA
        .byte   $2C             ; (skips the next ldy)
colour_tail_b:
        ldy     #>SCRB
        lda     _sm_rows
        cmp     #MAPROWS
        beq     @done
        tya                     ; the three loads' pages: the screen's
        ora     #>(MAPROWS * 40)
        sta     @r0 + 2
        sta     @r1 + 2
        sta     @r2 + 2
        ldx     #39             ; a column of all three a pass: nearly
@r0:    ldy     SCRA + 22 * 40, x       ; as quick as unrolled
        lda     ow_chcol, y
        sta     $D800 + 22 * 40, x
@r1:    ldy     SCRA + 23 * 40, x
        lda     ow_chcol, y
        sta     $D800 + 23 * 40, x
@r2:    ldy     SCRA + 24 * 40, x
        lda     ow_chcol, y
        sta     $D800 + 24 * 40, x
        dex
        bpl     @r0
@done:  rts
        .assert MAPROWS = 22 && ALLROWS = 25, error, "colour_tail's rows"
        .assert >(SCRA + 24 * 40 + 39) = >(SCRA + 22 * 40), error, "colour_tail page"
        .segment "CODE"
.else
; OW-REU colours a flip from the REU, and needs a copy from the screen only
; for a redraw (sm_draw_all, wfog.s's): one copy will do, made to read
; whichever screen that is by colour_for, in the main loop, beforehand.
colour_a:
        COLCOPY SCRA
CC_ROW = 2 + 4 * 9 + 3          ; a row's code: ldx, four ldy-lda-sta, dex, bpl
        .assert * - colour_a = MAPROWS * CC_ROW, error, "colour_for's layout"
        lda     _sm_rows        ; the full screen's last three rows: a loop
        cmp     #MAPROWS
        beq     :+
        ldx     #(ALLROWS - MAPROWS) * 40 - 1
cc_tail: ldy    SCRA + MAPROWS * 40, x
        lda     ow_chcol, y
        sta     $D800 + MAPROWS * 40, x
        dex
        bpl     cc_tail
:       rts

; colour_a, made to read the screen whose page is in A: the high byte of
; each of its hundred ldy's, flipped if it reads the other one. About 2K
; cycles, when it does. Clobbers X, Y and ptr1.
colour_for:
        cmp     cc_page
        beq     @done
        sta     cc_page
        lda     #<(colour_a + 4)
        sta     ptr1
        lda     #>(colour_a + 4)
        sta     ptr1+1
        lda     cc_tail+2       ; (and the tail's)
        eor     #(>SCRA) ^ (>SCRB)
        sta     cc_tail+2
        ldx     #MAPROWS
@row:   ldy     #0
@ldy:   lda     (ptr1),y
        eor     #(>SCRA) ^ (>SCRB)
        sta     (ptr1),y
        tya
        clc
        adc     #9
        tay
        cpy     #36
        bne     @ldy
        lda     ptr1
        clc
        adc     #CC_ROW
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       dex
        bne     @row
@done:  rts

        .segment "DATA"
cc_page: .byte  >SCRA           ; the screen colour_a reads
        .segment "CODE"
.endif

; ---------------------------------------------------------------------------
.if !OW_REU
; The back screen as the front moved one character. Column by column, each
; column all the map's rows unrolled: nine cycles a byte. One copy for every
; direction and screen, 2.2K less than sixteen copies: sm_shift patches its
; fifty addresses for a new direction (about 2K cycles), or for the same one
; from the other screen only flips their high bytes (about 900), which is
; every shift of a straight walk. The first pair is the map's last row: a
; direction that moves rows copies it and starts past it (it is the new edge,
; or it would land on the text).
        .segment "HICODE"
shiftcopy:
sc_ldx: ldx     #38
sc_go:  jmp     sc_body
sc_body:
        .repeat ALLROWS, R
        lda     $FFFF, x
        sta     $FFFF, x
        .endrep
sc_next:
        dex
        bmi     :+
sc_loop: jmp    sc_body
:       rts

; The camera's directions are the game's (sprite.h): down, up, left, right;
; then the diagonals, down-left, down-right, up-left, up-right. Down shows
; the next row below: everything moves up a row.
        .segment "CODE"
sh_soff: .byte 40, 0, 0, 1, 40, 41, 0, 1
sh_doff: .byte 0, 40, 1, 0, 1, 0, 41, 40
sh_skip: .byte 6, 6, 0, 0, 6, 6, 6, 6   ; past the last row if it moves rows
sh_cnt:  .byte 39, 39, 38, 38, 38, 38, 38, 38

        .segment "DATA"
_sm_scdir:
sc_dir:  .byte   $FF            ; ... this direction: none yet (stlow.s
                                ; says so when the rows change)
sc_lim:  .byte   MAPROWS * 6
        .segment "CODE"

.endif

; Which way each direction moves the camera, a character at a time.
dirdx:   .byte 0, 0, $FF, 1, $FF, 1, $FF, 1
dirdy:   .byte 1, $FF, 0, 0, 1, 1, $FF, $FF

; void __fastcall__ sm_build(unsigned char dir)
; The back screen, as the front would be with the camera a character further
; in `dir`. Never call it while a flip is pending: the back screen is still
; on show until the interrupt has made it. It is the three parts below,
; about 10K, 6K and 4K cycles, which can go in different frames (NTSC has no
; room for all of them in the frame after a flip): sm_shift, then sm_edge_row
; and sm_edge_col, all with the same `dir`.
_sm_build:
        pha
        jsr     _sm_shift
        pla
; void __fastcall__ sm_edge(unsigned char dir) -- both edges.
_sm_edge:
        pha
        jsr     _sm_edge_row
        pla
        jmp     _sm_edge_col

; void __fastcall__ sm_shift(unsigned char dir) -- the copy.
_sm_shift:
        and     #7
        sta     dir
        sta     built_dir
.if OW_REU
        lda     #1
        sta     built_reu
        jmp     reu_shift
.else
        jsr     patch
        jmp     shiftcopy
.endif

.if !OW_REU
; The copy, made ready for direction A from the screen in front.
patch:  cmp     sc_dir
        bne     @new
        lda     _sm_front       ; the same way: from the other screen?
        cmp     sc_front
        beq     @go
        sta     sc_front
        ldy     #0              ; flip every address's high byte
@flip:  lda     sc_body+2,y
        eor     #(>SCRA) ^ (>SCRB)
        sta     sc_body+2,y
        lda     sc_body+5,y
        eor     #(>SCRA) ^ (>SCRB)
        sta     sc_body+5,y
        tya
        clc
        adc     #6
        tay
        cpy     sc_lim
        bne     @flip
@go:    rts

@new:   sta     sc_dir
        tax
        lda     _sm_front
        sta     sc_front
        lda     sh_cnt,x
        sta     sc_ldx+1
        lda     sh_skip,x
        clc
        adc     #<sc_body
        sta     sc_go+1
        sta     sc_loop+1
        lda     #>sc_body
        adc     #0
        sta     sc_go+2
        sta     sc_loop+2
        lda     sh_soff,x
        sta     ptr1
        lda     sh_doff,x
        sta     ptr2
        lda     #>SCRA
        ldy     #>SCRB
        ldx     _sm_front
        beq     :+
        lda     #>SCRB
        ldy     #>SCRA
:       sta     ptr1+1
        sty     ptr2+1
        lda     _sm_rows        ; (its pairs are 6 bytes: the flip's end)
        asl     a
        adc     _sm_rows
        asl     a
        sta     sc_lim
        lda     #$BD            ; the full screen copies all 25 pairs: the
        ldx     _sm_rows        ; 23rd's lda back; with the window, a jump
        cpx     #MAPROWS        ; there, past the last three
        bne     :+
        lda     #<sc_next
        sta     sc_body+MAPROWS*6+1
        lda     #>sc_next
        sta     sc_body+MAPROWS*6+2
        lda     #$4C
:       sta     sc_body+MAPROWS*6
        ldy     #7              ; rows 0 on into pairs 1 on ...
        ldx     _sm_rows
@pair:  dex
        bne     :+
        ldy     #1              ; ... and the last row into pair 0
:       lda     ptr1
        sta     sc_body,y
        lda     ptr1+1
        sta     sc_body+1,y
        lda     ptr2
        sta     sc_body+3,y
        lda     ptr2+1
        sta     sc_body+4,y
        txa
        bne     :+
        rts
:       tya
        clc
        adc     #6
        tay
        lda     ptr1
        clc
        adc     #40
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       lda     ptr2
        clc
        adc     #40
        sta     ptr2
        bcc     @pair
        inc     ptr2+1
        bne     @pair           ; (always)

.endif

; The back screen's page into backhi, and dir from A.
backpage:
        and     #7
        sta     dir
        lda     _sm_front
        beq     :+
        lda     #>SCRA
        .byte   $2C
:       lda     #>SCRB
        sta     backhi
        rts

; void __fastcall__ sm_edge_row(unsigned char dir) -- the new row, at the
; top or the bottom, if the camera moves up or down.
_sm_edge_row:
        jsr     backpage
        ldx     dir
        lda     dirdy,x
        beq     @none
        bmi     @top
        ldy     _sm_rows        ; the bottom row, from the new origin's
        dey
        lda     rowlo40,y
        sta     ptr1
        lda     backhi
        clc
        adc     rowhi40,y
        sta     ptr1+1
        lda     _sm_oy
        clc
        adc     _sm_rows        ; (oy + 1) + the last row
        bne     @go             ; (never 0 on the map)
@top:   lda     #0
        sta     ptr1
        lda     backhi
        sta     ptr1+1
        lda     _sm_oy
        sec
        sbc     #1
@go:    sta     cy
        lda     _sm_ox
        clc
        adc     dirdx,x         ; the new origin's x
        sta     cx
        jmp     fill_row
@none:  rts

; void __fastcall__ sm_edge_col(unsigned char dir) -- the new column, at the
; left or the right, if the camera moves across.
_sm_edge_col:
        jsr     backpage
        ldx     dir
        lda     backhi
        sta     ptr1+1
        lda     dirdx,x
        beq     @none
        bmi     @left
        lda     #39
        sta     ptr1
        lda     _sm_ox
        clc
        adc     #40             ; (ox + 1) + 39
        bne     @go
@left:  lda     #0
        sta     ptr1
        lda     _sm_ox
        sec
        sbc     #1
@go:    sta     cx
        lda     _sm_oy
        clc
        adc     dirdy,x         ; the new origin's y
        sta     cy
        jmp     fill_col
@none:  rts

; void sm_draw_all(void) -- the front screen and colour RAM from scratch.
_sm_draw_all:
        lda     _sm_front
        beq     :+
        lda     #>SCRB
        .byte   $2C
:       lda     #>SCRA
        jsr     draw_page
.if OW_REU
        lda     _sm_front
        beq     :+
        lda     #>SCRB
        .byte   $2C
:       lda     #>SCRA
        jsr     colour_for
        jmp     colour_a
.else
        lda     _sm_front
        bne     :+
        jmp     colour_a
:       jmp     colour_b
.endif

; --- Squares changed since they were drawn -------------------------------------
;
; What the hero sees as they walk comes out of the fog in the middle of the
; screen, where the scroll only copies what was there. So the squares it
; changes (and those round them, whose edges it changes) are marked, a run
; a row of the window, and sm_patch draws them, a few at a time, in what is
; left of a frame (world.c's w_idle()): into the back screen once it has
; been shifted, so that the flip shows them whole and the next shift copies
; them on; or, with the hero standing, into the one on show.

; void sm_unmark(void) -- none (the screen is to be drawn whole).
_sm_unmark:
        ldx     #63
        lda     #$FF
:       sta     mk_lo,x
        dex
        bpl     :-
        inx
        stx     _sm_marked
        rts

; void sm_mark(void) -- squares sm_mk_x0 to sm_mk_x1 (the engine's, 0-127,
; wrapping) of sm_mk_n rows from sm_mk_y. A row has one run, grown to take
; in both; they are never more than a screen or so apart.
_sm_mark:
        lda     _sm_mk_y
        and     #63
        tax
        inc     _sm_mk_y
        lda     mk_lo,x
        bpl     @grow
        inc     _sm_marked
        lda     _sm_mk_x0
        sta     mk_lo,x
        bpl     @hi             ; (always)
@grow:  lda     _sm_mk_x0
        sec
        sbc     mk_lo,x
        and     #64             ; (less, the short way round)
        beq     :+
        lda     _sm_mk_x0
        sta     mk_lo,x
:       lda     _sm_mk_x1
        sec
        sbc     mk_hi,x
        and     #64
        bne     @next
@hi:    lda     _sm_mk_x1
        sta     mk_hi,x
@next:  dec     _sm_mk_n
        bne     _sm_mark
        rts

; void __fastcall__ sm_patch(unsigned char back) -- the next of what is
; marked: up to four squares of a row, into the back screen (built for
; `built_dir` and not yet flipped to) or, with 0, the one on show, with
; their colour. Or a row found to be off the screen, forgotten: it is drawn
; when it comes on. Only when sm_marked says there are any.
PATCH   = 4
_sm_patch:
        sta     pt_back
        lda     _sm_ox
        sta     pt_ox
        lda     _sm_oy
        sta     pt_oy
        lda     pt_back
        beq     :+
        ldx     built_dir       ; the back screen's top left
        lda     pt_ox
        clc
        adc     dirdx,x
        sta     pt_ox
        lda     pt_oy
        clc
        adc     dirdy,x
        sta     pt_oy
:       ldx     mk_row
@scan:  inx
        txa
        and     #63
        tax
        lda     mk_lo,x
        bmi     @scan
        stx     mk_row
        txa                     ; its first character row on the screen
        asl     a
        sec
        sbc     pt_oy
        and     #127
        cmp     #127            ; (its second is the screen's first)
        beq     :+
        cmp     _sm_rows
        bcs     @drop1
:       sta     pt_r
        lda     mk_lo,x         ; and column
        asl     a
        sec
        sbc     pt_ox
        bpl     @col
        eor     #$FF            ; off the left: the squares that are
        clc                     ; wholly so left out
        adc     #1
        lsr     a
        clc
        adc     mk_lo,x
        and     #127
        sta     mk_lo,x
        lda     mk_hi,x         ; (all of them?)
        sec
        sbc     mk_lo,x
        and     #64
        bne     @drop1
        lda     mk_lo,x
        asl     a
        sec
        sbc     pt_ox           ; (0, or $FF: half of it)
        jmp     @col
@drop1: jmp     @drop
@col:   sta     pt_c0
        cmp     #$FF
        beq     :+
        cmp     #40
        bcs     @drop1
:       lda     mk_hi,x         ; how many
        sec
        sbc     mk_lo,x
        and     #127
        clc
        adc     #1
        cmp     #PATCH
        bcc     :+
        lda     #PATCH
:       sta     pt_n
        asl     a
        clc
        adc     pt_c0           ; the last column
        sec
        sbc     #1
        cmp     #40
        bcc     :+
        lda     #39
:       sta     pt_c1
        lda     pt_c0
        bpl     :+
        inc     pt_c0
:       lda     #2
        sta     pt_two
@row:   lda     pt_r
        cmp     _sm_rows        ; (127, above the screen, is past it too)
        bcs     :+
        jsr     patch_row
:       inc     pt_r
        lda     pt_r
        and     #127
        sta     pt_r
        dec     pt_two
        bne     @row
        ldx     mk_row          ; the run less those; none left?
        lda     mk_lo,x
        clc
        adc     pt_n
        and     #127
        sta     mk_lo,x
        lda     mk_hi,x
        sec
        sbc     mk_lo,x
        and     #64
        bne     @drop
        rts
@drop:  lda     #$FF
        sta     mk_lo,x
        dec     _sm_marked
        rts

; Characters pt_c0 to pt_c1 of row pt_r.
patch_row:
        ldy     pt_r
        lda     rowlo40,y
        sta     ptr1
        sta     ptr3
        lda     _sm_front
        eor     pt_back
        beq     :+
        lda     #>(SCRB - SCRA)
:       clc
        adc     #>SCRA
        adc     rowhi40,y
        sta     ptr1+1
        lda     rowhi40,y       ; the colours: straight to where they show,
        adc     #>$D800
        sta     ptr3+1
        lda     pt_back         ; or into pt_col
        beq     :+
        lda     #<pt_col
        sta     ptr3
        lda     #>pt_col
        sta     ptr3+1
:       tya
        clc
        adc     pt_oy
        sta     cy
        ldy     pt_c0
@col:   sty     cnt
        tya
        clc
        adc     pt_ox
        sta     cx
        jsr     char_at         ; (keeps ptr1 and ptr3)
        ldy     cnt
        sta     (ptr1),y
        tax
        lda     ow_chcol,x
        sta     (ptr3),y
        cpy     pt_c1           ; (carry set at the last)
        iny
        bcc     @col
.if OW_REU
        lda     pt_back         ; a flip coloured from the REU: into the
        beq     @done           ; colours kept there, which are the front's
        lda     built_reu       ; and come back shifted
        beq     @done
        jsr     sm_guard
        sei
        lda     pt_c0
        clc
        adc     #<pt_col
        sta     r_c64
        lda     #>pt_col
        adc     #0
        sta     r_c64+1
        ldx     built_dir
        ldy     pt_r
        lda     rowlo40,y
        clc
        adc     offlo,x
        sta     r_addr
        lda     rowhi40,y
        adc     offhi,x
        sta     r_addr+1
        lda     r_addr
        clc
        adc     pt_c0
        sta     r_addr
        lda     r_addr+1
        adc     #>REU_COLOUR
        sta     r_addr+1
        lda     pt_c1
        sec
        sbc     pt_c0
        sta     r_len
        inc     r_len
        lda     #0
        sta     r_len+1
        lda     #STASH
        jsr     reu_go
        cli
@done:
.endif
        rts
        .assert <REU_COLOUR = 0, error, "patch_row adds its page alone"

; The map's rows from the map into the screen whose page is in A.
draw_page:
        sta     ptr1+1
        lda     #0
        sta     ptr1
        lda     _sm_oy
        sta     cy
        lda     _sm_rows
        sta     dir             ; a row count, here
@row:   lda     _sm_ox
        sta     cx
        jsr     fill_row
        lda     ptr1
        clc
        adc     #40
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       inc     cy
        dec     dir
        bne     @row
        rts

; ---------------------------------------------------------------------------
; void __fastcall__ sm_commit(unsigned char flip)
; What the next interrupt shows: the fine scroll from sm_fx and sm_fy and, if
; flip, the other screen. All of it at once, so that a frame never gets the
; new fine scroll with the old screen.
_sm_commit:
.if OW_REU
        pha                     ; a flip coloured from the screen: the copy
        tax                     ; made to read the one that will be in front
        beq     @nocol
        lda     built_reu
        bne     @nocol
        lda     _sm_front
        beq     @tob
        lda     #>SCRA
        bne     @pat
@tob:   lda     #>SCRB
@pat:   jsr     colour_for
@nocol: pla
.endif
        sei
        tay
        lda     #7
        sec
        sbc     _sm_fx
        ora     #$10            ; multicolour, 38 columns
        sta     pend16
        lda     #7
        sec
        sbc     _sm_fy
        ora     den             ; display on (unless blanked), 24 rows
        sta     pend11
        tya
        beq     @done
        lda     _sm_front
        eor     #1
        sta     _sm_front
        beq     :+
        lda     #D018_B
        .byte   $2C
:       lda     #D018_A
        sta     pend18
.if OW_REU
        lda     built_reu
        sta     pendreu
        lda     #0
        sta     built_reu       ; until the next build says otherwise
.endif
        lda     #1
        sta     pendswap
@done:  cli
        rts

; void __fastcall__ sm_sprite(unsigned char frame) -- the hero's frame, in
; both screens' sprite pointers, so a flip does not change it.
_sm_sprite:
        tax
        clc
        adc     #SPRBLOCK
        sta     SCRA + $3F8
        sta     SCRB + $3F8
        ldy     #0              ; a class's frame (0-5) has its skin over
        cpx     #6              ; it, in sprite 7; a ship has none
        bcs     :+
        txa
        and     #1
        adc     #SKINBLOCK      ; (carry clear)
        sta     SCRA + $3FF
        sta     SCRB + $3FF
        ldy     #$80
:       sty     skin_on
        rts

; void sm_animate(void) -- water flows a pixel east: each row of each water
; metatile, sixteen pixels across two characters, rotated one double-width
; pixel. A pair that is one character twice (the deep sea's, which is the
; same in all four quarters) is that character's eight pixels rotated, which
; is the same flow: its sixteen repeat every eight.
_sm_animate:
        ldx     #0
@pair:  cpx     ow_nwater
        bcs     @done
        txa
        pha
        asl     a
        tax
        lda     ow_water,x
        jsr     @addr
        sta     ptr1
        sty     ptr1+1
        lda     ow_water+1,x
        cmp     ow_water,x
        bne     :+
        jsr     sm_flow1        ; (HICODE: MAIN is full)
        jmp     @next
:       jsr     @addr
        sta     ptr2
        sty     ptr2+1
        ldy     #7
@row:   ldx     #2
@bit:   lda     (ptr2),y
        lsr     a
        lda     (ptr1),y
        ror     a
        sta     (ptr1),y
        lda     (ptr2),y
        ror     a
        sta     (ptr2),y
        dex
        bne     @bit
        dey
        bpl     @row
@next:  pla
        tax
        inx
        bne     @pair
@done:  rts

@addr:  ldy     #0              ; CHARS + A * 8, in A (low) and Y (high)
        sty     cnt
        asl     a
        rol     cnt
        asl     a
        rol     cnt
        asl     a
        rol     cnt
        pha
        lda     cnt
        clc
        adc     #>CHARS
        tay
        pla
        rts

; sm_animate's pair that is one character twice, at ptr1: each row rotated
; one double-width pixel east (a bit round, twice). X is not kept.
        .segment "HICODE"
sm_flow1:
        ldy     #7
@row:   lda     (ptr1),y
        ldx     #2
@bit:   lsr     a
        bcc     :+
        ora     #$80
:       dex
        bne     @bit
        sta     (ptr1),y
        dey
        bpl     @row
        rts
        .segment "CODE"

.if OW_REU
; ---------------------------------------------------------------------------
; The REU. Its transfers run at a byte a cycle with the CPU stopped, about
; five times the fastest copy the CPU can do, and it reaches colour RAM like
; any other address, so:
;
;  - the shift is two transfers: the front screen into the REU, and back
;    out into the back screen `off` bytes along (+-1 a column, +-40 a row,
;    both for a diagonal). What wraps round a row's end lands in the edge
;    column, which sm_edge_col then draws over. About 2K cycles, not 10K.
;  - colour RAM goes into the REU with it (it changes only at a flip, so
;    it is the front's), and at the flip the interrupt brings it back the
;    same `off` along -- a thousand cycles, not fifteen thousand -- and then
;    colours only the new edge from the screen.
;
; Only OW-REU has this: the bootstrap (src/openworld.c) loads it when it
; finds an REU whose transfers land in colour RAM (ow_reu_detect).

; Where each direction takes a byte from: the shift as a signed offset.
offlo:  .byte <40, <-40, <-1, <1, <39, <41, <-41, <-39
offhi:  .byte >40, >-40, >-1, >1, >39, >41, >-41, >-39

; One transfer: r_c64, r_addr (bank 0), r_len, the command in A.
reu_go: ldx     r_c64
        stx     REU_C64
        ldx     r_c64+1
        stx     REU_C64+1
        ldx     r_addr
        stx     REU_ADDR
        ldx     r_addr+1
        stx     REU_ADDR+1
        ldx     #0
        stx     REU_ADDR+2
        stx     REU_ACTL
        ldx     r_len
        stx     REU_LEN
        ldx     r_len+1
        stx     REU_LEN+1
        sta     REU_CMD
        rts

; r_addr = base + max(off, 0), r_c64 = c64 + max(-off, 0), r_len = MAPLEN -
; |off|, for the direction in X: what a shifted transfer needs. The bases
; come in r_addr and r_c64.
shifted:
        lda     offhi,x
        bmi     @neg
        lda     r_addr
        clc
        adc     offlo,x
        sta     r_addr
        lda     r_addr+1
        adc     #0
        sta     r_addr+1
        ldy     _sm_rows        ; (the map's rows: not the text's)
        lda     rowlo40,y
        sec
        sbc     offlo,x
        sta     r_len
        lda     rowhi40,y
        sbc     #0
        sta     r_len+1
        rts
@neg:   lda     r_c64           ; c64 + -off
        sec
        sbc     offlo,x
        sta     r_c64
        lda     r_c64+1
        sbc     #$FF
        sta     r_c64+1
        ldy     _sm_rows        ; the map's length + off
        lda     rowlo40,y
        clc
        adc     offlo,x
        sta     r_len
        lda     rowhi40,y
        adc     #$FF
        sta     r_len+1
        rts

; The page of the front screen into A.
frontpage:
        lda     _sm_front
        beq     :+
        lda     #>SCRB
        .byte   $2C
:       lda     #>SCRA
        rts

; Each transfer's setting up and running is one stretch with interrupts off
; (the interrupt uses the REU and these variables too), and no longer: a
; thousand cycles at most, so a flip is never held up past the border.
reu_shift:
        jsr     sm_guard
        sei
        lda     #0              ; the front screen out ...
        sta     r_c64
        sta     r_addr
        sta     r_addr+1
        jsr     frontpage
        sta     r_c64+1
        jsr     len1000
        lda     #STASH
        jsr     reu_go
        cli

        jsr     sm_guard
        sei
        lda     #<$D800         ; ... and its colour, for the flip ...
        sta     r_c64
        lda     #>$D800
        sta     r_c64+1
        lda     #<REU_COLOUR
        sta     r_addr
        lda     #>REU_COLOUR
        sta     r_addr+1
        jsr     len1000
        lda     #STASH
        jsr     reu_go
        cli

        jsr     sm_guard
        sei
        lda     #0              ; ... and into the back screen, shifted
        sta     r_c64
        sta     r_addr
        sta     r_addr+1
        jsr     frontpage
        eor     #(>SCRA) ^ (>SCRB)
        sta     r_c64+1
        ldx     dir
        jsr     shifted
        lda     #FETCH
        jsr     reu_go
        cli
        rts

len1000:                        ; (the map's rows: not the text's)
        ldy     _sm_rows
        lda     rowlo40,y
        sta     r_len
        lda     rowhi40,y
        sta     r_len+1
        rts

; In the interrupt, at a flip built through the REU: colour RAM from the
; REU, shifted, then the new edge's colours from the new front screen. The
; edge loops modify their own operands: the interrupt has no zero page.
reu_colour:
        lda     #<$D800
        sta     r_c64
        lda     #>$D800
        sta     r_c64+1
        lda     #<REU_COLOUR
        sta     r_addr
        lda     #>REU_COLOUR
        sta     r_addr+1
        ldx     built_dir
        jsr     shifted
        lda     #FETCH
        jsr     reu_go

        ldx     built_dir
        lda     dirdy,x
        beq     @col
        ldy     #0              ; the top row ...
        lda     dirdy,x
        bmi     :+
        ldy     _sm_rows        ; ... or the bottom
        dey
:       lda     rowlo40,y
        sta     @rs+1
        sta     @rc+1
        jsr     frontpage
        clc
        adc     rowhi40,y
        sta     @rs+2
        lda     #>$D800
        clc
        adc     rowhi40,y
        sta     @rc+2
        ldx     #39
@rs:    ldy     $FFFF,x
        lda     ow_chcol,y
@rc:    sta     $FFFF,x
        dex
        bpl     @rs

@col:   ldx     built_dir
        lda     dirdx,x
        beq     @done
        ldy     #0              ; the left column ...
        lda     dirdx,x
        bmi     :+
        ldy     #39             ; ... or the right
:       sty     @cs+1
        sty     @cc+1
        jsr     frontpage
        sta     @cs+2
        lda     #>$D800
        sta     @cc+2
        ldx     _sm_rows
@cs:    ldy     $FFFF
        lda     ow_chcol,y
@cc:    sta     $FFFF
        lda     @cs+1
        clc
        adc     #40
        sta     @cs+1
        sta     @cc+1
        bcc     :+
        inc     @cs+2
        inc     @cc+2
:       dex
        bne     @cs
@done:  rts

.endif

; void sm_vcopy(void) -- vc_n bytes from vc_src, in the RAM under the ROMs
; (the vault, where the lands are kept), to vc_dst, the source stepping
; vc_sstep a byte and the destination vc_dstep (1 along a row, 64 down a
; column). Interrupts are off for as long as it takes (vault.s). A source
; below $100 is none: its low byte fills the run instead (open sea).
_sm_vcopy:
        lda     _vc_dst
        sta     ptr2
        lda     _vc_dst+1
        sta     ptr2+1
        ldy     #0
        ldx     _vc_n
        lda     _vc_src+1       ; no source: fill with its low byte
        bne     @vault
@fill:  lda     _vc_src
        sta     (ptr2),y
        lda     ptr2
        clc
        adc     _vc_dstep
        sta     ptr2
        bcc     :+
        inc     ptr2+1
:       dex
        bne     @fill
        rts
@vault: sta     ptr1+1
        lda     _vc_src
        sta     ptr1
@chunk: jsr     sm_guard        ; sixteen at a time, clear of the split
        jsr     vault_enter
        lda     #16
        sta     cnt
@l:     lda     (ptr1),y
        sta     (ptr2),y
        lda     ptr1
        clc
        adc     _vc_sstep
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       lda     ptr2
        clc
        adc     _vc_dstep
        sta     ptr2
        bcc     :+
        inc     ptr2+1
:       dex
        beq     @end
        dec     cnt
        bne     @l
        jsr     vault_leave
        jmp     @chunk
@end:   jmp     vault_leave

; ---------------------------------------------------------------------------
; void sm_npcs(void) -- the people's sprites from the camera just committed
; (sm_ox/sm_fx, sm_oy/sm_fy): a plan for the next interrupt (mx_plan,
; below). Off the screen, a person is left out. On the screen: x = square *
; 16 - camera + 31 and y = square * 16 - camera + 54, as the hero's
; (engine.c).
_sm_npcs:
        lda     _sm_ox          ; camx = ox * 8 + fx
        ldx     #0
        stx     camx+1
        asl     a
        rol     camx+1
        asl     a
        rol     camx+1
        asl     a
        rol     camx+1
        ora     _sm_fx
        sta     camx
        lda     _sm_oy
        stx     camy+1
        asl     a
        rol     camy+1
        asl     a
        rol     camy+1
        asl     a
        rol     camy+1
        ora     _sm_fy
        sta     camy
        lda     #0              ; no new plan till this one is made
        sta     spr_ready
        ldy     #0
@one:   cpy     _sm_npc_n
        bcc     :+
        jmp     mx_plan
:
        lda     #0              ; x = square * 16 + 31 - camx, 16 bits
        sta     cnhi
        lda     _sm_npc_x,y
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        clc
        adc     #31
        bcc     :+
        inc     cnhi
:       clc                     ; + the glide, signed
        adc     _sm_npc_ox,y
        bcc     :+
        inc     cnhi
:       ldx     _sm_npc_ox,y
        bpl     :+
        dec     cnhi
:       sec
        sbc     camx
        sta     cnlo
        lda     cnhi
        sbc     camx+1
        and     #7              ; on a plane 2048 pixels round (the
        cmp     #2              ; overworld's 128 squares, wrapping)
        bcs     @off            ; off either side
        sta     cnhi
        lda     #0              ; y = square * 16 + 54 - camy, 8 bits or off
        sta     vtmp
        lda     _sm_npc_y,y
        asl     a
        rol     vtmp
        asl     a
        rol     vtmp
        asl     a
        rol     vtmp
        asl     a
        rol     vtmp
        clc
        adc     #54
        bcc     :+
        inc     vtmp
:       clc
        adc     _sm_npc_oy,y
        bcc     :+
        inc     vtmp
:       ldx     _sm_npc_oy,y
        bpl     :+
        dec     vtmp
:       sec
        sbc     camy
        tax
        lda     vtmp
        sbc     camy+1
        and     #7
        bne     @off            ; above the screen, or below it
        cpx     _sm_npclim
        bcs     @off            ; over the text window
        cpx     #MX_YMIN
        bcc     @off            ; in the top border
        txa                     ; on: where
        sta     _sm_vy,y
        lda     cnlo
        sta     _sm_vx,y
        lda     cnhi
        sta     _sm_vxh,y
        iny
        jmp     @one
@off:   lda     #0
        sta     _sm_vy,y
        iny
        jmp     @one

; ---------------------------------------------------------------------------
; The viewport's corners, and the multiplexer that pays for them.
;
; The map's four corners are rounded off: each is black where it lies
; outside a quarter circle of three squares' radius (48 pixels) drawn in
; from the corner, which gives the open world a look of its own. They are
; sprites, since a character would move with the fine scroll: hi-res,
; black, doubled both ways (48 by 42, two pixels a step, as a multicolour
; character's), in front of everything (sprite priority goes by number:
; the corners are 1 and 2, the people 3-6, the hero's skin 7; the hero,
; 0, is always in the middle, where no corner reaches). Sprites 1 and 2 are the top corners
; down to line CYT + 42, and then an NMI moves them down to be the bottom
; ones (CYB, or CYBF with the window hidden), which end before the flip's
; interrupt at IRQLINE puts them back at the top. Their four pictures are
; at CORNERS, the top of VIC bank 1 (the overlays' slot ends below it),
; drawn by sm_init from mx_w.
;
; Why an NMI: a raster interrupt costs some 200 cycles, most of them the
; KERNAL's way in and out, and on NTSC that was 25 frames missed on
; openworld-sail's walk where there had been 2. The NMI is CIA 2's timer
; A, one-shot, started by the flip's interrupt every frame to come round
; on about line MX_NMI (anywhere from CYT + 43 to CYB will do, so an
; interrupt held up by a dozen lines does no harm, and being started
; afresh it cannot drift); mx_nmi saves only A, and the NMI comes into the
; colour copy as into anything else. It is not started while sm_sproff is
; set: an NMI can break into the KERNAL's serial transfers, which an IRQ
; cannot, and every load and save in the engine sets that first
; (disk_on()). With the KERNAL banked out its vector is the RAM's at $FFFA,
; which vault.s and ow_tune.s point at vault_nmi, which comes here through
; $0318 too.
;
; That leaves the people four sprites where they had seven (7 is the
; hero's skin), so they are
; multiplexed: sm_npcs works out where each of them stands on the screen
; (sm_vx, sm_vxh, sm_vy; 0 is off), and mx_plan sorts them top down and
; gives the first four sprites 3-6. A sixth reuses the sprite of the
; first, on line y + 22 of it (an event), if it stands at least three
; lines below that; a seventh the second's. One that cannot is not drawn
; that plan (sm_mxdrops counts them), and the next starts its sort from the
; next person, so that of a crowd on one line each is left out in turn: the
; engine asks for a plan every fourth frame while one is (sm_mxwant). A plan is two copies (curoff says
; which is the interrupt's; sm_npcs makes the other and sets spr_ready), so
; that the interrupt never reads one half made.
;
; The interrupts: the flip's (IRQLINE) puts the corners at the top and the
; plan's first four sprites in, then the events (irqstep 3, irq_mid), if
; any, then the text window's two, if it is shown. The flip's colour copy,
; which on NTSC lasts most of the frame, is done with interrupts on, so
; that the events come in on time; it pays a couple of lines' lead for
; each. Its sprites but the events' are written after the copy, as they
; always were.

CORNERS  = $7F00                ; four sprite blocks: TL, TR, BL, BR
CBLK     = (CORNERS & $3FFF) / 64
CXL      = 31                   ; the 38 columns' first pixel
CXR      = 31 + 304 - 48        ; and the right corner's (x > 255)
CYT      = 54                   ; the 24 rows begin on line 55 (a sprite
CYB      = SPLITLINE - 42       ; at y is drawn from y + 1); the window's
CYBF     = 246 - 42             ; map ends on $DC, the full screen's on 246
MX_NMI   = 110                  ; about where the corners go down
MX_YMIN  = CYT - 20             ; a person's sprite higher is not seen
MX_GAP   = 22                   ; a sprite free again this far below its y
MX_LEAD  = 3                    ; and the next in it at least this below that
MX_LAST  = IRQLINE - 6          ; no event later than this

; A plan (curoff: 0 or PSZ into plan). The base: the people on sprites 3-6
; from the top of the frame; the events: the later people on sprites taken
; over part way down.
P_BV     = 0                    ; 5: which person (an index into sm_npc_*)
P_BX     = 5                    ; 5: x, low byte
P_BY     = 10                   ; 5: y
P_MSB    = 15                   ; $D010: theirs, and corner 2's
P_EN     = 16                   ; $D015: the hero, the corners, the base
P_EVN    = 17                   ; how many events
P_EVM    = 18                   ; the sprites they take over, as bits
P_EL     = 19                   ; 2: the line each comes in on
P_EH     = 21                   ; 2: its sprite, 3-6
P_EV     = 23                   ; 2: its person
P_EX     = 25                   ; 2: x, low byte
P_EY     = 27                   ; 2: y
P_EB     = 29                   ; 2: its sprite's bit
P_EM     = 31                   ; 2: and that bit if x > 255, else 0
PSZ      = 33

        .segment "OWCBSS"       ; (BSS is full: COMMON past OW-DATA)
plan:       .res PSZ * 2
split11:    .res 1              ; the split's first write to $D011
splitdly:   .res 1              ; and the wait for it
tune_owed:  .res 1              ; the music is the text's interrupt's to play
tune_skip:  .res 1              ; (and so not the flip's)
_sm_npc_ptr: .res 7             ; each person's sprite pointer ...
_sm_npc_col: .res 7             ; ... and colour (engine.h)
_sm_vx:     .res 7              ; on the screen: x, low byte ...
_sm_vxh:    .res 7              ; ... and high
_sm_vy:     .res 7              ; and y, 0 if off
_sm_mxdrops: .res 1             ; people left out of a frame, all told
_sm_mxwant: .res 1              ; the last plan left someone out
mxrot:      .res 1              ; the person mx_plan starts from
ord:        .res 7              ; the people on screen, top down ...
oky:        .res 7              ; ... and their y
mcount:     .res 1
key:        .res 1
nb:         .res 1              ; the plan being made
mxk:        .res 1
mxj:        .res 1
curoff:     .res 1              ; the interrupt's plan
cyb_now:    .res 1              ; where the bottom corners are: CYB, CYBF
nmi_at:     .res 2              ; the NMI's timer, from the flip's start
evi:        .res 1              ; the events done this frame
amask:      .res 1              ; mx_apply's sprites, as bits ...
pmask:      .res 1              ; ... and those whose pictures it writes
_sm_mxdirty: .res 1             ; a picture or a colour has changed
atmp:       .res 1
nline:      .res 1
mptr:       .res 1
mcol:       .res 1
_sm_sproff: .res 1              ; no sprites while the disk works

        .segment "CODE"

; The rest of sm_npcs: the plan, from sm_vy and the rest.
mx_plan:
        lda     #0              ; the people on screen, sorted by y, taken
        sta     mcount          ; from mxrot round, so that of those on
        sta     _sm_mxwant      ; one line the first in wins
        lda     _sm_npc_n
        beq     @sorted
        sta     mxk
        ldy     mxrot
        cpy     _sm_npc_n
        bcc     @ins
        ldy     #0
@ins:   lda     _sm_vy,y
        beq     @nexty
        sta     key
        ldx     mcount
@sh:    cpx     #0
        beq     @put
        lda     oky-1,x
        cmp     key
        bcc     @put
        beq     @put
        sta     oky,x
        lda     ord-1,x
        sta     ord,x
        dex
        bne     @sh
@put:   lda     key
        sta     oky,x
        tya
        sta     ord,x
        inc     mcount
@nexty: iny
        cpy     _sm_npc_n
        bcc     :+
        ldy     #0
:       dec     mxk
        bne     @ins

@sorted:
        lda     curoff          ; the plan that is not the interrupt's
        eor     #PSZ
        sta     nb
        tax
        lda     #%00000100      ; corner 2 is past x 255
        sta     plan+P_MSB,x
        lda     #%00000111      ; the hero and the corners
        sta     plan+P_EN,x
        lda     #0
        sta     plan+P_EVN,x
        sta     plan+P_EVM,x
        sta     mxk
@base:  lda     mxk             ; the first four: sprites 3-6
        cmp     mcount
        bcs     @evs
        cmp     #4
        bcs     @evs
        tay                     ; y: k, x: nb + k
        clc
        adc     nb
        tax
        lda     ord,y
        sta     plan+P_BV,x
        tay
        lda     _sm_vx,y
        sta     plan+P_BX,x
        lda     _sm_vy,y
        sta     plan+P_BY,x
        lda     _sm_vxh,y
        ldy     mxk
        ldx     nb
        cmp     #0
        beq     :+
        lda     mx_bit,y
        ora     plan+P_MSB,x
        sta     plan+P_MSB,x
:       lda     mx_bit,y
        ora     plan+P_EN,x
        sta     plan+P_EN,x
        inc     mxk
        bne     @base           ; (always)

@evs:   lda     #0              ; the rest: events, on the sprites the
        sta     mxj             ; first ones leave
@ev:    lda     mxk
        cmp     mcount
        bcc     :+
        jmp     @done
:
        ldy     mxj
        cpy     #2
        bcs     @drop
        lda     oky,y           ; the line its first is done by
        cmp     #MX_LAST - MX_GAP
        bcs     @drop
        adc     #MX_GAP
        sta     key
        adc     #MX_LEAD
        ldy     mxk
        cmp     oky,y
        beq     :+
        bcs     @drop           ; too close below it
:       lda     nb              ; x: nb + j
        clc
        adc     mxj
        tax
        lda     key
        sta     plan+P_EL,x
        ldy     mxj
        lda     mx_bit,y
        sta     plan+P_EB,x
        ldy     nb
        ora     plan+P_EVM,y
        sta     plan+P_EVM,y
        lda     mxj
        clc
        adc     #3
        sta     plan+P_EH,x
        ldy     mxk
        lda     ord,y
        sta     plan+P_EV,x
        tay
        lda     _sm_vx,y
        sta     plan+P_EX,x
        lda     _sm_vy,y
        sta     plan+P_EY,x
        lda     _sm_vxh,y
        beq     :+
        lda     plan+P_EB,x
:       sta     plan+P_EM,x
        ldy     nb
        lda     plan+P_EVN,y
        clc
        adc     #1
        sta     plan+P_EVN,y
        inc     mxj
@drop2: inc     mxk
        jmp     @ev
@drop:  inc     _sm_mxdrops
        lda     #1
        sta     _sm_mxwant
        jmp     @drop2
@done:  lda     _sm_mxwant      ; someone left out: the next plan starts
        beq     @ready          ; one on, and is asked for soon (engine.c)
        ldy     mxrot
        iny
        cpy     _sm_npc_n
        bcc     :+
        ldy     #0
:       sty     mxrot
@ready: lda     #1
        sta     spr_ready
        rts

mx_bit: .byte   $08, $10, $20, $40

; The plan's base people on their sprites: those of sprites 3-6 whose bits
; are in amask, and their bits of $D010 (corner 2's is set by sm_show and
; left alone); their pictures and colours too if
; their bits are in pmask. Y is curoff. Clobbers A, X.
.macro  MXBASE  i
        .local  skip
        lda     amask
        and     #($08 << i)
        beq     skip
        lda     plan+P_BX+i,y
        sta     $D006+2*i
        lda     plan+P_BY+i,y
        sta     $D007+2*i
        lda     pmask
        and     #($08 << i)
        beq     skip
        ldx     plan+P_BV+i,y
        lda     _sm_npc_ptr,x
        sta     SCRA+$3FB+i
        sta     SCRB+$3FB+i
        lda     _sm_npc_col,x
        sta     $D02A+i
skip:
.endmacro
; pmask: all of amask's, if a picture or a colour may have changed, or
; else only the events' sprites, which they changed. Y is curoff.
mx_pmask:
        lda     _sm_mxdirty
        bne     :+
        lda     plan+P_EVM,y
        and     amask
        sta     pmask
        rts
:       lda     amask
        sta     pmask
        rts

mx_apply:
        MXBASE  0
        MXBASE  1
        MXBASE  2
        MXBASE  3
        lda     amask
        eor     #$FF
        and     $D010
        sta     atmp
        lda     plan+P_MSB,y
        and     amask
        ora     atmp
        sta     $D010
        rts

; The next of this frame's interrupts below the flip's: an event, or else
; the text window's or the flip's. Carry clear if it is an event, with its
; line in A.
mx_next:
        lda     #$FF
        sta     nline
        lda     _sm_sproff
        bne     @which
        ldx     curoff
        lda     evi
        cmp     plan+P_EVN,x
        bcs     @which
        txa
        clc
        adc     evi
        tax
        lda     plan+P_EL,x
        cmp     nline
        bcs     @which
        sta     nline
@which: lda     nline
        cmp     #$FF
        beq     @none
        sta     $D012
        lda     #3
        sta     irqstep
        lda     nline
        clc
        rts
@none:  lda     den             ; the text window's split, unless the
        beq     @flip           ; screen is off or the window hidden
        lda     _sm_rows
        cmp     #MAPROWS
        bne     @flip
        lda     $D011           ; the split's first write: black, and the
        and     #7              ; fine scroll 7 -- or the map's own, if
        tax                     ; that puts row 21's bad line where the
        cmp     #SPLIT_YS       ; write lands (see "The text window")
        beq     :+
        lda     #7
:       ora     #$40 | $10 | $08 ; (den: the screen is on, or no split; 25 rows)
        sta     split11
        lda     #SPLIT_DLY      ; the split: two lines early, to time its
        cpx     #SPLIT_BAD      ; write to the end of SPLITLINE (see "The
        bne     :+              ; text window"), less the cycles row 21's
        lda     #SPLIT_DBAD     ; bad line takes if it is that line
:       sta     splitdly
        lda     #1
        sta     irqstep
        lda     #SPLITLINE - SPLIT_EARLY
        sta     $D012
        sec
        rts
@flip:  lda     #IRQLINE
        sta     $D012
        lda     #0
        sta     irqstep
        sec
        rts

; The interrupt below the flip's (irqstep 3): whatever is due.
irq_mid:
        lda     #$01
        sta     $D019
@loop:  lda     _sm_sproff      ; an event?
        bne     @sched
        ldx     curoff
        lda     evi
        cmp     plan+P_EVN,x
        bcs     @sched
        txa
        clc
        adc     evi
        tay
        lda     plan+P_EL,y
        cmp     $D012
        beq     :+
        bcs     @sched          ; not yet
:       lda     plan+P_EH,y     ; the sprite: x, y
        asl     a
        tax
        lda     plan+P_EX,y
        sta     $D000,x
        lda     plan+P_EY,y
        sta     $D001,x
        ldx     plan+P_EV,y     ; the person's picture and colour
        lda     _sm_npc_ptr,x
        sta     mptr
        lda     _sm_npc_col,x
        sta     mcol
        ldx     plan+P_EH,y
        lda     mptr
        sta     SCRA+$3F8,x
        sta     SCRB+$3F8,x
        lda     mcol
        sta     $D027,x
        lda     plan+P_EB,y
        eor     #$FF
        and     $D010
        ora     plan+P_EM,y
        sta     $D010
        inc     evi
        jmp     @loop
@sched: jsr     mx_next
        bcs     @spl
        cmp     $D012           ; due already?
        bcc     :+
        bne     @out
:       lda     #$01            ; then it is done now, and the VIC may have
        sta     $D019           ; latched it as $D012 was written: unlatch
        jmp     @loop           ; it, or it would come again at once
@out:   jmp     $EA81
@spl:   ldx     irqstep         ; the split, its line gone by already
        beq     @out            ; behind the events? Then now, or it is
        cmp     $D012           ; missed and the text shows the map's
        bcs     @out            ; scroll and colour for a frame
        jmp     irq_text

; The NMI: CIA 2's timer A, the corners going down; any other (RESTORE),
; the KERNAL's.
mx_nmi:
        pha
        lda     $DD0D           ; (which acknowledges it)
        lsr     a
        bcc     @other
        lda     cyb_now
        sta     $D003
        sta     $D005
        lda     #CBLK + 2
        sta     SCRA+$3F9
        sta     SCRB+$3F9
        lda     #CBLK + 3
        sta     SCRA+$3FA
        sta     SCRB+$3FA
        pla
        rti
@other: pla
        jmp     $FE47

; The NMI's timer, from the flip's interrupt to line MX_NMI, by the
; KERNAL's PAL flag (a Drean's 65-cycle lines put it at about 105, an old
; NTSC's 64 at about 113).
NMI_PAL  = (312 - IRQLINE + MX_NMI) * 63
NMI_NTSC = (263 - IRQLINE + MX_NMI) * 65

; The corners' pictures, into CORNERS: in each row of the top left one, the
; first mx_w[row] of its 24 pixels are set; the top right is that from the
; right, and the bottom two are those upside down. (sm_init's, so OWSTART:
; run once, at the start, then loaded over: engine.c's start().)
        .segment "OWSTART"
mx_corners:
        ldy     #0              ; Y: the row
@row:   lda     #0
        sta     atmp            ; A, key, mcol: the left's three bytes
        sta     key
        sta     mcol
        sta     mptr            ; mptr, nline, cnt: the right's
        sta     nline
        sta     cnt
        ldx     #0              ; X: the pixel
@px:    txa                     ; the left's: set while X < w
        cmp     mx_w,y
        rol     mcol            ; (carry clear: set)
        rol     key
        rol     atmp
        txa                     ; the right's: set while X >= 24 - w
        clc
        adc     mx_w,y
        cmp     #24
        rol     cnt
        rol     nline
        rol     mptr
        inx
        cpx     #24
        bne     @px
        lda     atmp            ; the left's ones are its zeros (the
        eor     #$FF            ; carry was clear where they belong)
        sta     atmp
        lda     key
        eor     #$FF
        sta     key
        lda     mcol
        eor     #$FF
        sta     mcol
        tya                     ; top: row * 3; bottom: (20 - row) * 3
        sta     mxk
        asl     a
        adc     mxk
        tax
        lda     atmp
        sta     CORNERS,x
        lda     key
        sta     CORNERS+1,x
        lda     mcol
        sta     CORNERS+2,x
        lda     mptr
        sta     CORNERS+64,x
        lda     nline
        sta     CORNERS+65,x
        lda     cnt
        sta     CORNERS+66,x
        lda     #20
        sec
        sbc     mxk
        sta     mxj
        asl     a
        adc     mxj
        tax
        lda     atmp
        sta     CORNERS+128,x
        lda     key
        sta     CORNERS+129,x
        lda     mcol
        sta     CORNERS+130,x
        lda     mptr
        sta     CORNERS+192,x
        lda     nline
        sta     CORNERS+193,x
        lda     cnt
        sta     CORNERS+194,x
        iny
        cpy     #21
        beq     :+
        jmp     @row
:       lda     #0              ; (the 64th bytes, and $7FFF, which the VIC
        sta     CORNERS+63      ; shows where it shows nothing)
        sta     CORNERS+127
        sta     CORNERS+191
        sta     CORNERS+255
        ldx     #PSZ * 2 - 1    ; and both plans: nobody
:       sta     plan,x
        dex
        bpl     :-
        sta     curoff
        sta     _sm_sproff
        lda     #%00000100
        sta     plan+P_MSB
        lda     #%00000111
        sta     plan+P_EN
        rts

; How many of a row's 24 (double) pixels are outside the circle, from the
; top: a pixel is, if its middle is more than 48 from (48, 48).
mx_w:   .byte   19, 16, 13, 12, 10, 9, 8, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 0, 0
        .segment "CODE"

; The lowest a person's sprite may stand: its sixteen lines end above the
; band (from $DD) and the text.
NPC_YMAX = SPLITLINE - 15

        .segment "DATA"
_sm_rows:   .byte MAPROWS       ; the map's rows: MAPROWS, or ALLROWS with
_sm_npclim: .byte NPC_YMAX + 1  ; no window (stlow.s), and how low a
.if OW_REU
_sm_scdir:  .byte 0             ; (the CPU's shift's: nothing here)
.endif
        .segment "CODE"         ; sprite may stand (255 then)

; ---------------------------------------------------------------------------
; void __fastcall__ sm_tileset(const unsigned char *set) -- a tile set in:
; its blob (src/lib/ow_data.s; the order is mkoverworld.py's) unpacked into
; the tables above and its characters into the character set, and its
; colours. Whatever is on screen is drawn in the new set until it is
; redrawn, so blank the screen first (sm_blank) if one is showing.
_sm_tileset:
        sta     ptr1
        stx     ptr1+1
        ldy     #5              ; the header: colours, counts
:       lda     (ptr1),y
        sta     ts_bg,y
        dey
        bpl     :-
        lda     #6
        jsr     skip
        lda     ts_bg
        sta     $D021
        lda     ts_mc1
        sta     $D022
        lda     ts_mc2
        sta     $D023

        lda     ow_nwater       ; the water pairs
        asl     a
        ldx     #0
        ldy     #<ow_water
        jsr     copyto
        lda     ts_nchars       ; each character's colour
        ldx     #0
        cmp     #0
        bne     :+
        inx                     ; 0 is 256
:       ldy     #<ow_chcol
        sty     ptr2
        ldy     #>ow_chcol
        sty     ptr2+1
        jsr     copyn
        lda     #<(64 * 5)      ; the five tables by tile code, end to end
        ldx     #>(64 * 5)
        ldy     #<ow_mt0
        sty     ptr2
        ldy     #>ow_mt0
        sty     ptr2+1
        jsr     copyn
        ldy     #0              ; each quarter's characters, 32 apart
@quart: tya
        pha
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        clc
        adc     #<ow_chq
        sta     ptr2
        lda     #>ow_chq
        adc     #0
        sta     ptr2+1
        lda     ts_nmt
        ldx     #0
        jsr     copyn
        pla
        tay
        iny
        cpy     #4
        bne     @quart
        lda     ts_nmt          ; the edges, 16 a metatile
        ldx     #0
        stx     cnhi
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        ldx     cnhi
        ldy     #<ow_blend
        sty     ptr2
        ldy     #>ow_blend
        sty     ptr2+1
        jsr     copyn
        lda     ts_nchars       ; and the characters, 8 bytes each
        ldx     #0
        stx     cnhi
        cmp     #0
        bne     :+
        inc     cnhi            ; 256 of them
:       asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        asl     a
        rol     cnhi
        ldx     cnhi
        ldy     #<CHARS
        sty     ptr2
        ldy     #>CHARS
        sty     ptr2+1
        jmp     copyn

; A bytes on from ptr1.
skip:   clc
        adc     ptr1
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       rts

; A bytes (under 256) from ptr1 to the page of ow_water at Y: for the
; little tables. (ow_water is the only one: it does not cross a page.)
copyto: sty     ptr2
        ldy     #>ow_water
        sty     ptr2+1
        ldx     #0
; X:A bytes from ptr1, which ends past them, to ptr2.
copyn:  sta     cnlo
        stx     cnhi
        ldy     #0
@l:     lda     cnlo
        ora     cnhi
        beq     @done
        lda     (ptr1),y
        sta     (ptr2),y
        inc     ptr1
        bne     :+
        inc     ptr1+1
:       inc     ptr2
        bne     :+
        inc     ptr2+1
:       lda     cnlo
        bne     :+
        dec     cnhi
:       dec     cnlo
        jmp     @l
@done:  rts

; void __fastcall__ sm_blank(unsigned char on) -- the screen off (1) or on
; (0) from the next frame: for while a tile set and a map change.
_sm_blank:
        tax
        lda     #$10
        cpx     #0
        beq     :+
        lda     #0
:       sta     den
        sei
        lda     pend11
        and     #$EF
        ora     den
        sta     pend11
        cli
        rts

; ---------------------------------------------------------------------------
; The raster interrupt, from the KERNAL's vector at $0314.

irq:
        lda     irqstep         ; the multiplexer's (irqstep 3), or the
        beq     :++             ; text window's two (below)?
        cmp     #3
        bne     :+
        jmp     irq_mid
:       jmp     irq_text
:       lda     $D012
        sta     _sm_irqline
        lda     #$01
        sta     $D019
        lda     pend16
        sta     $D016
        lda     pend11
        sta     $D011
        lda     ts_bg           ; (the text window made it black)
        sta     $D021
        lda     #CYT            ; the corners at the top
        sta     $D003
        sta     $D005
        lda     #CBLK
        sta     SCRA+$3F9
        sta     SCRB+$3F9
        lda     #CBLK + 1
        sta     SCRA+$3FA
        sta     SCRB+$3FA
        lda     $DD0D           ; (an NMI not acknowledged, as ow_cache.s's
        lda     _sm_sproff      ; RTI leaves one, would be the last)
        bne     :+
        lda     nmi_at          ; the corners' NMI, one-shot
        sta     $DD04
        lda     nmi_at+1
        sta     $DD05
        lda     #%00011001      ; start, one-shot, load
        sta     $DD0E
:       ldx     #CYB
        lda     _sm_rows
        cmp     #MAPROWS
        beq     :+
        ldx     #CYBF
:       stx     cyb_now
        lda     #0
        sta     evi
        lda     spr_ready       ; a new plan? Then every picture is
        beq     :+              ; written again
        lda     curoff
        eor     #PSZ
        sta     curoff
        lda     #0
        sta     spr_ready
        lda     #1
        sta     _sm_mxdirty
:       ldy     curoff
        lda     _sm_sproff
        beq     :+
        lda     #0
        sta     $D015
        beq     @next           ; (always)
:       lda     plan+P_EN,y
        ora     skin_on         ; (the hero's skin, on foot)
        sta     $D015
        lda     #$78            ; the people, with the scroll: all now,
        ldx     pendswap        ; or on a flip only those on the sprites
        beq     :+              ; the events take over, and the rest
        lda     plan+P_EVM,y    ; after the colour copy
:       and     plan+P_EN,y     ; (those there are)
        beq     @next
        sta     amask
        jsr     mx_pmask
        jsr     mx_apply
@next:  jsr     mx_next         ; the corners going down, at least
        lda     pendswap
        bne     :+
        jmp     @tail
:       lda     #0
        sta     pendswap
        lda     pend18
        sta     $D018
.if OW_REU
        lda     pendreu
        beq     :+
        jsr     reu_colour
        jmp     :++
:       cli                     ; (the multiplexer's interrupts come in)
        jsr     colour_a        ; (colour_for chose the screen)
        sei
.else
        cli                     ; (the multiplexer's interrupts come in)
        lda     _sm_front
        bne     :+
        jsr     colour_a
        jmp     :++
:       jsr     colour_b
.endif
:       sei
        lda     $D012
        sta     _sm_colend
        cmp     #SPLITLINE - SPLIT_EARLY - 16 ; ended so near the split
        bcc     @tail0          ; that what is left (the people, the music)
        cmp     #TEXTLINE + 12  ; would hold it or the text up? Then the
        bcs     @tail0          ; people with interrupts on (no event is
        lda     irqstep         ; left to race them for $D010), and the
        cmp     #1              ; music, which banks the KERNAL out, after
        beq     :+              ; the text's write (irq_text; see "The text
        cmp     #2              ; window")
        bne     @tail0
:       lda     #1
        sta     tune_owed
        sta     tune_skip
        cli
@tail0: lda     _sm_sproff
        bne     @tail
        ldy     curoff
        lda     plan+P_EVM,y
        eor     #$FF
        and     #$78
        and     plan+P_EN,y
        beq     @tail
        sta     amask
        jsr     mx_pmask
        jsr     mx_apply
@tail:  lda     #0              ; every picture written
        sta     _sm_mxdirty
        inc     _sm_frame
        lda     tune_skip       ; the music (ow_tune.s), here or after the
        bne     :+              ; text's write
        jsr     ow_tune_irq
:       sei
        lda     #0
        sta     tune_skip
        lda     $D012           ; (how late a split could be, for --peek)
        sta     _sm_irqend
        lda     gen_on          ; a continent being built is put down until
        beq     @kb             ; the main loop has had its frame (ow_gen.s):
        lda     $D012           ; a switch that keeps interrupts off for
        cmp     #SPLITLINE - SPLIT_EARLY - 14 ; lines (the keyboard's scan
        bcc     @pre            ; too), so after the split and the text if
        cmp     #TEXTLINE + 12  ; they are near
        bcs     @pre
        cli
:       lda     irqstep
        beq     :+
        lda     $D012
        cmp     #TEXTLINE + 12
        bcc     :-
:       sei
@pre:   jmp     gen_preempt
@kb:    cli                     ; the keyboard's scan with the split's and
        jmp     $EA31           ; the text's interrupts let in (see "The
                                ; text window")

; ---------------------------------------------------------------------------
; The text window: two lines that stay put under a map that scrolls.
;
; The map is rows 0-21 of the screens and the text rows 22 and 23. Across,
; that is only the fine scroll, which can change anywhere on the screen. Down,
; the VIC starts a character row on each line whose low three bits are the
; fine scroll (a "bad line"), so with the map's fine scroll (0-7) row 22 would
; start anywhere in eight lines, and the text would bob as the map moves. So
; at the end of line $DC, once row 20 has begun whatever the fine scroll,
; this sets it to 7: row 22 starts at $E7 every frame, and 22 and 23 are
; $E7-$F6. The same write picks 25 rows, so the bottom border starts at $FB,
; not $F7, and the top four lines of row 24 show too, $F7-$FA: twenty lines
; for the window. (Row 21 starts where it would have, or, if the
; write came before its bad line, at $DF; or starts again at $DF; in every
; case the VIC has counted it once by $E7.) What it shows between the map
; and the text depends on all that, so the same write turns on extended
; colour, which with multicolour is a mode with no colours at all: black,
; whatever the characters, from here to line $E6, where the second interrupt
; turns it off again just before the text. Black on black: a band below the
; map, always the same.
;
; When the first write lands. It must come after the last of the map's
; pixels on $DC, the map's last line, and before $DD's are drawn; and with
; the map's fine scroll 5, whose bad line (row 21's) is $DD, before the VIC
; takes the CPU for that line, at cycle 12. So it is timed to the right
; border at the end of $DC: the interrupt is asked for on $D9
; (SPLITLINE - SPLIT_EARLY), loops on $D012 to the start of $DC, and waits
; there (splitdly) to cycle 58-63 of it, or 0-5 of $DD. With fine scroll 4,
; whose bad line is $DC itself, the VIC's 40 cycles are most of that wait.
; (Written as the line starts, it came behind those cycles at cycle 55 of
; $DD, and that line showed the map below the bottom corners: the flicker
; walking north and south. Written by an interrupt asked for on $DC, a few
; cycles late was a few pixels of $DD.) The three lines' lead lets the
; interrupt come in a line late and still be on time; one later than that
; writes at once.
;
; Nor may the first write change the fine scroll as the VIC decides a bad
; line: on $DD with fine scroll 5 that counts a row too many, and row 23
; shows in row 22's place for a frame. So with fine scroll 5 the first write
; keeps the map's fine scroll (writing the same one changes nothing for the
; VIC) and only turns the band black, and the fine scroll 7 waits for $DE.
; mx_next works the write out beforehand (split11). Later than cycle 58 of
; $DF, with fine scroll 0, the VIC would count row 21 twice; a write that
; late (--peek sm_splitline is the latest line seen just after it) means
; something held interrupts off for lines.
;
; The second write has to land at the end of line $E6, in the right border,
; after the last of its pixels and before $E7's bad line. It is asked for on
; $E3 (TEXTLINE), with the same line's lead, and waits for $E5 to pass and
; then some 55 cycles. A late one must not wait: the write would then come
; partway across $E7, and the left of the names' line would be black. So it
; writes at once if it starts on $E6 or later, and the split does its work
; itself if it ends on TEXTLINE or later, when it would be missed.
;
; So nothing may keep interrupts off from some twenty lines before $D9 to
; $E6 for more than a line or so. What does it otherwise:
;  - sm_guard's copies, and ow-isles' drawing (wfog.s's isl_run), which
;    is given only as much time as there is before sm_guard0;
;  - gen_run()'s switch to the builder (ow_gen.s's SPLIT0);
;  - the flip's interrupt itself, on NTSC, whose colour copy (interrupts
;    on) can end just before the split: what it does after (the people's
;    sprites, the music, the keyboard's scan, gen_preempt's switch) would
;    hold the split back by lines. So if the copy ends that near, the
;    people go with interrupts on (no event is left to race them for
;    $D010), the music, which banks the KERNAL out, is left to the text's
;    interrupt to play after its write (tune_owed), the keyboard is scanned
;    with interrupts on, and a switch to the builder waits for the text;
;  - an event of the multiplexer's (irq_mid), after which the split's line
;    may have gone by: irq_mid then does the split at once rather than miss
;    it, which would leave the text on the map's colour and scroll.
; The KERNAL's GETIN keeps them off for a line or so; the lead covers it.
; Measured in VICE by stopping on every write to $D011 and grabbing the
; frame (VICE's own picture): a frame in some thousands still shows a line.
;
; The flip's interrupt at IRQLINE (252) puts the map's own scroll back for
; the next frame, and its 24 rows: no sooner, for the VIC decides on $FB
; whether the border starts there (25 rows), and 24 rows written before then
; would keep it open all the way down; and line $FA shows row 24, so nothing
; of the VIC's may change on it. The others are a few dozen cycles (and the waits) and leave by
; $EA81: only the flip's goes on to the KERNAL's keyboard scan.
irq_text:
        lda     #$01
        sta     $D019
        lda     irqstep
        cmp     #2
        beq     @text
        ldx     split11         ; extended colour, multicolour: black; and
        lda     #SPLITLINE - 1  ; the fine scroll 7, 25 rows (mx_next): here
:       cmp     $D012           ; on SPLITLINE - 3, to the start of
        bcs     :-              ; SPLITLINE (cycle 0-6), then to its end
        .assert >* = >:-, error, "irq_text: the poll for SPLITLINE crosses a page"
        ldy     splitdly
        lda     $D012           ; (or at once if late)
        cmp     #SPLITLINE + 1
        bcs     :++
:       dey
        bne     :-
        .assert >* = >:-, error, "irq_text: the split's wait crosses a page"
:       stx     $D011
        lda     #0
        sta     $D021
        lda     #$18            ; text: no fine scroll, 40 columns
        sta     $D016
        txa                     ; or the map's own fine scroll kept (5, not
        and     #2              ; 7), row 21's bad line on this line: the
        bne     :++             ; scroll once the line is past
        lda     #SPLITLINE + 1
:       cmp     $D012
        bcs     :-
        txa
        ora     #7
        sta     $D011
:       lda     $D012           ; (the latest yet, for --peek)
        cmp     _sm_splitline
        bcc     :+
        sta     _sm_splitline
:       cmp     #TEXTLINE       ; this late (held behind the flip's colour,
        bcs     @text           ; on NTSC), the text's interrupt would be
        lda     #TEXTLINE       ; missed: its work now instead
        sta     $D012
        lda     #2
        sta     irqstep
        jmp     $EA81
@text:  lda     den             ; the text's, ready
        ora     #$0F            ; (25 rows: row 24's top four lines show)
        tax
        lda     #TEXTWAIT
        cmp     $D012           ; already on the line after (late): at
        bcc     @now            ; once, for the text's first line is next
@line:  cmp     $D012           ; to the start of the line after
        bcs     @line
        .assert >* = >@line, error, "irq_text: the line's poll loop crosses a page (a cycle a pass)"
        ldy     #10             ; and into its right border: about 55 cycles
@wait:  dey
        bne     @wait
        nop
@now:   stx     $D011
        lda     #IRQLINE
        sta     $D012
        lda     #0
        sta     irqstep
        lda     tune_owed       ; the music the flip's interrupt left, if
        beq     :+              ; it ran late (the flip's colour copy, on
        lda     #0              ; NTSC)
        sta     tune_owed
        jsr     ow_tune_irq
:       jmp     $EA81

; void sm_guard(void) -- wait while the split is near: from about twenty
; lines before it until it is done. For whatever is about to keep interrupts
; off for up to sixteen lines (a row copied out of the vault, an REU
; transfer), which would hold the split back past where it works. Clobbers A.
GUARD0 = SPLITLINE - SPLIT_EARLY - 17  ; (the split is asked for early)
GUARD1 = TEXTWAIT + 3
sm_guard0 = GUARD0              ; (wfog.s's isl_run: how long it has)
sm_guard1 = GUARD1
        .export sm_guard0, sm_guard1
sm_guard:
_sm_guard:
:       lda     $D012
        cmp     #GUARD0
        bcc     @ok
        cmp     #GUARD1
        bcc     :-
@ok:    rts

        .segment "HICODE"       ; (the rest of the window: MAIN is full)

; void __fastcall__ sm_say_raw(const char *s) -- a line of text: the
; window's bottom line moves up into the top one, and s (PETSCII, up to 40)
; is the new bottom line, in the colour sm_ink (0-7), in both screens.
; (stlow.s's sm_say() clears the party's status off the window first.)
_sm_say_raw:
        sta     ptr1
        stx     ptr1+1
        ldx     #39
@up:    lda     SCRA + (TEXTROW+1)*40,x
        sta     SCRA + TEXTROW*40,x
        sta     SCRB + TEXTROW*40,x
        lda     $D800 + (TEXTROW+1)*40,x
        sta     $D800 + TEXTROW*40,x
        dex
        bpl     @up
        ldy     #0
@ch:    lda     (ptr1),y
        beq     @pad
        jsr     font_of
        sta     SCRA + (TEXTROW+1)*40,y
        sta     SCRB + (TEXTROW+1)*40,y
        lda     _sm_ink
        and     #7              ; 8-15 would be a multicolour character
        sta     $D800 + (TEXTROW+1)*40,y
        iny
        cpy     #40
        bne     @ch
        rts
@pad:   lda     #FONT + $20
        sta     SCRA + (TEXTROW+1)*40,y
        sta     SCRB + (TEXTROW+1)*40,y
        iny
        cpy     #40
        bne     @pad
        rts

; PETSCII in A to the text's character: its screen code in the lowercase
; set, from FONT. What has none is a space.
font_of:
        cmp     #$20
        bcc     @sp
        cmp     #$40
        bcc     @add            ; $20-$3F: the same
        cmp     #$60
        bcc     @low            ; $40-$5F: a-z and @[£]^<-
        cmp     #$C0
        bcc     @sp
        cmp     #$E0
        bcs     @sp
        and     #$7F            ; $C0-$DF: A-Z
        bne     @add            ; (always)
@low:   and     #$1F
        .byte   $2C             ; (skips the two-byte lda)
@sp:    lda     #$20
@add:   clc
        adc     #FONT
        rts

        .segment "OWLO"         ; (for HICODE's room)
; void sm_text_clear(void) -- both lines blank, and row 24, whose top four
; lines show under them (see "The text window").
_sm_text_clear:
        ldx     #3*40 - 1
        lda     #FONT + $20
:       sta     SCRA + TEXTROW*40,x
        sta     SCRB + TEXTROW*40,x
        dex
        bpl     :-
        rts

; The font: the game's own letters, the bold ones the screens of text have,
; as the lowercase set's first 96 (screen codes 0-$5F), with a coin, a
; draught and an arrow on its last three graphics characters (ow_font, OW-DATA's:
; tools/mkowfont.py), into the character set from FONT. Above anything a
; tile set has (mkoverworld.py keeps them under it), so it is done once,
; by sm_init, and is OWSTART's with it.
        .segment "OWSTART"
font_copy:
        ldx     #0
:       lda     ow_font,x
        sta     CHARS + FONT*8,x
        lda     ow_font + $100,x
        sta     CHARS + FONT*8 + $100,x
        lda     ow_font + $200,x
        sta     CHARS + FONT*8 + $200,x
        inx
        bne     :-
        rts

; void sm_init(void) -- the hero into the VIC's bank. The display stays as
; it is until sm_show(); a tile set goes in with sm_tileset(). Called once,
; by engine.c's start(), and with what only it calls (copy8s, mx_corners,
; font_copy) in OWSTART, at the start of the slot, which the first overlay
; loads over: it writes the sprite blocks ($5000), the font's characters
; ($4D00-$4FFF), the corners ($7F00) and the text rows, none of them in
; OWSTART.
_sm_init:
        lda     #$10
        sta     den
        lda     #<ow_sprites
        sta     ptr1
        lda     #>ow_sprites
        sta     ptr1+1
        lda     #<SPRITES
        sta     ptr2
        lda     #>SPRITES
        sta     ptr2+1
        lda     ow_nsprites     ; 64 bytes a frame: eight eights
        asl     a
        asl     a
        asl     a
        sta     cnt
        jsr     copy8s

        lda     #7 - 4
        ora     #$10
        sta     pend16
        sta     pend11
        lda     #0
        sta     pendswap
        sta     irqstep
        lda     #COLOR_WHITE
        sta     _sm_ink
        jsr     mx_corners
        jsr     font_copy
        jmp     _sm_text_clear

COLOR_WHITE = 1

; Copy cnt lots of 8 bytes from ptr1 to ptr2.
copy8s:
        ldy     #0
@l:     lda     (ptr1),y
        sta     (ptr2),y
        iny
        bne     :+
        inc     ptr1+1
        inc     ptr2+1
:       tya
        and     #7
        bne     @l
        dec     cnt
        bne     @l
        rts

        .segment "CODE"

; void sm_show(void) -- switch the VIC over to the scrolling screen, with the
; hero in the middle, and start the interrupt.
_sm_show:
        sei
        lda     $DD00           ; VIC bank 1
        and     #$FC
        ora     #$02
        sta     $DD00
        lda     _sm_front
        beq     :+
        lda     #D018_B
        .byte   $2C
:       lda     #D018_A
        sta     $D018
        lda     pend16
        sta     $D016
        lda     pend11
        sta     $D011
        lda     #0
        sta     $D020

        lda     _ow_spr1        ; the hero: sprite 0, multicolour
        sta     $D025
        lda     _ow_spr2
        sta     $D026
        lda     _sm_tunic       ; the leader's colour
        sta     $D027
        lda     _sm_skin        ; and their skin, hi-res over it
        sta     $D02E
        lda     #%01111001      ; the hero and the people multicolour,
        sta     $D01C           ; the corners and the skin not, and
        lda     #%00000110      ; the corners doubled
        sta     $D017
        sta     $D01D
        lda     #%00000100
        sta     $D010
        lda     #0
        sta     $D01B
        sta     $D028           ; the corners: black, at the top
        sta     $D029
        lda     #CXL
        sta     $D002
        lda     #<CXR
        sta     $D004
        lda     #CYT
        sta     $D003
        sta     $D005
        lda     #1
        sta     $D015           ; (the interrupt puts the rest on)
        lda     #179            ; see engine.c: the square at 148, 84
        sta     $D000
        sta     $D00E
        lda     #138
        sta     $D001
        sta     $D00F

        ldx     #<NMI_NTSC      ; the corners' NMI: CIA 2's timer A
        ldy     #>NMI_NTSC
        lda     $02A6
        beq     :+
        ldx     #<NMI_PAL
        ldy     #>NMI_PAL
:       stx     nmi_at
        sty     nmi_at+1
        lda     #<mx_nmi
        sta     $0318
        lda     #>mx_nmi
        sta     $0319
        lda     #0
        sta     $DD0E           ; (the flip's interrupt starts it)
        lda     #$7F
        sta     $DD0D
        lda     #$81
        sta     $DD0D
        lda     $DD0D

        lda     #$7F            ; the CIA's timer interrupt off ...
        sta     $DC0D
        lda     $DC0D
        lda     #<irq           ; ... and a raster one instead
        sta     $0314
        lda     #>irq
        sta     $0315
        lda     #IRQLINE
        sta     $D012
        lda     $D011
        and     #$7F
        sta     $D011
        lda     #$01
        sta     $D01A
        sta     $D019
        cli
        rts

; void sm_quit(void) -- the machine as the KERNAL had it: its interrupt,
; VIC bank 0 and the text screen, no sprites, so that a program can be
; loaded over this one (ow_run).
_sm_quit:
        sei
        lda     #0
        sta     $D01A           ; no raster interrupt
        sta     $D015           ; no sprites
        sta     $DD0E           ; no NMI, and the KERNAL's handler back
        lda     #$7F
        sta     $DD0D
        lda     $DD0D
        lda     #<$FE47
        sta     $0318
        lda     #>$FE47
        sta     $0319
        lda     #$FF
        sta     $D019
        lda     #<$EA31
        sta     $0314
        lda     #>$EA31
        sta     $0315
        lda     #$81            ; the CIA's timer interrupt again
        sta     $DC0D
        lda     $DD00           ; VIC bank 0
        ora     #$03
        sta     $DD00
        lda     #$17            ; the screen at $0400, the lowercase set
        sta     $D018
        lda     #$1B
        sta     $D011
        lda     #$C8
        sta     $D016
        cli
        rts

        .segment "RODATA"

; A screen row's offset, row * 40, for the rows the edges use.
rowlo40:
        .repeat 26, N
        .byte   <(N * 40)
        .endrep
rowhi40:
        .repeat 26, N
        .byte   >(N * 40)
        .endrep

; The map's rows: WORLD + y * 64.
rowlo:
        .repeat 64, N
        .byte   <(WORLD + N * 64)
        .endrep
rowhi:
        .repeat 64, N
        .byte   >(WORLD + N * 64)
        .endrep
