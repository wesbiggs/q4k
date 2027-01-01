; SPDX-License-Identifier: GPL-3.0-or-later
; q4k -- walking a talk's file (src/lib/talk.c's dialog_talk()).
;
; What a talk's menu is as the player goes down its branches: talk.c asks
; these for the greetings and topics that fit, and says what was chosen. In
; assembly because owtalk's MAIN has no room for cc65's of it (about a third
; the size). tools/mktalk.py has the file's layout; in short, an entry is
;
;     flags, stages (lo << 4 | hi), [parent, condition, label NUL,] text NUL
;
; with the bracketed part a topic's (flags bit 0), and $FF ends the file.
;
; The menu is the topics under path[deep] ($FF: the top) that fit the quest
; stage and whose condition is met: $FF none; a topic's number (0-63) is
; shown once that topic has been asked in this talk, and with $80 too,
; until then. asked[] is a bit a topic, for this talk only.
;
; A gossip topic's answer is one of the topics under it (its rumours, never
; a menu) that fit the stage: tk_rumour() picks it by the seed it is given,
; modulo how many fit (tools/mktalk.py makes sure one does).

        .export _tk_greet, _tk_topic, _tk_reset, _tk_mark, _tk_into
        .export _tk_rumour
        .export _tk_found, _tk_num, _tk_deep, _tk_path
        .import _talk, _quest_stage
        .importzp ptr1, tmp1, tmp2, tmp3, tmp4

T_END    = $FF
NONE     = $FF
MAX_DEEP = 4                    ; mktalk.py's MAX_DEPTH

        .segment "TALKCODE"

; unsigned char *__fastcall__ tk_greet(unsigned char n);
; unsigned char *__fastcall__ tk_topic(unsigned char n);
; The nth greeting (or rumour), or topic in the menu, that fits, counting
; from 0, or 0 if there are not that many; either way tk_found is how many
; it passed, and tk_num the topic's number (its place among the file's).
_tk_greet:
        ldx     #0
        beq     find
_tk_topic:
        ldx     #1
find:   stx     tmp3            ; the kind: 0 a greeting, 1 a topic
        sta     tmp4            ; n
        lda     #<_talk
        sta     ptr1
        lda     #>_talk
        sta     ptr1+1
        lda     #0
        sta     _tk_found
        sta     count
@entry: ldy     #0
        lda     (ptr1),y
        cmp     #T_END
        bne     @kind
        lda     #0              ; none
        tax
        rts
@kind:  and     #1
        cmp     tmp3
        bne     @skip
        iny                     ; the stages: lo <= quest_stage <= hi
        lda     (ptr1),y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     tmp1
        lda     _quest_stage
        cmp     tmp1
        bcc     @skip           ; lo > quest_stage
        lda     (ptr1),y
        and     #$0F
        cmp     _quest_stage
        bcc     @skip           ; hi < quest_stage
        lda     tmp3
        beq     @fits           ; a greeting: no more to it
        iny                     ; under the menu's topic?
        lda     (ptr1),y
        ldx     _tk_deep
        cmp     _tk_path,x
        bne     @skip
        iny                     ; and its condition met?
        lda     (ptr1),y
        cmp     #NONE
        beq     @fits
        sta     tmp1
        and     #$38
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     asked,x
        sta     tmp2
        lda     tmp1
        and     #7
        tax
        lda     bits,x
        and     tmp2
        beq     @no
        lda     #$80            ; asked: $80, against the condition's $80
@no:    eor     tmp1            ; (shown until asked): bit 7 set, shown
        bpl     @skip
@fits:  lda     _tk_found
        cmp     tmp4
        beq     @hit
        inc     _tk_found
@skip:  ldy     #0              ; on to the next entry
        lda     (ptr1),y
        ldy     #2
        lsr     a
        bcc     @text
        inc     count           ; a topic: its number, and its label
        ldy     #4
        jsr     skip
@text:  jsr     skip
        tya
        clc
        adc     ptr1
        sta     ptr1
        bcc     @next
        inc     ptr1+1
@next:  jmp     @entry
@hit:   lda     count
        sta     _tk_num
        lda     ptr1
        ldx     ptr1+1
        rts

; Past the string at (ptr1),y.
skip:   lda     (ptr1),y
        iny
        tax
        bne     skip
        rts

; void tk_reset(void): a talk starts, at the top, nothing asked.
_tk_reset:
        lda     #0
        sta     _tk_deep
        ldx     #7
@clear: sta     asked,x
        dex
        bpl     @clear
        lda     #NONE
        sta     _tk_path
        rts

; void tk_mark(void): tk_num, the topic last found, is asked.
_tk_mark:
        lda     _tk_num
        and     #7
        tax
        lda     bits,x
        sta     tmp1
        lda     _tk_num
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     tmp1
        ora     asked,x
        sta     asked,x
        rts

; void tk_into(void): the menu is now the topics under tk_num.
_tk_into:
        inc     _tk_deep
        ldx     _tk_deep
        lda     _tk_num
        sta     _tk_path,x
        rts

; unsigned char *__fastcall__ tk_rumour(unsigned char seed): the rumour
; under tk_num, the gossip topic last found, that seed picks from those that
; fit the stage.
_tk_rumour:
        pha
        jsr     _tk_into        ; the topics under it, for a moment
        lda     #NONE
        jsr     _tk_topic       ; (none is the $FFth: how many fit)
        pla
@mod:   cmp     _tk_found       ; modulo how many
        bcc     @pick
        sbc     _tk_found       ; (C set: no borrow)
        bcs     @mod
@pick:  jsr     _tk_topic
        dec     _tk_deep        ; back up, with A/X the rumour
        rts

        .segment "CHDATA2"
bits:   .byte   1, 2, 4, 8, 16, 32, 64, 128

        .segment "BSS"
_tk_found:  .res 1
_tk_num:    .res 1
_tk_deep:   .res 1
_tk_path:   .res MAX_DEEP + 1
asked:      .res 8
count:      .res 1
