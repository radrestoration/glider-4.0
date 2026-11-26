; (shared: title program / C64 overlay.  SPRBASE: the sprite file; the clean copy is the
; screen + VOFF pages - BBC: bank 7, paged here)
; ===================================================================== flying sprites
; the Mac's DoIdle: a glider (+4 px a frame) and a paper plane cross the room
SPRINIT:
        lda #$80                ; nothing on the screen yet
        sta OLDC
        sta OLDC+1
        lda #<-48               ; glider
        sta XL
        lda #>-48
        sta XH
        lda #<-200              ; the plane starts later
        sta XL+1
        lda #>-200
        sta XH+1
        rts

; Each flyer is drawn in one pass, every byte written once: (clean AND keep) OR data, so the screen never
; shows it erased; only the columns it has moved out of are put back first.  With the two close together
; (rare: the plane can catch up after the wraps) the exact old way: both erased, then both drawn over the
; screen.  (The old way, with the erase gap, flickered; the platform's VSYNC also times this after the
; beam has passed the flyers' rows.)
; A = 0: the glider (and, with the two close together, the plane too: the exact way), 1: the plane
ANIMN:  sta SPR_N
.ifndef PLATFORM_C64
        lda #7
        jsr HAL_PAGE
.endif
        lda SPR_N
        bne @two
        sta ANBOTH
        sec                     ; d = glider x - plane x: |d| < 72 -> both now, the exact way
        lda XL
        sbc XL+1
        tax
        lda XH
        sbc XH+1
        beq @pos
        cmp #$FF
        bne @one
        cpx #<-72+1
        bcs @both
        bcc @one
@pos:   cpx #72
        bcs @one
@both:  inc ANBOTH
        jmp ANIMSLOW
@two:   lda ANBOTH
        beq @one
        rts
@one:   jsr SPRMOVE
        jsr SPRSET
        jmp SPRFAST

ANIMSLOW:
        lda #0
        sta SPR_N
:       jsr SPRSET              ; erase (copy the clean room back), move, draw
        jsr SPRERASE
        inc SPR_N
        lda SPR_N
        cmp #2
        bne :-
        lda #0
        sta SPR_N
:       jsr SPRMOVE
        jsr SPRSET
        jsr SPRDRAW
        ldx SPR_N
        lda SPR_C
        sta OLDC,x
        inc SPR_N
        lda SPR_N
        cmp #2
        bne :-
        rts

; the flyer SPR_N (SPRSET done for its new place): the old columns the new one does not cover back to
; clean, then the new one in one pass
SPRFAST:
        ldx SPR_N
        lda OLDC,x
        cmp #$80
        beq @draw               ; (nothing drawn yet)
        sta FS_EC
        lda #0
        sta FS_EI
@e:     clc                     ; column EC + EI: inside the new one (SPR_C .. + WB - 1)? then it is redrawn
        lda FS_EC
        adc FS_EI
        sta FS_COL
        sec
        sbc SPR_C
        cmp SPR_WB
        bcc :+
        lda FS_COL
        jsr ERASECOL
:       inc FS_EI
        lda FS_EI
        cmp SPR_WB
        bne @e
@draw:  jsr DRAWFAST
        ldx SPR_N
        lda SPR_C
        sta OLDC,x
        rts

; A = byte column (signed): its SPR_H rows from SPR_Y back to clean, if it is on the screen
ERASECOL:
        cmp #40
        bcc :+
        rts
:       sta T0                  ; FS_COFF = column * 8
        lda #0
        asl T0
        rol
        asl T0
        rol
        asl T0
        rol
        sta FS_COFF+1
        lda T0
        sta FS_COFF
        lda #0
        sta FS_R
@r:     clc
        lda SPR_Y
        adc FS_R
        jsr ROWADR              ; SCR / VP, Y = line in the cell
        lda (VP),y
        sta (SCR),y
        inc FS_R
        lda FS_R
        cmp SPR_H
        bne @r
        rts

; A = screen line -> SCR = its cell row's address + FS_COFF, VP = the clean copy there, Y = line in the cell
ROWADR: pha
        lsr
        lsr
        lsr
        tax
        clc
        lda ROWLO,x
        adc FS_COFF
        sta SCR
        sta VP
        lda ROWHI,x
        adc FS_COFF+1
        sta SCR+1
        clc
        adc #VOFF
        sta VP+1
        pla
        and #7
        tay
        rts

; the flyer at SPR_C (signed), SPR_Y: every visible byte = (clean AND keep) OR data
DRAWFAST:
        lda #0                  ; visible columns I0 .. I1 - 1 of the picture
        sta FS_I0
        lda SPR_WB
        sta FS_I1
        lda SPR_C
        bpl @r0
        eor #$FF                ; left of the screen: from -C
        clc
        adc #1
        cmp SPR_WB
        bcc :+
        rts                     ; (all of it)
:       sta FS_I0
        jmp @cols
@r0:    cmp #40
        bcc :+
        rts
:       lda #40
        sec
        sbc SPR_C
        cmp SPR_WB
        bcs @cols
        sta FS_I1
@cols:  lda SPR_C               ; FS_COFF = C * 8 (signed)
        sta T0
        lda #0
        bit T0
        bpl :+
        lda #$FF
:       asl T0
        rol
        asl T0
        rol
        asl T0
        rol
        sta FS_COFF+1
        lda T0
        sta FS_COFF
        lda SPP                 ; the keep rows at SPP, the data rows WB * H on
        sta @k+1
        sta FS_D
        lda SPP+1
        sta @k+2
        sta FS_D+1
        ldx SPR_H
:       clc
        lda FS_D
        adc SPR_WB
        sta FS_D
        bcc :+
        inc FS_D+1
:       dex
        bne :--
        lda FS_D
        sta @d+1
        lda FS_D+1
        sta @d+2
        lda FS_I1
        sta @cp+1
        lda #0
        sta FS_R
@row:   clc
        lda SPR_Y
        adc FS_R
        jsr ROWADR
        lda FS_I0               ; Y = line + I0 * 8, X = I0
        tax
        asl
        asl
        asl
        sta T0
        tya
        ora T0
        tay
@b:     lda (VP),y
@k:     and $FFFF,x             ; (patched) the keep row
@d:     ora $FFFF,x             ; (patched) the data row
        sta (SCR),y
        tya
        clc
        adc #8
        tay
        inx
@cp:    cpx #0                  ; (patched) I1
        bne @b
        clc                     ; next rows
        lda @k+1
        adc SPR_WB
        sta @k+1
        bcc :+
        inc @k+2
:       clc
        lda @d+1
        adc SPR_WB
        sta @d+1
        bcc :+
        inc @d+2
:       inc FS_R
        lda FS_R
        cmp SPR_H
        bne @row
        rts

; SPR_N -> SPX, SPR_WB, SPR_H, SPR_Y, SPP (frame for SPX & 4)
SPRSET: ldx SPR_N
        lda XL,x
        sta SPX
        lda XH,x
        sta SPX+1
        lda SPR_N
        bne @p
        lda #SPR0_WB
        sta SPR_WB
        lda #SPR0_H
        sta SPR_H
        lda #SPR0_Y
        sta SPR_Y
        lda #<(SPRBASE+SPR0_OFF)
        sta SPP
        lda #>(SPRBASE+SPR0_OFF)
        sta SPP+1
        jmp @fr
@p:     lda #SPR1_WB
        sta SPR_WB
        lda #SPR1_H
        sta SPR_H
        lda #SPR1_Y
        sta SPR_Y
        lda #<(SPRBASE+SPR1_OFF)
        sta SPP
        lda #>(SPRBASE+SPR1_OFF)
        sta SPP+1
@fr:    lda SPX                 ; x & 4: the second frame (keep + data of both frames follow)
        and #4
        beq @c
        lda SPR_WB              ; + 2 * WB * H
        sta T0
        lda #0
        sta T1
        ldx SPR_H
        lda #0
:       clc
        adc T0
        bcc :+
        inc T1
:       dex
        bne :--
        asl                     ; * 2
        rol T1
        clc
        adc SPP
        sta SPP
        lda T1
        adc SPP+1
        sta SPP+1
@c:     lda SPX                 ; first byte column = x >> 3 (arithmetic)
        sta T0
        lda SPX+1
        sta T1
        ldx #3
:       lda T1
        cmp #$80
        ror T1
        ror T0
        dex
        bne :-
        lda T0
        sta SPR_C
        rts

; +4 pixels; past the right edge: back to the left, a while off screen
SPRMOVE:
        ldx SPR_N
        clc
        lda XL,x
        adc #4
        sta XL,x
        lda XH,x
        adc #0
        sta XH,x
        bmi @rts                ; still left of the screen (signed)
        cmp #>320
        bcc @rts
        bne @wrap
        lda XL,x
        cmp #<320
        bcc @rts
@wrap:  lda #<-60
        sta XL,x
        lda #>-60
        sta XH,x
        lda SPR_N               ; (a different gap each time round)
        bne @rts
        lda #<-120
        sta XL,x
        lda #>-120
        sta XH,x
@rts:   rts

; one row of the sprite on screen: SCR = address of byte column SPR_C on row SPR_Y + SPR_R
; (16 bit: may be left of the screen; only 0..39 are touched)
SPRROW: clc
        lda SPR_Y
        adc SPR_R
        tay
        lsr
        lsr
        lsr
        tax                     ; cell row
        tya
        and #7
        sta T2                  ; line in the cell
        clc
        lda ROWLO,x
        adc T2
        sta SCR
        lda ROWHI,x
        adc #0
        sta SCR+1
        lda SPR_C               ; + column * 8 (signed)
        sta T0
        lda #0
        bit T0
        bpl :+
        lda #$FF
:       sta T1
        asl T0
        rol T1
        asl T0
        rol T1
        asl T0
        rol T1
        clc
        lda SCR
        adc T0
        sta SCR
        lda SCR+1
        adc T1
        sta SCR+1
        rts

; erase: the clean room back over the sprite's rectangle
SPRERASE:
        lda #0
        sta SPR_R
@row:   jsr SPRROW
        lda SPR_C
        sta T5                  ; column
        ldx #0
@col:   lda T5
        bmi @skip
        cmp #40
        bcs @skip
        lda SCR                 ; the clean copy is the screen + VOFF pages
        sta VP
        lda SCR+1
        clc
        adc #VOFF
        sta VP+1
        ldy #0
        lda (VP),y
        sta (SCR),y
@skip:  clc
        lda SCR
        adc #8
        sta SCR
        bcc :+
        inc SCR+1
:       inc T5
        inx
        cpx SPR_WB
        bne @col
        inc SPR_R
        lda SPR_R
        cmp SPR_H
        bne @row
        rts

; draw: screen = (screen AND keep) OR data
SPRDRAW:
        lda #0
        sta SPR_R
@row:   jsr SPRROW
        ldy SPR_R               ; keep row y: SPP + y * WB; data row: that + WB * H
        lda #0
        sta PTR
        sta PTR+1
        ldx SPR_R
        beq @got
:       clc
        lda PTR
        adc SPR_WB
        sta PTR
        bcc :+
        inc PTR+1
:       dex
        bne :--
@got:   clc
        lda PTR
        adc SPP
        sta PTR
        lda PTR+1
        adc SPP+1
        sta PTR+1               ; PTR = keep row
        ldx SPR_H               ; P2 = data row = PTR + WB * H
        lda PTR
        sta P2
        lda PTR+1
        sta P2+1
:       clc
        lda P2
        adc SPR_WB
        sta P2
        bcc :+
        inc P2+1
:       dex
        bne :--
        lda SPR_C
        sta T5
        ldx #0                  ; byte index in the row
@col:   lda T5
        bmi @skip
        cmp #40
        bcs @skip
        txa
        tay
        lda (PTR),y             ; keep
        ldy #0
        and (SCR),y
        sta T6
        txa
        tay
        lda (P2),y              ; data
        ora T6
        ldy #0
        sta (SCR),y
@skip:  clc
        lda SCR
        adc #8
        sta SCR
        bcc :+
        inc SCR+1
:       inc T5
        inx
        cpx SPR_WB
        bne @col
        inc SPR_R
        lda SPR_R
        cmp SPR_H
        beq @done
        jmp @row
@done:  rts

