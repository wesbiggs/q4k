; SPDX-License-Identifier: GPL-3.0-or-later
; q4k -- the open world: the party's lines under the map, and the few
; things the engine says or asks that came after its memory was full.
;
; All of it is in OWLO, the engine's file below $0801 (cfg/c64-openworld.cfg:
; the KERNAL's text screen, which the engine never shows), with its few
; variables beside the code (it is RAM, loaded with the engine), since the
; engine's BSS is full. In assembly, for room. The game block's offsets
; here are checked in engine.c.
;
;  - The text window shows the party as a fight's panel does (fight.c's
;    show_party(): each member's health and a wizard's magic, the health
;    green over half, yellow down to a quarter and red under it), on row
;    22, and under them each name in Puyallup, twelve lines high (stname.s
;    draws them); and in the last column, if there is room, the draughts
;    and arrows (by their pictures, mkowfont.py's) and the food and the
;    gold, on rows 22 and 23 in the talk font, with the four lines of row
;    24 under them blank (the food's number is drawn again as it is
;    eaten: st_food()). Anything said takes the window over (sm_say(),
;    which puts the font's letters back where the names were), and the
;    lines come back with the next step (st_step()).
;  - SPACE hides the window: no split, and the map on all 25 rows
;    (smooth.s's _sm_rows), redrawn there and then; SPACE again brings it
;    back. OWG_HIDE in the game block keeps it hidden across programs.
;    Anything said while it is hidden brings it back, to stay.
;  - A new game opens with a greeting (nothing has happened in it yet).
;  - F1 and F3 ask first, Y or N, as the game does.

        .export _st_show, _st_start, _st_step, _st_toggle, _st_save, _st_load
        .export _sm_say
        .import _party, _sm_frame, _sm_text_clear, _sm_npcs, _sm_commit
        .import _next_frame, _sm_say_raw, _sm_draw_all, _sm_ink
        .import _sm_rows, _sm_npclim, _sm_scdir, _yes, _save_game, _rebuild
        .import _pre_dir, _frame
        .import st_names_put, st_names_cells, names_in, ow_font
        .export _st_food
        .importzp ptr1, ptr2

G_COUNT   = $CE35 + 86          ; the game block's party_count (engine.c
G_GOLD    = $CE35 + 90
G_TURN    = $CE35 + 92          ; checks these)
G_POTIONS = $CE35 + 94
G_ARROWS  = $CE35 + 95
G_QUIET   = $CE35 + 138
G_FOOD    = $CE35 + 201
OWG_HIDE  = 8
OWB_LOAD  = 8
MAPROWS   = 22                  ; smooth.s's: the map with the window ...
ALLROWS   = 25                  ; ... and without
NPC_LIM   = $DC - 15 + 1        ; smooth.s's NPC_YMAX + 1
ACTOR     = 21                  ; an Actor: hp at 2, hp_max 3, the name 4-12,
A_HP      = 2                   ; mp 17, mp_max 18
A_HPMAX   = 3
A_NAME    = 4
A_MP      = 17
A_MPMAX   = 18
MAX_PARTY = 4

TEXT      = $4000 + 22 * 40     ; the window's first row, in screen A ...
TEXTB     = TEXT + $0400        ; ... and B
TEXTC     = $D800 + 22 * 40     ; and its colour
FONT      = $A0                 ; the text's characters (smooth.s)
CHARS     = $4800

        .segment "OWLO"

st_up:  .byte 0                 ; the status is in the window
msg_up: .byte 0                 ; something was said over it
pos:    .byte 0                 ; where out() writes: 0-39 the first row,
ink:    .byte 0                 ; 40-79 the second; and in what colour
mem:    .byte 0
col:    .byte 0
nval:   .word 0
rj:     .byte 0                 ; num's: right-justified, the digit, and
dig:    .byte 0                 ; the digits
dbuf:   .res  5
nlead:  .byte 0
sx:     .byte 0
q:      .byte 0

; --- The status --------------------------------------------------------------

        .segment "HICODE"       ; (the helpers: OWLO is full)

; A as a letter (PETSCII, as smooth.s's font_of has it) at pos, in both
; screens, in ink. Keeps X and Y.
out:    cmp     #$C0
        bcc     :+
        and     #$7F            ; A-Z
        bne     @put            ; (always)
:       cmp     #$40
        bcc     @put
        and     #$1F            ; a-z
@put:   clc
        adc     #FONT
        stx     sx
        ldx     pos
        sta     TEXT,x
        sta     TEXTB,x
        lda     ink
        sta     TEXTC,x
        inc     pos
        ldx     sx
        rts

        .segment "CODE"         ; (OWLO and HICODE are full)

; A in decimal (num16: X the high byte), no leading zeros, from pos; numr
; (numr16) ends it just before pos instead, right-justified. Keeps Y.
num:    ldx     #0
num16:  sta     nval
        stx     nval+1
        lda     #0
        beq     numgo           ; (always)
numr:   ldx     #0
numr16: sta     nval
        stx     nval+1
        lda     #1
numgo:  sta     rj
        tya
        pha
        ldy     #0              ; the digits so far, into dbuf
        ldx     #4
@digit: lda     #$30
        sta     dig
@sub:   lda     nval
        sec
        sbc     tenl,x
        sta     nlead
        lda     nval+1
        sbc     tenh,x
        bcc     @got
        sta     nval+1
        lda     nlead
        sta     nval
        inc     dig
        bne     @sub            ; (always)
@got:   lda     dig
        cpy     #0              ; after the first digit, every one shows
        bne     @keep
        cpx     #0              ; and the units always
        beq     @keep
        cmp     #$30
        beq     @skip
@keep:  sta     dbuf,y
        iny
@skip:  dex
        bpl     @digit
        lda     rj
        beq     @out
        sty     nlead
        lda     pos
        sec
        sbc     nlead
        sta     pos
@out:   ldx     #0
:       lda     dbuf,x
        jsr     out
        inx
        dey
        bne     :-
        pla
        tay
        rts

        .segment "RODATA"       ; (COMMON: OW-DATA's)
tenl:   .byte   <1, <10, <100, <1000, <10000
tenh:   .byte   >1, >10, >100, >1000, >10000

        .segment "HICODE"

; Set pos to A and ink to X.
at:     sta     pos
        stx     ink
        rts

; void st_food(void): the food has changed (engine.c's hunger()): its
; number drawn again where the status shows it, if it does.
_st_food:
        lda     st_up
        beq     fdone
        lda     G_COUNT
        cmp     #MAX_PARTY
        bcs     fdone
; The food on row 23: an apple in green, and the rations (two columns,
; right-justified, the first cleared); then a coin, in yellow, for the
; gold after it: "F20 C5678", the gap before the coin given up only to
; gold of five figures.
food:   lda     #70
        ldx     #5
        jsr     at
        lda     #$DC            ; an apple (mkowfont.py)
        jsr     out
        lda     #$20
        jsr     out
        lda     #73
        ldx     #1
        jsr     at
        lda     G_FOOD
        jsr     numr
        lda     #73
        ldx     #7
        jsr     at
        lda     G_GOLD+1
        cmp     #>10000
        bcc     @gap
        bne     @coin
        lda     G_GOLD
        cmp     #<10000
        bcs     @coin
@gap:   lda     #$20
        jsr     out
@coin:  lda     #$DD
        jmp     out
fdone:  rts

s_hail:    .asciiz "Hail, adventurers! Press ? for help."

        .segment "OWLO"

; --- The window --------------------------------------------------------------

; void sm_say(const char *s): everything said goes through here (A low, X
; high): the window back if it was hidden, the party's lines off it, and
; then smooth.s's sm_say_raw(). The lines come back at the next step.
_sm_say:
        pha
        txa
        pha
        lda     G_QUIET
        and     #OWG_HIDE
        beq     :+
        jsr     window_on
        jmp     @said
:       lda     st_up
        beq     @said
        jsr     _sm_text_clear
@said:  lsr     names_in        ; the font's letters back over the party's
        bcc     :++             ; names (stname.s), the window clear first
        ldx     #0
:       lda     ow_font,x
        sta     CHARS + FONT*8,x
        lda     ow_font + $100,x
        sta     CHARS + FONT*8 + $100,x
        lda     ow_font + $200,x
        sta     CHARS + FONT*8 + $200,x
        inx
        bne     :-
:       lda     #0
        sta     st_up
        lda     #1
        sta     msg_up
        pla
        tax
        pla
        jmp     _sm_say_raw

; The window back: the split, the map on its 22 rows (the shift copy made
; again for them), and the text rows cleared of it.
window_on:
        lda     G_QUIET
        and     #<~OWG_HIDE
        sta     G_QUIET
        lda     #MAPROWS
        ldx     #NPC_LIM
        jsr     rows
        jmp     _sm_text_clear

; The window hidden: no split, and the map on all 25 rows, drawn now. The
; text goes first, while the split still shows it: otherwise the rows lose
; the split at the next frame with the letters still on them, which shows
; them as multicolour rubbish until the draw reaches the bottom.
window_off:
        jsr     _sm_text_clear
        lda     G_QUIET
        ora     #OWG_HIDE
        sta     G_QUIET
        lda     #0
        sta     st_up
        sta     msg_up
        lda     #ALLROWS
        ldx     #$FF
        jsr     rows
        sta     _pre_dir        ; (any shift made for the next step: $FF)
        jsr     _sm_draw_all
        jsr     _sm_npcs
        lda     _sm_frame       ; (the frames that took were not missed)
        sta     _frame
        rts

; The map's rows A, and the lowest a sprite may stand X; the CPU's shift
; copy patched again. Returns $FF in A.
rows:   sta     _sm_rows
        stx     _sm_npclim
        lda     #$FF
        sta     _sm_scdir
        rts

; void st_show(void): the party under the map, unless it is hidden.
_st_show:
        lda     G_QUIET
        and     #OWG_HIDE
        bne     :+
        jmp     _st_draw
:       rts

; void st_step(void): a step begins: the party's lines over what was said.
_st_step:
        lda     msg_up
        beq     :+
        lda     #0
        sta     msg_up
        jmp     _st_draw
:       rts

; void st_toggle(void): SPACE.
_st_toggle:
        lda     #0
        sta     msg_up
        lda     G_QUIET
        and     #OWG_HIDE
        beq     window_off
        jsr     window_on
        jmp     _st_draw

; void st_start(void): the engine has the screen: a new game's greeting, or
; the party (or the full screen, if it was hidden when the engine was left).
_st_start:
        lda     G_TURN
        ora     G_TURN+1
        bne     :+
        lda     #7              ; yellow
        sta     _sm_ink
        lda     #<s_hail
        ldx     #>s_hail
        jmp     _sm_say
:       lda     G_QUIET
        and     #OWG_HIDE
        bne     window_off
        jmp     _st_draw

; void st_save(void), st_load(void): F1 and F3, asked first.
_st_save:
        lda     #<s_save_q
        ldx     #>s_save_q
        jsr     _yes
        tax
        beq     _st_show
        jmp     _save_game

_st_load:
        lda     #<s_load_q
        ldx     #>s_load_q
        jsr     _yes
        tax
        beq     _st_show
        lda     #OWB_LOAD
        jmp     _rebuild

s_save_q:  .asciiz "Overwrite save? (Y/N)"     ; (the game's words)
        .segment "RODATA"       ; (COMMON: OWLO is full)
s_load_q:  .asciiz "Load game? (Y/N)"
        .segment "OWLO"

; st_draw: the window cleared, and the party as a fight's panel has them
; (src/fight/fight.c's show_party()).
_st_draw:
        jsr     _sm_text_clear
        jsr     st_names_put    ; (stname.s: the names, under the numbers)
        jsr     st_names_cells
        lda     #0
        sta     mem
        sta     col
@member:
        lda     mem
        cmp     G_COUNT
        bcc     :+
        jmp     @rest
:       tax
        lda     member,x
        clc
        adc     #<_party
        sta     ptr1
        lda     #>_party
        adc     #0
        sta     ptr1+1
        ldy     #A_HPMAX        ; health: green over half, yellow down
        lda     (ptr1),y        ; to a quarter, red under it
        lsr     a
        sta     q               ; (half, rounded down)
        ldx     #5
        ldy     #A_HP
        lda     (ptr1),y
        cmp     q
        beq     :+
        bcs     @ink            ; more than half
:       ldx     #7
        ldy     #A_HPMAX
        lda     (ptr1),y
        clc
        adc     #3
        ror     a
        lsr     a
        sta     q               ; (a quarter, rounded up)
        ldy     #A_HP
        lda     (ptr1),y
        cmp     q
        bcs     @ink            ; at least a quarter
        ldx     #2
@ink:   lda     col
        clc
        adc     #1
        jsr     at
        lda     (ptr1),y
        jsr     num
        lda     #$2F            ; /
        jsr     out
        ldy     #A_HPMAX
        lda     (ptr1),y
        jsr     num
        ldy     #A_MPMAX        ; a wizard's magic, in cyan
        lda     (ptr1),y
        beq     @next
        lda     col
        clc
        adc     #7
        ldx     #3
        jsr     at
        ldy     #A_MP
        lda     (ptr1),y
        jsr     num
@next:  lda     col             ; nine across: eight for a name, and two
        clc                     ; for a third member's magic before the
        adc     #9              ; arrows at 29 ("26/26 12  Arrows")
        sta     col
        inc     mem
        jmp     @member

@rest:  cmp     #MAX_PARTY      ; the draughts, arrows, food and gold, if
        bcs     @done           ; there is room, by their pictures: "D 12 A
        lda     #30             ; 34" over "F20 C5678", right-justified
        ldx     #4              ; (column 39 is under the border)
        jsr     at
        lda     #$DE            ; a draught, in purple (mkowfont.py)
        jsr     out
        lda     #34
        ldx     #1
        jsr     at
        lda     G_POTIONS
        jsr     numr
        lda     #35
        ldx     #2              ; (brown would be 9: a multicolour
        jsr     at              ; character here, so red)
        lda     #$DF            ; an arrow
        jsr     out
        lda     #39
        ldx     #1
        jsr     at
        lda     G_ARROWS
        jsr     numr
        jsr     food            ; the food, by an apple, and a coin;
        lda     #79
        ldx     #1
        jsr     at
        lda     G_GOLD
        ldx     G_GOLD+1
        jsr     numr16
@done:  lda     #1
        sta     st_up
        rts

member: .byte   0, ACTOR, 2 * ACTOR, 3 * ACTOR

; Sprite 0's pointer on the KERNAL's screen, which this file loads over
; while the disk icon is showing: the icon's block (ow_disk.s's DISK_BLOCK).
        .segment "OWSPTR"
        .byte   $0E, 0, 0, 0, 0, 0, 0, 0

