; SPDX-License-Identifier: GPL-3.0-or-later
; ow-roads: home's levels and then its roads, which keep to them. The
; bootstrap (src/openworld.c) loads this to ROADS_AT (q4k/ow.h) once home
; is built in the vault, puts where home's places are into the block below
; and calls it; it is a file of its own because the bootstrap has no room
; for it, and it runs where the splash's picture was, beside the roads'
; grid and queues (src/lib/ow_roads.s). It is linked with q4k.lib, for
; ow_roads.s, elev.s and vault_bank.s; it uses the zero page the bootstrap's
; C code lets a call have.

        .export _isle_fx, _isle_fy, _isle_port_x, _isle_port_y, _local
        .import _ow_roads, elev_level, vault_enter, vault_leave

        .segment "LOADADDR"
        .addr   *+2

        .segment "STARTUP"

; ROADS_AT: void roads(void). Then the block, ROADS_AT + 3 on (q4k/ow.h).
        jmp     start
_isle_fx:       .res 5          ; home's places (isle.h's order), as far as
_isle_fy:       .res 5          ; its town, the fifth
_isle_port_x:   .res 4          ; and its four ports
_isle_port_y:   .res 4

_local  = $B000                 ; (elev.s's for a continent: not here)

        .segment "CODE"

; Home's levels (elev.s), in the vault under the I/O area: all RAM and the
; interrupts off while they are worked out, a second or two. Then its roads.
start:  jsr     vault_enter
        lda     #64
        ldx     #$D0
        jsr     elev_level
        jsr     vault_leave
        jmp     _ow_roads
