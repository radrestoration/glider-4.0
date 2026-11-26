; ===================================================================== burning glider (C64)
; M_BURN: glideRct 24-27 (48 x 36) as sprites 0-7: the black layer and the white layer, 21 lines in sprites 0-3 and
; the other 15 in 4-7 (the shadow sprites, and the band / score sprites, are not shown meanwhile; 6 and 7 are
; white).  Only the right-facing pictures are stored (tools/c64_assets.py BURNSPR, LZSA2, under the I/O area);
; the left-facing ones are mirrored when they are unpacked.  Called from OB_SPR (all RAM visible).
; Also: M_SHRED hides the glider's sprites (the shredded glider is a software object, objects.s OB_SHRED).

BURNBUF = SPRTMP                ; 512 bytes: $C600-$C7FF

.segment "BSS"
OB_BK:    .res 1                ; the burn picture (0-3) in the slots, $FF none
OB_BURNON: .res 1
SPC6:     .res 1                ; colours of sprites 6 and 7 (the IRQ copies them)
SPC7:     .res 1
OB_LP:    .res 1
OB_MT:    .res 6
OB_ROW:   .res 1
OB_MR:    .res 6
OB_TMP2:  .res 1

.code
BURNHOOK:
        lda MODE
        cmp #M_BURN
        beq BURNSPRITES
        lda OB_BURNON           ; the burn is over: the glider's and the band / score pictures are rebuilt
        beq @nb
        lda #0
        sta OB_BURNON
        sta SPC6
        sta SPC7
        lda #$FF
        sta OB_BK
        sta OB_BMK
        sta OB_FMK
        sta IMGKEY
@nb:    lda MODE
        cmp #M_SHRED
        bne @no
        lda SPEN                ; shredded: no glider sprites
        and #$F0
        sta SPEN
@no:    clc                     ; C=0: carry on with the band and the score
        rts

BURNSPRITES:
        lda #1
        sta OB_BURNON
        sta SPC6
        sta SPC7
        lda SRCNUM              ; 24, 25 right, 26, 27 left
        sec
        sbc #24
        cmp OB_BK
        beq @place
        sta OB_BK
        and #1
        asl
        tax
        clc
        lda BURNSPR,x
        adc #<BURNSPR
        sta SRC
        lda BURNSPR+1,x
        adc #>BURNSPR
        sta SRC+1
        lda #$FF                ; (SPRTMP no longer holds a glider image)
        sta SPRKEY
        lda #<BURNBUF
        sta DP
        lda #>BURNBUF
        sta DP+1
        jsr LZSA2
        lda OB_BK
        cmp #2
        bcc :+
        jsr BURNMIRROR
:       ldy #0                  ; sprites 0-3
@c1:    lda BURNBUF,y
        sta SLOTS_A,y
        sta SLOTS_B,y
        iny
        bne @c1
@c2:    lda BURNBUF+256,y       ; 4, 5: the shadow's slots
        sta SLOTS_A+256,y
        sta SLOTS_B+256,y
        lda BURNBUF+384,y       ; 6, 7: the band's and the score's
        sta SLOT6A,y
        sta SLOT6B,y
        iny
        cpy #128
        bne @c2
@place: ldx #0
@sp:    stx OB_LP
        lda #0
        txa
        and #1
        beq :+
        lda #24
:       clc
        adc GX
        sta SPT
        lda GX+1
        adc #0
        sta SPT+1
        lda #0
        cpx #4
        bcc :+
        lda #21
:       clc
        adc GY
        sta OB_PY
        lda GY+1
        adc #0
        sta OB_PY+1
        jsr OB_PLACE
        ldx OB_LP
        inx
        cpx #8
        bne @sp
        sec                     ; C=1: that was all
        rts

; mirror the 4 layers (each: left sprite, right sprite, 21 lines of 3 bytes) of BURNBUF
BURNMIRROR:
        lda #<BURNBUF
        sta P2
        lda #>BURNBUF
        sta P2+1
        lda #4
        sta OB_LP
@lay:   lda #0
        sta OB_ROW
@row:   ldy OB_ROW              ; the 6 bytes of the 48 pixel line: left sprite, right sprite (+64)
        ldx #0
:       lda (P2),y
        sta OB_MT,x
        iny
        inx
        cpx #3
        bne :-
        tya
        clc
        adc #61
        tay
:       lda (P2),y
        sta OB_MT,x
        iny
        inx
        cpx #6
        bne :-
        ldy #0                  ; OB_MR[k] = reversed OB_MT[5 - k]
@rv:    sty OB_TMP
        lda #5
        sec
        sbc OB_TMP
        tax
        lda OB_MT,x
        jsr REVBYTE
        ldy OB_TMP
        sta OB_MR,y
        iny
        cpy #6
        bne @rv
        ldy OB_ROW              ; write back
        ldx #0
:       lda OB_MR,x
        sta (P2),y
        iny
        inx
        cpx #3
        bne :-
        tya
        clc
        adc #61
        tay
:       lda OB_MR,x
        sta (P2),y
        iny
        inx
        cpx #6
        bne :-
        lda OB_ROW
        clc
        adc #3
        sta OB_ROW
        cmp #63
        bne @row
        clc                     ; next layer: 128 bytes on
        lda P2
        adc #128
        sta P2
        bcc :+
        inc P2+1
:       dec OB_LP
        bne @lay
        rts

; A = A with its bits in reverse order (X, OB_TMP2 used)
REVBYTE:
        sta T6
        and #15
        tax
        lda REVN,x
        asl
        asl
        asl
        asl
        sta OB_TMP2
        lda T6
        lsr
        lsr
        lsr
        lsr
        tax
        lda REVN,x
        ora OB_TMP2
        rts

REVN:   .byte $0,$8,$4,$C,$2,$A,$6,$E,$1,$9,$5,$D,$3,$B,$7,$F

; the shredded glider (core DoSpecial: SHREDH lines of it have come out of the shredder at the glider's top GY,
; then it falls): the room's shredded-glider picture for GX & 7 (PICTAB: CBASE 16, SHREDI 8), its bottom
; SHREDH lines, drawn SHREDH - 36 lines higher and clipped at GY.  Called by OB_ENEMIES' end, OB_BUF set.
OB_SHRED:
        lda MODE
        cmp #M_SHRED
        bne @rts
        lda GX
        and #7
        clc
        adc #16
        tay
        lda (PICTAB),y
        cmp #$FF
        beq @rts
        sta OB_IMG
        lda GX                  ; SBX = GX >> 3
        sta T0
        lda GX+1
        sta T1
        ldy #3
:       lsr T1
        ror T0
        dey
        bne :-
        lda T0
        sta OB_SBX
        lda SHREDH              ; SY = GY + SHREDH - 36
        sec
        sbc #36
        sta T0
        lda #$FF
        bcc :+
        lda #0
:       sta T1
        clc
        lda GY
        adc T0
        sta OB_SY
        lda GY+1
        adc T1
        sta OB_SY+1
        jsr OB_VIEW
        LT16 OB_LO, GY          ; the window's top, but not above the glider's top
        bpl :+
        lda GY
        sta OB_LO
        lda GY+1
        sta OB_LO+1
:       jsr OB_ONE
        jmp OB_ADD
@rts:   rts
