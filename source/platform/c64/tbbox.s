; ===================================================================== the Mac's "Time Bonus = n" box (C64)
; G-PlaySetUp.p CheckForTimeBonus, B&W: (190, 100)-(312, 117) painted black, the rectangle inset 1 framed and the text
; (MoveTo(left + 3, bottom - 4)) XORed - white on black - on the screen, then 30 ticks before the room changes (the
; BBC: far7.s TBBOX).  Here: drawn into the bitmap shown, where the room's (190, 100) is - moved right / down when
; the view starts further on (the C64's view is 192 lines high: the room's line 100 may be above it).  The text is
; the strip's (core PUTTXT / PUTDEC with HAL_PUTCH into the strip image, black with white ink: the box's own
; colours), its pixel x = the box's column, row 0 = box line 7 (glyph row 6 on the Mac's baseline, bottom - 4).
; The strip is put back afterwards (MAKESTRIP).
; Code: the end of every room file's build window, $BF40-$BFFF, past bitmap A's last line: still there while the
; room is played (link.cfg PLAYWIN); the drawing loop (TBDRAW) in the copy at $C800 (wipe.s WIPECOPY).
.segment "PLAYWIN"
TBBOX:  lda #0
        sta BONUST
:       lda PENDFLIP            ; the flip asked for has happened: SHOWN is on the screen
        bne :-
        jsr HAL_STRIPCLEAR      ; "Time Bonus = n" into the strip image from pixel 3
        lda #3
        ldx #0
        jsr SETTX
        ldx #TXT_BONUS
        jsr PUTTXT
        lda #'='
        jsr HAL_PUTCH
        lda #' '
        jsr HAL_PUTCH
        ldx #2
:       lda BONUSV,x
        sta NUM,x
        dex
        bpl :-
        jsr PUTDEC
        ldx SHOWN               ; screen x = max(190 - VIEWX * 8, 0); y = max(100 - VIEWY * 8, 8)
        lda BMHI,x
        sta BXB
        lda VIEWX,x
        ldy #190
        jsr @pos
        sta BXX
        lda VIEWY,x
        ldy #100
        jsr @pos
        cmp #8
        bcs :+
        lda #8
:       sta BXY
        lda #$35                ; (bitmap B is under the KERNAL: read with it switched out; IRQRAM)
        sta $01
        jsr TBDRAW
        lda #$36
        sta $01
        lda FRAMES              ; 30 ticks (NTSC frames = the Mac's ticks)
        clc
        adc #30
:       cmp FRAMES
        bne :-
        jmp MAKESTRIP

; A = the view's cell, Y = the Mac's position -> A = Y - 8 * A, 0 if below
@pos:   asl
        asl
        asl
        sta T0
        tya
        sec
        sbc T0
        bcs :+
        lda #0
:       rts

; the box's 17 lines (in the copy at $C800, wipe.s WIPECOPY: there while the room is played)
.segment "PLAYCOPY"
TBDRAW: lda #0
        sta BY
@row:   clc                     ; DSTP = the bitmap's byte at (BXX, BXY + BY): page + w + w / 4, (w & 3) * 64 + line
        lda BXY
        adc BY
        pha
        and #7
        sta T0
        pla
        lsr
        lsr
        lsr
        tax
        lsr
        lsr
        sta T1
        txa
        clc
        adc T1
        adc BXB
        sta DSTP+1
        txa
        and #3
        lsr
        ror
        ror
        ora T0
        sta DSTP
        lda BXX
        and #$F8
        clc
        adc DSTP
        sta DSTP
        bcc :+
        inc DSTP+1
:       lda BXX
        and #7
        tax
        lda #$80
:       dex
        bmi :+
        lsr
        bpl :-
:       sta T0                  ; T0 = the bitmap's bit, T1 = the strip image's
        lda #$80
        sta T1
        lda BY                  ; X = the strip image's byte: column * 8 + text row (BY - 7)
        sec
        sbc #7
        tax
        ldy #0
        sty BX
@px:    lda BY                  ; C = 1: black
        beq @blk
        cmp #16
        beq @blk
        lda BX
        beq @blk
        cmp #121
        beq @blk
        cmp #1
        beq @wht
        cmp #120
        beq @wht
        lda BY
        cmp #1
        beq @wht
        cmp #15
        beq @wht
        cmp #7
        bcc @blk
        lda STRIPIMG,x          ; text rows: the strip image (1 = black)
        and T1
        bne @blk
@wht:   lda T0
        eor #$FF
        and (DSTP),y
        jmp @put
@blk:   lda T0
        ora (DSTP),y
@put:   sta (DSTP),y
        lsr T0
        bcc :+
        ror T0                  ; ($80 again; C = 0)
        tya
        adc #8
        tay
:       lsr T1
        bcc :+
        ror T1
        txa
        adc #8
        tax
:       inc BX
        lda BX
        cmp #122
        bne @px
        inc BY
        lda BY
        cmp #17
        beq :+
        jmp @row
:       rts

.bss
BXX:    .res 1                  ; the box on the screen: x (0-190), y
BXY:    .res 1
BXB:    .res 1                  ; the bitmap's page
BX:     .res 1
BY:     .res 1
.code
