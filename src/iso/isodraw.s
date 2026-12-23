; SPDX-License-Identifier: GPL-3.0-or-later
; owiso's screen (src/owiso.c): a window of the town's character map
; copied into the hidden screen, with its colours, and the unpacking.
;
; The town is drawn once, offline, into a character map (tools/mkiso.py),
; so showing any part of it is a copy, as in the open world's engine: 22
; rows of 40 from a map bl_stride wide, in parts, so that the program can
; do what is due between them. Each character has its own colour
; (_iso_ccol), so colour RAM is a function of the screen, as the engine's
; ow_chcol makes it: worked out as the screen is drawn, into a buffer that
; the flip copies (isomux.s).
;
; The maps are kept packed (tools/mkiso.py's lz_pack()) and unpacked by
; iso_unpack() at the start, and a building's patch when it is opened.

        .export _iso_build, _bl_src, _bl_dst, _bl_stride, _bl_cb, _bl_rows
        .export _iso_unpack, _lz_src, _lz_dst, _lz_end
        .export _iso_mask, _mk_src, _mk_dst, _mk_mask, _mk_src2, _mk_dst2
        .import _iso_ccol
        .importzp ptr1, ptr2, ptr3, ptr4, tmp1, tmp2, tmp3, tmp4, sreg
        .import __ONCE_RUN__, __ONCE_SIZE__, __STACKSIZE__, __ISOONCE_RUN__

; MAIN's end is the C stack's top ($4000, cfg/c64-owiso.cfg): what is in
; MAIN must leave the stack its room.
        .assert __ONCE_RUN__ + __ONCE_SIZE__ <= $4000 - __STACKSIZE__, lderror, "owiso: MAIN runs into the C stack"
; HIGH's: only ISOONCE, last in it, unpacked as owiso starts, may run on
; past $6C00, into the sprite blocks and character set made after.
        .assert __ISOONCE_RUN__ <= $6C00, lderror, "owiso: HIGH runs into the sprite blocks"

        .segment "HIADDR"       ; owiso.hi's load address
        .import __HIGH_START__
        .addr   __HIGH_START__

        .segment "BSS"
_bl_src: .res 2                 ; the map's character at the window's top left
_bl_dst: .res 2                 ; the screen
_bl_stride: .res 1              ; the map's width
_bl_cb:  .res 2                 ; the colours
_bl_rows: .res 1                ; how many rows
_lz_src: .res 2                 ; iso_unpack(): what is packed
_lz_dst: .res 2                 ; where it goes
_lz_end: .res 2                 ; and where it ends
_mk_src: .res 2                 ; iso_mask(): the sprite,
_mk_dst: .res 2                 ; its block
_mk_mask: .res 2                ; and the mask; and a second sprite
_mk_src2: .res 2                ; masked the same into a second block
_mk_dst2: .res 2                ; (0: none)

        .segment "CODE"

; void iso_build (void): bl_rows rows of the map's window, from bl_src
; (bl_stride wide), into the screen at bl_dst, and their colours (each
; character's own, _iso_ccol) into bl_cb (isomux.s's mx_cbuf), which the
; flip copies into colour RAM; the three moved on past them, so that a
; screen may be drawn a part at a time. The addresses are written into the
; loop's instructions. About 1,050 cycles a row.
.proc _iso_build
        lda _bl_rows
        sta tmp1
row:    lda _bl_src
        sta s + 1
        lda _bl_src+1
        sta s + 2
        lda _bl_dst
        sta d + 1
        lda _bl_dst+1
        sta d + 2
        lda _bl_cb
        sta c + 1
        lda _bl_cb+1
        sta c + 2
        ldy #39
s:      lda $FFFF,y
d:      sta $FFFF,y
        tax
        lda _iso_ccol,x
c:      sta $FFFF,y
        dey
        bpl s
        clc
        lda _bl_src
        adc _bl_stride
        sta _bl_src
        bcc :+
        inc _bl_src+1
:       clc
        lda _bl_dst
        adc #40
        sta _bl_dst
        bcc :+
        inc _bl_dst+1
:       clc
        lda _bl_cb
        adc #40
        sta _bl_cb
        bcc :+
        inc _bl_cb+1
:       dec tmp1
        bne row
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

; void iso_mask (void): a person's sprite (mk_src, 64 bytes, 16 rows used)
; into its block (mk_dst) with the pixels its square's mask (mk_mask, 16
; bytes, a row a byte, its left pixel the top bit, four pixels a row: a
; multicolour sprite's two bytes) says are hidden cleared; and, if mk_dst2
; is not 0, mk_src2 into mk_dst2 with the same mask (one of the party's
; strides: owiso.c's dress()), whose third bytes it leaves as they are (0).
; A row its mask hides nothing of (most) is copied. Some 800 cycles for a
; sprite nothing hides, 1,400 with the second; the C was some 12,000.
.proc _iso_mask
        lda _mk_src
        sta ptr1
        lda _mk_src+1
        sta ptr1+1
        lda _mk_dst
        sta ptr2
        lda _mk_dst+1
        sta ptr2+1
        lda _mk_mask
        sta ptr3
        lda _mk_mask+1
        sta ptr3+1
        lda _mk_src2
        sta ptr4
        lda _mk_src2+1
        sta ptr4+1
        lda _mk_dst2
        sta sreg
        lda _mk_dst2+1
        sta sreg+1
        lda #0
        sta tmp1                ; the byte, in the sprite and the block
        sta tmp2                ; the row
row:    ldy tmp2
        lda (ptr3),y
        bne masked
        ldy tmp1                ; nothing hidden: copied
        lda (ptr1),y
        sta (ptr2),y
        iny
        lda (ptr1),y
        sta (ptr2),y
        ldx sreg+1
        beq next
        lda (ptr4),y
        sta (sreg),y
        dey
        lda (ptr4),y
        sta (sreg),y
        iny
        bne next                ; (always)
masked: tay
        and #15
        tax
        lda keep,x              ; the right pixels' bits kept
        sta tmp3
        tya
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda keep,x              ; the left's
        sta tmp4
        ldy tmp1
        lda (ptr1),y
        and tmp4
        sta (ptr2),y
        ldx sreg+1
        beq :+
        lda (ptr4),y
        and tmp4
        sta (sreg),y
:       iny
        lda (ptr1),y
        and tmp3
        sta (ptr2),y
        ldx sreg+1
        beq next
        lda (ptr4),y
        and tmp3
        sta (sreg),y
next:   iny
        lda #0
        sta (ptr2),y
        iny
        sty tmp1
        inc tmp2
        lda tmp2
        cmp #16
        bne row
        rts
keep:                           ; a mask's four pixels: the bits kept
        .byte $FF, $FC, $F3, $F0, $CF, $CC, $C3, $C0
        .byte $3F, $3C, $33, $30, $0F, $0C, $03, $00
.endproc
