; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the land and town generators' random numbers: their
; own LFSR, so that neither touches rand() or the encounter seed. A module of
; its own so that the towns' generator (tgen.s) can have it without the
; land's, which the smooth-scrolling prototype's engines leave to their
; bootstrap.

        .export isle_rnd, isle_seed
        .export _isle_rnd, _isle_seed   ; (and for C: ow_isles.c's islands)

        .segment "BSS"
_isle_seed:
isle_seed:      .res 2

        .segment "MAPCODE"           ; the map's engine: engine.h

; A = a random byte: eight bits of a Galois LFSR, taps $B400, whose period is
; 65535. X = 0, as C wants it of a char; keeps Y.
;
; Eight steps at once rather than a bit at a time (a third of the time): the
; eight bits shifted out are the low byte L's, since the taps' lowest, bit
; 10, comes no lower than bit 3 in eight steps, and each one set put $B400
; in at its step, so the new seed is the high byte H, shifted down, xored
; with L times $B4 carry-less, shifted left once: (L<<3)^(L<<5)^(L<<6)^(L<<8).
; Its low byte is H ^ (L ^ (L ^ L<<1) << 2) << 3, and its high byte
; L ^ (L ^ (L ^ L>>2) >> 1) >> 2. tools/isleref.py's rnd() is the bit at a
; time.
_isle_rnd:
isle_rnd:
        lda isle_seed           ; the low byte...
        asl
        eor isle_seed
        asl
        asl
        eor isle_seed
        asl
        asl
        asl
        eor isle_seed+1
        tax
        lda isle_seed           ; ...and the high one
        lsr
        lsr
        eor isle_seed
        lsr
        eor isle_seed
        lsr
        lsr
        eor isle_seed
        sta isle_seed+1
        stx isle_seed
        ldx #0
        lda isle_seed
        rts
