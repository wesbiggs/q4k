; SPDX-License-Identifier: GPL-3.0-or-later
; owiso's party after the hero (src/owiso.c's step()): not in single file,
; but each of the rest about him, a square or two off, a little apart from
; one another, wandering a little. In assembly as cc65 made it some 770
; bytes, which neither MAIN nor HIGH had; in owiso.hi (ISOHI), as nothing
; times it.
;
; unsigned char follow(void): member fk (1 to np - 1) to the square of its own and the eight
; round it that costs least of those it may take: walked (ISO_WALK), under
; the hero's roof or, as his, none (ISO_BLD), not a squeeze between two
; corners (a diagonal with neither square beside it walked), nobody's (the
; hero's, the party's as already moved, the town's people's), and within
; two of the hero in king's moves (weighed in about that order, whose it
; is last, and only for a square that would beat the best so far: on
; NTSC a step's followers have to be found in the frames before its last).
; The cost is a random 0-3 (rnd, an
; 8-bit LFSR the caller stirs with the clock) and 3 for each other member
; beside it (a king's move), so they keep apart. If no square will do (as
; when the hero goes through a door, and his roof is not theirs), it takes
; the trail: of the same squares but under any roof, the nearest (both
; ways summed: it may be some way off, back from a fight) the
; square the one ahead of it has just left (ox, oy: where the party was
; before the step), as single file had it. If none at all, it stays.
; Returns how: 0 about the hero, 1 on the trail (the caller has it take a
; second square, hurrying, so that one left behind catches up), 2 stayed.

        .export _follow, _fk, _rnd
        .import _wx, _wy, _ox, _oy, _np, _npeople, _sq
        .importzp ptr1, ptr2, tmp1, tmp2

ISO_AT    = $8000               ; the town's file (iso_data.h)
IT_W      = ISO_AT + 7          ; IsoTown's w: the squares' row length
ISO_PARTY = 4                   ; owiso.c's: people 0-3 the party's
ISO_WALK  = 1                   ; a square's bits (iso_data.h)

        .segment "BSS"
_fk:    .res 1                  ; who follows
_rnd:   .res 1                  ; the LFSR (never 0)
wd:     .res 1                  ; the squares' row length
hb:     .res 1                  ; the hero's building, 0 none
mode:   .res 1                  ; 0 about the hero, 1 the trail
best:   .res 1                  ; the least cost so far ($FF none)
bx:     .res 1
by:     .res 1
dx:     .res 1                  ; the square weighed, 0-2 each way
dy:     .res 1
x0:     .res 1                  ; fk's square less one each way
y0:     .res 1
px:     .res 1                  ; the square weighed, in the map's
py:     .res 1                  ; squares
ax:     .res 1                  ; what it is weighed against
ay:     .res 1
cost:   .res 1
top:    .res 2                  ; the row above fk's, from x0

rowp    = ptr1                  ; the row weighed, from x0
mid     = ptr2                  ; fk's own row, from x0

        .segment "ISOHI"

_follow:
        lda IT_W
        sta wd
        ldx #0                  ; the hero's building
        jsr sqat
        ldy #0
        lda (rowp),y
        lsr a
        lsr a
        lsr a
        lsr a
        sta hb
        ldx _fk                 ; fk's rows
        lda _wx,x
        sta x0
        dec x0
        lda _wy,x
        sta y0
        dec y0
        jsr sqat
        lda rowp                ; mid: its own, less one
        sec
        sbc #1
        sta mid
        lda rowp+1
        sbc #0
        sta mid+1
        lda mid                 ; top: the one above
        sec
        sbc wd
        sta top
        lda mid+1
        sbc #0
        sta top+1
        lda #0
        sta mode

@mode:  lda #$FF
        sta best
        lda top
        sta rowp
        lda top+1
        sta rowp+1
        lda #0
        sta dy
@row:   lda #0
        sta dx
@cell:  ldy dx
        lda (rowp),y
        lsr a                   ; (ISO_WALK into C)
        bcs :+
        jmp @next
