; ===================================================================== glider image
; Which picture DrawScene (G-PlayActive.p 1932) shows for the glider, B&W branch:
;   normal, burning, ascending, descending: glideRct[srcNum]
;   turning: glideRct[nextPhase[mode, phase]] (4-9)
;   fading in/out: glideRct[srcNum] through fade mask nextPhase[mode, phase] (10-16,
;   +7 facing left).  The masks are the glider mask AND an 8x8 pattern (make_data.py
;   fade_patterns), so the platform draws the normal image through FADEPAT rows.
; Out: A = glideRct index (0-9); FADE = 0, or 1 with FADEIDX = offset of the 8 pattern
; rows in FADEPAT (pattern row 0 = the glider's top line, bit 7 = its left pixel).
GLIDERIMG:
        lda #0
        sta FADE
        ldx MODE
        cpx #M_FADEIN
        beq @fade
        cpx #M_FADEOUT
        beq @fade
        cpx #M_BURN             ; burning: glideRct 24-27 (the BBC draws them itself,
        bne :+                  ;   render.s BURNDRAW); the C64 has the normal one for now
        jmp FWDSRCA
:       lda SRCNUM
        cpx #M_RT2LF
        bne :+
        ldx PHASE
        lda NP_RT2LF,x
        rts
:       cpx #M_LF2RT
        bne :+
        ldx PHASE
        lda NP_LF2RT,x
:       rts
@fade:  ldx PHASE
        lda NP_FADEIN,x
        ldy MODE
        cpy #M_FADEIN
        beq :+
        lda NP_FADEOUT,x
:       sec
        sbc #10
        asl
        asl
        asl
        ldx ISRIGHT
        bne :+
        clc
        adc #56
:       sta FADEIDX
        lda #1
        sta FADE
        lda SRCNUM
        rts

; nextPhase (G-Initialize.p 1331-1391)
NP_FADEIN:  .byte 10,11,10,11,12,11,12,13,12,13,14,13,14,15,14,15,16
NP_FADEOUT: .byte 16,15,16,15,14,15,14,13,14,13,12,13,12,11,12,11,10
NP_RT2LF:   .byte 4,4,5,5,6,6,7,7,8,8,9,9
NP_LF2RT:   .byte 9,9,8,8,7,7,6,6,5,5,4,4

; A = 0 facing right, 2 facing left
FWDSRCA:
        lda #0
        ldx ISRIGHT
        bne :+
        lda #2
:       rts
