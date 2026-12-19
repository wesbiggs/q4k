; SPDX-License-Identifier: GPL-3.0-or-later
;
; The open world's saved game, OW-SAVE, written without losing the one
; there (q4k/owsave.h): the new one goes to OW-TEMP first, and only once
; the drive says that went well is OW-SAVE scratched and OW-TEMP renamed to
; it (the drive will not write over a file). A save that fails -- a full
; disk, a drive that says no -- leaves the old one as it was. Used by the
; engine's F1 (src/ow/engine.c's save_game()) and the party's making
; (ow_party.c's save_new()), each of which writes OW-TEMP its own way
; between the two calls.
;
; In assembly, on the KERNAL's own calls: the CPU engine's MAIN had no room
; for it in C. The command channel is logical file 15 on unit 8, opened
; afresh for each command (opening it with a name sends the command), and
; the drive's status is its first two characters, "00" for OK.

        .export _ow_save_begin, _ow_save_end, _ow_scratch_temp

SETLFS  = $FFBA
SETNAM  = $FFBD
OPEN    = $FFC0
CLOSE   = $FFC3
CHKIN   = $FFC6
CLRCHN  = $FFCC
CHRIN   = $FFCF

        .rodata

; The commands, in bytes (PETSCII capitals are ASCII's), with no drive
; number (the drive's only one, 0). The first is sent nine bytes long, as
; S:OW-TEMP; after its S: it is also the name OW-TEMP is written under
; (ow_temp_name: a program file, for writing, ended for cbm_open() and
; cbm_save()), so that the engines' OW-DATA holds it once.
_ow_scratch_temp:
        .byte   $53, $3A                        ; S:
        .byte   $4F, $57, $2D, $54, $45, $4D, $50       ; OW-TEMP
        .byte   $2C, $50, $2C, $57, 0                   ; ,P,W
rename_save:
        .byte   $52, $3A                        ; R:
        .byte   $4F, $57, $2D, $53, $41, $56, $45, $3D  ; OW-SAVE=
        .byte   $4F, $57, $2D, $54, $45, $4D, $50       ; OW-TEMP

        .code                   ; (the engines' OW-DATA is full)

scratch_save:
        .byte   $53, $3A                        ; S:
        .byte   $4F, $57, $2D, $53, $41, $56, $45       ; OW-SAVE

; By the command's number, X for cmd: its name and its length.
cmd_lo: .byte   <_ow_scratch_temp, <scratch_save, <rename_save
cmd_hi: .byte   >_ow_scratch_temp, >scratch_save, >rename_save
cmd_n:  .byte   9, 9, 17

        .bss
which:  .res    1
result: .res    1

        .code

; Command X (0 scratch OW-TEMP, 1 scratch OW-SAVE, 2 rename OW-TEMP to it)
; on the command channel, closed and opened again.
cmd:    stx     which
        lda     #15
        jsr     CLOSE
        ldx     which           ; (SETNAM: A the length, X/Y the name)
        ldy     cmd_hi,x
        lda     cmd_n,x
        pha
        lda     cmd_lo,x
        tax
        pla
        jsr     SETNAM
        lda     #15
        ldx     #8
        ldy     #15
        jsr     SETLFS
        jmp     OPEN

; The drive's status: A 1 (Z clear) if it is 00, else 0 (Z set).
status: ldx     #15
        jsr     CHKIN
        lda     #0
        bcs     @out            ; (the channel is not open: no drive)
        jsr     CHRIN
        eor     #$30
        sta     result
        jsr     CHRIN
        eor     #$30
        ora     result
        pha
        jsr     CLRCHN
        pla
        bne     @bad
        lda     #1
        rts
@bad:   lda     #0
@out:   rts

; void ow_save_begin(void): any OW-TEMP a failed save left scratched.
_ow_save_begin:
        ldx     #0
        jsr     cmd
        jmp     status          ; (read: none to scratch is fine)

; unsigned char __fastcall__ ow_save_end(unsigned char wrote): if OW-TEMP
; was written and the drive says so, it takes OW-SAVE's place. Nonzero if
; the game is saved.
_ow_save_end:
        tay
        beq     @done
        jsr     status
        beq     @done
        ldx     #1
        jsr     cmd
        ldx     #2
        jsr     cmd
        jsr     status
@done:  sta     result
        lda     #15
        jsr     CLOSE
        ldx     #0
        lda     result
        rts
