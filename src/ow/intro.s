; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the intro: the story, scrolling up the screen.
;
; Made from vic2orious's scroll demo (asm/scroll.s in wesbiggs/vic2orious,
; Apache-2.0, by the same author), which this keeps the workings of: a page
; of text taller than the screen, scrolled smoothly a pixel at a time, drawn
; with vic2orious's v2t.inc (assets/vic2/lib) in the GEOS font Puyallup,
; 12 point (assets/fonts/puyallup.cvt, as build/v2t/font.inc, which
; tools/mkgeosfont.py makes). The page is tools/mkintro.py's (build/intro/
; intro.inc, from assets/intro.txt): a column (27 cells, its --cols) in the
; middle of the screen, each line centred in it.
;
; Two bitmaps, A ($6000, colours $4000, VIC bank 1) and B ($A000, colours
; $8000, bank 2): one is shown (front), the other is prepared (back). The
; VIC's fine scroll ($D011 bits 0-2, s) moves the front 0-7 pixels; past
; that the interrupt shows the back instead, if it holds the page one char
; row further on (base + 8). The main loop prepares it: the colours of the
; rows whose colour changes, 24 char rows of bitmap copied from the front,
; one row up, and the new row drawn with v2t (every line that touches it,
; clipped to that row and ORed in). Until it is ready the scroll waits.
; 24-row mode: the screen shows page lines v..v+191, v = base + 7 - s.
;
; Pictures (mkintro.py's "@ FILE"): hires, on whole character rows of the
; page that hold no text, so a row of one is copied in where a row of text
; would be drawn (render), and its colours, a cell each, are set with the
; rows' (colours, which rewrites every row that holds a picture or held
; one). That is at most about a frame's work more a row, of the 32 (PAL)
; or 40 (NTSC) frames a row has; the room they take is the program's,
; below $4000, and the $4400-$5FFF between A's colours and A (9 bytes a
; cell; tools/mkintro.py says which goes where).
;
; It scrolls up by itself, a pixel every intro_scroll's A frames, until
; the page's line SCR_VMAX is at the top, and then stays. Any key (the
; KERNAL's buffer: the interrupt chains to the KERNAL's, which reads the
; keyboard) or the fire button in port 2 ends it at once, whenever; the key
; is left in the buffer for the caller (src/owintro.c) to take. Everything
; it uses is below $C000 and above the program, which ends below $4000 but
; for those pictures (cfg/c64-owintro.cfg): nothing the game keeps between programs.

        .export _intro_scroll

        .include "intro.inc"            ; generated: the page

BMP_A   = $6000
SCR_A   = $4000
BMP_B   = $A000
SCR_B   = $8000
VOFF    = 4                             ; v2t draws 4 rows lower, at a bitmap 4 rows early,
                                        ; so lines may start up to 32 pixels above row 0
IRQ_LN  = 250                           ; below the last visible line in both systems

