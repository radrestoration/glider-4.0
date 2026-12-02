; ===================================================================== vent markers (C64)
; The code (core marks.s with this file, markhal.s) is a window of the room file at MARKWIN (platform.inc: the top of the play-time window, where a mirror room has the mirror), in every room but those with a mirror.  OB_MARK (objects.s) calls it after the software objects are drawn
; into a bitmap - the shown one every update, a fresh one when its view is done - so a marker is simply
; stamped over its cells again each time: nothing is erased (a new view is drawn from the clean room).

.segment "ZEROPAGE"
MK_BUF: .res 1                  ; the bitmap
MK_A0:  .res 1
MK_A1:  .res 1
MK_A2:  .res 1

.segment "MARKJMP"              ; the entry first
        jmp MARKMAIN

.segment "MARKCODE"
MARKMAIN:
        ldx OB_BUF
        stx MK_BUF
        lda VIEWX,x
        sta MK_VX
        lda VIEWY,x
        sta MK_VY
        jmp MARKS

; X = room row, MK_C .. MK_LAST = room cell columns (in the bitmap's view), MK_K: a run of cells
HAL_MARKSPAN:
@c:     ldx MK_ROW
        ldy MK_C
        jsr MARKCELL
        inc MK_C
        lda MK_LAST
        cmp MK_C
        bcs @c
        rts

; X = room row, Y = room cell column: 6 lines of the cell, MKPAT + MKOFF[MK_K]
MARKCELL:
        tya
        sec
        sbc MK_VX
        sta MK_A0               ; MK_A1:MK_A0 = window column * 8
        lda #0
        asl MK_A0
        rol
        asl MK_A0
        rol
        asl MK_A0
        rol
        sta MK_A1
        txa
        sec
        sbc MK_VY
        sta MK_A2               ; window cell row r: the cell is at bitmap + r * 320 + column * 8
        lsr                     ;   = + (r + r / 4) * 256 + (r & 3) * 64
        lsr
        clc
        adc MK_A2
        adc MK_A1
        ldx MK_BUF
        adc BMHI,x
        sta MK_P+1
        lda MK_A2
        and #3
        lsr
        ror
        ror
        clc
        adc MK_A0
        sta MK_P
        bcc :+
        inc MK_P+1
:       ldx MK_K
        lda MKLINE,x
        tay
        lda MKOFF,x
        tax
        lda #6
        sta MK_A0
:       lda MKPAT,x
        sta (MK_P),y
        inx
        iny
        dec MK_A0
        bne :-
        rts
