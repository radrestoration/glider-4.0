; ===================================================================== camera (shared core)
; ===================================================================== camera
; target: glider centre, 40 px look-ahead in the direction of travel; vertically the glider is
; kept CAM_TOPMARGIN lines below the top of the window wherever the camera can follow, i.e.
; "looking down" (core.inc); at most one cell per update
CAMERA:
        lda FORVEL
        beq @keep
        bmi :+
        lda #40
        sta BIAS
        lda #0
        sta BIAS+1
        beq @keep
:       lda #<-40
        sta BIAS
        lda #$FF
        sta BIAS+1
@keep:  jsr CAMTARGET
        cmp CAMX
        beq @ty
        bcc :+
        inc CAMX
        bne @ty
:       dec CAMX
@ty:    txa
        cmp CAMY
        beq @done
        bcc :+
        inc CAMY
        rts
:       dec CAMY
@done:  rts

; A = target CAMX, X = target CAMY
.ifdef CAM_PROPORTIONAL
; C64: the view position is proportional to the glider's, so the camera crosses its
; 64-WIN_COLS cells while the glider crosses the room (it needs a full redraw per cell)
CAM_KX = ((64-WIN_COLS)*1024 + 512-48-1) / (512-48)
CAM_REACH = (43-WIN_ROWS)*8 + CAM_TOPMARGIN - CEILY    ; glider travel from the ceiling to full down
CAM_KY = ((43-WIN_ROWS)*1024 + CAM_REACH-1) / CAM_REACH
CAMTARGET:
        lda GX+1                ; tx = GX * KX / 1024 (cells), 0 if GX < 0
        bpl :+
        lda #0
        beq @xs
:       sta T1
        lda GX
        sta T0
        lda #CAM_KX
        jsr MULSH10
        cmp #64-WIN_COLS
        bcc @xs
        lda #64-WIN_COLS
@xs:    sta T2
        sec                     ; ty = (GY - CEILY) * KY / 1024
        lda GY
        sbc #<CEILY
        sta T0
        lda GY+1
        sbc #>CEILY
        sta T1
        bpl :+
        ldx #0
        beq @ys
:       lda #CAM_KY
        jsr MULSH10
        cmp #43-WIN_ROWS
        bcc :+
        lda #43-WIN_ROWS
:       tax
@ys:    lda T2
        rts

; T1:T0 (0..32767) * A >> 10 -> A (bits 10-17 of the product)
MULSH10:
        sta MULF
        lda #0
        sta MULP
        sta MULP+1
        sta MULP+2
        sta MULM+2
        lda T0
        sta MULM
        lda T1
        sta MULM+1
        ldx #8
@b:     lsr MULF
        bcc :+
        clc
        lda MULP
        adc MULM
        sta MULP
        lda MULP+1
        adc MULM+1
        sta MULP+1
        lda MULP+2
        adc MULM+2
        sta MULP+2
:       asl MULM
        rol MULM+1
        rol MULM+2
        dex
        bne @b
        lda MULP+2
        lsr
        ror MULP+1
        lsr
        ror MULP+1
        lda MULP+1
        rts
.else
CAMTARGET:
        clc                     ; tx = GX + 24 - WIN_COLS*4 + BIAS
        lda GX
        adc BIAS
        sta T0
        lda GX+1
        adc BIAS+1
        sta T1
        sec
        lda T0
        sbc #WIN_COLS*4-24
        sta T0
        lda T1
        sbc #0
        sta T1
        bmi @x0
        lsr T1
        ror T0
        lsr T1
        ror T0
        lsr T1
        ror T0
        lda T0
        cmp #64-WIN_COLS
        bcc @xs
        lda #64-WIN_COLS
        bne @xs
@x0:    lda #0
@xs:    sta T2
        sec                     ; ty = (GY - CAM_TOPMARGIN) / 8
        lda GY
        sbc #CAM_TOPMARGIN
        sta T0
        lda GY+1
        sbc #0
        bmi @y0
        lsr
        ror T0
        lsr
        ror T0
        lsr
        ror T0
        lda T0
        cmp #43-WIN_ROWS
        bcc @ys
        lda #43-WIN_ROWS
        bne @ys
@y0:    lda #0
@ys:    tax
        lda T2
        rts
.endif

; after a room change: camera straight onto the glider
CAMSNAP:
        lda #0
        sta BIAS+1
        lda #40
        ldx ISRIGHT
        bne :+
        lda #<-40
        dec BIAS+1
:       sta BIAS
        jsr CAMTARGET
        sta CAMX
        stx CAMY
        rts