p       = $FB                           ; 2 bytes each: pointers
q       = $FD
z       = $57                           ; (BASIC's float scratch, $57-$5E)
pz      = $59                           ; a picture's bytes
pp      = $5B                           ; scr_pr for the rows prepared (colours)
qq      = $5D                           ; scr_pr for the rows shown before

        .code

; void __fastcall__ intro_scroll(unsigned char frames) -- the intro, until
; a key or the fire button: a pixel every `frames` frames.
_intro_scroll:
        sta     speed
        sta     acnt
        sei
        lda     #$36                    ; BASIC off: bitmap B is under it
        sta     $01
        lda     #1                      ; lines are ORed into a cleared row
        sta     v2t_over
        sta     $CC                     ; the KERNAL's cursor: off
        lda     #0
        sta     $C6                     ; nothing typed before it counts
        sta     quit
        sta     front
        sta     base
        sta     base+1
        sta     rr
        sta     pb
        sta     pb+1
        lda     #7
        sta     fs
        lda     #$FF
        sta     btag
        sta     btag+1
        sta     cblo
        sta     cbhi
        sta     cblo+1
        sta     cbhi+1
        ldx     #0                      ; the first page into A, rows 0-24
        jsr     colours
@first: ldx     #0
        lda     rr
        jsr     render
        inc     rr
        lda     rr
        cmp     #25
        bne     @first

        lda     #$7F                    ; the interrupt: raster line IRQ_LN only
        sta     $DC0D
        lda     $DC0D
        lda     #<irq
        sta     $0314
        lda     #>irq
        sta     $0315
        lda     #IRQ_LN
        sta     $D012
        lda     #0
        sta     $D020
        sta     $D021
        sta     $D015                   ; (no sprite)
        lda     #$37                    ; bitmap, 24 rows, s = 7 (raster bit 8 = 0)
        sta     $D011
        lda     #$08                    ; screen at +$0000, bitmap at +$2000
        sta     $D018
        lda     $DD02
        ora     #$03
        sta     $DD02
        ldx     #0
        jsr     bank
        lda     #1
        sta     $D01A
        asl     $D019
        cli

; prepare the back for base + 8, until it is what the interrupt needs
main:   lda     quit
        bne     done
        lda     $C6                     ; a key
        bne     done
        sei
        clc                             ; base + 8, if the scroll can get there
        lda     base
        adc     #8
        sta     pb
        lda     base+1
        adc     #0
        sta     pb+1
        lda     #<SCR_VMAX
        cmp     pb
        lda     #>SCR_VMAX
        sbc     pb+1
        bcc     @idle                   ; vmax < base + 8
        lda     pb
        cmp     btag
        bne     :+
        lda     pb+1
        cmp     btag+1
        beq     @idle                   ; the back holds it
:       lda     #$FF                    ; the back is being changed: no swap until done
        sta     btag
        sta     btag+1
        lda     front
        sta     pfront
        cli
        jsr     prepare
        sei
        lda     pb
        sta     btag
        lda     pb+1
        sta     btag+1
@idle:  cli
        jmp     main

; back to the KERNAL's text screen, blank, in VIC bank 0
done:   sei
        lda     #0
        sta     $D01A
        asl     $D019
        lda     #<$EA31
        sta     $0314
        lda     #>$EA31
        sta     $0315
        lda     #$81
        sta     $DC0D
        lda     #$0B                    ; text, the screen off
        sta     $D011
        lda     #$17
        sta     $D018
        lda     $DD00
        ora     #$03
        sta     $DD00
        lda     #$37
        sta     $01
        cli
        rts

; the back (1 - pfront) for base pb: colours, the front copied one row up,
; the new row
prepare:
        lda     pfront
        eor     #1
        tax
        jsr     colours
        lda     pfront                  ; rows 1-24 to 0-23, draw row 24
        bne     :+
        jsr     copy_ab
        jmp     @d
:       jsr     copy_ba
@d:     lda     pfront
        eor     #1
        tax
        lda     #24
        jmp     render

; draw char row A of bitmap X (0: A, 1: B) for base pb: page row pb / 8 + A
render: sta     rr
        lsr                             ; clear it: p = bitmap + 320 * rr, q = p + 160
        lsr
        sta     p+1
        lda     rr
        asl
        asl
        asl
        asl
        asl
        asl
        clc
        adc     bmp0lo,x
        sta     p
        lda     p+1
        adc     bmp0hi,x
        clc
        adc     rr
        sta     p+1
        clc
        lda     p
        adc     #160
        sta     q
        lda     p+1
        adc     #0
        sta     q+1
        lda     p                       ; (where a picture's row goes)
        sta     rowp
        lda     p+1
        sta     rowp+1
        lda     #0
        ldy     #160
:       dey
        sta     (p),y
        sta     (q),y
        bne     :-
        lda     bmplo,x                 ; v2t draws VOFF rows lower into a bitmap VOFF
        sta     v2t_bitmap              ; rows early, clipped to row rr + VOFF
        lda     bmphi,x
        sta     v2t_bitmap+1
        lda     scrlo,x
        sta     v2t_screen
        lda     scrhi,x
        sta     v2t_screen+1
        lda     rr
        clc
        adc     #VOFF
        sta     v2t_rtop
        adc     #1
        sta     v2t_rbot
        jsr     prow                    ; j = pb / 8 + rr
        clc
        adc     rr
        sta     q
        bcc     :+
        inc     q+1
:       lda     q
        sta     jrow
        lda     q+1
        sta     jrow+1
        clc                             ; first line and count from the row tables
        lda     q
        adc     #<scr_first
        sta     p
        lda     q+1
        adc     #>scr_first
        sta     p+1
        ldy     #0
        lda     (p),y
        sta     li
        clc
        lda     q
        adc     #<scr_cnt
        sta     p
        lda     q+1
        adc     #>scr_cnt
        sta     p+1
        lda     (p),y
        beq     picrow
        sta     ln
@line:  ldx     li                      ; y = line's page y - pb + 8 * VOFF (0..255)
        sec
        lda     scr_ylo,x
        sbc     pb
        clc
        adc     #8 * VOFF
        sta     v2t_y
        lda     scr_clr,x
        sta     v2t_color
        lda     scr_xlo,x               ; centred: its own x, and the cells from
        sta     v2t_x                   ; there to the right edge
        lsr
        lsr
        lsr
        eor     #$FF
        sec
        adc     #40
        sta     v2t_cols
        lda     scr_xhi,x
        sta     v2t_x+1
        lda     scr_tlo,x
        ldy     scr_thi,x
        jsr     v2t_line
        inc     li
        dec     ln
        bne     @line
        ; then the row's picture, if it has one (a row of text has none)

; copy page row jrow's picture row, if it has one, to the row cleared (rowp)
picrow: clc
        lda     jrow
        adc     #<scr_pr
        sta     p
        lda     jrow+1
        adc     #>scr_pr
        sta     p+1
        ldy     #0
        lda     (p),y
        beq     @done
        tay                             ; picture row Y: from pr_bl/bh, 8 * pr_w bytes
        lda     pr_bl,y
        sta     pz
        lda     pr_bh,y
        sta     pz+1
        lda     pr_nlo,y
        sta     nlo
        lda     pr_nhi,y
        sta     nhi
        lda     #0                      ; to rowp + 8 * pr_c0
        sta     p+1
        lda     pr_c0,y
        asl
        rol     p+1
        asl
        rol     p+1
        asl
        rol     p+1
        clc
        adc     rowp
        sta     p
        lda     p+1
        adc     rowp+1
        sta     p+1
        ldy     #0
        lda     nhi                     ; a whole page first (a picture over 32 cells)
        beq     @part
:       lda     (pz),y
        sta     (p),y
        iny
        bne     :-
        inc     pz+1
        inc     p+1
@part:  ldx     nlo
        beq     @done
:       lda     (pz),y
        sta     (p),y
        iny
        dex
        bne     :-
@done:  rts

; colour bitmap X's rows for base pb: those whose colour (scr_rc) differs from what they
; show now (for base cb, all if that is unknown), and those that hold a picture's row
; now or held one (scr_pr), whose cells take the picture's colours
colours:
        stx     cx
        jsr     prow                    ; p = scr_rc + pb / 8, pp = scr_pr + pb / 8
        clc
        adc     #<scr_rc
        sta     p
        lda     q+1
        adc     #>scr_rc
        sta     p+1
        clc
        lda     q
        adc     #<scr_pr
        sta     pp
        lda     q+1
        adc     #>scr_pr
        sta     pp+1
        lda     #0
        sta     call
        lda     cbhi,x                  ; q = scr_rc + cb
        sta     q+1
        lda     cblo,x
        sta     q
        and     q+1
        cmp     #$FF
        bne     :+
        dec     call                    ; unknown: all of them
:       clc                             ; qq = scr_pr + cb
        lda     q
        adc     #<scr_pr
        sta     qq
        lda     q+1
        adc     #>scr_pr
        sta     qq+1
        clc
        lda     q
        adc     #<scr_rc
        sta     q
        lda     q+1
        adc     #>scr_rc
        sta     q+1
        lda     scr0lo,x
        sta     z
        lda     scr0hi,x
        sta     z+1
        ldx     #0
@row:   txa
        tay
        lda     (p),y
        bit     call
        bmi     @set
        cmp     (q),y
        bne     @set
        lda     (pp),y                  ; a picture's row, now or before
        ora     (qq),y
        beq     @next
        lda     (p),y
@set:   ldy     #39
:       sta     (z),y
        dey
        bpl     :-
        txa
        tay
        lda     (pp),y
        beq     @next
        tay                             ; picture row Y: its cells' colours
        lda     pr_cl,y                 ; (pr_cl/ch less pr_c0: by screen column)
        sta     pz
        lda     pr_ch,y
        sta     pz+1
        lda     pr_c0,y
        clc
        adc     pr_w,y
        sta     cend
        lda     pr_c0,y
        tay
:       lda     (pz),y
        sta     (z),y
        iny
        cpy     cend
        bne     :-
@next:  clc
        lda     z
        adc     #40
        sta     z
        bcc     :+
        inc     z+1
:       inx
        cpx     #25
        bne     @row
        ldx     cx                      ; cb = pb / 8
        jsr     prow
        sta     cblo,x
        lda     q+1
        sta     cbhi,x
        rts

prow:   lda     pb+1                    ; A = q = pb / 8 (q+1 high)
        sta     q+1
        lda     pb
        lsr     q+1
        ror
        lsr     q+1
        ror
        lsr     q+1
        ror
        sta     q
        rts

; raster interrupt (through the KERNAL's $0314): a pixel every `speed`
; frames, the bitmaps swapped at the row boundary; then the KERNAL's own
; interrupt, which reads the keyboard
irq:    asl     $D019
        jsr     fire
        lda     quit
        bne     @set
        dec     acnt
        bne     @set
        lda     speed
        sta     acnt
        jsr     vpos                    ; up the screen: if v < vmax
        lda     iv
        cmp     #<SCR_VMAX
        lda     iv+1
        sbc     #>SCR_VMAX
        bcs     @set
        lda     fs
        beq     :+
        dec     fs
        jmp     @set
:       clc                             ; s = 0: the back must hold base + 8
        lda     base
        adc     #8
        sta     it
        lda     base+1
        adc     #0
        sta     it+1
        jsr     swap
        bne     @set
        lda     #7
        sta     fs
@set:   lda     fs
        ora     #$30
        sta     $D011
        ldx     front
        jsr     bank
        jmp     $EA31                   ; the KERNAL's: keys, clock, RTI

; the fire button in port 2, pressed after it was seen up: quit
fire:   lda     #$FF
        sta     $DC00
        lda     $DC00
        and     #$10
        beq     :+
        sta     fup                     ; up
        rts
:       lda     fup
        beq     :+
        inc     quit
:       rts

; if btag = it: show the back, base = it, btag = old base, Z=1; else Z=0
swap:   lda     it
        cmp     btag
        bne     @no
        lda     it+1
        cmp     btag+1
        bne     @no
        lda     base
        sta     btag
        lda     base+1
        sta     btag+1
        lda     it
        sta     base
        lda     it+1
        sta     base+1
        lda     front
        eor     #1
        sta     front
        lda     #0
@no:    rts

vpos:   sec                             ; iv = base + 7 - s
        lda     #7
        sbc     fs
        clc
        adc     base
        sta     iv
        lda     base+1
        adc     #0
        sta     iv+1
        rts

bank:   lda     $DD00                   ; VIC bank of bitmap X
        and     #$FC
        ora     banks,x
        sta     $DD00
        rts

; copy 24 char rows of bitmap (7680 bytes) one row up
.macro rows src, dst
        ldx     #0                      ; 30 pages, in two loops (branch range)
:       .repeat 15, I
        lda     src + I * 256,x
        sta     dst + I * 256,x
        .endrep
        inx
        bne     :-
:       .repeat 15, I
        lda     src + (I + 15) * 256,x
        sta     dst + (I + 15) * 256,x
        .endrep
        inx
        bne     :-
        rts
.endmacro
copy_ab:  rows BMP_A + 320, BMP_B
copy_ba:  rows BMP_B + 320, BMP_A

        .rodata
bmplo:  .byte <(BMP_A - VOFF * 320), <(BMP_B - VOFF * 320)
bmphi:  .byte >(BMP_A - VOFF * 320), >(BMP_B - VOFF * 320)
scrlo:  .byte <(SCR_A - VOFF * 40), <(SCR_B - VOFF * 40)
scrhi:  .byte >(SCR_A - VOFF * 40), >(SCR_B - VOFF * 40)
bmp0lo: .byte <BMP_A, <BMP_B
bmp0hi: .byte >BMP_A, >BMP_B
scr0lo: .byte <SCR_A, <SCR_B
scr0hi: .byte >SCR_A, >SCR_B
banks:  .byte $02, $01                  ; $DD00 bits: bank 1 ($4000), bank 2 ($8000)

        .bss
cblo:   .res 2                          ; page row whose colours each bitmap's row 0 has
cbhi:   .res 2
cx:     .res 1
call:   .res 1
front:  .res 1                          ; bitmap shown (0: A, 1: B)
base:   .res 2                          ; page line in its row 0
fs:     .res 1                          ; fine scroll s
btag:   .res 2                          ; base the back holds ($FFFF: none yet, or changing)
quit:   .res 1
fup:    .res 1                          ; the fire button has been seen up
speed:  .res 1                          ; frames a pixel
acnt:   .res 1                          ; frames left to the next pixel
iv:     .res 2                          ; interrupt: v
it:     .res 2                          ; interrupt: base wanted
pb:     .res 2                          ; main: base being prepared
pfront: .res 1
rr:     .res 1                          ; render: row
rowp:   .res 2                          ; render: the row's first byte
jrow:   .res 2                          ; render: its page row
nlo:    .res 1                          ; picrow: bytes to copy
nhi:    .res 1
cend:   .res 1                          ; colours: past a picture's last column
li:     .res 1                          ; render: line
ln:     .res 1                          ; render: lines left

        .code
        .include "v2t.inc"
