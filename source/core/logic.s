; ===================================================================== logic (shared core)
; ===================================================================== game logic
; Coordinate (G-PlayActive.p 2638), one pass
LOGIC:
        lda #2                  ; liftAmount := 2
        sta LIFT
        lda BINFLIP             ; binaryFlip := binaryFlip xor 1
        eor #1
        sta BINFLIP
        clc                     ; (TickCount: the Mac's loop takes 2 ticks)
        lda GTICK
        adc #2
        sta GTICK
        bcc :+
        inc GTICK+1
:       FARCALL HANDLEBAND      ; if (bandBorne) then HandleBand
        lda MODE
        bne @special
        jsr SEARCH
        jsr GETINPUT
        FARCALL PUSHIT          ; (FireBand, then PushIt)
        jsr MOVEGLIDER
        FARCALL LOGICEND
        rts
@special:
        jsr DOSPECIAL
        FARCALL LOGICEND
        rts

; GetInput, holdKey (G-PlayActive.p 762)
GETINPUT:
        lda KEYS_NOW
        lsr
        bcc @nl
        lda #<-5                ; left key
        sta FORVEL
        lda ISRIGHT
        beq :+
        lda #0
        sta ISFWD
        lda #1
        sta SRCNUM
        rts
:       lda #1
        sta ISFWD
        lda #2
        sta SRCNUM
        rts
@nl:    lsr
        bcc @none
        lda #5                  ; right key
        sta FORVEL
        lda ISRIGHT
        beq :+
        lda #1
        sta ISFWD
        lda #0
        sta SRCNUM
        rts
:       lda #0
        sta ISFWD
        lda #3
        sta SRCNUM
        rts
@none:  lda #1
        sta ISFWD
        lda #0
        sta FORVEL
        jmp FWDSRC

; MoveGlider (G-PlayActive.p 1114)
MOVEGLIDER:
        lda WINOPEN             ; an open window blows the glider about
        beq :+
        FARCALL WINDRIFT
:       inc LIFT                ; gravity
        lda SLIDING             ; sliding: liftAmount := 0, no vertical move
        beq @fall
        lda #0
        sta LIFT
        sta SLIDING
        beq @fwd
@fall:  ldy #0
        lda LIFT
        bpl :+
        dey
:       clc
        adc GY
        sta GY
        tya
        adc GY+1
        sta GY+1
@fwd:   clc
        lda FORVEL
        adc SHIFT
        sta FORVEL
        ; fall into ADDGX
; GX += signed A
ADDGX:  ldy #0
        cmp #$80
        bcc :+
        dey
:       clc
        adc GX
        sta GX
        tya
        adc GX+1
        sta GX+1
        rts

; SearchRects (G-PlayActive.p 573)
SEARCH:
        lda #0
        sta ROOMCHG
        ; hotRect := touchRect = dest inset 10 (left/right), 5 (top/bottom)
        clc
        lda GX
        adc #10
        sta HOTL
        lda GX+1
        adc #0
        sta HOTL+1
        clc
        lda GX
        adc #38
        sta HOTR
        lda GX+1
        adc #0
        sta HOTR+1
        clc
        lda GY
        adc #5
        sta HOTT
        lda GY+1
        adc #0
        sta HOTT+1
        clc
        lda GY
        adc #15
        sta HOTB
        lda GY+1
        adc #0
        sta HOTB+1
        ; right edge
        lda RECORD+R_RIGHTOPEN
        beq @rclosed
        lda #<500               ; destRect.left > 500 -> next room
        cmp GX
        lda #>500
        sbc GX+1
        bvc :+
        eor #$80
:       bpl @left
        jmp ADVANCE
@rclosed:
        lda #<(512-48)          ; destRect.right > 512 -> pushed back
        cmp GX
        lda #>(512-48)
        sbc GX+1
        bvc :+
        eor #$80
:       bpl @left
        lda #<(512-48)
        sta GX
        lda #>(512-48)
        sta GX+1
@left:  lda RECORD+R_LEFTOPEN
        beq @lclosed
        lda GX                  ; destRect.right < 12  <=>  left < -36
        cmp #<-36
        lda GX+1
        sbc #>-36
        bvc :+
        eor #$80
:       bpl @floor
        jmp RETREAT
@lclosed:
        lda GX+1
        bpl @floor
        lda #0
        sta GX
        sta GX+1
@floor: lda #<(FLOORLIM-20)     ; destRect.bottom > kFloorLimit -> BiteIt
        cmp GY
        lda #>(FLOORLIM-20)
        sbc GY+1
        bvc :+
        eor #$80
:       bpl :+
        jsr CRASH
:       lda #0
        sta SHIFT
        ; events
        lda #0
        sta T6
@ev:    lda T6
        cmp NEV
        bcs @done
        cmp #16
        bcs @done
        jsr EVPTR               ; X = offset of event T6 in RECORD
        lda RECORD+R_EV,x
        beq @next
        ; hot.left < ev.right
        lda HOTL
        cmp RECORD+R_EV+6,x
        lda HOTL+1
        sbc RECORD+R_EV+7,x
        bvc :+
        eor #$80
:       bpl @next
        ; ev.left < hot.right
        lda RECORD+R_EV+2,x
        cmp HOTR
        lda RECORD+R_EV+3,x
        sbc HOTR+1
        bvc :+
        eor #$80
:       bpl @next
        ; hot.top < ev.bottom
        lda HOTT
        cmp RECORD+R_EV+8,x
        lda HOTT+1
        sbc RECORD+R_EV+9,x
        bvc :+
        eor #$80
:       bpl @next
        ; ev.top < hot.bottom
        lda RECORD+R_EV+4,x
        cmp HOTB
        lda RECORD+R_EV+5,x
        sbc HOTB+1
        bvc :+
        eor #$80
:       bpl @next
        jsr COLLISION
        lda ROOMCHG             ; the room changed: hotRect := nullRect
        bne @done
@next:  inc T6
        jmp @ev
@done:  lda ROOMCHG             ; (room changed: hotRect is nullRect)
        bne :+
        FARCALL ANHIT           ; the enemies
:       rts

EVPTR:  lda T6                  ; X = T6 * 12
        asl
        asl
        sta T0
        asl
        clc
        adc T0
        tax
        rts

; Collision (G-PlayActive.p 137), X = event offset
COLLISION:
        lda RECORD+R_EV,x
        cmp #E_CRASH
        bne :+
        jmp CRASH
:
        cmp #E_LIFT
        bne :+
        lda AIROUT
        bne @rts
        lda #<-7
        sta LIFT
@rts:   rts
:       cmp #E_DROP
        bne :+
        lda AIROUT
        bne @rts
        lda #7
        sta LIFT
        rts
:       cmp #E_MOVE
        bne :+
        lda RECORD+R_EV+10,x
        pha
        lda RECORD+R_EV+11,x
        tax
        pla
        jmp TRANSPORT
:       cmp #E_TURNL
        bne :+
        lda #<-7
        sta SHIFT
        lda MODE
        bne @rts
        lda ISRIGHT
        beq @rts
        lda #M_RT2LF
        sta MODE
        rts
:       cmp #E_TURNR
        bne :+
        lda #7
        sta SHIFT
        lda MODE
        bne @rts
        lda ISRIGHT
        bne @rts
        lda #M_LF2RT
        sta MODE
        rts
:       cmp #E_ASCEND
        bne :+
        lda #M_ASCEND
        sta MODE
        lda RECORD+R_EV+10,x
        pha
        lda RECORD+R_EV+11,x
        tax
        pla
        jmp UPFLIGHT
:       cmp #E_DESCEND
        bne @far
        lda #M_DESCEND
        sta MODE
        lda RECORD+R_EV+10,x
        pha
        lda RECORD+R_EV+11,x
        tax
        pla
        jmp DOWNFLIGHT
@far:   FARCALL COLLIDE2        ; pickups, switches, hazards (pickups.s, cycles.s)
        rts

; crashIt / BiteIt: fade out
CRASH:  SOUND 1                 ; Awww (CRASH2: no sound of its own: the zap)
CRASH2: lda #M_FADEOUT
        sta MODE
        lda #0
        ldx ISFWD
        bne :+
        lda #2
:       sta SRCNUM
        rts

; DoSpecial (G-PlayActive.p 2381)
DOSPECIAL:
        lda MODE
        cmp #M_FADEIN
        bne @fo
        inc PHASE
        lda PHASE
        cmp #17
        bcc @rts
        jsr FWDSRC
        lda #0
        sta PHASE
        sta MODE
@rts:   rts
@fo:    cmp #M_FADEOUT
        bne @turn
        inc PHASE
        jsr FWDSRC
        lda PHASE
        cmp #17
        bcc @rts
        jmp OFFAMORTAL
@turn:  cmp #M_RT2LF
        beq :+
        cmp #M_LF2RT
        bne @asc
:       inc PHASE
        lda PHASE
        cmp #12
        bcc @srch
        lda MODE                ; turn finished: isRight := (mode = turnLf2Rt)
        cmp #M_LF2RT
        lda #0
        sta PHASE
        sta MODE
        sta SHIFT
        rol                     ; C from the compare
        sta ISRIGHT
@srch:  jsr SEARCH
        lda SHIFT
        jmp ADDGX
@asc:   cmp #M_ASCEND
        bne @desc
        lda #<-2
        jsr ADDGX
        sec
        lda GY
        sbc #6
        sta GY
        bcs :+
        dec GY+1
:       lda GY                  ; top < 220 -> normal
        cmp #220
        lda GY+1
        sbc #0
        bvc :+
        eor #$80
:       bpl @rts2
        lda #0
        sta MODE
        sta PHASE
@rts2:  rts
@desc:  cmp #M_DESCEND
        beq :+
        jmp BURNSHRED
:
        lda #2
        jsr ADDGX
        clc
        lda GY
        adc #6
        sta GY
        bcc :+
        inc GY+1
:       lda #120                ; top > 120 -> normal
        cmp GY
        lda #0
        sbc GY+1
        bvc :+
        eor #$80
:       bpl @rts2
        lda #0
        sta MODE
        sta PHASE
        rts

; DoSpecial burning / shredding (G-PlayActive.p 2381)
BURNSHRED:
        cmp #M_BURN
        bne @shred
        lda #1                  ; phase := 1 - phase
        sec
        sbc PHASE
        sta PHASE
        clc                     ; srcNum := 24 + phase (right) / 26 + phase, forVel +-1
        adc #24
        ldx #1
        ldy ISRIGHT
        bne :+
        adc #2
        ldx #<-1
:       sta SRCNUM
        stx FORVEL
        jsr SEARCH
        jsr MOVEGLIDER
        sec                     ; TickCount > timeStamp -> fade out (the 16-bit difference's sign: GTICK wraps)
        lda BURNT
        sbc GTICK
        lda BURNT+1
        sbc GTICK+1
        bpl @rts
        SOUND 1
        lda #M_FADEOUT
        sta MODE
        lda #0
        sta PHASE
        clc                     ; destRect.top := destRect.bottom - 20 (bottom = top + 36)
        lda GY
        adc #16
        sta GY
        bcc :+
        inc GY+1
:       lda #0
        ldx ISFWD
        bne :+
        lda #2
:       sta SRCNUM
@rts:   rts
@shred: cmp #M_SHRED
        bne @rts
        lda PHASE
        bne @drop
        inc SHREDH              ; the shredded glider comes out a line at a time
        lda SHREDH
        cmp #36
        bcc @rts
        lda #1
        sta PHASE
        rts
@drop:  clc                     ; then falls 8 a time; off the bottom: OffAMortal
        lda GY
        adc #8
        sta GY
        bcc :+
        inc GY+1
:       lda #<342
        cmp GY
        lda #>342
        sbc GY+1
        bcs @rts
        lda #0
        sta PHASE
        jmp OFFAMORTAL
