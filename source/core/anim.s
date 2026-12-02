; ===================================================================== enemies (core)
; theAnimates: darts, copters, balloons.  ResetAnimate (G-PlayUtils.p 1471), ReadyRoom's
; set-up (G-PlayUtils.p 2087), MoveAnimates (G-PlayActive.p 1149), the glider hitting one
; (SearchRects, G-PlayActive.p 680: BiteIt) and a band hitting one (HandleBand, 691).
;
; For the platform, after every update: AN_N enemies, DA_FRAME[i] = picture ($FF: none)
; at AN_X / AN_Y (destRect left / top).  Pictures per kind (bbc_assets.py ANIM_PICS):
;   dart 0, crushed 1; copter 0-7 (animateRct[1, phase]), crushed 8 (x & 4 = 0) or 9;
;   balloon 0-2 (animateRct[2, phase]: 0 0 1 1 2 2 1 1), popped 3.
; Deliberate differences from the Mac:
; - start x: a copter's is rounded to a multiple of 8, plus 4 when its phase is odd, and
;   a balloon's to a multiple of 8 (both are random anyway).  A copter moves 4 px as its
;   phase steps, so every copter picture is then always at the same pixel shift: one
;   pre-shifted copy each (the BBC's picture cache); darts always start at 512, move 8.
; - an enemy not yet in the room (unSeen) can't be hit by a band: the Mac still tests
;   its off-room rect, so a band flying past the right edge could score a dart that
;   had not appeared yet.
; Not yet: sounds.

AN_MAX  = 10

.ifdef NO_ANIM                  ; platform without room for the enemies
.segment "FARCODE3"
ANINIT:
MOVEAN:
ANHIT:
BANDHIT:
        rts
.else

; The entry points are ANINIT / MOVEAN / ANHIT / BANDHIT (no parameters).  On the C64 (ANIM_IO) this code is
; not resident: tools/c64_assets.py puts it into the room files of rooms with enemies, at ANWIN in the
; play-time window; it starts with a jump table (ANWIN + 0, 3, 6, 9) which the C64's own entry points use.
.macro ANSEG
.ifdef ANIM_IO
        .segment "ANWIN"
.else
        .segment "FARCODE3"
.endif
.endmacro
.ifndef ANIM_IO
ANINIT = AN_INIT
MOVEAN = AN_MOVE
ANHIT = AN_HIT
BANDHIT = AN_BAND
.endif

.segment "FARBSS"
AN_PH:  .res AN_MAX             ; phase (-1: crushed / popped)
AN_HO:  .res AN_MAX             ; horiOff
AN_VO:  .res AN_MAX             ; vertOff
AN_UNS: .res AN_MAX             ; unSeen
AN_TSL: .res AN_MAX             ; tickStamp
AN_TSH: .res AN_MAX
AN_DLL: .res 1                  ; the room's animateDelay
AN_DLH: .res 1
AN_I:   .res 1
.zeropage
RR:     .res 16                 ; OVERLAP: rect A (l, t, r, b), rect B

ANSEG
.ifdef ANIM_IO
        jmp AN_INIT
        jmp AN_MOVE
        jmp AN_HIT
        jmp AN_BAND
.endif

; ReadyRoom: animateNumber enemies of animateKind (record, after the build)
AN_INIT:
        lda #0
        sta AN_N
        lda RECORD+R_ANNUM
        beq @rts
        bmi @rts
        cmp #AN_MAX+1
        bcc :+
        lda #AN_MAX
:       sta AN_N
        lda RECORD+R_ANKIND
        sta AN_KIND
        lda RECORD+R_ANDELAY
        sta AN_DLL
        lda RECORD+R_ANDELAY+1
        sta AN_DLH
        ldx #0
:       lda #1                  ; ResetAnimate(animateKind, i): unSeen
        sta AN_UNS,x
        jsr RESETAN
        inx
        cpx AN_N
        bne :-
        jmp ANLIST
@rts:   rts

; X = enemy: ResetAnimate's start position and tickStamp (keeps X)
RESETAN:
        stx AN_I
        lda AN_KIND
        bne @cop
        lda #<512               ; dart: left 512, top Randomize(150), -8 / +1
        sta AN_XL,x
        lda #>512
        sta AN_XH,x
        lda #150
        jsr RANDOMIZE
        ldx AN_I
        sta AN_YL,x
        lda #0
        sta AN_YH,x
        sta AN_PH,x
        lda #<-8
        sta AN_HO,x
        lda #1
        sta AN_VO,x
        jmp @ts
@cop:   cmp #1
        bne @bal
        lda #0                  ; copter: left Randomize(256) + 256, top -32, phase
        ldx #1                  ;   Randomize(8), -4 / +2
        jsr RAND16
        and #$F8
        ldx AN_I
        sta AN_XL,x
        lda #1
        sta AN_XH,x
        lda #8
        jsr RANDOMIZE
        ldx AN_I
        sta AN_PH,x
        and #1                  ; odd phase: x & 4 = 4 (see the top)
        beq :+
        lda AN_XL,x
        ora #4
        sta AN_XL,x
:       lda #<-32
        sta AN_YL,x
        lda #>-32
        sta AN_YH,x
        lda #<-4
        sta AN_HO,x
        lda #2
        sta AN_VO,x
        jmp @ts
@bal:   lda #<400               ; balloon: left Randomize(400) + 50, top 342, phase
        ldx #>400               ;   Randomize(8), 0 / -3
        jsr RAND16
        clc
        adc #50
        and #$F8
        pha
        txa
        adc #0
        ldx AN_I
        sta AN_XH,x
        pla
        sta AN_XL,x
        lda #<342
        sta AN_YL,x
        lda #>342
        sta AN_YH,x
        lda #8
        jsr RANDOMIZE
        ldx AN_I
        sta AN_PH,x
        lda #0
        sta AN_HO,x
        lda #<-3
        sta AN_VO,x
@ts:    clc                     ; tickStamp := Randomize(delay + 120) + TickCount + 60
        lda AN_DLL
        adc #120
        pha
        lda AN_DLH
        adc #0
        tax
        pla
        jsr RAND16
        clc
        adc GTICK
        pha
        txa
        adc GTICK+1
        tay
        pla
        clc
        adc #60
        ldx AN_I
        sta AN_TSL,x
        tya
        adc #0
        sta AN_TSH,x
        rts

; MoveAnimates
AN_MOVE:
        ldx #0
@n:     cpx AN_N
        bne :+
        jmp ANLIST
:       stx AN_I
        lda AN_UNS,x
        beq @seen
        sec                     ; TickCount > tickStamp: in it comes (the 16-bit difference's sign: GTICK wraps)
        lda AN_TSL,x
        sbc GTICK
        lda AN_TSH,x
        sbc GTICK+1
        bpl @skip
        jsr RESETAN             ; ResetAnimate(-1, i)
        lda #0
        sta AN_UNS,x
@skip:  jmp @next
@seen:  lda AN_PH,x             ; phase cycles 0-7 (not when crushed)
        bmi :+
        clc
        adc #1
        and #7
        sta AN_PH,x
:       jsr ANRECT              ; RR = old destRect
        lda AN_HO,x             ; destRect moves by horiOff, vertOff
        jsr SEXT
        clc
        adc AN_XL,x
        sta AN_XL,x
        tya
        adc AN_XH,x
        sta AN_XH,x
        lda AN_VO,x
        jsr SEXT
        clc
        adc AN_YL,x
        sta AN_YL,x
        tya
        adc AN_YH,x
        sta AN_YH,x
        ; wholeRect = old and new destRect together (as the Mac's per-kind sums):
        ; off the room (0, 0, 512, 342) -> unSeen again after delay ticks
        lda AN_XL,x             ; min left < 512
        cmp RR
        lda AN_XH,x
        sbc RR+1
        bvc :+
        eor #$80
:       bpl :+                  ; old left <= new left: test the old one
        lda AN_XL,x
        ldy AN_XH,x
        jmp :++
:       lda RR
        ldy RR+1
:       cmp #<512
        tya
        sbc #>512
        bvc :+
        eor #$80
:       bpl @gone
        lda RR+4                ; max right > 0: old right, or new (old + horiOff >= 0)
        ldy RR+5
        jsr POSR
        bcs :+
        jsr ANRECT2             ; RR+8.. = new destRect
        lda RR+12
        ldy RR+13
        jsr POSR
        bcc @gone
:       lda AN_YL,x             ; min top < 342
        cmp RR+2
        lda AN_YH,x
        sbc RR+3
        bvc :+
        eor #$80
:       bpl :+
        lda AN_YL,x
        ldy AN_YH,x
        jmp :++
:       lda RR+2
        ldy RR+3
:       cmp #<342
        tya
        sbc #>342
        bvc :+
        eor #$80
:       bpl @gone
        lda RR+6                ; max bottom > 0
        ldy RR+7
        jsr POSR
        bcs @next
        jsr ANRECT2
        lda RR+14
        ldy RR+15
        jsr POSR
        bcs @next
@gone:  ldx AN_I                ; tickStamp := TickCount + delay; unSeen
        clc
        lda GTICK
        adc AN_DLL
        sta AN_TSL,x
        lda GTICK+1
        adc AN_DLH
        sta AN_TSH,x
        lda #1
        sta AN_UNS,x
@next:  ldx AN_I
        inx
        jmp @n

; A/Y (16 bit) > 0 -> C=1
POSR:   cpy #$80
        bcs @no
        cpy #0
        bne @yes
        cmp #0
        beq @no
@yes:   sec
        rts
@no:    clc
        rts

; A = signed byte -> A = low, Y = high (sign extension)
SEXT:   ldy #0
        cmp #$80
        bcc :+
        dey
:       rts

; X = enemy -> RR (or RR+8 via ANRECT2) = its destRect: left, top, right, bottom
ANRECT: ldy #0
        beq ANR
ANRECT2: ldy #8
ANR:    lda AN_XL,x
        sta RR,y
        clc
        lda AN_KIND             ; width: dart 64, copter / balloon 32
        bne :+
        lda #64
        bne :++
:       lda #32
:       adc AN_XL,x
        sta RR+4,y
        lda AN_XH,x
        sta RR+1,y
        adc #0
        sta RR+5,y
        lda AN_YL,x
        sta RR+2,y
        clc
        lda AN_KIND             ; height: dart 22, others 32
        bne :+
        lda #22
        bne :++
:       lda #32
:       adc AN_YL,x
        sta RR+6,y
        lda AN_YH,x
        sta RR+3,y
        adc #0
        sta RR+7,y
        rts

; RR (A) and RR+8 (B) overlap (SectRect not empty, as RectLap): C=1.  Signed.
OVERLAP:
        ldx #3
@k:     ldy OVQ,x
        lda RR,y
        sta CYW
        lda RR+1,y
        sta CYW+1
        ldy OVP,x
        lda RR,y
        cmp CYW
        lda RR+1,y
        sbc CYW+1
        bvc :+
        eor #$80
:       bpl @no
        dex
        bpl @k
        sec
        rts
@no:    clc
        rts
OVP:    .byte 0, 8, 2, 10       ; A.left < B.right, B.left < A.right,
OVQ:    .byte 12, 4, 14, 6      ; A.top < B.bottom, B.top < A.bottom

; SearchRects: the glider's hotRect on an enemy -> BiteIt (the first one only)
AN_HIT:
        ldx #7                  ; RR+8 = hotRect
:       lda HOTL,x
        sta RR+8,x
        dex
        bpl :-
        ldx #0
@n:     cpx AN_N
        beq @rts
        lda AN_UNS,x
        bne @next
        stx AN_I
        jsr ANRECT
        jsr OVERLAP
        bcc :+
        jmp CRASH               ; BiteIt; Leave
:       ldx AN_I
@next:  inx
        bne @n
@rts:   rts

; HandleBand: the band (dest, after its move) on an enemy not already hit: crushed,
; falls (horiOff 0, vertOff 12), suppScore + 100 * (3 - kind)
AN_BAND:
        lda BANDX               ; RR+8 = band dest: 16 x 7
        sta RR+8
        clc
        adc #16
        sta RR+12
        lda BANDX+1
        sta RR+9
        adc #0
        sta RR+13
        lda BANDY
        sta RR+10
        clc
        adc #7
        sta RR+14
        lda BANDY+1
        sta RR+11
        adc #0
        sta RR+15
        ldx #0
@n:     cpx AN_N
        beq @rts
        stx AN_I
        lda AN_UNS,x
        bne @next
        lda AN_VO,x
        cmp #12
        beq @next
        jsr ANRECT
        jsr OVERLAP
        bcc @next
        ldx AN_I
        lda #$FF
        sta AN_PH,x
        lda #0
        sta AN_HO,x
        lda #12
        sta AN_VO,x
        ldy AN_KIND             ; Glider Crunch (dart, copter), Pop! (balloon)
        SOUNDY ANSND
        jsr ROLLSTART           ; StartScoreRolling
        lda #3
        sec
        sbc AN_KIND
        tax
        clc
        lda SUPP
        adc HUNLO,x
        sta SUPP
        lda SUPP+1
        adc HUNHI,x
        sta SUPP+1
        bcc @next
        inc SUPP+2
@next:  ldx AN_I
        inx
        bne @n
@rts:   jmp ANLIST
ANSND:  SOUNDBYTE 6
        SOUNDBYTE 6
        SOUNDBYTE 19
HUNLO:  .byte <0, <100, <200, <300
HUNHI:  .byte >0, >100, >200, >300

; DA_FRAME for the platform
ANLIST:
        ldx #0
@n:     cpx AN_N
        beq @rts
        lda #$FF
        ldy AN_UNS,x
        bne @set
        lda AN_KIND
        beq @dart
        cmp #1
        beq @cop
        lda AN_PH,x             ; balloon
        bmi :+
        tay
        lda BALPIC,y
        bpl @set
:       lda #3
        bne @set
@cop:   lda AN_PH,x
        bpl @set
        lda AN_XL,x             ; crushed: 8 / 9 by x & 4
        and #4
        lsr
        lsr
        ora #8
        bne @set
@dart:  lda AN_PH,x
        bpl :+
        lda #1
        bne @set
:       lda #0
@set:   sta DA_FRAME,x
        inx
        bne @n
@rts:   rts
BALPIC: .byte 0, 0, 1, 1, 2, 2, 1, 1
.endif
