; (shared: title program / C64 overlay; ROWLO / ROWHI = the screen's cell rows)
; A = item: invert its highlight bar (MENU_BX0..MENU_BX1 byte columns, MENU_H lines)
INVBAR: tax
        lda MENU_TOPS,x
        sta T0
        lda #MENU_H
        sta T1
@line:  lda T0
        lsr
        lsr
        lsr
        tax
        clc
        lda ROWLO,x
        adc #<(MENU_BX0*8)
        sta SCR
        lda ROWHI,x
        adc #>(MENU_BX0*8)
        sta SCR+1
        lda T0
        and #7
        tay
        ldx #MENU_BX1-MENU_BX0+1
:       lda (SCR),y
        eor #$FF
        sta (SCR),y
        tya
        clc
        adc #8
        tay
        dex
        bne :-
        inc T0
        dec T1
        bne @line
        rts

