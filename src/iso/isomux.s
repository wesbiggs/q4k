; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the oblique towns' raster interrupt (owiso): the
; people's sprites, more of them than the VIC has (as the fight shows more,
; src/fight/mux.s), the smooth scroll of a step, and the text window's
; split (the engine's, src/ow/smooth.s's "The text window").
;
; The corners. The map's four are rounded off as the engine's are
; (src/ow/smooth.s, "The viewport's corners", and the fight's): black
; outside a quarter circle of three squares' radius. Real sprites 0 and 1,
; hi-res, black, doubled both ways, in front of everyone, are the top two
; from the top of the frame, and the bottom two from line LINE_CNR (an
; event of its own, sched()), to the end of SPLITLINE: the split leaves
; them on. Their blocks are at CORNERS, after the party's figures
; (tools/mkiso.py draws them from src/fight/corners.s). Their DMA costs a
; step on NTSC some 10,000 cycles, which follow.s's quicker sums paid for.
;
; The people. owiso.c's are up to sixteen sprites, each with its own
; block (masked for where it stands). mx_plan() (below, once a step) sorts
; them by how high they stand on the screen and gives each a real sprite
; in turn, 7 down to 2 and round again: so of two that
; overlap, the lower on the screen, the nearer the viewer, has the lower
; number and is drawn in front, as the town's painter's order wants. The
; first six are set at the top of the frame; each one after wants the
; real sprite given out six before it, free once the raster is 22 lines
; past that one's y, and is given an event on that line, on which this
; interrupt writes its registers. Two plans are kept (at +0 and +16 of each
; table below), each with a script of its own: the main program fills the
; one not on show and sets mx_pending, and the top of a frame takes it up
; once the script on show has played its last frame. So a step's plan and
; script are made while the step before it plays, and steps follow one
; another with no frame between them.
;
; The script. A step is eight frames (owiso.c's walk(), with
; mx_script() below), and its plan is made for its frame 0, the camera
; where the step starts: the step before's last, so frame 0 is not shown
; again unless it flips (a roof off or on). For each frame f (0-8) the
; script has the map's fine scroll (sc_d011, sc_d016), how far the camera
; has moved from frame 0 (sc_dx, sc_dy: every sprite is moved back by
; it), how far each of the party (up to four) has walked (mv_x, mv_y: the
; plan's entries that are theirs, p_mov, move by that too), and whether
; the screen flips (sc_flip: the $D018 to show), when the camera has
; crossed a character. The top of each frame takes the script's next
; frame, so the step runs at a frame a frame whatever the main program is
; doing; which meanwhile draws the next flip's screen into the hidden one,
; its colours into mx_cbuf, and sets mx_ready. A flip whose screen is not
; ready waits, the frame before it shown again (a hitch: owiso.c's
; camera and service() see to it that there is time). The flip copies
; mx_cbuf into colour RAM, interrupts on, top down and ahead of the beam
; (some 9,500 cycles from line 252; the beam reaches the map at $37,
; about 7,000 later). A sprite the camera's move puts off the map (below
; YMAX, or past either side) is put where nothing shows. Events stay on the plan's lines less
; the camera's move; one past EVLAST is left out.
;
; The text window. The map is rows 0-21, scrolled, in 24 rows (its top
; under the border to $37, which hides the fine scroll there) and 38
; columns; the window is rows 22-24, still, 40 columns, in a character set
; of its own (TEXTCH: so the map has all 256), shown $E7-$FA. The split is
; the engine's, line for line: on $D9 the sprites go off; then, timed to
; the end of $DC (SPLITLINE), extended colour on with multicolour (a mode
; that shows black), 25 rows (so that the border starts at $FB, below row
; 24's top four lines) and the fine scroll 7, so that whatever the map's
; scroll was, row 22 starts on $E7: a black band $DD-$E6, the same every
; frame. With the map's scroll 5, whose bad line (row 21's) is $DD, that
; write keeps the 5 and the 7 waits for $DE (a change as the VIC decides
; the bad line counts a row too many). At the end of $E6 extended colour
; goes off, for the text. The waits are the engine's (SPLIT_DLY,
; SPLIT_DBAD, irq_text's), and so are the reasons, in its long comment.
; No sprite may be drawn on $DC, where it would take the write's cycles:
; nobody is shown below YMAX.
;
; The top: line 252 (no sooner: the VIC decides on $FB that the border
; starts there, as 25 rows want, and 24 rows written before then would keep
; it open), the map's scroll and 24 rows, the screen, the corners at the
; top and the first six sprites; then, with interrupts on (the events and the split come in over
; it), the colours if it flipped, the sound effects (sfx.s's sfx_tick), the
; town's tune (ow_play.s's owt_music_frame, which the program has started,
; or nothing), and the
; KERNAL's own work (keyboard, jiffy clock) through $EA31. The others go
; through $EA81. It is the KERNAL's IRQ vector ($0314), the CIA's timer
; interrupt off. The tune plays with the KERNAL out, so an event then comes
; in by the vector in the RAM under it (irqram), which banks it in and back.
; It uses no zero page: the C program's may be in use.

        .export _mx_start, _mx_pending, _mx_cur, _mx_ready, _mx_bg
        .export _p_x, _p_xh, _p_y, _p_bit, _p_num, _p_ptr, _p_col, _p_mov
        .export _p_line, _p_n, _p_ena
        .export _sc_n, _sc_f, _sc_d011, _sc_d016, _sc_dx, _sc_dxh, _sc_dy
        .export _sc_flip, _mv_x, _mv_y, _mx_cbuf, _mx_shown, _mx_plan
        .export _mx_script, _ms_n, _ms_sb, _ms_mb, _ms_hx, _ms_hy, _ms_pvx
        .export _ms_pvy, _ms_flip, _cx_max, _cy_max, _mx_sptr
        .import _mp_x, _mp_y, _seen, _wcol, _npeople, _cam_x, _cam_y, _byy
        .import _mx_drops, _owt_music_frame, sfx_tick

TOP       = 252
SPLITLINE = $DC                 ; the engine's (smooth.s)
SPLIT     = SPLITLINE - 3       ; the split's interrupt
SPLIT_YS  = (SPLITLINE + 1) & 7 ; the fine scroll whose bad line is the write's
SPLIT_BAD = SPLITLINE & 7       ; and the one whose bad line is SPLITLINE
SPLIT_DLY  = 8                  ; the wait to the end of SPLITLINE
SPLIT_DBAD = 1                  ; with that bad line's cycles taken
TEXTWAIT  = $E5                 ; the text's write: once this is past
EVLAST    = SPLIT - 4           ; the last line an event may be on
YMAX      = SPLITLINE - 15      ; the lowest sprite (16 lines of picture)
TEXTCH    = $02                 ; $D018's character set bits for $4800
NFRAMES   = 9                   ; the script's frames, 0-8
PARTY     = 4                   ; the party: people 0-3 (owiso.c's ISO_PARTY)
SPRBLOCK  = 176                 ; sprite block 0, $6C00
NREAL     = 6                   ; the people's real sprites: 7 down to 2
CORNERS   = $7F00               ; the corners' four blocks (owiso.c's FIGS'
CBLK      = (CORNERS & $3FFF) / 64  ; last): TL, TR, BL, BR
CXL       = 31                  ; the engine's (smooth.s): the 38 columns'
CXR       = 31 + 304 - 48       ; first pixel, the right corner's (x > 255)
CYT       = 54                  ; the map's first line less 1
CYB       = SPLITLINE - 42      ; the bottom ones, ending on SPLITLINE
LINE_CNR  = 110                 ; they go down (from CYT + 43 to CYB)
CAM_X     = 149                 ; owiso.c's: the hero's place in the
CAM_Y     = 92                  ; window, less the camera's fine scroll

        .segment "BSS"

; Two plans, sixteen entries each (the second's at +16). Entry j uses real
; sprite p_num[j], whose bit is p_bit[j]; its place, for the script's
; frame 0, is p_x + 256 p_xh, p_y; p_mov is which of the party it is
; (0 to PARTY - 1), PARTY for none; p_line the line its event is on (from the seventh).
_p_x:    .res 32
_p_xh:   .res 32
_p_y:    .res 32
_p_bit:  .res 32
_p_num:  .res 32
_p_ptr:  .res 32
_mx_sptr: .res 2 * PARTY        ; each plan's party's stride blocks (0: none)
soff:    .res 1                 ; the plan's in mx_sptr
_p_col:  .res 32
_p_mov:  .res 32
_p_line: .res 32
_p_n:    .res 32                ; at +0 and +16: how many entries
_p_ena:  .res 32                ; ... the first six's bits, and the corners'
_mx_pending: .res 1             ; the plan not on show is ready, and its
_mx_cur: .res 1                 ; script; the plan on show: 0 or 16
_mx_ready: .res 1               ; the hidden screen is drawn for the next flip
_mx_shown: .res 1               ; the $D018 shown
_mx_bg:  .res 1                 ; the map's background
; Two scripts, as two plans: the first's at +0 of each table, the
; second's at +NFRAMES (the party's walk at +PARTY NFRAMES); the plan at +0
; has the first.
_sc_n:    .res 2                ; the script: its last frame
_sc_f:    .res 1                ; and the frame shown
_sc_d011: .res 2 * NFRAMES
_sc_d016: .res 2 * NFRAMES
_sc_dx:   .res 2 * NFRAMES      ; the camera's move, x (16 bits) and y
_sc_dxh:  .res 2 * NFRAMES
_sc_dy:   .res 2 * NFRAMES      ; (signed)
_sc_flip: .res 2 * NFRAMES      ; 0, or the $D018 to flip to
_mv_x:    .res 2 * PARTY * NFRAMES      ; each of the party's walk, x and y, frame
_mv_y:    .res 2 * PARTY * NFRAMES      ; by frame, a member's after another's
sbase:    .res 1                ; the script shown: 0 or NFRAMES
mbase:    .res 1                ; and its walk: 0 or PARTY NFRAMES
snum:     .res 1                ; and its last frame
_mx_cbuf: .res 22 * 40          ; the next flip's colour RAM
; This frame's
cdx:     .res 2
cdy:     .res 2
mox:     .res PARTY + 1         ; (the last: nobody's, 0)
moxh:    .res PARTY + 1
moy:     .res PARTY + 1
moyh:    .res PARTY + 1
flipped: .res 1
split11: .res 1
splitdly: .res 1
nxt:     .res 1                 ; the next entry
last:    .res 1                 ; one past the last entry
phase:   .res 1                 ; 0 the top next, 1 an event, 2 the split
cdown:   .res 1                 ; the corners have gone down this frame
cline:   .res 1                 ; sched()'s
tx:      .res 2                 ; put()'s
ty:      .res 2
; mx_plan()'s: those who show, unsorted, their order, and the rest
pk_y:    .res 16
pk_xl:   .res 16
pk_xh:   .res 16
pk_who:  .res 16
pord:    .res 16
lasty:   .res 8                 ; each real sprite's last y
pn:      .res 1                 ; how many show
pi:      .res 1
pk:      .res 1                 ; entries made
pc:      .res 1
pr:      .res 1
pa:      .res 1
ay:      .res 1
axl:     .res 1
axh:     .res 1
pline:   .res 1
pt:      .res 1
pbase:   .res 1
; mx_script()'s: what it is given, and what it gives back (ms_flip)
_ms_n:   .res 1                 ; the script's last frame
_ms_sb:  .res 1                 ; where it goes: 0 or NFRAMES
_ms_mb:  .res 1                 ; and the party's walks: 0 or PARTY NFRAMES
_ms_hx:  .res 2                 ; the hero at frame 0, in the map's pixels
_ms_hy:  .res 2
_ms_pvx: .res PARTY             ; each of the party's walk a frame, x and y
_ms_pvy: .res PARTY
_ms_flip: .res NFRAMES          ; a flip at the frame: 1
_cx_max: .res 2                 ; the camera's limits
_cy_max: .res 2
mhx:     .res 2
mhy:     .res 2
mcx:     .res 2
mcy:     .res 2
mf:      .res 1

        .segment "CODE"

; void mx_plan (void): the plan not on show, from each person i's sprite
; place with the camera at 0 (mp_x[i], mp_y[i]) less the camera (cam_x,
; cam_y), for those seen[i]: those whose sprite is on the map (x 0-511,
; y 0 to YMAX + 8), sorted by y and then x (the east one, nearer, after:
; it gets the lower sprite, in front), each given real sprite 7, 6 ... 2
; and round again; the seventh on takes the sixth before it 22 lines after
; that one's y, if it stands 3 lines below that, or is left out
; (mx_drops counts them). They are taken in byy's order, the town's
; people sorted by where they stand and then the party, so that the sort
; has only the party to move. About 3,000 cycles for sixteen.
_mx_plan:
        lda #0
        sta pn
        sta pi
@each:  ldx pi
        cpx _npeople
        beq @sort
        lda _byy,x              ; (nearly in order: a quicker sort)
        tax
        lda _seen,x
        beq @skip
        txa
        asl a
        tay
        lda _mp_y,y
        sec
        sbc _cam_y
        sta pt
        lda _mp_y+1,y
        sbc _cam_y+1
        bne @skip               ; above or below
        lda pt
        cmp #YMAX + 9
        bcs @skip
        lda _mp_x,y
        sec
        sbc _cam_x
        sta axl
        lda _mp_x+1,y
        sbc _cam_x+1
        cmp #2
        bcs @skip               ; left (negative) or right
        ldy pn
        sta pk_xh,y
        lda axl
        sta pk_xl,y
        lda pt
        sta pk_y,y
        txa
        sta pk_who,y
        tya
        sta pord,y
        inc pn
@skip:  inc pi
        bne @each               ; (always)

@sort:  lda #1                  ; insertion, by y, x
        sta pi
@si:    lda pi
        cmp pn
        bcs @plan
        tay
        ldx pord,y
        stx pa
        lda pk_y,x
        sta ay
        lda pk_xh,x
        sta axh
        lda pk_xl,x
        sta axl
@sj:    cpy #0
        beq @put
        ldx pord-1,y
        lda pk_y,x
        cmp ay
        bcc @put
        bne @shift
        lda pk_xh,x
        cmp axh
        bcc @put
        bne @shift
        lda pk_xl,x
        cmp axl
        bcc @put
        beq @put
@shift: txa
        sta pord,y
        dey
        jmp @sj
@put:   lda pa
        sta pord,y
        inc pi
        jmp @si

@plan:  lda _mx_cur
        eor #16
        sta pbase
        lda #0
        sta pk
        sta pi
        sta _mx_drops
@pl:    ldx pi
        cpx pn
        bne :+
        jmp @done
:       lda pord,x
        sta pc
        ldx pk                  ; real sprite 7, 6 ... 2 and round
        lda realof,x
        sta pr
        lda #0
        sta pline
        cpx #NREAL
        bcc @take
        ldx pr                  ; the seventh on: its event's line
        lda lasty,x
        clc
        adc #22
        sta pline
        cmp #EVLAST + 1
        bcs @drop
        adc #3                  ; (carry clear)
        sta pt
        ldy pc
        lda pk_y,y
        cmp pt
        bcc @drop               ; too close below it
@take:  lda pbase
        clc
        adc pk
        tax
        ldy pc
        lda pk_xl,y
        sta _p_x,x
        lda pk_xh,y
        sta _p_xh,x
        lda pk_y,y
        sta _p_y,x
        ldy pr
        sta lasty,y
        tya
        sta _p_num,x
        lda bits,y
        sta _p_bit,x
        lda pline
        sta _p_line,x
        ldy pc
        lda pk_who,y
        tay
        ora #SPRBLOCK
        sta _p_ptr,x
        lda _wcol,y
        sta _p_col,x
        tya
        cmp #PARTY
        bcc :+
        lda #PARTY
:       sta _p_mov,x
        inc pk
        bne @next               ; (always)
@drop:  inc _mx_drops
@next:  inc pi
        jmp @pl
@done:  ldx pbase
        lda pk
        sta _p_n,x
        cmp #NREAL
        bcc :+
        lda #NREAL
:       tay
        lda ena,y
        sta _p_ena,x
        rts

bits:   .byte $01, $02, $04, $08, $10, $20, $40, $80
ena:    .byte $03, $83, $C3, $E3, $F3, $FB, $FF     ; the corners, and n
realof: .byte 7, 6, 5, 4, 3, 2, 7, 6, 5, 4, 3, 2, 7, 6, 5, 4

; void mx_script (void): a step's script, ms_n frames at ms_sb of the
; tables, from the camera at (cam_x, cam_y): each frame's camera for the
; hero at (ms_hx, ms_hy) plus his walk (ms_pvx[0], ms_pvy[0] a frame),
; him at (CAM_X, CAM_Y) in the window and the window kept on the map (cx_max,
; cy_max), as its fine scroll and its move from frame 0; ms_flip[f] set
; where the camera's character changes. And the party's walks, all nine
; frames, at ms_mb. The caller queues the flips. Some 1,500 cycles.
_mx_script:
        ldx _ms_mb              ; the walks
        ldy #0
@m:     lda #0
        sta pt
        sta pa
        lda #NFRAMES
        sta pi
@mf:    lda pt
        sta _mv_x,x
        clc
        adc _ms_pvx,y
        sta pt
        lda pa
        sta _mv_y,x
        clc
        adc _ms_pvy,y
        sta pa
        inx
        dec pi
        bne @mf
        iny
        cpy #PARTY
        bne @m

        lda _ms_hx              ; the camera
        sta mhx
        lda _ms_hx+1
        sta mhx+1
        lda _ms_hy
        sta mhy
        lda _ms_hy+1
        sta mhy+1
        lda _cam_x
        sta mcx
        lda _cam_x+1
        sta mcx+1
        lda _cam_y
        sta mcy
        lda _cam_y+1
        sta mcy+1
        lda #0
        sta mf
        sta _ms_flip
        jmp @out                ; frame 0: where it is

@frame: lda #0
        sta pt                  ; (a flip)
        lda _ms_pvx             ; the hero a frame on
        jsr sext
        tay
        lda _ms_pvx
        clc
        adc mhx
        sta mhx
        tya
        adc mhx+1
        sta mhx+1
        lda _ms_pvy
        jsr sext
        tay
        lda _ms_pvy
        clc
        adc mhy
        sta mhy
        tya
        adc mhy+1
        sta mhy+1
        lda mcx                 ; x: the character it was on
        and #$F8
        sta axl
        lda mcx+1
        sta axh
        lda mhx                 ; cx = hx - CAM_X, 0 to cx_max
        sec
        sbc #CAM_X
        tax
        lda mhx+1
        sbc #0
        bcs :+
        lda #0
        tax
:       sta pc                  ; (16 bits: A high, X low)
        cpx _cx_max
        sbc _cx_max+1
        lda pc
        bcc :+
        ldx _cx_max
        lda _cx_max+1
:       stx mcx
        sta mcx+1
        cmp axh
        bne @fx
        txa
        and #$F8
        cmp axl
        beq :+
@fx:    inc pt
:       lda mcy                 ; y the same, with CAM_Y
        and #$F8
        sta axl
        lda mcy+1
        sta axh
        lda mhy
        sec
        sbc #CAM_Y
        tax
        lda mhy+1
        sbc #0
        bcs :+
        lda #0
        tax
:       sta pc                  ; (16 bits: A high, X low)
        cpx _cy_max
        sbc _cy_max+1
        lda pc
        bcc :+
        ldx _cy_max
        lda _cy_max+1
:       stx mcy
        sta mcy+1
        cmp axh
        bne @fy
        txa
        and #$F8
        cmp axl
        beq :+
@fy:    inc pt
:       ldx mf
        lda pt
        sta _ms_flip,x

@out:   lda mf                  ; frame mf's fine scroll and move
        clc
        adc _ms_sb
        tax
        lda mcy
        and #7
        eor #$17
        sta _sc_d011,x
        lda mcx
        and #7
        eor #$17
        sta _sc_d016,x
        lda mcx
        sec
        sbc _cam_x
        sta _sc_dx,x
        lda mcx+1
        sbc _cam_x+1
        sta _sc_dxh,x
        lda mcy
        sec
        sbc _cam_y
        sta _sc_dy,x
        lda mf
        cmp _ms_n
        bcs @done
        inc mf
        jmp @frame
@done:  rts

; void mx_start (void): the interrupt on, from the next frame's top.
.proc _mx_start
        sei
        lda #$7F
        sta $DC0D               ; the CIA's timer interrupt off
        lda $DC0D
        lda #<irq
        sta $0314
        lda #>irq
        sta $0315
        lda #<irqram            ; (with the KERNAL in, these reach the RAM
        sta $FFFE               ; under it)
        lda #>irqram
        sta $FFFF
        lda #0
        sta phase
        sta $D027               ; the corners: black, hi-res, doubled, in
        sta $D028               ; front of everyone (the lower the number
        sta $D01B               ; the nearer)
        lda #$FC
        sta $D01C
        lda #$03
        sta $D017
        sta $D01D
        lda #CXL
        sta $D000
        lda #<CXR
        sta $D002
        lda $D011
        and #$7F
        sta $D011
        lda #TOP
        sta $D012
        lda #1
        sta $D01A
        sta $D019
        cli
        rts
.endproc

; Entry X's registers: its real sprite's place, colour and block (in the
; shown screen's pointers: ptrs, set at the top), and its bit of $D010.
; Its place is the plan's, less the camera's move, and its own walk if it
; is one of the party; off the map, nowhere.
put:    lda _p_y,x
        sec
        sbc cdy
        sta ty
        lda #0
        sbc cdy+1
        sta ty+1
        lda _p_x,x
        sec
        sbc cdx
        sta tx
        lda _p_xh,x
        sbc cdx+1
        sta tx+1
        ldy _p_mov,x
        lda ty
        clc
        adc moy,y
        sta ty
        lda ty+1
        adc moyh,y
        sta ty+1
        lda tx
        clc
        adc mox,y
        sta tx
        lda tx+1
        adc moxh,y
        sta tx+1
        bne :+                  ; on the map?
        lda ty+1
        bne @off
        beq @y                  ; (always)
:       cmp #1
        bne @off
        lda tx
        cmp #344 - 256
        bcs @off
        lda ty+1
        bne @off
@y:     lda ty
        beq @off
        cmp #YMAX + 1
        bcc @on
@off:   lda #0
        sta ty
        sta tx
        sta tx+1
@on:    lda _p_num,x
        asl a
        tay
        lda tx
        sta $D000,y
        lda ty
        sta $D001,y
        ldy _p_num,x
        lda _p_col,x
        sta $D027,y
        lda _p_mov,x            ; its block, or one of the party's strides
        cmp #PARTY              ; (owiso.c's walk() and service())
        bcs @blk
        adc soff                ; (C clear)
        tay
        lda _mx_sptr,y
        ldy _p_num,x
        cmp #0
        bne ptrs
@blk:   lda _p_ptr,x
ptrs:   sta $43F8,y             ; (the high byte set at the top)
        lda _p_bit,x
        eor #$FF
        and $D010
        ldy tx+1
        beq :+
        ora _p_bit,x
:       sta $D010
        rts

; An event's line: the plan's less the camera's move (A, for entry X).
evline: lda _p_line,x
        sec
        sbc cdy
        rts

; A, signed, to 16 bits: the high byte in A
sext:   and #$80
        beq :+
        lda #$FF
:       rts

irq:    lda $D019
        sta $D019
        lda phase
        beq top
        cmp #1
        bne :+
        jmp event
:       jmp split

top:    lda #0
        sta flipped
        lda _mx_pending         ; a new plan, and its script, once the
        beq @next               ; one playing is done
        lda _sc_f
        cmp snum
        bcc @next
        ldx #0                  ; (a flip at its frame 0 waits for its
        lda _mx_cur             ; screen, as any)
        bne :+
        ldx #NFRAMES
:       lda _sc_flip,x
        beq @take
        lda _mx_ready
        bne @take
        jmp @same
@take:  lda _mx_cur
        eor #16
        sta _mx_cur
        beq @s0                 ; the plan at +16 has the second script
        ldx #NFRAMES
        ldy #PARTY * NFRAMES
        lda #1
        bne @s1                 ; (always)
@s0:    ldx #0
        ldy #0
        lda #0
@s1:    stx sbase
        sty mbase
        tax
        lda _sc_n,x
        sta snum
        lda #0
        sta _sc_f
        sta _mx_pending
        jsr frame
        ldx sbase               ; frame 0 is the last one again, unless
        lda _sc_flip,x          ; it flips: on to frame 1 if it may
        bne @same
@next:  ldx _sc_f               ; or the script's next frame, if any
        cpx snum
        bcs @same
        inx
        txa
        clc
        adc sbase
        tay
        lda _sc_flip,y          ; (a flip waits for its screen)
        beq @go
        lda _mx_ready
        beq @same
@go:    stx _sc_f
        jsr frame
@same:  lda _sc_f
        clc
        adc sbase
        tax
        lda _sc_d011,x
        sta $D011
        lda _sc_d016,x
        sta $D016
        lda _mx_bg
        sta $D021
        lda _mx_shown
        sta $D018
        and #$10                ; screen B ($4400) or A
        beq :+
        lda #$47
        bne :++                 ; (always)
:       lda #$43
:       sta ptrs + 2
        lda _sc_d011,x          ; the split's first write, and its wait
        and #7
        tay
        cmp #SPLIT_YS
        beq :+
        lda #7
:       ora #$40 | $10 | $08
        sta split11
        lda #SPLIT_DLY
        cpy #SPLIT_BAD
        bne :+
        lda #SPLIT_DBAD
:       sta splitdly
        lda #CYT                ; the corners at the top
        sta $D001
        sta $D003
        lda #CBLK
        sta $43F8
        sta $47F8
        lda #CBLK + 1
        sta $43F9
        sta $47F9
        lda #0
        sta cdown
        lda $D010               ; (the right one's x past 255)
        ora #$02
        sta $D010
        ldx _mx_cur             ; the first six
        lda _p_ena,x
        sta $D015
        txa
        clc
        adc _p_n,x
        sta last
        txa
        clc
        adc #NREAL
        sta nxt
@first: cpx last
        beq @sch
        cpx nxt
        beq @sch
        jsr put
        inx
        bne @first
@sch:   stx nxt                 ; the seventh, if any: its event; or the
        jsr sched               ; corners', which is sooner
        sta $D012
@copy:  cli                     ; the colours, while the events and the
        lda flipped             ; split come in over them
        beq :+
        jsr colour
:       lda $01                 ; and the town's tune, with the KERNAL out
        pha                     ; (it is under it); an event that comes in
        and #$F8                ; meanwhile goes by irqram
        ora #$05
        sta $01
        jsr tunes
        pla
        sta $01
        jmp $EA31

; An interrupt while the KERNAL is out, from its vector in the RAM under
; it: the KERNAL's own way in ($FF48, but for its test for BRK), with the
; KERNAL in, and a way back that puts $01 as it was (ow_play.s's owt_nmi,
; the same for the NMI).
irqram: pha
        lda $01
        pha
        ora #$02
        sta $01
        lda #>@back
        pha
        lda #<@back
        pha
        php
        pha
        txa
        pha
        tya
        pha
        jmp ($0314)
@back:  pla
        sta $01
        pla
        rti

; The script's frame sc_f taken up: the flip, the camera's move and the
; party's walks.
frame:  lda _mx_cur              ; the plan's strides in mx_sptr: (0 or
        lsr a                   ; 16: 0 or 4)
        lsr a
        sta soff
        lda _sc_f
        clc
        adc sbase
        tax
        lda _sc_flip,x
        beq @move
        sta _mx_shown
        lda #0
        sta _mx_ready
        inc flipped
@move:  lda _sc_dx,x
        sta cdx
        lda _sc_dxh,x
        sta cdx+1
        lda _sc_dy,x
        sta cdy
        jsr sext
        sta cdy+1
        lda _sc_f
        clc
        adc mbase
        tax
        ldy #0
:       lda _mv_x,x
        sta mox,y
        jsr sext
        sta moxh,y
        lda _mv_y,x
        sta moy,y
        jsr sext
        sta moyh,y
        txa
        clc
        adc #NFRAMES
        tax
        iny
        cpy #PARTY
        bne :-
        lda #0
        sta mox,y
        sta moxh,y
        sta moy,y
        sta moyh,y
        rts

; mx_cbuf into colour RAM, top down, eight bytes a pass.
colour:
.repeat 3, P
        ldx #0
:
  .repeat 8, I
        lda _mx_cbuf + P * 256 + I,x
        sta $D800 + P * 256 + I,x
  .endrep
        txa
        clc
        adc #8
        tax
        bne :-
.endrep
        ldx #0
:
.repeat 8, I
        lda _mx_cbuf + 768 + I,x
        sta $D800 + 768 + I,x
.endrep
        txa
        clc
        adc #8
        tax
        cpx #22 * 40 - 768
        bne :-
        rts

; An event: the corners down, if it is their line, and the entries whose
; lines are here, or due within two; then the next of either, or the split.
event:  lda cdown
        bne @ev
        lda $D012
        cmp #LINE_CNR - 2
        bcc @ev
        lda #CYB                ; the corners down: the bottom ones
        sta $D001
        sta $D003
        lda #CBLK + 2
        sta $43F8
        sta $47F8
        lda #CBLK + 3
        sta $43F9
        sta $47F9
        inc cdown
@ev:    ldx nxt
        cpx last
        beq @sch
        jsr evline
        cmp #EVLAST + 1
        bcs @sch
        sta tx
        lda $D012
        clc
        adc #2
        cmp tx
        bcc @sch
        jsr put
        inx
        stx nxt
        jmp event
@sch:   jsr sched
        bcs @split
        sta tx                  ; due already (events that ran long): now,
        lda $D012               ; with $D012 left alone, or the VIC would
        clc                     ; latch it as the raster went by and the
        adc #2                  ; next interrupt would wait a frame
        cmp tx
        bcs event
        lda tx
        sta $D012
        jmp $EA81
@split: sta $D012
        lda $D012               ; on it or past it already: now, or it
        cmp #SPLIT              ; would wait a frame
        bcs split
        jmp $EA81

; The next interrupt after the top's or an event's: the corners going down
; or the next entry's event, whichever is first, at phase 1 (carry clear);
; else the split's (carry set). Its line in A.
sched:  lda #$FF
        ldx cdown
        bne :+
        lda #LINE_CNR
:       ldx nxt
        cpx last
        beq @which
        sta cline
        jsr evline
        cmp #EVLAST + 1
        bcs :+
        cmp cline
        bcc @which              ; (sooner)
:       lda cline
@which: cmp #$FF
        beq @text
        ldx #1
        stx phase
        clc
        rts
@text:  ldx #2
        stx phase
        lda #SPLIT
        sec
        rts

; The split (see the head): the engine's irq_text, but for its lateness
; checks, which EVLAST makes room for.
split:  lda #$03                ; the people off; the corners on to the
        sta $D015               ; end of SPLITLINE (at the end of each
                                ; line, before the write)
        ldx split11
        lda #SPLITLINE - 1
:       cmp $D012               ; to the start of SPLITLINE (cycle 0-6)
        bcs :-
        .assert >* = >:-, error, "split: the poll crosses a page"
        ldy splitdly
        lda $D012               ; (or at once if late)
        cmp #SPLITLINE + 1
        bcs :++
:       dey
        bne :-
        .assert >* = >:-, error, "split: the wait crosses a page"
:       stx $D011
        lda #0
        sta $D021
        lda #$18                ; text: no fine scroll, 40 columns
        sta $D016
        lda _mx_shown
        and #$F0
        ora #TEXTCH
        sta $D018
        txa                     ; or the map's own fine scroll kept (5, not
        and #2                  ; 7), row 21's bad line on this line: the
        bne :++                 ; scroll once the line is past
        lda #SPLITLINE + 1
:       cmp $D012
        bcs :-
        txa
        ora #7
        sta $D011
:       ldx #$1F                ; the text: extended colour off
        lda #TEXTWAIT
        cmp $D012               ; already on the line after (late): at
        bcc @now                ; once, for the text's first line is next
@line:  cmp $D012               ; to the start of the line after
        bcs @line
        .assert >* = >@line, error, "split: the line's poll crosses a page"
        ldy #10                 ; and into its right border
@wait:  dey
        bne @wait
        nop
@now:   stx $D011
        lda #TOP
        sta $D012
        lda #0
        sta phase
        jmp $EA81

; The effects (sfx.s, voice 3) and the tune, a frame's: out here, after the
; timed code, so that nothing before it moves.
tunes:  jsr sfx_tick
        jmp _owt_music_frame
