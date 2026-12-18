; SPDX-License-Identifier: GPL-3.0-or-later
; The open world's roads on home (Keldmarch): one network joining Millford,
; the castle, home's own town and the four port towns, laid once home is
; built into the vault and given its levels (src/lib/elev.s), and kept there
; with the land. It runs in ow-roads (src/roads/roads.s), which the bootstrap
; (src/openworld.c) loads for it. tools/roadref.py is the same algorithm in
; Python, step for step, and says why it is this one; tools/roadref.py
; --machine holds the two up against each other.
;
; Prim's algorithm on the grid. A search from everything joined so far
; (Millford at first, then every road and every place joined) stops at the
; first place not yet joined that it meets, which is so the nearest, and the
; way back from there to the network is laid as road; again, until no place
; is left or none can be reached. A road goes only on grass, forest, sand
; and swamp, never on a mountain or water nor through another place, and
; four ways. At the end each landing becomes its port's town, and a road to
; it stops beside it, as at any place.
;
; The search is Dijkstra's, with a queue for each distance in reach (Dial's
; algorithm): a step costs one on one level and C onto another, so a road
; keeps to its level where going round costs it little, and climbs where it
; must. A square is put on a queue again when a cheaper way to it is found;
; the stale one is known, as it is taken off, by its number not being the
; distance's. The way back keeps going the way it was going while that is
; as much nearer as the step costs, so a road runs straight where it can.
;
; A road is one tile (assets/overworld.txt's `code road`, $96): what shape
; it is drawn in -- a straight, a turn, a crossroads, a fork -- is its edges,
; from its neighbours, as any coast is. It keeps no level.
;
; The grid is a byte a square: BLOCK for what no road crosses, and GOAL on
; it for a place not joined yet; else ROAD, the square's level (1-3) and the
; search's distance mod M, plus one (0: not seen). That is all the way back
; needs: two neighbours' distances differ by C at most, and M is more than
; twice that, so the number one step's cost less is the one.
;
; The grid is at $4000-$4FFF and the queues at $5000-$5CFF, free in the
; bootstrap once the splash picture is unpacked (cfg/c64-owboot.cfg). A
; queue holds 255 squares: no world needs more than 182 (roadref.py
; --check 256, which is every seed there is). Only reading home and writing
; the roads into it need the vault (interrupts off); the search does not,
; so the disk icon goes on blinking. About three and a half seconds (seed
; 1, PAL): once every place is joined it stops, without a last search of
; all the land.

        .include "zeropage.inc"
        .include "q4k/tiles.inc"

        .export _ow_roads
        .import vault_enter, vault_leave
        .import _isle_fx, _isle_fy, _isle_port_x, _isle_port_y

GRID    = $4000                 ; a byte a square, 64 by 64
QLO     = $5000                 ; queue b: its squares' addresses in GRID,
QHI     = $5800                 ; low bytes at QLO + 256 b, high at QHI
HOME    = $D000                 ; home in the vault (vault.s)
T_ROAD  = $96                   ; assets/overworld.txt's `code road`

C       = 4                     ; what a step onto another level costs
M       = 15                    ; distances are kept mod this
NB      = C + 1                 ; the queues

BLOCK   = $80
ROAD    = $40
GOAL    = $20
LEVEL   = $30
DIST    = $0F
JOINED  = BLOCK | 1             ; a place joined: a source, at distance 0

; The square being looked at is p + 64, so that its neighbours are (p),y
; with Y one of these.
OFF_N   = 0
OFF_W   = 63
OFF_AT  = 64
OFF_E   = 65
OFF_S   = 128

p       = ptr1                  ; the square's address - 64
ql      = ptr2                  ; the queue taken from: its low bytes ...
qh      = ptr3                  ; ... and its high bytes, by (ql),y
wl      = ptr4                  ; the queue put on, the same way
wh      = sreg
dm      = tmp1                  ; the distance taken from, mod M
cb      = tmp2                  ; and its queue
v       = tmp3                  ; the square's byte
cost    = tmp4                  ; a step's
goal    = regsave               ; the place found, until the way is laid
nd      = regsave+2             ; scratch
empty   = regsave+3             ; queues found empty, one after another

        .segment "BSS"
head:   .res NB                 ; each queue's first square
tail:   .res NB                 ; and where its next goes
dir:    .res 1                  ; the way back: the way it last went
want:   .res 1                  ; and the number a step nearer
pages:  .res 1
left:   .res 1                  ; places not joined yet

; The neighbour (p),y, Y = off: a place not joined is the end of the
; search; an open square gets this distance and the step's cost, and goes
; on that distance's queue, unless it has as near a one. Written out four
; times, once for each way, for speed.
.macro  LOOK off
        .local  open, cost1, new, no
        ldy #off
        lda (p),y
        bpl open
        and #GOAL
        beq no
        jmp found
open:   ldx #1                  ; from a place, or on one level: 1
        bit v
        bmi cost1
        eor v
        and #LEVEL
        beq cost1
        ldx #C
cost1:  stx cost
        lda (p),y
        and #DIST
        beq new
        sec                     ; seen: how much further than this
        sbc #1                  ; distance, mod M
        sec
        sbc dm
        bcs :+
        adc #M
:       cmp #C + 1              ; more than C: taken already
        bcs no
        cmp cost                ; no further than this way: as near
        bcc no
        beq no
new:    lda dm                  ; (dm + cost) mod M, plus one
        sec
        adc cost
        cmp #M + 1
        bcc :+
        sbc #M
:       sta nd
        lda (p),y
        and #$FF ^ DIST
        ora nd
        sta (p),y
        lda cb                  ; on queue (cb + cost) mod NB
        clc
        adc cost
        cmp #NB
        bcc :+
        sbc #NB
:       tax
        clc
        adc #>QLO
        sta wl+1
        adc #>QHI - >QLO
        sta wh+1
        tya
        clc
        adc p
        sta nd
        lda p+1
        adc #0
        ldy tail,x
        sta (wh),y
        lda nd
        sta (wl),y
        inc tail,x
no:
.endmacro

        .segment "CODE"

; North, east, south and west: where in (p),y, and how far p moves.
offs:   .byte OFF_N, OFF_E, OFF_S, OFF_W
movelo: .byte <-64, <1, <64, <-1
movehi: .byte >-64, >1, >64, >-1

; ptr4 = the square (X, Y) in GRID.
square: lda #0
        sta ptr4
        tya
        lsr
        ror ptr4
        lsr
        ror ptr4
        clc
        adc #>GRID
        sta ptr4+1
        txa
        ora ptr4
        sta ptr4
        rts

; The place (X, Y) is A.
mark:   pha
        jsr square
        pla
        ldy #0
        sta (ptr4),y
        rts

; void ow_roads(void)
_ow_roads:
        ; The grid from home: its level where a road may go, BLOCK
        ; elsewhere. A levelled tile is its code + $40 in the middle and
        ; + $80 in the lowest (elev.s).
        jsr vault_enter
        lda #<HOME
        sta ptr1
        sta ptr2
        lda #>HOME
        sta ptr1+1
        lda #>GRID
        sta ptr2+1
        lda #16
        sta pages
        ldy #0
@copy:  lda (ptr1),y
        ldx #$30                ; the highest
        cmp #$A0
        bcc @plain
        ldx #$20                ; the middle
        cmp #$E0
        bcc @mid
        ldx #$10                ; the lowest: - $80, in two
        sbc #$40
@mid:   sec
        sbc #$40
@plain: cmp #T_GRASS
        beq @open
        cmp #T_FOREST
        beq @open
        cmp #T_SHORE
        beq @open
        cmp #T_SWAMP
        beq @open
        ldx #BLOCK
@open:  txa
        sta (ptr2),y
        iny
        bne @copy
        inc ptr1+1
        inc ptr2+1
        dec pages
        bne @copy
        jsr vault_leave

        ; The places: Millford joined, the rest to be.
        ldx _isle_fx+1          ; the castle
        ldy _isle_fy+1
        lda #BLOCK | GOAL
        jsr mark
        ldx _isle_fx+4          ; home's town
        ldy _isle_fy+4
        lda #BLOCK | GOAL
        jsr mark
        lda #3
        sta tmp4
@port:  ldx tmp4
        ldy _isle_port_y,x
        lda _isle_port_x,x
        tax
        lda #BLOCK | GOAL
        jsr mark
        dec tmp4
        bpl @port
        ldx _isle_fx            ; Millford
        ldy _isle_fy
        lda #JOINED
        jsr mark

; A search: the queues empty, then every place joined and every road on the
; first, at distance 0, the last search's numbers cleared on the way, and
; the places not joined counted. None left: done.
search: lda #0
        ldx #NB - 1
@clear: sta head,x
        sta tail,x
        dex
        bpl @clear
        sta cb
        sta dm
        sta empty
        sta left
        sta ql
        sta qh
        sta wl
        sta wh
        lda #>QLO
        sta wl+1
        lda #>QHI
        sta wh+1
        lda #<GRID              ; p walks the grid a page at a time
        sta p
        lda #>GRID
        sta p+1
@page:  ldy #0
@sq:    lda (p),y
        bmi @block
        and #ROAD | LEVEL
        sta (p),y
        and #ROAD
        beq @next
        lda (p),y
        ora #1
        sta (p),y
        bne @push               ; (always)
@block: cmp #JOINED
        beq @push
        cmp #BLOCK | GOAL
        bne @next
        inc left
        bne @next               ; (always)
@push:  sty nd
        tya
        ldy tail
        sta (wl),y
        lda p+1
        sta (wh),y
        inc tail
        ldy nd
@next:  iny
        bne @sq
        inc p+1
        lda p+1
        cmp #>GRID + 16
        bne @page
        lda left
        bne :+
        jmp lay
:       lda #>QLO               ; taking from queue 0
        sta ql+1
        lda #>QHI
        sta qh+1

; The next square, from the queue of the distance being taken; when that is
; empty, the next distance's. Once all of them are, nothing is left to reach.
take:   ldx cb
        lda head,x
        cmp tail,x
        bne @have
        inc empty
        lda empty
        cmp #NB
        bne :+
        jmp lay
:       inx
        cpx #NB
        bne :+
        ldx #0
:       stx cb
        txa
        clc
        adc #>QLO
        sta ql+1
        adc #>QHI - >QLO
        sta qh+1
        ldy dm
        iny
        cpy #M
        bne :+
        ldy #0
:       sty dm
        jmp take
@have:  tay
        inc head,x
        lda #0
        sta empty
        lda (ql),y
        sec
        sbc #OFF_AT
        sta p
        lda (qh),y
        sbc #0
        sta p+1
        ldy #OFF_AT
        lda (p),y
        sta v
        and #DIST               ; this distance's; else a cheaper way came
        sec                     ; since, and this one is stale
        sbc #1
        cmp dm
        bne take
        ; North, east, south and west. Nothing on a queue is on the map's
        ; edge, which is always the deep sea (BLOCK): the land generator's
        ; walker keeps four columns and three rows in, its stamp reaches one
        ; square past that and the shallows one more, so no square here has
        ; a neighbour off the map.
        LOOK OFF_N
        LOOK OFF_E
        LOOK OFF_S
        LOOK OFF_W
        jmp take

; The place at (p),y is the nearest not joined, seen from the square at
; p + 64. Out of the way back's reach until it is laid, then joined.
found:  lda #BLOCK
        sta (p),y
        tya
        clc
        adc p
        sta goal
        lda p+1
        adc #0
        sta goal+1
        lda #0
        sta dir                 ; north first

; The way back: road, until a square already on the network.
@step:  ldy #OFF_AT
        lda (p),y
        and #ROAD | BLOCK
        bne @laid
        lda (p),y
        ora #ROAD
        sta (p),y
        sta v
        ldx dir                 ; the same way, if it can
        jsr try
        bcs @step
        ldx #0                  ; else the first way that is nearer
@other: cpx dir
        beq :+
        jsr try
        bcs @step
:       inx
        cpx #4
        bne @other
@laid:  ldy #0                  ; (no way back: cannot happen)
        lda #JOINED
        sta (goal),y
        jmp search

; Way X from the square (its byte in v), if that is as much nearer as the
; step costs: p moved and the carry set; else the carry clear, X as it was.
try:    ldy offs,x
        lda (p),y
        bpl @open
        cmp #JOINED             ; a place joined, at distance 0: from
        bne @no                 ; distance 1
        lda v
        and #DIST
        cmp #2
        bne @no
        beq @go
@open:  eor v
        and #LEVEL
        beq @one
        lda #C
        .byte $2C               ; (BIT: skips the LDA)
@one:   lda #1
        sta cost
        lda v                   ; its number less the cost, round M
        and #DIST
        sec
        sbc cost
        beq :+
        bpl @want
:       clc
        adc #M
@want:  sta want
        lda (p),y
        and #DIST
        cmp want
        bne @no
@go:    clc
        lda p
        adc movelo,x
        sta p
        lda p+1
        adc movehi,x
        sta p+1
        stx dir
        sec
        rts
@no:    clc
        rts

; Every road into home; and on each landing a town, the port's (game.h's
; TOWN_PORT), which the road to it ends at as any place's does.
lay:    jsr vault_enter
        lda #<HOME
        sta ptr1
        sta ptr2
        lda #>HOME
        sta ptr1+1
        lda #>GRID
        sta ptr2+1
        ldx #16
        ldy #0
@sq:    lda (ptr2),y
        bmi :+                  ; (a place: GOAL is a level's bit)
        and #ROAD
        beq :+
        lda #T_ROAD
        sta (ptr1),y
:       iny
        bne @sq
        inc ptr1+1
        inc ptr2+1
        dex
        bne @sq
        lda #3
        sta tmp4
@port:  ldx tmp4
        ldy _isle_port_y,x
        lda _isle_port_x,x
        tax
        jsr square              ; its square in GRID, and so in HOME
        lda ptr4+1
        clc
        adc #>(HOME - GRID)
        sta ptr4+1
        lda #T_TOWN
        ldy #0
        sta (ptr4),y
        dec tmp4
        bpl @port
        jmp vault_leave
