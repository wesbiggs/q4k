; GENERATED from assets/monsters.txt by tools/mkfields.py -- do not edit.

; The monsters that roam the overworld (src/ow/roam.s): a picture each, the
; first frame, two bytes for each of sixteen rows (the third byte of a
; sprite's row is 0, and so are its last five rows): roam.s unpacks one into
; a sprite block the overworld does not use when a monster turns up.

        .export roam_art
        .segment "ROAMHI"
roam_art:
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$10,$04,$A4,$29,$AA,$A9,$AE,$AD,$6A,$A9,$1A,$A4,$0A,$91,$2A,$A5,$19,$64,$04,$10   ; rat
        .byte $00,$00,$00,$00,$81,$42,$AA,$AA,$2A,$A8,$2E,$B8,$29,$68,$0A,$A0,$2A,$A4,$A6,$99,$8A,$A2,$8A,$93,$0A,$A0,$08,$20,$28,$24,$14,$14   ; goblin
        .byte $00,$00,$00,$00,$00,$00,$10,$04,$24,$28,$2A,$A8,$2E,$B8,$2A,$A8,$09,$60,$2A,$A8,$AA,$AA,$AA,$AA,$A6,$9A,$A2,$8A,$A2,$8A,$51,$45   ; wolf
        .byte $00,$00,$14,$14,$41,$41,$4A,$91,$2A,$A4,$2E,$B8,$2A,$A8,$05,$50,$2A,$A8,$2A,$A8,$05,$50,$0A,$A0,$02,$80,$01,$40,$01,$00,$00,$00   ; wasp
        .byte $01,$40,$0A,$90,$2A,$A4,$3F,$F4,$17,$5C,$0F,$F0,$2A,$A4,$AA,$A9,$AA,$A9,$E9,$69,$6A,$AB,$2A,$A4,$29,$64,$28,$24,$14,$14,$54,$15   ; bandit
        .byte $0A,$A0,$2A,$A8,$26,$98,$2A,$A8,$09,$60,$02,$80,$2A,$A8,$89,$62,$8A,$A2,$89,$62,$82,$82,$0A,$A0,$08,$20,$08,$20,$08,$20,$28,$28   ; skeleton
        .byte $06,$90,$2A,$A4,$2E,$B8,$2A,$A8,$29,$68,$AA,$A9,$AA,$AA,$AA,$AA,$A6,$9A,$AA,$AA,$DA,$A7,$2A,$A4,$29,$68,$28,$28,$28,$28,$54,$15   ; ogre
        .byte $02,$80,$0A,$A0,$2A,$A8,$25,$58,$2D,$78,$25,$58,$2A,$A8,$AA,$AA,$AA,$AA,$8A,$A2,$8A,$A2,$0A,$A0,$2A,$A8,$22,$88,$22,$08,$02,$00   ; wraith
        .byte $04,$10,$0A,$A0,$2E,$B8,$2A,$A8,$89,$62,$A2,$8A,$AA,$AA,$AA,$AA,$A2,$8A,$82,$82,$0A,$A0,$0A,$A0,$28,$24,$28,$28,$50,$05,$00,$00   ; drake
        .byte $40,$01,$91,$4A,$2A,$A8,$2A,$A4,$2E,$B8,$2A,$A8,$09,$60,$AA,$A9,$AA,$AA,$A6,$9A,$A6,$9A,$DA,$A7,$2A,$A4,$28,$28,$28,$28,$54,$15   ; keeper
        .byte $00,$00,$02,$A0,$09,$AC,$0A,$A0,$00,$A0,$00,$A0,$02,$80,$0A,$00,$0A,$00,$02,$80,$20,$A0,$A0,$28,$88,$28,$0A,$88,$00,$00,$00,$00   ; serpent
        .byte $00,$00,$80,$02,$A0,$0A,$A8,$2A,$2A,$A8,$0B,$E0,$09,$60,$02,$80,$0A,$A0,$0A,$A0,$02,$80,$08,$20,$04,$10,$00,$00,$00,$00,$00,$00   ; eagle
        .byte $00,$00,$00,$00,$10,$04,$20,$08,$A0,$0A,$88,$22,$0A,$A0,$2A,$A8,$AA,$AA,$9A,$A6,$2A,$A8,$88,$22,$80,$02,$00,$00,$00,$00,$00,$00   ; seacrab
        .byte $0A,$A0,$2A,$A8,$AA,$AA,$9A,$A6,$AA,$AA,$2A,$A8,$22,$88,$88,$22,$88,$22,$22,$88,$82,$82,$22,$22,$88,$08,$20,$02,$00,$00,$00,$00   ; kraken
