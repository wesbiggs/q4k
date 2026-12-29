; SPDX-License-Identifier: GPL-3.0-or-later
; The way back from the open world's other programs (the party's making,
; the talk, the shops ...: q4k/ow.h), linked flat over the engine and over
; OW-DATA: to the engine, or, for a party in a town or a dungeon, straight
; to owiso or owdeep, which would only be loaded by the engine in turn.
; The machine is left as the engine's sm_quit() leaves it for a program to
; be loaded over, which is how they all expect to find it, and whichever
; it is carries on from the game block (owgame.h) where the party stood
; (OWB_BACK): a program that changed the game has put it back there
; (owg_out()) first.
;
; Or to the program the caller names: after a fight won that left something
; (OWB_SPOILS, which ow_fight.c sets), owtown again, for the spoils: the
; fight module was loaded over the shop's code that hands them out. And
; while a fight is set aside (I or ? in it: OW_ASIDE), the screen it was
; set aside for and back to the fight: ow_next() says which,
; src/lib/ow_next.c.
;
; In assembly as owtalk had no room for it from cc65.

        .export _ow_back, _ow_home
        .import _ow_cload, _ow_run, _clrscr, _cputs, _cgetc, pushax
        .import _tune_file, _tune_song

; q4k/ow.h's, and the game block's (owgame.h), at their addresses; the two
; at offsets C knows are checked by src/lib/ow_next.c.
OW_REU   = $02A8                ; OW->reu
OW_TUNE  = $02EB                ; OW->tune
OWB_MODE = $02ED                ; OWB->mode
OWB_SONG = $02F0                ; OWB->song
G_AREA   = $CE9C                ; G->area
G_X      = $CEA0                ; G->x
G_QUIET  = $CEBF                ; G->quiet
OW_REU_OK    = 1
OWB_BACK     = 2
OWG_STAIR    = $FD              ; (and OWG_FELL, OWG_GATE above it: a G->x
                                ; that is the engine's to see to)
MUSIC_TOWN    = 2               ; (music_map.h: then the castle's, then the
MUSIC_DUNGEON = 4               ; dungeons', in the order of AREA_*)

        .segment "RODATA"
s_data:   .asciiz "ow-data"
s_iso:    .asciiz "owiso"
s_deep:   .asciiz "owdeep"
s_reu:    .asciiz "ow-reu"
s_cpu:    .asciiz "ow-cpu"
s_disk:   .byte   "Put the disk back and press a key.", $0D, $0A, 0

; lda #1, rts: STOP's answer, "not pressed" (Z clear). Below $3800 in
; every program that comes back this way, where OW-DATA does not reach.
nostop: .byte   $A9, $01, $60

        .segment "CODE"

; const char *ow_home(void): what ow_back(0) loads first: "owiso" or
; "owdeep" if the party stands in a town or a dungeon, or "ow-data" (C set)
; for the engine. The engine also has a party at a way in, or on its way
; out, to see to (G->x), and starts a place's tune if it is not the one
; paused under the KERNAL; with the music off none is playing, and the
; song is set for M to go on with.
_ow_home:
        lda     G_AREA
        beq     @engine
        ldy     G_X
        cpy     #OWG_STAIR
        bcs     @engine
        adc     #MUSIC_TOWN - 1 ; (C clear)
        tax
        lda     _tune_file,x
        cmp     OW_TUNE
        bne     @engine
        ldy     _tune_song,x
        iny
        lda     G_QUIET
        lsr     a
        bcs     @song
        cpy     OWB_SONG
        bne     @engine
@song:  sty     OWB_SONG
        cpx     #MUSIC_DUNGEON
        beq     @deep
        lda     #<s_iso
        ldx     #>s_iso
        clc
        rts
@deep:  lda     #<s_deep
        ldx     #>s_deep
        clc
        rts
@engine:
        lda     #<s_data
        ldx     #>s_data
        sec
        rts

; void __fastcall__ ow_back(const char *next)
_ow_back:
        sta     next+1
        stx     nexth+1
        ; RUN/STOP, which may have left the talk, may still be down, or
        ; still flagged in $91: the KERNAL's LOAD gives up when it sees it,
        ; with no drive error, so wait for it to come up (row 7 of the
        ; keyboard, STOP's bit) and set the flag to released ($FF; $7F is
        ; STOP held down) before loading.
        lda     #$7F
        sta     $DC00
@stop:  bit     $DC01
        bpl     @stop
        ldx     #$FF
        stx     $DC00
        stx     $91
        ; And the KERNAL's STOP never pressed from here on, for this load
        ; and the next program's (ow_run.s's loader does the same): a
        ; RUN/STOP pressed again now would break it too.
        lda     #<nostop
        sta     $0328
        lda     #>nostop
        sta     $0329

        lda     nexth+1         ; (no name is in page 0)
        bne     quit
        lda     #OWB_BACK
        sta     OWB_MODE
        jsr     _ow_home
        sta     next+1
        stx     nexth+1
        bcc     quit
@data:  lda     #<s_data        ; where OW-DATA was: the engine's tables
        ldx     #>s_data
        jsr     pushax
        lda     #0
        tax
        jsr     _ow_cload
        cpx     #0              ; (the end address, past page 0, or 0)
        bne     @which
        lda     #<s_disk
        ldx     #>s_disk
        jsr     _cputs
        jsr     _cgetc
        jmp     @data
@which: ldy     #<s_cpu
        ldx     #>s_cpu
        lda     OW_REU
        cmp     #OW_REU_OK
        bne     :+
        ldy     #<s_reu
        ldx     #>s_reu
:       sty     next+1
        stx     nexth+1

quit:   sei
        lda     #$31            ; the KERNAL's interrupt again
        sta     $0314
        lda     #$EA
        sta     $0315
        lda     #0
        sta     $D01A
        sta     $D015
        lda     #$81            ; the CIA's timer interrupt again
        sta     $DC0D
        cli
        lda     $DD00           ; VIC bank 0
        ora     #$03
        sta     $DD00
        lda     #$17            ; the text screen, the lowercase set
        sta     $D018
        jsr     _clrscr         ; and clear before the next loads
        ; Black while it starts; it sets its own colours over that, and
        ; turns the screen on only once its area is drawn.
        lda     #0
        sta     $D020
        sta     $D021
next:   lda     #0              ; (the name, written here: owtown's BSS
nexth:  ldx     #0              ; is full)
        jmp     _ow_run
