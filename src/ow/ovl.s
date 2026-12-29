; SPDX-License-Identifier: GPL-3.0-or-later
;
; Open world: the overlay's jump table (engine.h).
;
; The world's overlay (world.c) is loaded over the start-up code, in the
; slot (cfg/c64-openworld.cfg's SLOT). It starts with a table of jumps, and
; the core calls it only through the labels below. It is a file of its own
; (ld65 writes it beside the engine), whose first two bytes are its load
; address, as the KERNAL's LOAD wants.
;

        .export _ov_enter, _ov_can_step, _ov_arrived, _ov_bump, _ov_after
        .export _ov_idle, _ov_look, _ov_gen, _ov_use
        .import __SLOTW_START__, __SLOTW_SIZE__

        .import _w_enter, _w_can_step, _w_arrived, _w_after, _w_idle
        .import _w_bump, _w_look, _w_gen
        .import _w_use

_ov_enter       = __SLOTW_START__ + 0
_ov_can_step    = __SLOTW_START__ + 3
_ov_arrived     = __SLOTW_START__ + 6
_ov_bump        = __SLOTW_START__ + 9
_ov_after       = __SLOTW_START__ + 12
_ov_idle        = __SLOTW_START__ + 15
_ov_look        = __SLOTW_START__ + 18
_ov_gen         = __SLOTW_START__ + 21     ; a continent's build (ow_gen.s's
                                           ; thread starts here)
_ov_use         = __SLOTW_START__ + 24     ; + or - (or fire, 1): in

        .import __VICTOP_START__
        .segment "OWHIADDR"     ; the engine's code past the screens: %O.hi
        .word   __VICTOP_START__

        ; And after HIGH in that file, its start-up (OWSTART: engine.c's
        ; start()), at the start of the slot, where the overlay loads
        ; over it. HIGH is filled to its end, so the file runs on to it.
        .import __HIGH_START__, __HIGH_SIZE__, __ONSTART_START__, __ONSTART_SIZE__
        .assert __HIGH_START__ + __HIGH_SIZE__ = __ONSTART_START__, lderror, "ovl: the start-up must follow HIGH in the .hi file"
        .assert __ONSTART_START__ = __SLOTW_START__, lderror, "ovl: the start-up must be at the start of the slot"
        .assert __ONSTART_SIZE__ = __SLOTW_SIZE__, lderror, "ovl: the start-up may have the slot, no more"

        .import __TAIL_START__
        .segment "OWTLADDR"     ; and past BSS: %O.tl
        .word   __TAIL_START__

        .import __ROAM_START__
        .segment "OWRMADDR"     ; and the roaming monsters: %O.rl (roam.s)
        .word   __ROAM_START__
        .import __ROAMHI_START__
        .segment "OWRAADDR"     ; and their other half: %O.rh
        .word   __ROAMHI_START__

        .segment "OVWADDR"
        .word   __SLOTW_START__
        .segment "OVWHEAD"
        jmp     _w_enter
        jmp     _w_can_step
        jmp     _w_arrived
        jmp     _w_bump
        jmp     _w_after
        jmp     _w_idle
        jmp     _w_look
        jmp     _w_gen          ; the build (genbuild.s)
        jmp     _w_use          ; + : into the place underfoot
