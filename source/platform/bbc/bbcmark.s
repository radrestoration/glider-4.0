; ===================================================================== vent markers (BBC)
; Core marks.s with this: bank 5 (FARCODE), called by DRAWALL (render.s) before the objects, the shadow and the
; glider are drawn, so those cover a marker.  Each run of marker cells is one erase list entry, an image
; $F0 + width (render.s RESTORE: width byte columns of 6 lines, from SY0), so the next update puts the clean room
; back first - the screen is a ring that scrolls, a marker drawn at one view is in the middle of the next.
; (The erase list full - rooms with 14 hazards and several vents in view: the marker is left out.)

MARKENTRY:
        lda CAMX
        sta MK_VX
        lda CAMY
        sta MK_VY
        jmp MARKS

; X = room row, MK_C .. MK_LAST = room cell columns, MK_K: one run of cells
HAL_MARKSPAN:
        ldy BACK
        lda EL_N,y
        cmp #EL_MAX
        bcs @rts
        sec                     ; at most 8 columns (an image $F1 - $F8)
        lda MK_LAST
        sbc MK_C
        cmp #8
        bcc :+
        lda #7
        sta T0
        lda MK_C
        adc #6                  ; (C = 1: + 7)
        sta MK_LAST
        lda T0
:       clc
        adc #$F1
        sta SIDX
        lda MK_C
        sta SBX
        stx SY0                 ; SY0 = row * 8 + the lines the arrow starts at
        lda #0
        asl SY0
        rol
        asl SY0
        rol
        asl SY0
        rol
        sta SY0+1
        ldx MK_K
        lda MKLINE,x
        clc
        adc SY0
        sta SY0
        bcc :+
        inc SY0+1
:       jsr ADDERASE
@c:     ldx MK_ROW
        ldy MK_C
        jsr CELLADDR            ; main RAM, pages nothing
        ldx MK_K
        lda MKLINE,x
        tay
        lda MKOFF,x
        tax
        lda #6
        sta T0
:       lda MKPAT,x
        sta (SCR),y
        inx
        iny
        dec T0
        bne :-
        inc MK_C
        lda MK_LAST
        cmp MK_C
        bcs @c
@rts:   rts

; (the room change fade: far7.s, bank 7)
