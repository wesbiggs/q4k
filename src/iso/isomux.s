; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the oblique town experiment's sprites: more people
; than the VIC has sprites, as the fight shows more (src/fight/mux.s, whose
; plan this follows, without the fight's corners, text or ranks).
;
; isotown.inc's people are up to sixteen sprites, each with its own block
; (masked for where it stands). mx_plan() (in isotown.inc, C: it runs once
; a step, not a frame) sorts them by how high they stand on the screen and
; gives each a real sprite in turn, 7 down to 0 and round again: so of two
; that overlap, the lower on the screen, the nearer the viewer, has the
; lower number and is drawn in front, as the town's painter's order wants.
; The first eight are set at the top of the frame; each one after wants
; the real sprite given out eight before it, free once the raster is 22
; lines past that one's y (a sprite at y is drawn on lines y+1 to y+21),
; and is given an event on that line, on which this interrupt writes its
; registers. One standing less than 3 lines below that line has no room
; this frame and is left out (the plan's count says how many are in).
;
; Two plans are kept (at +0 and +16 of each table below): the main program
; fills the one not on show and sets mx_pending, and the interrupt at the
; bottom of the frame takes it up whole, with its $D018 (the screen it was
; drawn for: the flip and the sprites change in the same frame, so a
; sprite's block, drawn for its screen, is never shown on the other).
;
; The interrupt: line 251, the top of the next frame: the plan taken up,
; $D018, the first eight sprites, then the KERNAL's own work (keyboard,
; jiffy clock) through $EA31. Then each event's line: its sprite and any
; whose lines are within two of it, and on to the next, through $EA81. It
; is the KERNAL's IRQ vector ($0314), the CIA's timer interrupt off. It
; uses no zero page: the C program's may be in use.

        .export _mx_start, _mx_pending, _mx_cur
        .export _p_x, _p_y, _p_bit, _p_msb, _p_num, _p_ptr, _p_col
        .export _p_line, _p_n, _p_ena, _p_d018

TOP     = 251

        .segment "BSS"

; Two plans, sixteen entries each (the second's at +16). Entry j uses real
; sprite p_num[j], whose bit is p_bit[j]; p_msb is that bit if its x is
; past 255. p_line is the line its event is on (from the ninth entry).
_p_x:    .res 32
_p_y:    .res 32
_p_bit:  .res 32
_p_msb:  .res 32
_p_num:  .res 32
_p_ptr:  .res 32
_p_col:  .res 32
_p_line: .res 32
_p_n:    .res 32                ; at +0 and +16: how many entries
_p_ena:  .res 32                ; ... the first eight's bits
_p_d018: .res 32                ; ... and the screen
_mx_pending: .res 1             ; the plan not on show is ready
_mx_cur: .res 1                 ; the plan on show: 0 or 16
nxt:     .res 1                 ; the next entry, cur-relative + cur
last:    .res 1                 ; one past the last entry
phase:   .res 1                 ; 0: the next interrupt is the top

        .segment "CODE"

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
        lda #0
        sta phase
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
; shown screen's pointers: ptrs, below, set at the top), and its bit of
; $D010.
put:    lda _p_num,x
        asl a
        tay
        lda _p_x,x
        sta $D000,y
        lda _p_y,x
        sta $D001,y
        ldy _p_num,x
        lda _p_col,x
        sta $D027,y
        lda _p_ptr,x
ptrs:   sta $C3F8,y             ; (the high byte set at the top)
        lda _p_bit,x
        eor #$FF
        and $D010
        ora _p_msb,x
        sta $D010
        rts

irq:    lda $D019
        sta $D019
        lda phase
        bne event
        lda _mx_pending         ; the top: a new plan?
        beq @same
        lda _mx_cur
        eor #16
        sta _mx_cur
        lda #0
        sta _mx_pending
@same:  ldx _mx_cur
        lda _p_d018,x
        sta $D018
        and #$10                ; screen B ($C400) or A
        beq :+
        lda #$C7
        .byte $2C
:       lda #$C3
        sta ptrs + 2
        lda _p_ena,x
        sta $D015
        txa
        clc
        adc _p_n,x
        sta last
        txa
        clc
        adc #8
        sta nxt
@first: cpx last
        beq @none
        cpx nxt
        beq @more
        jsr put
        inx
        bne @first
@more:  lda _p_line,x           ; the ninth: its event
        sta $D012
        inc phase
        jmp $EA31
@none:  lda #TOP
        sta $D012
        jmp $EA31

event:  ldx nxt
@one:   jsr put
        inx
        cpx last
        beq @done
        lda $D012               ; the next, if it is due within two lines
        clc
        adc #2
        cmp _p_line,x
        bcs @one
        stx nxt
        lda _p_line,x
        sta $D012
        jmp $EA81
@done:  lda #0
        sta phase
        lda #TOP
        sta $D012
        jmp $EA81
