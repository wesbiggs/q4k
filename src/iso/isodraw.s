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
;
; The maps are kept packed (tools/mkiso.py's lz_pack()) and unpacked by
; iso_unpack() when the town turns: a side's maps, roofed and open, and its
; squares.

        .export _iso_blit, _iso_colour, _bl_src, _bl_dst, _bl_stride
        .export _iso_unpack, _iso_unpack_ram, _lz_src, _lz_dst, _lz_end
        .import _iso_ccol
        .importzp ptr1, ptr2, ptr3, tmp1

MAPROWS = 22                    ; isotown.inc's: the text window under them

        .segment "BSS"
_bl_src: .res 2                 ; the map's character at the window's top left
_bl_dst: .res 2                 ; the screen
_bl_stride: .res 1              ; the map's width
_lz_src: .res 2                 ; iso_unpack(): what is packed
_lz_dst: .res 2                 ; where it goes
_lz_end: .res 2                 ; and where it ends

        .segment "CODE"

; void iso_blit (void): bl_src's window into bl_dst, the map's 22 rows
; (the three under them are the text window's). About 16,000 cycles.
.proc _iso_blit
        lda _bl_src
        sta ptr1
        lda _bl_src+1
        sta ptr1+1
        lda _bl_dst
        sta ptr2
        lda _bl_dst+1
        sta ptr2+1
        ldx #MAPROWS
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

; void iso_colour (void): colour RAM from the screen at bl_dst, top down,
; the map's 22 rows: three pages and 112 bytes. About 20,000 cycles:
; started in the bottom border it stays ahead of the beam for the top two
; thirds of the screen.
.proc _iso_colour
        lda _bl_dst
        sta ptr1
        lda _bl_dst+1
        sta ptr1+1
        lda #$00
        sta ptr2
        lda #$D8
        sta ptr2+1
        lda #3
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
        ldy #MAPROWS * 40 - 768 - 1
tail:   lda (ptr1),y
        tax
        lda _iso_ccol,x
        sta (ptr2),y
        dey
        bpl tail
        rts
.endproc

; void iso_unpack (void): lz_src into lz_dst, up to lz_end. A byte under
; $80 is that many bytes plus one, as they are; one from $80 a copy of its
; low seven bits plus three bytes from the distance the next two bytes give
; back, a byte at a time, so a copy may overlap what it writes (a run).
.proc _iso_unpack
        lda _lz_src
        sta ptr1
        lda _lz_src+1
        sta ptr1+1
        lda _lz_dst
        sta ptr2
        lda _lz_dst+1
        sta ptr2+1
next:   lda ptr2
        cmp _lz_end
        lda ptr2+1
        sbc _lz_end+1
        bcs done                ; ptr2 >= lz_end
        ldy #0
        lda (ptr1),y
        bmi copy
        tax                     ; that many plus one, as they are
        inx
        iny
lit:    lda (ptr1),y
        dey
        sta (ptr2),y
        iny
        iny
        dex
        bne lit
        tya                     ; y: the count plus one, read
        clc
        adc ptr1
        sta ptr1
        bcc :+
        inc ptr1+1
:       dey                     ; and the count, written
        tya
        jmp bump
copy:   and #$7F
        clc
        adc #3
        tax
        iny
        sec
        lda ptr2
        sbc (ptr1),y
        sta ptr3
        iny
        lda ptr2+1
        sbc (ptr1),y
        sta ptr3+1
        lda ptr1                ; past the three bytes
        clc
        adc #3
        sta ptr1
        bcc :+
        inc ptr1+1
:       ldy #0
cp:     lda (ptr3),y
        sta (ptr2),y
        iny
        dex
        bne cp
        tya
bump:   clc                     ; ptr2 += a
        adc ptr2
        sta ptr2
        bcc next
        inc ptr2+1
        jmp next
done:   rts
.endproc

; void iso_unpack_ram (void): iso_unpack() with nothing but RAM showing,
; for the character set at $F000, under the KERNAL: a copy reads back what
; was written, which with the ROM in would be the ROM. Interrupts are off
; meanwhile. It also clears $FFFF, under the KERNAL, the byte the VIC
; shows in the band above the text window (isomux.s).
.proc _iso_unpack_ram
        php
        sei
        lda $01
        pha
        lda #$34
        sta $01
        jsr _iso_unpack
        lda #0                  ; what the VIC shows where it has no row
        sta $FFFF               ; to show (isomux.s's band): nothing
        pla
        sta $01
        plp
        rts
.endproc
