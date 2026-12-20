; SPDX-License-Identifier: GPL-3.0-or-later
; isotown's screen (src/isotown.c): a window of the town's character map
; copied into the hidden screen, and colour RAM made from a screen.
;
; The town is drawn once, offline, into a character map (tools/mkiso.py),
; so showing any part of it is a copy, as in the open world's engine: 25
; rows of 40 from a map bl_stride wide (each side of the town has its own
; width). Each character has its own colour
; (_iso_ccol), so colour RAM is a function of the screen, as the engine's
; ow_chcol makes it.

        .export _iso_blit, _iso_colour, _bl_src, _bl_dst, _bl_stride
        .import _iso_ccol
        .importzp ptr1, ptr2, tmp1

        .segment "BSS"
_bl_src: .res 2                 ; the map's character at the window's top left
_bl_dst: .res 2                 ; the screen
_bl_stride: .res 1              ; the map's width

        .segment "CODE"

; void iso_blit (void): bl_src's window into bl_dst. About 18,000 cycles.
.proc _iso_blit
        lda _bl_src
        sta ptr1
        lda _bl_src+1
        sta ptr1+1
        lda _bl_dst
        sta ptr2
        lda _bl_dst+1
        sta ptr2+1
        ldx #25
row:    ldy #39
col:    lda (ptr1),y
        sta (ptr2),y
        dey
        bpl col
        clc
        lda ptr1
        adc _bl_stride
        sta ptr1
        bcc :+
        inc ptr1+1
:
        clc
        lda ptr2
        adc #40
        sta ptr2
        bcc :+
        inc ptr2+1
:       dex
        bne row
        rts
.endproc

; void iso_colour (void): colour RAM from the screen at bl_dst, top down
; (four pages: the last 24 bytes are the sprite pointers' and colour RAM's
; unseen nybbles). About 22,500 cycles: started in the bottom border it
; stays ahead of the beam for the top two thirds of the screen.
.proc _iso_colour
        lda _bl_dst
        sta ptr1
        lda _bl_dst+1
        sta ptr1+1
        lda #$00
        sta ptr2
        lda #$D8
        sta ptr2+1
        lda #4
        sta tmp1
        ldy #0
loop:   lda (ptr1),y
        tax
        lda _iso_ccol,x
        sta (ptr2),y
        iny
        bne loop
        inc ptr1+1
        inc ptr2+1
        dec tmp1
        bne loop
        rts
.endproc
