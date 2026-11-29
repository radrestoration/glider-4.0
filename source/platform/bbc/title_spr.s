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
; shows it erased; only the columns it has moved out of are put back first.  The platform's VSYNC times
; this after the beam has passed the flyers' rows: the glider in one frame, the plane in the next.
; With the two close together (|dx| < 72: the plane can catch up after the wraps) both in the first frame
; (ANBOTH: the loop skips the second): both moved, both lots of left columns put back, the glider drawn,
; then the plane over it - inside the glider's new rectangle on what is on the screen (clean + glider),
; elsewhere on clean.  The same layering as the Mac's (the plane on top), still one write per byte.
; A = 0: the glider (or both, close together), 1: the plane
ANIMN:  sta SPR_N
.ifndef PLATFORM_C64
        lda #4
        jsr HAL_PAGE
.endif
        lda SPR_N
        bne @two
        sta ANBOTH
        sec                     ; d = glider x - plane x: |d| < 72 -> both now
        lda XL
        sbc XL+1
        tax
        lda XH
        sbc XH+1
        beq @pos
        cmp #$FF
        bne @one
        cpx #<-72+1
        bcs ANIMBOTH
        bcc @one
@pos:   cpx #72
        bcc ANIMBOTH
        bcs @one
@two:   lda ANBOTH
        beq @one
        rts
@one:   jsr SPRMOVE
        jsr SPRSET
        jmp SPRFAST

ANIMBOTH:
        inc ANBOTH
        lda #0
        sta SPR_N
        jsr SPRMOVE
        inc SPR_N
        jsr SPRMOVE
        jsr SPRSET              ; the plane's left columns, then the glider's
        jsr ERASEVAC
        lda #0
        sta SPR_N
        jsr SPRSET
        jsr ERASEVAC
        jsr DRAWFAST            ; the glider on clean
        lda SPR_C
        sta OLDC
        inc SPR_N
        jsr SPRSET
        inc FS_BASE             ; the plane over it
        jsr DRAWFAST
        dec FS_BASE
        lda SPR_C
        sta OLDC+1
        rts

; the flyer SPR_N (SPRSET done for its new place): the old columns the new one does not cover back to
; clean, then the new one in one pass
SPRFAST:
        jsr ERASEVAC
        jsr DRAWFAST
        ldx SPR_N
        lda SPR_C
        sta OLDC,x
        rts

; the old columns of flyer SPR_N (OLDC) that its new place (SPR_C, SPRSET done) does not cover: back to clean
ERASEVAC:
        ldx SPR_N
        lda OLDC,x
        cmp #$80
        beq @rts                ; (nothing drawn yet)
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
@rts:   rts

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
        lda SPR_Y
        jsr ROWADR              ; SCR / VP, Y = line in the cell
        ldx SPR_H
@r:     lda (VP),y
        sta (SCR),y
        iny
        cpy #8
        bne :+
        jsr NEXTCELL
        ldy #0
:       dex
        bne @r
        rts

; SCR, VP += 320: the next cell row
NEXTCELL:
        clc
        lda SCR
        adc #<320
        sta SCR
        sta VP
        lda SCR+1
        adc #>320
        sta SCR+1
        clc                     ; (VP = SCR + VOFF pages: the low byte's carry is in SCR+1 already)
        adc #VOFF
        sta VP+1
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

; the flyer at SPR_C (signed), SPR_Y: every visible byte = (base AND keep) OR data, base = clean - or, with
; FS_BASE (the plane over the glider), the screen where the glider's new rectangle is.  The picture's bytes
; are indexed row * WB + column (X), so the keep / data addresses are set once.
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
        sta @k2+1
        sta FS_D
        lda SPP+1
        sta @k+2
        sta @k2+2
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
        sta @d2+1
        lda FS_D+1
        sta @d+2
        sta @d2+2
        lda FS_I0
        asl
        asl
        asl
        sta FS_I08
        lda SPR_Y
        jsr ROWADR
        sty FS_LN
        lda #0
        sta FS_R
        sta FS_XR
@row:   lda FS_LN               ; Y = line + I0 * 8; X = row * WB + I0 .. + I1
        ora FS_I08
        tay
        clc
        lda FS_XR
        adc FS_I1
        sta @cp+1
        sta @cp2+1
        lda FS_XR
        adc FS_I0
        tax
        lda FS_BASE
        bne @chk
@pl:    lda (VP),y
@k:     and $FFFF,x             ; (patched) keep
@d:     ora $FFFF,x             ; (patched) data
        sta (SCR),y
        tya
        clc
        adc #8
        tay
        inx
@cp:    cpx #0                  ; (patched) the row's end
        bne @pl
        jmp @nx
@chk:   clc                     ; one of the glider's rows? its new bytes (OLDC ..) are on the screen
        lda SPR_Y
        adc FS_R
        sec
        sbc #SPR0_Y
        cmp #SPR0_H
        bcs @pl
        sec                     ; SA = XR + max(0, OLDC - C), SB = XR + OLDC + WB0 - C (none if <= 0)
        lda OLDC
        sbc SPR_C
        bpl :+
        lda #0
:       clc
        adc FS_XR
        sta @sa+1
        clc
        lda OLDC
        adc #SPR0_WB
        sec
        sbc SPR_C
        bmi @pl
        beq @pl
        clc
        adc FS_XR
        sta @sb+1
@ch:
@sa:    cpx #0                  ; (patched)
        bcc @cl
@sb:    cpx #0                  ; (patched)
        bcs @cl
        lda (SCR),y
        jmp @k2
@cl:    lda (VP),y
@k2:    and $FFFF,x             ; (patched) keep
@d2:    ora $FFFF,x             ; (patched) data
        sta (SCR),y
        tya
        clc
        adc #8
        tay
        inx
@cp2:   cpx #0                  ; (patched)
        bne @ch
@nx:    clc                     ; the next row
        lda FS_XR
        adc SPR_WB
        sta FS_XR
        inc FS_LN
        lda FS_LN
        cmp #8
        bne :+
        lda #0
        sta FS_LN
        jsr NEXTCELL
:       inc FS_R
        lda FS_R
        cmp SPR_H
        beq :+
        jmp @row
:       rts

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
