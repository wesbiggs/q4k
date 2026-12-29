; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the multicolour fight: the module's front door.
;
; The file's load address, the jump at $5800 that fight_call() goes through
; (include/q4k/fight.h), and what a program's startup would have done for
; it: the BSS cleared, every time, since nothing is kept between fights.
; The block the caller fills in follows the jump (block.c). Before that,
; the party's names are drawn in Puyallup (names.s), with code and glyphs
; the BSS is laid over; not in FIGHTBOT (NO_NAMES), which keeps them as
; text.

        .import         _fight_run
        .import         __BSS_RUN__, __BSS_SIZE__
        .import         _party, _fq_end
        .import         __FSTATE_RUN__, __FSTATE_SIZE__, __DATA_SIZE__
        .import         __FPLACE_RUN__, _mem_x, _mem_y
        .export         _fp_x, _fp_y
        .importzp       ptr1
.ifndef NO_NAMES
        .import         fn_draw
.else
        .segment "FNAMES"       ; (where the BSS starts: cfg/c64-fight.cfg)
        .byte   0
.endif

        .segment "LOADADDR"
        .addr   * + 2

        .segment "FIGHTHDR"
        jmp     start

; The block is where fight.h says it is, and as long.
        .assert _party = $5803, lderror, "the fight's block has moved"
        .assert _fq_end - _party = 158, lderror, "the fight's block: see fight.h"
; And the fight's own state right after it, inside what a caller keeps of a
; fight set aside (fight.h's FIGHT_KEEP); the module's DATA is rand()'s seed
; alone, which fight.c keeps there too (fs_rand).
        .assert __FSTATE_RUN__ = _fq_end + 1, lderror, "FSTATE is not after the block"
        .assert __FSTATE_RUN__ + __FSTATE_SIZE__ - _party <= 240, lderror, "the fight's state: see FIGHT_KEEP"
        .assert __DATA_SIZE__ = 4, lderror, "the fight's DATA is more than rand()'s"
; A placed fight's squares, which the caller writes once the module is
; loaded (fight.h's FH_PLACED and FIGHT_PLACE): after the state, not kept
; with it, as only the fight's start reads them. (Not FIGHTBOT's, whose
; state is longer, and which nothing calls placed.)
.ifndef NO_NAMES
        .assert __FPLACE_RUN__ = $58EC, lderror, "FPLACE has moved: see fight.h's FIGHT_PLACE"
; And where the party stands at the end, which the caller reads.
        .assert _mem_x = $58A6 && _mem_y = $58AA, lderror, "mem_x has moved: see fight.h's FIGHT_STOOD"
.endif

        .segment "FPLACE"
_fp_x:  .res    10              ; the party's four, then the foes' six
_fp_y:  .res    10

        .segment "CODE"

start:
.ifndef NO_NAMES
        jsr     fn_draw
.endif
        lda     #<__BSS_RUN__
        sta     ptr1
        lda     #>__BSS_RUN__
        sta     ptr1+1
        lda     #0
        tay
        ldx     #>__BSS_SIZE__
        beq     @rest
@page:  sta     (ptr1),y
        iny
        bne     @page
        inc     ptr1+1
        dex
        bne     @page
@rest:  cpy     #<__BSS_SIZE__
        beq     @done
        sta     (ptr1),y
        iny
        bne     @rest
@done:  jmp     _fight_run
