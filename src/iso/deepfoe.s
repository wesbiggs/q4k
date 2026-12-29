; SPDX-License-Identifier: GPL-3.0-or-later
;
; Quest for the King -- owdeep's monsters' turns (src/owiso.c built with
; ISO_DEEP: "The level's monsters" there says what a group is, and what
; of it the game block keeps).
;
; foe_go(g) is group g's turn, one of the party's steps:
;
;   - not there (none placed, or killed): nothing;
;   - its leader out of sight of the hero (beyond SEE_X, SEE_Y, or rock
;     on the way between them: sees), or foe_calm set: asleep, not on the
;     map (owiso.c's mon_doze(), if it was awake);
;   - in sight and asleep: woken (mon_wake()), its members shown round the
;     leader's square, to come for them at its next turn;
;   - in sight and awake: 1 back if all of it is within FIT_X, FIT_Y of
;     the hero, the squares a fight round them is on; else each of it a
;     square toward them (two goes round, so that one barred by another
;     that then moves comes on too), and 1 back if all of it is within
;     them after.
;
; A group out of sight neither shows nor moves. Whoever moves is shown
; (owiso.c's mon_show(): its sprite's place, and dressed for its square);
; the leader's square goes into the game block (foe_mark()).
;
; The way clear: the squares from the leader to the hero, a step each,
; diagonally while both ways differ, then straight, are none of them rock.
; Not a true line, but the same thing in a room, which is a box, and along
; a corridor.
;
; foe_free(), foe_mark() and foe_sees() (the keeper's, once met) are
; owiso.c's too, on (fg_x, fg_y).
;
; unsigned char __fastcall__ isl_peek(unsigned char c) -- cell c's byte
; of q4k/isles.h's ISL_STATE, under the KERNAL (owiso.c: a sea cave's
; level, which the engine's isl_mark() set as the party went in). An NMI
; while the KERNAL is out finds an RTI (the vector written with it in, as
; src/ow/islmark.s's).

        .export _foe_go, _foe_free, _foe_mark, _fg_x, _fg_y, _foe_calm
        .export _foe_sees, _isl_peek
        .import _wx, _wy, _mg, _np, _g_n, _mon_base
        .import _mon_show, _mon_wake, _mon_doze
        .import deep_sqlo, deep_sqhi
        .importzp ptr1, tmp1

NV      = 16                    ; owiso.c's people
PARTY   = 4                     ; (ISO_PARTY)
FREE    = $FF                   ; (MG_FREE)
PAD     = 1
WALK    = 1                     ; (iso_data.h's ISO_WALK)
FOE_A   = $CEC5                 ; (the game block's foe_a: owiso.c checks)
FOE_B   = FOE_A + 24            ; (MAX_DEEP * OWG_FOES)
SEE_X   = 9
SEE_Y   = 6
FIT_X   = 7                     ; (owiso.c's PW / 2, PH / 2)
FIT_Y   = 4
ISL_STATE = $FBE0

        .segment "BSS"
_fg_x:     .res 1               ; a square, for foe_free(), foe_mark(), try
_fg_y:     .res 1
_foe_calm: .res 1               ; (set: the group does not come for them)
grp:    .res 1                  ; the group
pass:   .res 1
mem:    .res 1                  ; the one moving
tx:     .res 1                  ; toward
ty:     .res 1
vx:     .res 1                  ; a step
vy:     .res 1

        .segment "DEEPCODE"

_isl_peek:
        tax
        lda     #<nmi
        sta     $FFFA
        lda     #>nmi
        sta     $FFFB
        sei
        lda     $01
        pha
        lda     #$34
        sta     $01
        ldy     ISL_STATE,x
        pla
        sta     $01
        cli
        ldx     #0
        tya
        rts
nmi:    rti

        .segment "CODE"

; A: |A|, A signed, its flags set by the caller
absa:   bpl :+
        eor #$FF
        clc
        adc #1
:       rts

; A: -1, 0 or 1, A's sign
sgn:    cmp #0
        beq :+
        bmi @neg
        lda #1
:       rts
@neg:   lda #$FF
        rts

; ptr1: sq's row fg_y; Y: fg_x
at:     ldx _fg_y
        lda deep_sqlo,x
        sta ptr1
        lda deep_sqhi,x
        sta ptr1+1
        ldy _fg_x
        rts

; unsigned char foe_free(void): 1 if (fg_x, fg_y) can be walked on and no
; one is there (the party, a monster, the keeper)
_foe_free:
        jsr at
        lda (ptr1),y
        and #WALK
        beq @no
        ldx #NV - 1
@each:  cpx #PARTY
        bcs @mon
        cpx _np
        bcs @next
        bcc @cmp                ; (always)
@mon:   lda _mg,x
        cmp #FREE
        beq @next
@cmp:   lda _wx,x
        cmp _fg_x
        bne @next
        lda _wy,x
        cmp _fg_y
        beq @no
@next:  dex
        bpl @each
        ldx #0
        lda #1
        rts
@no:    ldx #0
        txa
        rts

; void __fastcall__ foe_mark(unsigned char g): group g's leader on
; (fg_x, fg_y), in the game block
_foe_mark:
        clc
        adc _mon_base
        tax
        lda _fg_x
        sec
        sbc #PAD
        sta tmp1
        lda FOE_A,x
        and #$C0
        ora tmp1
        sta FOE_A,x
        lda _fg_y
        sec
        sbc #PAD
        sta tmp1
        lda FOE_B,x
        and #$E0
        ora tmp1
        sta FOE_B,x
        rts

; mem to (fg_x, fg_y) if it is free, shown there: A 1 (Z clear), else 0
try:    jsr _foe_free
        beq @no
        ldx mem
        lda _fg_x
        sta _wx,x
        lda _fg_y
        sta _wy,x
        txa
        jsr _mon_show
        lda #1
@no:    rts

; mem a square toward (tx, ty): straight at it, or along one way
toward: ldx mem
        lda tx
        sec
        sbc _wx,x
        jsr sgn
        sta vx
        lda ty
        sec
        sbc _wy,x
        jsr sgn
        sta vy
        lda _wx,x
        clc
        adc vx
        sta _fg_x
        lda _wy,x
        clc
        adc vy
        sta _fg_y
        jsr try
        bne @done
        lda vx
        beq @y
        ldx mem
        lda _wy,x
        sta _fg_y
        jsr try
        bne @done
@y:     lda vy
        beq @done
        ldx mem
        lda _wx,x
        sta _fg_x
        lda _wy,x
        clc
        adc vy
        sta _fg_y
        jsr try
@done:  rts

; unsigned char foe_sees(void): 1 if the way from (fg_x, fg_y) to the
; hero is clear (the head), and within FIT_X, FIT_Y of them
_foe_sees:
        lda _wx
        sec
        sbc _fg_x
        jsr absa
        cmp #FIT_X + 1
        bcs @no
        lda _wy
        sec
        sbc _fg_y
        jsr absa
        cmp #FIT_Y + 1
        bcc sees
@no:    ldx #0
        txa
        rts

; A 1 if the way from (fg_x, fg_y) to the hero is clear (the head)
sees:   lda _wx
        sec
        sbc _fg_x
        jsr sgn
        sta vx
        lda _wy
        sec
        sbc _fg_y
        jsr sgn
        sta vy
        ora vx
        beq @yes                ; (there)
        lda _fg_x
        clc
        adc vx
        sta _fg_x
        lda _fg_y
        clc
        adc vy
        sta _fg_y
        jsr at
        lda (ptr1),y
        and #WALK
        bne sees
        rts
@yes:   lda #1
        rts

; A 1 if all of grp is within FIT_X, FIT_Y of the hero
fits:   ldx #NV - 1
@each:  lda _mg,x
        cmp grp
        bne @next
        lda _wx,x
        sec
        sbc _wx
        jsr absa
        cmp #FIT_X + 1
        bcs @no
        lda _wy,x
        sec
        sbc _wy
        jsr absa
        cmp #FIT_Y + 1
        bcs @no
@next:  dex
        cpx #PARTY
        bne @each
        lda #1
        rts
@no:    lda #0
        rts

; unsigned char __fastcall__ foe_go(unsigned char g): group g's turn (the
; head); 1 if it has come for the party, a fight
_foe_go:
        sta grp
        clc
        adc _mon_base
        tax
        lda FOE_A,x
        and #63
        beq none                ; (none placed)
        lda FOE_A,x
        cmp #$C0
        bcc :+
        lda FOE_B,x
        cmp #$E0
        bcs none                ; (killed: OWG_FOE_DEAD)
:       lda FOE_A,x
        and #63
        clc
        adc #PAD
        sta _fg_x
        lda FOE_B,x
        and #31
        clc
        adc #PAD
        sta _fg_y
        lda _foe_calm           ; does it see the hero?
        bne unseen
        lda _wx
        sec
        sbc _fg_x
        jsr absa
        cmp #SEE_X + 1
        bcs unseen
        lda _wy
        sec
        sbc _fg_y
        jsr absa
        cmp #SEE_Y + 1
        bcs unseen
        jsr sees
        beq unseen
        ldx grp
        lda _g_n,x
        bne awake
        lda grp                 ; (seen: shown, its next turn to come)
        jsr _mon_wake
none:   ldx #0
        txa
        rts
unseen: ldx grp
        lda _g_n,x
        beq none
        lda grp                 ; (out of sight: gone from the map)
        jsr _mon_doze
        jmp none

awake:  jsr fits
        bne fight
        lda _wx                 ; all of it toward the hero, twice over,
        sta tx                  ; so that one barred by another that then
        lda _wy                 ; moves comes on too
        sta ty
        lda #2
        sta pass
@pass:  ldx #PARTY
        stx mem
@each:  inc mem
        ldx mem
        cpx #NV
        beq @done
        lda _mg,x
        cmp grp
        bne @each
        jsr toward
        jmp @each
@done:  dec pass
        bne @pass
        ldx #PARTY              ; its leader, the first of it: its square
@find:  inx                     ; kept
        lda _mg,x
        cmp grp
        bne @find
        lda _wx,x
        sta _fg_x
        lda _wy,x
        sta _fg_y
        lda grp
        jsr _foe_mark
@after: jsr fits
        bne fight
        jmp none
fight:  ldx #0
        lda #1
        rts
