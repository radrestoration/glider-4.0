; ===================================================================== cycle objects (core)
; MoveCycleObs (G-PlayActive.p 1250) and the Frame*/Ready* set-ups in ExtractEventRects
; (G-PlayUtils.p 1532): candle flames, outlets, grease, drips, toast, ball, fish, tea
; kettle.  Their collision effects (burnIt, zapIt, spillIt, slideIt, steamIt, toggleIt)
; are here too.  Data: the room's cycle block in the group file (tools/make_data.py
; cycles()), right after its item block.
;
; Time: the Mac compares TickCount (60/s, +2 per game loop); GTICK does the same, +2 per
; update.  binaryFlip toggles every update (BINFLIP).
;
; For the platform, after every update: DR_FRAME[slot] = picture (0-based within the
; kind's pictures, see FRAMEOF; $FF = nothing), DR_X/DR_Y = where, DR_CT/DR_CB = lines
; it may cover (the toast is clipped to above its toaster).  CYBLK = the cycle block
; (platform data offset at +1).  The grease spill line goes into the clean room
; (HAL_REFRESH), as the Mac draws it into offVirginMap.
; Not yet: the glider's burning and shredding pictures (GLIDERIMG shows the normal one),
; sounds.

CY_MAX  = 14
CY_REC  = 18                    ; bytes per cycle object in the block

; Mac objectIs codes
K_CANDLE = 11
K_GREASE = 18
K_OUTLET = 25
K_SHREDR = 27
K_LFTFAN = 12
K_RITFAN = 13
K_DRIP  = 32
K_TOAST = 33
K_BALL  = 34
K_FISH  = 35
K_TEA   = 36

.segment "FARBSS"
CY_KIND: .res CY_MAX
CY_TIED: .res CY_MAX            ; event index
CY_IMG: .res CY_MAX             ; srcRect number (accel / phase / position)
CY_POSL: .res CY_MAX
CY_POSH: .res CY_MAX
CY_VELL: .res CY_MAX
CY_VELH: .res CY_MAX
CY_RSTL: .res CY_MAX            ; reset
CY_RSTH: .res CY_MAX
CY_EXL: .res CY_MAX             ; outlet: reset ticks; toast/fish: extra; tea: amount;
CY_EXH: .res CY_MAX             ;   grease: amount (spill end)
CY_P2L: .res CY_MAX             ; grease: bottom; drip: holdRect.bottom
CY_P2H: .res CY_MAX
CY_P3L: .res CY_MAX             ; grease: right; drip: holdRect height
CY_P3H: .res CY_MAX
CY_XL:  .res CY_MAX             ; where candle / outlet / grease pictures go
CY_XH:  .res CY_MAX
CY_YL:  .res CY_MAX
CY_YH:  .res CY_MAX
CY_CTL: .res CY_MAX             ; toast clip
CY_CTH: .res CY_MAX
CY_CBL: .res CY_MAX
CY_CBH: .res CY_MAX
TOGGLED: .res 80                ; power switch: objects switched (16 bits per room)
TOGTIME: .res 32                ; eventKind[who, 2] of each power switch
CYI:    .res 1
CYW:    .res 2                  ; scratch

.bss
CY_N:   .res 1
CYBLK:  .res 2
DR_FRAME: .res CY_MAX
DR_XL:  .res CY_MAX
DR_XH:  .res CY_MAX
DR_YL:  .res CY_MAX
DR_YH:  .res CY_MAX
DR_CTL: .res CY_MAX
DR_CTH: .res CY_MAX
DR_CBL: .res CY_MAX
DR_CBH: .res CY_MAX

.segment "FARCODE"

BUILDCODE
; ---------------------------------------------------------------- set-up (room build)
; after the record and the room's art: read the cycle block (LOADBUF, the group file)
CYINIT_R:
        SOUNDROOM               ; (C64: the room file's sound window)
        lda #0
        sta BANDON              ; bandBorne := FALSE (ExtractEventRects)
        sta FLTT                ; floatPoints.out := FALSE
        sta WINOPEN
        sta MIRROR
        sta CY_N
        sta CYBLK+1
        ldx ROOM
        lda ROOMBG-1,x          ; no art: no item / cycle block
        cmp #$FF
        bne :+
        rts
:       clc                     ; block = LOADBUF + items offset + items length
        lda RECORD+R_ITEMS
        adc RECORD+R_ITEMS+3
        sta SRC
        lda RECORD+R_ITEMS+1
        adc RECORD+R_ITEMS+4
        sta SRC+1
        clc
        lda SRC
        adc #<LOADBUF
        sta SRC
        sta CYBLK
        lda SRC+1
        adc #>LOADBUF
        sta SRC+1
        sta CYBLK+1
        ldy #0
        lda (SRC),y
        sta CY_N
        ldy #3                  ; flags: bit 0 a window is open, bit 1 a mirror (and its rectangle)
        lda (SRC),y
        pha
        and #1
        sta WINOPEN
        pla
        lsr
        pha
        and #1
        sta MIRROR
        pla
        lsr
        and #1
        STORMFLAG               ; (BBC: sta HASWIN: the room has a window)
        ldy #11
:       lda (SRC),y
        sta MIRL-4,y
        dey
        cpy #3
        bne :-
        lda #12
        jsr ADDSRC
        jsr TOGGLEIN            ; power switches already used in this room
        ldx #0
@obj:   cpx CY_N
        bne :+
        jmp @done
:       stx CYI
        ldy #0
        lda (SRC),y
        sta CY_KIND,x
        iny
        lda (SRC),y
        sta CY_TIED,x
        iny
        lda (SRC),y
        sta CYW                 ; isOn
        ldy #4
        lda (SRC),y
        sta CY_XL,x
        iny
        lda (SRC),y
        sta CY_XH,x
        iny
        lda (SRC),y
        sta CY_YL,x
        iny
        lda (SRC),y
        sta CY_YH,x
        iny
        lda (SRC),y             ; p1 -> EX
        sta CY_EXL,x
        iny
        lda (SRC),y
        sta CY_EXH,x
        iny
        lda (SRC),y             ; p2
        sta CY_P2L,x
        iny
        lda (SRC),y
        sta CY_P2H,x
        iny
        lda (SRC),y             ; p3
        sta CY_P3L,x
        iny
        lda (SRC),y
        sta CY_P3H,x
        iny
        lda (SRC),y             ; p4, p5: toast clip
        sta CY_CTL,x
        iny
        lda (SRC),y
        sta CY_CTH,x
        iny
        lda (SRC),y
        sta CY_CBL,x
        iny
        lda (SRC),y
        sta CY_CBH,x
        lda #0
        sta CY_VELL,x
        sta CY_VELH,x
        lda CY_KIND,x
        jsr CYSETUP
        lda #CY_REC
        jsr ADDSRC
        ldx CYI
        inx
        jmp @obj
@done:  STORMSTART              ; (BBC: the lightning's first flash)
        jmp CYDRAWLIST

; X = slot, A = kind: the kind's starting state
CYSETUP:
        cmp #K_CANDLE
        bne :+
        lda #3                  ; position := Randomize(3) + 48
        jsr RANDOMIZE
        clc
        adc #48
        ldx CYI
        sta CY_IMG,x
        rts
:       cmp #K_OUTLET
        bne :+
        lda #25                 ; accel := 25, position := TickCount
        sta CY_IMG,x
        lda GTICK
        sta CY_POSL,x
        lda GTICK+1
        sta CY_POSH,x
        rts
:       cmp #K_GREASE
        bne @drip
        lda CY_TIED,x           ; spilled before in this game (isOn := FALSE kept)?
        clc
        adc #1
        jsr ISCOLLECTED
        php
        ldx CYI
        plp
        beq :+
        jsr @spilt              ; as SetUpGrease's spilled case:
        ldx CYI
        jsr GREASESPILT         ; eventRect = right, bottom - 5, amount, bottom
        ldx CYI
        jsr EVX
        lda CY_EXL,x
        sta RECORD+R_EV+6,y
        lda CY_EXH,x
        sta RECORD+R_EV+7,y
        lda #E_SLIDE
        sta RECORD+R_EV,y
        jmp GREASELINE          ; the line was in the clean room on the Mac
:       lda CYW
        beq @spilt
        lda #18                 ; standing: accel := grease, velocity := right
        sta CY_IMG,x
        lda #0
        sta CY_RSTL,x
        sta CY_RSTH,x
        lda CY_P3L,x
        sta CY_VELL,x
        lda CY_P3H,x
        sta CY_VELH,x
        jmp @gpos
@spilt: lda #59                 ; spilt: accel := 59, reset := 999, velocity := amount
        sta CY_IMG,x
        lda #<999
        sta CY_RSTL,x
        lda #>999
        sta CY_RSTH,x
        lda CY_EXL,x
        sta CY_VELL,x
        lda CY_EXH,x
        sta CY_VELH,x
@gpos:  lda CY_EXL,x            ; position := amount
        sta CY_POSL,x
        lda CY_EXH,x
        sta CY_POSH,x
        rts
@drip:  cmp #K_DRIP
        bne @bounce
        lda #53                 ; phase := 53, position := holdRect.bottom * 32
        sta CY_IMG,x
        lda CY_EXL,x            ; reset := amount * 32 (p1)
        sta CY_RSTL,x
        lda CY_EXH,x
        sta CY_RSTH,x
        jmp DRIPHOME
@bounce:
        cmp #K_TEA
        beq @tea
        ldy #34                 ; ball / toast (phase 60) / fish (phase 69)
        cmp #K_TOAST
        bne :+
        ldy #60
:       cmp #K_FISH
        bne :+
        ldy #69
:       tya
        sta CY_IMG,x
        lda CY_EXL,x            ; position := reset (p1), velocity := p2
        sta CY_RSTL,x
        sta CY_POSL,x
        lda CY_EXH,x
        sta CY_RSTH,x
        sta CY_POSH,x
        lda CY_P2L,x
        sta CY_VELL,x
        lda CY_P2H,x
        sta CY_VELH,x
        lda CY_P3L,x            ; toast / fish: extra stays in EX
        sta CY_EXL,x
        lda CY_P3H,x
        sta CY_EXH,x
        rts
@tea:   lda #0                  ; phase 0, reset := position + Randomize(120)
        sta CY_IMG,x
        lda #120
        jsr RANDOMIZE
        ldx CYI
        clc
        adc CY_EXL,x
        sta CY_RSTL,x
        lda CY_EXH,x
        adc #0
        sta CY_RSTH,x
        rts

ENDBUILDCODE
; drip back at its tap: position := holdRect.bottom * 32, eventRect := holdRect
DRIPHOME:
        lda CY_P2L,x
        sta CYW
        lda CY_P2H,x
        ldy #5
:       asl CYW
        rol
        dey
        bne :-
        sta CY_POSH,x
        lda CYW
        sta CY_POSL,x
        jsr EVX                 ; Y = event offset
        lda CY_YL,x             ; top
        sta RECORD+R_EV+4,y
        lda CY_YH,x
        sta RECORD+R_EV+5,y
        lda CY_P2L,x            ; bottom
        sta RECORD+R_EV+8,y
        lda CY_P2H,x
        sta RECORD+R_EV+9,y
        rts

; X = slot -> Y = its event's offset in RECORD (tied * 12)
EVX:    ldy CY_TIED,x
        lda EV12,y
        tay
        rts
EV12:   .repeat 16, I
        .byte I*12
        .endrepeat

; ---------------------------------------------------------------- every update
CYMOVE:
        ldx #0
@n:     cpx CY_N
        bne :+
        jmp CYDRAWLIST
:       stx CYI
        lda CY_KIND,x
        cmp #K_CANDLE
        bne :+
        inc CY_IMG,x            ; position: 48, 49, 50, 48, ...
        lda CY_IMG,x
        cmp #51
        bcc @next
        lda #48
        sta CY_IMG,x
        bne @next
:       cmp #K_OUTLET
        bne :+
        jsr MOVEOUTLET
        jmp @next
:       cmp #K_GREASE
        bne :+
        jsr MOVEGREASE
        jmp @next
:       cmp #K_DRIP
        bne :+
        jsr MOVEDRIP
        jmp @next
:       cmp #K_TOAST
        bne :+
        jsr MOVETOAST
        jmp @next
:       cmp #K_BALL
        bne :+
        jsr FALL
        bcc @nb
        SOUND 4                 ; Bounce
@nb:    jsr BOUNCE
        jmp @next
:       cmp #K_FISH
        bne :+
        jsr MOVEFISH
        jmp @next
:       cmp #K_TEA
        bne @next
        jsr MOVETEA
@next:  ldx CYI
        inx
        jmp @n

; TickCount > (CYW) ?  C=1 if so (signed 16-bit difference)
TICKPAST:                       ; C = 1: TickCount > CYW, i.e. CYW - GTICK < 0 as a 16-bit difference (GTICK wraps:
        sec                     ;   a true signed compare of the two - as this was until 2026-12-01 - stopped kettles,
        lda CYW                 ;   outlets ... from 11 minutes into a game, until GTICK came round again)
        sbc GTICK
        lda CYW+1
        sbc GTICK+1
        asl                     ; C = the difference's sign
        rts

MOVEOUTLET:
        jsr EVX
        lda CY_IMG,x
        cmp #25
        bne @zap
        lda CY_POSL,x           ; waiting: TickCount > position -> zap
        sta CYW
        lda CY_POSH,x
        sta CYW+1
        jsr TICKPAST
        bcc @rts
        lda GTICK
        sta CY_POSL,x
        lda GTICK+1
        sta CY_POSH,x
        SOUND 24                ; Zap
        lda #1                  ; eventKind[tiedTo, 1] := 1
        sta RECORD+R_EV+10,y
        jmp @flip
@zap:   clc                     ; zapping: TickCount > position + 60 -> stop
        lda CY_POSL,x
        adc #60
        sta CYW
        lda CY_POSH,x
        adc #0
        sta CYW+1
        jsr TICKPAST
        bcc @flip
        lda #25
        sta CY_IMG,x
        clc                     ; position := TickCount + reset
        lda GTICK
        adc CY_EXL,x
        sta CY_POSL,x
        lda GTICK+1
        adc CY_EXH,x
        sta CY_POSH,x
        lda #0
        sta RECORD+R_EV+10,y
@rts:   rts
@flip:  lda BINFLIP             ; accel := binaryFlip + 51
        clc
        adc #51
        sta CY_IMG,x
        rts

MOVEGREASE:
        jsr EVX
        lda RECORD+R_EV,y       ; spillIt set it to ignoreIt: start sliding
        bne @run
        SOUND 14                ; Grease Spill
        lda #E_SLIDE
        sta RECORD+R_EV,y
        lda #1
        sta CY_RSTL,x
        lda #0
        sta CY_RSTH,x
        rts
@run:   lda CY_RSTH,x           ; reset <> 0 and reset <> 999
        bne @rts                ; (999: high byte 3; 1..5: high byte 0)
        lda CY_RSTL,x
        beq @rts
        inc CY_RSTL,x
        lda CY_RSTL,x
        cmp #5
        bcs @grow
        ldy #58                 ; accel := 58 while reset < 3, then 59
        cmp #3
        bcc :+
        ldy #59
:       tya
        sta CY_IMG,x
@rts:   rts
@grow:  lda #4                  ; (reset stays past 4)
        sta CY_RSTL,x
        inc CY_VELL,x           ; velocity += 1, eventRect.right += 1
        bne :+
        inc CY_VELH,x
:       lda RECORD+R_EV+6,y
        clc
        adc #1
        sta RECORD+R_EV+6,y
        bcc :+
        lda RECORD+R_EV+7,y
        adc #0
        sta RECORD+R_EV+7,y
:       jsr GREASELINE
        ldx CYI
        lda CY_POSL,x           ; velocity > position -> reset := 999
        cmp CY_VELL,x
        lda CY_POSH,x
        sbc CY_VELH,x
        bvc :+
        eor #$80
:       bpl @rts2
        lda #<999
        sta CY_RSTL,x
        lda #>999
        sta CY_RSTH,x
@rts2:  rts

; spillIt: eventRect.left := right, top := bottom - 5 (right, bottom stay); ignoreIt
; until MoveCycleObs turns it into slideIt; isOn := FALSE for the rest of the game
; X = slot
GREASESPILT:
        jsr EVX
        lda RECORD+R_EV+6,y
        sta RECORD+R_EV+2,y
        lda RECORD+R_EV+7,y
        sta RECORD+R_EV+3,y
        sec
        lda RECORD+R_EV+8,y
        sbc #5
        sta RECORD+R_EV+4,y
        lda RECORD+R_EV+9,y
        sbc #0
        sta RECORD+R_EV+5,y
        lda CY_TIED,x
        clc
        adc #1
        jmp COLLECTBIT

; the spill line: PenSize(2, 2), MoveTo(right, bottom - 2), LineTo(velocity, bottom - 2)
; -> pixels right .. velocity + 1, lines bottom - 2 and - 1 (if velocity > right + 1).
; X = slot.  Into the clean room (main RAM code), then HAL_REFRESH.
GREASELINE:
        sec                     ; velocity - (right + 1) > 0 ?
        lda CY_P3L,x
        adc #0                  ; (C=1: right + 1)
        sta CYW
        lda CY_P3H,x
        adc #0
        sta CYW+1
        lda CYW
        cmp CY_VELL,x
        lda CYW+1
        sbc CY_VELH,x
        bvc :+
        eor #$80
:       bpl @rts
        lda CY_P3L,x            ; LINE_X0 = right, LINE_X1 = velocity + 1, LINE_Y
        sta LINE_X0
        lda CY_P3H,x
        sta LINE_X0+1
        clc
        lda CY_VELL,x
        adc #1
        sta LINE_X1
        lda CY_VELH,x
        adc #0
        sta LINE_X1+1
        sec
        lda CY_P2L,x
        sbc #2
        sta LINE_Y
        lda CY_P2H,x
        sbc #0
        sta LINE_Y+1
        NEARCALL HLINE2
@rts:   rts

MOVEDRIP:
        lda CY_IMG,x
        cmp #57
        bcs @fall
        lda BINFLIP             ; forming: phase += 1 every other update
        beq @rts
        inc CY_IMG,x
        lda CY_IMG,x
        cmp #57
        bne @rts
        clc                     ; position += 160
        lda CY_POSL,x
        adc #160
        sta CY_POSL,x
        bcc @rts
        inc CY_POSH,x
@rts:   rts
@fall:  lda #12                 ; velocity += 12, position += velocity
        jsr ACCEL
        jsr OVERRESET
        bcc @move
        SOUND 7                 ; Drip
        lda #0                  ; landed: back to the tap
        sta CY_VELL,x
        sta CY_VELH,x
        jsr DRIPHOME
        ldx CYI
        lda #53
        sta CY_IMG,x
@move:  jmp MOVERECT

MOVETOAST:
        lda CY_IMG,x
        bne @fly
        jsr WAITED              ; in the toaster: TickCount > reset -> up again
        bcc @rts
        SOUND 23                ; Toast Launch
        lda #60
        sta CY_IMG,x
@rts:   rts
@fly:   lda BINFLIP             ; phase 60..65 on even updates
        bne :+
        inc CY_IMG,x
        lda CY_IMG,x
        cmp #66
        bcc :+
        lda #60
        sta CY_IMG,x
:       jsr FALL
        bcc :+
        SOUND 22                ; Toast Land
        lda #0                  ; landed: phase 0 (hidden), reset := TickCount + extra
        sta CY_IMG,x
:       jmp BOUNCE

MOVEFISH:
        lda CY_IMG,x
        bne @jump
        jsr WAITED
        bcc @rts
        lda #66
        sta CY_IMG,x
@rts:   rts
@jump:  ldy #69                 ; -16 < velocity < 16: 69, else 66 going up, 68 down
        lda CY_VELL,x
        clc
        adc #15
        lda CY_VELH,x
        adc #0
        bne :+
        lda CY_VELL,x
        clc
        adc #15
        cmp #31
        bcc @ph
:       ldy #66
        lda CY_VELH,x
        bmi @ph
        ldy #68
@ph:    tya
        sta CY_IMG,x
        jsr FALL
        bcc :+
        SOUND 7
        lda #0
        sta CY_IMG,x
:       jmp BOUNCE

; waiting (phase 0): TickCount > reset -> C=1, reset := position
WAITED: lda CY_RSTL,x
        sta CYW
        lda CY_RSTH,x
        sta CYW+1
        jsr TICKPAST
        bcc @rts
        lda CY_POSL,x
        sta CY_RSTL,x
        lda CY_POSH,x
        sta CY_RSTH,x
        sec
@rts:   rts

; velocity += 8, position += velocity; past reset: velocity := -velocity, position :=
; reset, C=1 (and for toast / fish reset := TickCount + extra - by the caller's kind)
FALL:   lda #8
        jsr ACCEL
        jsr OVERRESET
        bcc @rts
        sec                     ; velocity := -velocity
        lda #0
        sbc CY_VELL,x
        sta CY_VELL,x
        lda #0
        sbc CY_VELH,x
        sta CY_VELH,x
        lda CY_RSTL,x           ; position := reset
        sta CY_POSL,x
        lda CY_RSTH,x
        sta CY_POSH,x
        lda CY_KIND,x
        cmp #K_BALL
        beq @c
        clc                     ; toast / fish: reset := TickCount + extra
        lda GTICK
        adc CY_EXL,x
        sta CY_RSTL,x
        lda GTICK+1
        adc CY_EXH,x
        sta CY_RSTH,x
@c:     sec
@rts:   rts

; ball / toast / fish after FALL: the event rect follows position (MOVERECT)
BOUNCE: jmp MOVERECT

; A = acceleration: velocity += A, position += velocity
ACCEL:  clc
        adc CY_VELL,x
        sta CY_VELL,x
        lda CY_VELH,x
        adc #0
        sta CY_VELH,x
        clc
        lda CY_POSL,x
        adc CY_VELL,x
        sta CY_POSL,x
        lda CY_POSH,x
        adc CY_VELH,x
        sta CY_POSH,x
        rts

; C=1 if position > reset (signed)
OVERRESET:
        lda CY_RSTL,x
        cmp CY_POSL,x
        lda CY_RSTH,x
        sbc CY_POSH,x
        bvc :+
        eor #$80
:       asl
        rts

; diff := (position >> 5) - eventRect.bottom; eventRect top and bottom += diff
MOVERECT:
        lda CY_POSL,x
        sta CYW
        lda CY_POSH,x
        ldy #5
:       cmp #$80
        ror
        ror CYW
        dey
        bne :-
        sta CYW+1
        jsr EVX
        sec
        lda CYW
        sbc RECORD+R_EV+8,y
        sta CYW
        lda CYW+1
        sbc RECORD+R_EV+9,y
        sta CYW+1
        clc
        lda RECORD+R_EV+8,y
        adc CYW
        sta RECORD+R_EV+8,y
        lda RECORD+R_EV+9,y
        adc CYW+1
        sta RECORD+R_EV+9,y
        clc
        lda RECORD+R_EV+4,y
        adc CYW
        sta RECORD+R_EV+4,y
        lda RECORD+R_EV+5,y
        adc CYW+1
        sta RECORD+R_EV+5,y
        rts

MOVETEA:
        lda CY_RSTL,x
        sta CYW
        lda CY_RSTH,x
        sta CYW+1
        jsr TICKPAST
        bcc @rts
        SOUND 25                ; Teapot Whistle (each update of the steam: it plays once)
        jsr EVX
        lda #E_STEAM            ; eventKind := steamIt while phase 1..10
        sta RECORD+R_EV,y
        inc CY_IMG,x
        lda CY_IMG,x
        cmp #11
        bcc @rts
        lda #0
        sta CY_IMG,x
        sta RECORD+R_EV,y
        clc                     ; reset := TickCount + position
        lda GTICK
        adc CY_EXL,x
        sta CY_RSTL,x
        lda GTICK+1
        adc CY_EXH,x
        sta CY_RSTH,x
@rts:   rts

; ---------------------------------------------------------------- draw list
; DrawScene: candle at wholeRect, outlet / grease at wholeRect (accel), ball / drip /
; toast / fish at eventRect[tiedTo] (toast only when phase <> 0, fish 69 when phase 0)
CYDRAWLIST:
        ldx #0
@n:     cpx CY_N
        bne :+
        rts
:       lda #$00                ; no clip: 0 .. $7FFF
        sta DR_CTL,x
        sta DR_CTH,x
        lda #$FF
        sta DR_CBL,x
        lda #$7F
        sta DR_CBH,x
        lda CY_IMG,x
        ldy CY_KIND,x
        cpy #K_FISH
        bne :+
        cmp #0
        bne :+
        lda #69
:       jsr FRAMEOF
        sta DR_FRAME,x
        cmp #$FF
        beq @next
        lda CY_KIND,x
        cmp #K_CANDLE
        beq @fixed
        cmp #K_OUTLET
        beq @fixed
        cmp #K_GREASE
        beq @fixed
        jsr EVX                 ; at eventRect[tiedTo]
        lda RECORD+R_EV+2,y
        sta DR_XL,x
        lda RECORD+R_EV+3,y
        sta DR_XH,x
        lda RECORD+R_EV+4,y
        sta DR_YL,x
        lda RECORD+R_EV+5,y
        sta DR_YH,x
        lda CY_KIND,x
        cmp #K_TOAST
        bne @next
        lda CY_CTL,x            ; SetClip(toastRgn): amount .. toaster top
        sta DR_CTL,x
        lda CY_CTH,x
        sta DR_CTH,x
        lda CY_CBL,x
        sta DR_CBL,x
        lda CY_CBH,x
        sta DR_CBH,x
        jmp @next
@fixed: lda CY_XL,x
        sta DR_XL,x
        lda CY_XH,x
        sta DR_XH,x
        lda CY_YL,x
        sta DR_YL,x
        lda CY_YH,x
        sta DR_YH,x
@next:  inx
        jmp @n

; A = srcRect number, Y = kind -> A = picture number within the kind ($FF: none).
; Pictures per kind (bbc_assets.py CYCLE_PICS): candle 48-50, outlet 25 51 52,
; grease 18 58 59, drip 53-57, toast 60-65, ball 34, fish 66-69; tea none.
FRAMEOF:
        cpy #K_CANDLE
        bne :+
        sec
        sbc #48
        rts
:       cpy #K_OUTLET
        bne :+
        cmp #25
        beq @z
        sbc #50                 ; 51, 52 -> 1, 2 (C=1)
        rts
:       cpy #K_GREASE
        bne :+
        cmp #18
        beq @z
        sbc #57                 ; 58, 59 -> 1, 2
        rts
:       cpy #K_DRIP
        bne :+
        sec
        sbc #53
        rts
:       cpy #K_TOAST
        bne :+
        cmp #0
        beq @none
        sec
        sbc #60
        rts
:       cpy #K_BALL
        beq @z
        cpy #K_FISH
        bne @none
        sec
        sbc #66
        rts
@z:     lda #0
        rts
@none:  lda #$FF
        rts

; ---------------------------------------------------------------- collisions
; X = event offset, T6 = event index, A = effect: burnIt, zapIt, slideIt, spillIt,
; steamIt, toggleIt (called from COLLIDE2)
COLLIDE3:
        cmp #E_BURN
        bne @zap
        lda #<-7                ; liftAmount := -7
        sta LIFT
        lda MODE                ; lifeNormal and destRect.bottom > eventKind[who, 1]
        bne @rts
        clc
        lda GY
        adc #20
        sta CYW
        lda GY+1
        adc #0
        sta CYW+1
        lda RECORD+R_EV+10,x
        cmp CYW
        lda RECORD+R_EV+11,x
        sbc CYW+1
        bvc :+
        eor #$80
:       bpl @rts
        lda #0                  ; burning: phase 1 if facing right
        ldy ISRIGHT
        beq :+
        lda #1
:       sta PHASE
        SOUND 8                 ; Yeow!
        lda #M_BURN
        sta MODE
        clc                     ; timeStamp := TickCount + 300
        lda GTICK
        adc #<300
        sta BURNT
        lda GTICK+1
        adc #>300
        sta BURNT+1
        sec                     ; destRect.top := destRect.bottom - 36
        lda GY
        sbc #16
        sta GY
        bcs @rts
        dec GY+1
@rts:   rts
@zap:   cmp #E_ZAP
        bne @slide
        lda RECORD+R_EV+10,x    ; only while it sparks
        ora RECORD+R_EV+11,x
        beq @rts
        SOUND 24
        jmp CRASH2
@slide: cmp #E_SLIDE
        bne @spill
        sec                     ; tempInt := eventRect.top - touchRect.bottom + 1
        lda RECORD+R_EV+4,x     ;   touchRect.bottom = destRect.top + 15
        sbc GY
        sta CYW
        lda RECORD+R_EV+5,x
        sbc GY+1
        sta CYW+1
        sec
        lda CYW
        sbc #14
        sta CYW
        lda CYW+1
        sbc #0
        sta CYW+1
        clc
        lda GY
        adc CYW
        sta GY
        lda GY+1
        adc CYW+1
        sta GY+1
        lda #1
        sta SLIDING
        rts
@spill: cmp #E_SPILL
        bne @steam
        lda #0                  ; eventKind := ignoreIt
        sta RECORD+R_EV,x
        jsr CYOFEVENT           ; the grease's slot -> X
        bcc @rts2
        jmp GREASESPILT
@steam: cmp #E_STEAM
        bne @toggle
        lda #<-7
        sta LIFT
        sta SHIFT
@rts2:  rts
@toggle:
        cmp #E_TOGGLE
        bne @shred
        jmp TOGGLEIT
@shred: cmp #E_SHRED
        beq @doshred
.ifdef HAS_SOUND
        cmp #E_PLAY             ; playIt: the guitar sounds, at most every 120 ticks
        bne @rts2
        lda RECORD+R_EV+10,x
        sta CYW
        lda RECORD+R_EV+11,x
        sta CYW+1
        jsr TICKPAST
        bcc @rts2
        SOUND 15                ; Guitar Strum
        clc
        lda GTICK
        adc #120
        sta RECORD+R_EV+10,x
        lda GTICK+1
        adc #0
        sta RECORD+R_EV+11,x
.endif
@rts3:  rts
@doshred:
        SOUND 20                ; Shred (only the start: the Mac starts it every update of the shredding)
        lda #M_SHRED            ; shredIt: destRect.top := eventRect.bottom, height 0,
        sta MODE                ;   left := eventRect.left + 12, phase 0
        lda RECORD+R_EV+8,x
        sta GY
        lda RECORD+R_EV+9,x
        sta GY+1
        clc
        lda RECORD+R_EV+2,x
        adc #12
        sta GX
        lda RECORD+R_EV+3,x
        adc #0
        sta GX+1
        lda #0
        sta SHREDH
        sta PHASE
        rts

; T6 = event index -> X = the cycle slot tied to it, C=1 (C=0: none)
CYOFEVENT:
        ldx #0
:       cpx CY_N
        beq @no
        lda CY_TIED,x
        cmp T6
        beq @yes
        inx
        bne :-
@no:    clc
        rts
@yes:   stx CYI
        sec
        rts

; toggleIt: every 90 ticks at most, switch the linked object (fan, shredder)
TOGGLEIT:
        lda T6
        asl
        tay
        lda TOGTIME,y
        sta CYW
        lda TOGTIME+1,y
        sta CYW+1
        jsr TICKPAST
        bcs :+
@no:    rts
:       clc                     ; eventKind[who, 2] := TickCount + 90
        lda GTICK
        adc #90
        sta TOGTIME,y
        lda GTICK+1
        adc #0
        sta TOGTIME+1,y
        SOUND 3                 ; Blower On (the Mac: Click, and Blower On for a fan switched on)
        lda RECORD+R_EV+10,x    ; eventKind[who, 1] = linked object number (1-based)
        beq @no
        cmp #17
        bcs @no
        pha
        jsr TOGBIT              ; remember it for the rest of the game
        eor TOGGLED,y
        sta TOGGLED,y
        pla
        sec
        sbc #1
        ; fall into FLIPOBJ
; A = event index: lftFan ignoreIt <-> turnItLeft, ritFan <-> turnItRight,
; shredr <-> shredIt (as the Mac's case in toggleIt)
FLIPOBJ:
        sta CYW
        asl
        asl
        sta CYW+1
        asl
        clc
        adc CYW+1
        tax
        lda RECORD+R_EV+1,x     ; kind
        ldy #E_TURNL
        cmp #K_LFTFAN
        beq @f
        ldy #E_TURNR
        cmp #K_RITFAN
        beq @f
        ldy #E_SHRED
        cmp #K_SHREDR
        bne @rts
@f:     lda RECORD+R_EV,x
        beq :+
        ldy #0                  ; on -> ignoreIt
:       tya
        sta RECORD+R_EV,x
@rts:   rts

; A = object number 1-16 -> Y = TOGGLED byte for this room, A = bit
TOGBIT: sec
        sbc #1
        pha
        lda ROOM
        asl
        tay
        dey
        dey
        pla
        cmp #8
        bcc :+
        iny
        sbc #8
:       tax
        lda BITS,x
        rts

; at room entry: objects switched over before keep their state (isOn := not isOn)
; (the object number on the stack: FLIPOBJ uses CYW+1 - kept there, it jumped the loop past 16 and ran through
; 255; found by the soak test 2026-11-30)
TOGGLEIN:
        ldx #1
@o:     txa
        pha
        jsr TOGBIT
        and TOGGLED,y
        beq :+
        pla
        pha
        sec
        sbc #1
        jsr FLIPOBJ
:       pla
        tax
        inx
        cpx #17
        bne @o
        ldx #30                 ; eventKind[who, 2] := TickCount
:       lda GTICK
        sta TOGTIME,x
        lda GTICK+1
        sta TOGTIME+1,x
        dex
        dex
        bpl :-
        rts

; A = object index 1-16 -> Z=0 if its COLLECTED bit is set (TAKEN with A)
ISCOLLECTED:
        sta T5
        jmp TAKEN

; an open window (MoveGlider): liftAmount, shiftAmount += Randomize(11) - 5
WINDRIFT:
        lda #11
        jsr RANDOMIZE
        sec
        sbc #5
        clc
        adc LIFT
        sta LIFT
        lda #11
        jsr RANDOMIZE
        sec
        sbc #5
        clc
        adc SHIFT
        sta SHIFT
        rts

; ---------------------------------------------------------------- random numbers
; Randomize(range) for a 16-bit range: A/X = range -> A/X = (|Random| * range) div 32768.
; Uses DIGITS and NUM as scratch.
RAND16: sta DIGITS
        stx DIGITS+1
        jsr RNDSTEP
        lda RNDL
        sta NUM
        lda RNDH
        and #$7F
        sta NUM+1
        lda #0
        sta NUM+2
        ldx #4                  ; DIGITS+2 = multiplicand's 4th byte, +3..+6 product
:       sta DIGITS+2,x
        dex
        bpl :-
        ldy #16
@b:     lsr DIGITS+1
        ror DIGITS
        bcc :+
        clc
        lda DIGITS+3
        adc NUM
        sta DIGITS+3
        lda DIGITS+4
        adc NUM+1
        sta DIGITS+4
        lda DIGITS+5
        adc NUM+2
        sta DIGITS+5
        lda DIGITS+6
        adc DIGITS+2
        sta DIGITS+6
:       asl NUM
        rol NUM+1
        rol NUM+2
        rol DIGITS+2
        dey
        bne @b
        lda DIGITS+4            ; >> 15
        asl
        lda DIGITS+5
        rol
        pha
        lda DIGITS+6
        rol
        tax
        pla
        rts

; step the LFSR
RNDSTEP:
        lsr RNDH
        ror RNDL
        bcc :+
        lda RNDH
        eor #$B4
        sta RNDH
:       rts

; Randomize(range) = (|Random| * range) div 32768; Random: 16-bit Galois LFSR (taps
; $B400) - not the Mac's generator, only its range.  A = range (1-255) -> A
RANDOMIZE:
        sta DIGITS              ; multiplier (DIGITS / NUM: PUTDEC's scratch)
        jsr RNDSTEP
        lda #0                  ; product T0, T1, CYW = (RND & $7FFF) * range
        sta T0
        sta T1
        sta CYW
        sta NUM+2
        lda RNDL
        sta NUM
        lda RNDH
        and #$7F
        sta NUM+1
        ldy #8
@b:     lsr DIGITS
        bcc :+
        clc
        lda T0
        adc NUM
        sta T0
        lda T1
        adc NUM+1
        sta T1
        lda CYW
        adc NUM+2
        sta CYW
:       asl NUM
        rol NUM+1
        rol NUM+2
        dey
        bne @b
        lda T1                  ; >> 15: (T1 >> 7) | (CYW << 1)
        asl
        lda CYW
        rol
        rts

.code