:
        ldx mode
        bne @roof
        lsr a
        lsr a
        lsr a
        cmp hb
        beq :+
        jmp @next
:
@roof:  lda dx                  ; a diagonal: not squeezed
        cmp #1
        beq @free
        lda dy
        cmp #1
        beq @free
        ldy dx
        lda (mid),y
        lsr a
        bcs @free
        ldy #1
        lda (rowp),y
        lsr a
        bcs :+
        jmp @next
:
@free:  lda x0
        clc
        adc dx
        sta px
        lda y0
        clc
        adc dy
        sta py
        lda mode
        beq @near
        ldx _fk                 ; the trail: as near the one ahead's
        lda _ox-1,x             ; last square as may be
        sta ax
        lda _oy-1,x
        sta ay
        jsr cheb
        lda tmp1                ; (both ways summed: by king's moves, a
        clc                     ; corner on the way has squares as near
        adc tmp2                ; either side, and they would stay at it)
        jmp @cost
@near:  ldx #0                  ; within two of the hero
        jsr chebx
        cmp #3
        bcs @next
        lda _rnd                ; a random 0-3
        lsr a
        bcc :+
        eor #$B8
:       sta _rnd
        and #3
        sta cost
        ldx #1                  ; 3 for each of the party beside it
@crowd: cpx _np
        bcs @sum
        cpx _fk
        beq @cnext
        jsr chebx
        cmp #2
        bcs @cnext
        lda cost                ; (C clear)
        adc #3
        sta cost
@cnext: inx
        bne @crowd
@sum:   lda cost
@cost:  cmp best                ; (whose it is weighed last, as it costs
        bcs @next               ; the most to find out: only for a square
        sta cost                ; better than the best so far)
        jsr someone
        bcs @next
        lda cost
        sta best
        lda px
        sta bx
        lda py
        sta by
@next:  inc dx
        lda dx
        cmp #3
        beq :+
        jmp @cell
:
        lda rowp                ; the next row
        clc
        adc wd
        sta rowp
        bcc :+
        inc rowp+1
:       inc dy
        lda dy
        cmp #3
        beq :+
        jmp @row
:
        lda best
        cmp #$FF
        bne @take
        inc mode
        lda mode
        cmp #2
        beq :+
        jmp @mode
:       ldx #0                  ; (stays: 2, as mode is)
        rts
@take:  ldx _fk
        lda bx
        sta _wx,x
        lda by
        sta _wy,x
        ldx #0
        lda mode                ; (0, or the trail 1)
        rts

; rowp = &sq[wy[X] * wd + wx[X]]: member X's square
sqat:   lda _wy,x
        sta tmp1
        lda #0                  ; tmp1 * wd: A high, tmp1 low
        ldy #8
        lsr tmp1
@m:     bcc :+
        clc
        adc wd
:       ror a
        ror tmp1
        dey
        bne @m
        sta rowp+1
        lda tmp1
        clc
        adc _wx,x
        bcc :+
        inc rowp+1
:       clc
        adc #<_sq
        sta rowp
        lda rowp+1
        adc #>_sq
        sta rowp+1
        rts

; C set if (px, py) is anyone's but fk's
someone:
        ldx #0
@l:     cpx _npeople
        bcs @no
        cpx _np                 ; (no party member from np to 3)
        bne :+
        ldx #ISO_PARTY
        cpx _npeople
        bcs @no
:       cpx _fk
        beq @n
        lda _wx,x
        cmp px
        bne @n
        lda _wy,x
        cmp py
        bne @n
        sec
        rts
@n:     inx
        bne @l
@no:    clc
        rts

; A = king's moves from (px, py) to member X's square (chebx, X kept) or
; to (ax, ay) (cheb); tmp2 and tmp1 how far each way
chebx:  lda _wx,x
        sta ax
        lda _wy,x
        sta ay
cheb:   lda px
        sec
        sbc ax
        bcs :+
        eor #$FF
        adc #1
:       sta tmp2
        lda py
        sec
        sbc ay
        bcs :+
        eor #$FF
        adc #1
:       sta tmp1
        cmp tmp2
        bcs :+
        lda tmp2
:       rts
