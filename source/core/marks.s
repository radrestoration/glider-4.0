; ===================================================================== vent markers (shared core)
; (user 2026-11-27: "drawing a shadow to show where the vents are when we are looking at the top of the room")
; A lift (E_LIFT: floor vents, steam) is an updraft column from near the ceiling down to the floor, a blower
; (E_DROP) a downdraft from the ceiling.  When the window shows part of such a column but not its source -
; the lift's bottom, the blower's top is outside - a row of arrows at that edge of the window shows where the
; air moves: up arrows in the window's bottom cell row for a lift, down arrows in its first room row (below the
; status strip) for a blower.  6 lines of the cell, white above and below the arrow so that it reads on any
; background.  The events are the room's own (RECORD), so nothing is stored per room.
;
; MARKS: MK_VX / MK_VY = the window's first room cell column / row (room row MK_VY is under the strip);
; for each run of marker cells the platform's HAL_MARKSPAN (X = room row, MK_C .. MK_LAST = room cell columns,
; MK_K = 0 lift / 1 blower) puts MKPAT + MKOFF[MK_K] in each cell, MKLINE[MK_K] lines down.

.segment "ZEROPAGE"
MK_VX:  .res 1
MK_VY:  .res 1
MK_K:   .res 1
MK_I:   .res 1                  ; event offset in RECORD
MK_END: .res 1
MK_TV:  .res 1                  ; the window's first / last room row below the strip
MK_BV:  .res 1
MK_L:   .res 1                  ; the event's first / last cell column, first / last cell row
MK_R:   .res 1
MK_TP:  .res 1
MK_B:   .res 1
MK_ROW: .res 1
MK_C:   .res 1
MK_LAST: .res 1
MK_T0:  .res 1
MK_T1:  .res 1
MK_P:   .res 2

.ifdef MARK_WIN
.segment "MARKCODE"             ; the C64: a window of the room file (platform.inc MARKWIN)
.else
.segment "FARCODE"
.endif

MKPAT:  .byte $00,$18,$3C,$66,$C3,$00   ; up arrow (a lift: bottom edge)
        .byte $00,$C3,$66,$3C,$18,$00   ; down arrow (a blower: top edge)
MKOFF:  .byte 0, 6
MKLINE: .byte 2, 0                      ; lines 2-7 of the bottom row, lines 0-5 of the top one

MARKS:
        clc
        lda MK_VY
        adc #1
        sta MK_TV
        lda MK_VY
        clc
        adc #WIN_ROWS-1
        sta MK_BV
        lda NEV                 ; 12 bytes an event, 16 at most
        cmp #17
        bcc :+
        lda #16
:       asl
        asl
        sta MK_T0
        asl
        clc
        adc MK_T0
        sta MK_END
        lda #0
        sta MK_I
@ev:    lda MK_I
        cmp MK_END
        bcc :+
        rts
:       clc
        adc #<(RECORD+R_EV)
        sta MK_P
        lda #>(RECORD+R_EV)
        adc #0
        sta MK_P+1
        ldy #0
        lda (MK_P),y
        ldx #0
        cmp #E_LIFT
        beq @kind
        inx
        cmp #E_DROP
        bne @next
@kind:  stx MK_K
        ldy #2                  ; left .. right - 1 (cells), top .. bottom - 1
        sec
        jsr MKCELL
        sta MK_L
        ldy #6
        clc
        jsr MKCELL
        sta MK_R
        ldy #4
        sec
        jsr MKCELL
        sta MK_TP
        ldy #8
        clc
        jsr MKCELL
        sta MK_B
        lda MK_K
        bne @blow
        lda MK_BV               ; a lift: its bottom is below the window, its top is not
        cmp MK_B
        bcs @next
        cmp MK_TP
        bcc @next
        bcs @row                ; (always)
@blow:  lda MK_TP               ; a blower: its top is above the window, its bottom is not
        cmp MK_TV
        bcs @next
        lda MK_B
        cmp MK_TV
        bcc @next
        lda MK_TV
@row:   sta MK_ROW
        lda MK_L                ; columns max(left, VX) .. min(right, VX + 39)
        cmp MK_VX
        bcs :+
        lda MK_VX
:       sta MK_C
        lda MK_VX
        clc
        adc #WIN_COLS-1
        cmp MK_R
        bcc :+
        lda MK_R
:       sta MK_LAST
        lda MK_LAST
        cmp MK_C
        bcc @next
        ldx MK_ROW
        jsr HAL_MARKSPAN
@next:  lda MK_I
        clc
        adc #12
        sta MK_I
        jmp @ev

; the 16 bit value at (MK_P),y (+1) >> 3 -> A, minus 1 first if C = 0 (the exclusive right / bottom edge)
MKCELL: lda (MK_P),y
        sbc #0
        sta MK_T0
        iny
        lda (MK_P),y
        sbc #0
        asl
        asl
        asl
        asl
        asl
        sta MK_T1
        lda MK_T0
        lsr
        lsr
        lsr
        ora MK_T1
        rts
