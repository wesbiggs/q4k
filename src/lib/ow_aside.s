; SPDX-License-Identifier: GPL-3.0-or-later
; A fight set aside (I or ? in a fight: include/q4k/fight.h's FH_ASIDE)
; waits under the KERNAL at OW_ASIDE_AT (q4k/ow.h), where nothing else is
; kept (tools/mkmemmap.py), while owparty or owtown shows its screen.
; owtown's ow_fight.c puts it there, which needs no banking (a write
; reaches the RAM under the ROM), and reads it back with this.
;
; In CODE, below $3800: owtown calls it once the module is loaded over
; HIGH. The KERNAL is out for as long as the copy takes, with interrupts
; off; an NMI meanwhile is let go (an RTI, as ow_cache.s's owc_xfer has
; it), the vector to it written while the KERNAL is in, and the one that
; was there put back after.

        .include "zeropage.inc"
        .export _aside_get
        .import popax

        .segment "CODE"

; void __fastcall__ aside_get(void *dst, const void *src, unsigned char n)
_aside_get:
        sta     tmp1
        jsr     popax
        sta     ptr1
        stx     ptr1+1
        jsr     popax
        sta     ptr2
        stx     ptr2+1
        php
        sei
        lda     $01
        pha
        lda     #$35            ; the RAM under the KERNAL, the I/O kept
        sta     $01
        lda     $FFFA           ; the NMI's vector there, to put back
        pha
        lda     $FFFB
        pha
        lda     #$36            ; (the writes reach the RAM under it)
        sta     $01
        lda     #<let_go
        sta     $FFFA
        lda     #>let_go
        sta     $FFFB
        lda     #$35
        sta     $01
        ldy     #0
@copy:  cpy     tmp1
        beq     @done
        lda     (ptr1),y
        sta     (ptr2),y
        iny
        bne     @copy
@done:  lda     #$36
        sta     $01
        pla
        sta     $FFFB
        pla
        sta     $FFFA
        pla
        sta     $01
        plp
        rts
let_go: rti
