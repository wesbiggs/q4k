; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the overworld land's three levels, worked out once a
; land is built: home by the engine the first time it starts after the
; bootstrap built it (OW_FLAT, q4k/ow.h; the bootstrap has no room for this),
; a continent by the engine's build thread before it goes under the KERNAL
; (src/ow/genbuild.s). tools/elevref.py is the same in Python, step for
; step, and says how the levels are chosen; tools/roadref.py --machine holds
; home up against it.
;
; Grass, forest, sand and swamp keep their level in the code's top two
; bits: the code as it is ($60-$9F) for the highest, + $40 for the middle,
; + $80 for the lowest. Everything else keeps its code, and so reads as the
; highest beside anything. The engine draws a rise on grass and forest where
; a neighbour is lower (smooth.s) and masks the bits off wherever a tile is
; compared (engine.c's tile_at, and the few that read the map themselves).
;
; While it works, each square is s = code + $A0: the tile's index ($00-$3F)
; in the low six bits, and in the top two its k -- 1 water (the sea, a lake,
; a bridge, the clouds), 2 land not yet reached, 0 or 1 land given a level
; (the lowest, the middle), 3 marked in this ring; a swamp is 0 from the
; start. The map's edge rows and columns are always sea, and no land comes
; within a square of them (isle_gen.s), so only the squares inside them are
; walked; the edge is left as its codes, which are no mountain's.
;
; A square is reached through P, its north west neighbour, and a constant
; Y: the map is 64 wide, so P only steps along a row.

        .include "zeropage.inc"

        .export elev_level, elev_local, _elev_home
        .import _local, vault_enter, vault_leave

W       = 64
NW      = 0                     ; (P),y offsets from the square's north west
N       = 1
NE      = 2
WEST    = W
AT      = W + 1
EAST    = W + 2
SW      = 2 * W
S       = 2 * W + 1
SE      = 2 * W + 2
COLS    = W - 2                 ; the squares of a row inside the edge

; Only the zero page the build thread keeps when the frame's interrupt
; takes the machine from it (ow_gen.s's gen_yield): sreg, ptr1, ptr2,
; ptr4, tmp1 and tmp3.
P       = ptr1
Q       = ptr2
cols    = tmp1
left    = ptr4
t       = tmp3
ways    = ptr4+1                ; the ring's neighbours, 8 or 4, less one
targ    = sreg                  ; its k, in the top two bits ($FF: no ring)

        .segment "BSS"
rows:   .res 1                  ; the map's rows
page:   .res 1                  ; its first page
peel:   .res 1                  ; which ring

        .segment "CODE"

; Home, in the vault under the I/O area (64 rows at $D000): all RAM and the
; interrupts off while it works, a second or two. void elev_home(void).
_elev_home:
        jsr     vault_enter
        lda     #64
        ldx     #$D0
        jsr     elev_level
        jmp     vault_leave

; The continent in local[], 31 rows (the build thread's).
elev_local:
        lda     #31
        ldx     #>_local
; A = the map's rows, X = its first page (it starts on one).
elev_level:
        sta     rows
        stx     page
        lda     #$FF
        sta     targ            ; (no ring yet)
        lda     #0
        sta     peel

; 1. Into s: water k 1, swamp 0, the rest of the land 2.
        jsr     start
@init:  ldy     #AT
        lda     (P),y
        clc
        adc     #$A0
        and     #$3F
        cmp     #$06            ; swamp: as low as the water, and as wet
        beq     @put
        cmp     #$04            ; water
        beq     @wet
        cmp     #$0A            ; a bridge
        beq     @wet
        cmp     #$34            ; the clouds ($94) and the deep sea ($95)
        bcc     @dry
        cmp     #$36
        bcs     @dry
@wet:   ora     #$40
        .byte   $2C             ; (BIT: skips the ORA)
@dry:   ora     #$80
@put:   sta     (P),y
        inc     P
        dec     cols
        bne     @init
        jsr     rowend
        bne     @init

; 2. The rings: land not yet reached beside water or land already given a
; level (s < $80) is marked, then given the ring's level once the rows
; round it are done with it (rowend), so a ring is one square deep. Eight
; ways and four by turns.
@ring:  lda     peel
        lsr     a               ; odd?
        lda     #7
        bcc     :+
        lda     #3
:       sta     ways
        ldx     peel
        lda     targets,x
        sta     targ
        jsr     start
@mark:  ldy     #AT
        lda     (P),y
        bpl     @mnext          ; k 0 or 1
        asl     a
        bmi     @mnext          ; k 3
        ldx     ways
:       ldy     offs,x
        lda     (P),y
        bpl     @hit
        dex
        bpl     :-
        bmi     @mnext
@hit:   ldy     #AT
        lda     (P),y
        ora     #$40            ; k 2 to 3
        sta     (P),y
@mnext: inc     P
        dec     cols
        bne     @mark
        jsr     rowend
        bne     @mark
        inc     peel
        lda     peel
        cmp     #5
        bne     @ring

; 3. The codes back: for grass, forest, sand and swamp, the index + $60 and
; $80 more for k 0, $40 for 1, none for 2; for the rest, the index + $60.
; The lowest beside a mountain (but a swamp) goes up one: the foothills.
; Whether a neighbour is a mountain reads the same from its s and, a row up
; and to the west, from its code: its bottom five bits are 2 (as nothing
; else's are on the overworld but a wolf's, $82, which is no square's).
        lda     #$FF
        sta     targ
        jsr     start
@fin:   ldy     #AT
        lda     (P),y
        and     #$C0
        sta     t               ; k
        eor     (P),y           ; the index
        cmp     #$06
        beq     @lev
        cmp     #$05
        beq     @hill
        cmp     #$02
        bcc     @hill
        ldx     #$80            ; the rest: as k 2
        stx     t
        bne     @lev            ; (always)
@hill:  ldx     t
        bne     @lev
        ldx     #7
:       ldy     offs,x
        lda     (P),y
        and     #$1F
        cmp     #$02
        beq     @foot
        dex
        bpl     :-
        bmi     @k0
@foot:  lda     #$40
        sta     t
@k0:    ldy     #AT             ; (k 0: s is the index)
        lda     (P),y
@lev:   clc
        adc     #$E0
        sec
        sbc     t
        ldy     #AT
        sta     (P),y
        inc     P
        dec     cols
        bne     @fin
        jsr     rowend
        bne     @fin
        rts

; The neighbours, four ways first: N W E S, then NW NE SW SE.
offs:   .byte   N, WEST, EAST, S, NW, NE, SW, SE
; Each ring's level: two rings of the lowest, three of the middle.
targets:
        .byte   $00, $00, $40, $40, $40

; P to the first square's north west, and the counts.
start:  lda     rows
        sec
        sbc     #2
        sta     left
        lda     #0
        sta     P
        lda     page
        sta     P+1
        lda     #COLS
        sta     cols
        rts

; A row's end: P is just past its last square's north west. In a ring, the
; row above it has its marks made the ring's level (the first row's is the
; edge, which has none); then on to the next row, Z once there is none, and
; at the very end the last row's marks too.
rowend: lda     #COLS
        sta     cols
        bit     targ
        bmi     :+
        jsr     rowop
:       lda     P               ; on two, to the next row's first
        clc
        adc     #2
        sta     P
        bcc     :+
        inc     P+1
:       dec     left
        bne     @r
        bit     targ            ; done: in a ring, the last row too
        bmi     @z
        lda     P               ; (P, as rowop wants it for the row
        ora     #COLS           ; below the last: it starts a row)
        sta     P
        jsr     rowop
@z:     lda     #0
@r:     rts

; The row starting at P less COLS: its marks (k 3), Y COLS to 1, to targ.
rowop:  lda     P
        sec
        sbc     #COLS
        sta     Q
        lda     P+1
        sbc     #0
        sta     Q+1
        ldy     #COLS
@sq:    lda     (Q),y
        cmp     #$C0
        bcc     :+
        and     #$3F
        ora     targ
        sta     (Q),y
:       dey
        bne     @sq
        rts
