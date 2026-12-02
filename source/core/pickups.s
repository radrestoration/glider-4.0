; ===================================================================== pickups (shared core)
; Collision for the table / wall objects (G-PlayActive.p 137: awardIt, extraIt, trickIt,
; energizeIt, bandIt, lightIt, airOnIt), score keeping (G-PlayUtils.p BumpTheScore /
; StartScoreRolling, G-GlobalUtils.p CalcRoomScore), SetRoomState and CheckForTimeBonus
; (G-PlaySetUp.p 842 / 732), the battery boost (PushIt).
; Not yet: FloatTheScore (points floating over the glider), firing bands (needs the band
; sprite), the 30-tick pause with the time bonus box (the strip shows it instead).

.segment "FARCODE"              ; (BBC: sideways bank 5 - see platform.inc FARCALL)

; X = event offset in RECORD, T6 = event index, A = effect (8 .. 21)
COLLIDE2:
        cmp #E_LIGHT
        bne :+
        jmp LIGHTON
:       cmp #E_AIRON
        bne :+
        lda AIROUT              ; airOnIt: if airOut, airOut := FALSE
        beq @rts
        SOUND 3                 ; Blower On
        lda #0
        sta AIROUT
@rts:   rts
:       cmp #E_AWARD
        beq @get
        cmp #E_EXTRA
        beq @get
        cmp #E_TRICK
        beq @get
        cmp #E_ENERGIZE
        beq @get
        cmp #E_BAND
        beq @get
        jmp COLLIDE3            ; hazards, power switch (cycles.s)
@get:   sta T5
        lda RECORD+R_EV+10,x    ; eventKind[who, 1] <> 0
        ora RECORD+R_EV+11,x
        bne :+
        rts
:       lda RECORD+R_EV+10,x    ; T0/T1 = amount
        sta T0
        lda RECORD+R_EV+11,x
        sta T1
        lda #0                  ; eventKind[who, 1] := 0
        sta RECORD+R_EV+10,x
        sta RECORD+R_EV+11,x
        ldy T5                  ; the clock rings, ...
        SOUNDY PICKSND-E_AWARD
        jsr FLOATSCORE          ; FloatTheScore(eventKind[who, 1]) (all five)
        lda T5
        cmp #E_ENERGIZE
        bne :+
        clc                     ; energy := energy + amount
        lda ENERGY
        adc T0
        sta ENERGY
        lda ENERGY+1
        adc T1
        sta ENERGY+1
        jmp @took
:       cmp #E_BAND
        bne :+
        clc                     ; bands := bands + amount (kept below 256)
        lda BANDS
        adc T0
        bcc @b
        lda #255
@b:     ldx T1
        beq @b2
        lda #255
@b2:    sta BANDS
        jmp @took
:       cmp #E_EXTRA
        bne :+
        inc MORTALS             ; IncInt(mortals)
:       jsr ROLLSTART           ; StartScoreRolling, then suppScore += amount
        clc
        lda SUPP
        adc T0
        sta SUPP
        lda SUPP+1
        adc T1
        sta SUPP+1
        bcc @took
        inc SUPP+2
@took:  lda T6                  ; amount := 0 for good (SetRoomState keeps it)
        clc
        adc #1
        pha
        jsr COLLECTBIT
        pla
        ldx T5
        cpx #E_TRICK            ; the bonus rect is not drawn
        beq :+
        ldx LIGHTSOUT           ; (if not lightsOut) put back what was behind the item
        bne :+
        NEARCALL REMOVEITEM     ; (pages the room banks, restores FARRESTORE)
:       jmp MAKESTRIP

; lightIt: lights on - the room is built again with its background
LIGHTON:
        lda LIGHTSOUT
        bne :+
        rts
:       SOUND 18                ; Click
        lda #0
        ldx ROOM
        sta CONDNOW-1,x
        NEARCALL BUILDROOM      ; (sets ROOMCHG: SearchRects stops)
        rts

; the pickups' sounds by effect: Alarm Clock, Guitar 1 (the paper), -, Whistle, Energize, Guitar 2 (bands)
PICKSND:
        SOUNDBYTE 5
        SOUNDBYTE 10
        SOUNDBYTE 0
        SOUNDBYTE 13
        SOUNDBYTE 9
        SOUNDBYTE 12

; A = object index 1-16 in this room -> its COLLECTED bit set
COLLECTBIT:
        sec
        sbc #1
        pha
        lda ROOM
        asl
        tax
        pla
        cmp #8
        bcc :+
        inx
        sbc #8
:       tay
        lda BITS,y
        ora COLLECTED-2,x
        sta COLLECTED-2,x
        rts

; after the record is loaded: collectibles already taken can't be collected again
; (ExtractEventRects gives them an empty rect: amount < 1)
DISABLETAKEN:
        lda T6
        pha
        lda #0
        sta T6
@e:     lda T6
        cmp NEV
        bcs @done
        cmp #16
        bcs @done
        jsr EVPTR
        lda RECORD+R_EV,x
        cmp #E_AWARD
        beq @c
        cmp #E_EXTRA
        beq @c
        cmp #E_TRICK
        beq @c
        cmp #E_ENERGIZE
        beq @c
        cmp #E_BAND
        bne @n
@c:     stx T2
        lda T6
        clc
        adc #1
        sta T5
        jsr TAKEN
        beq @n
        ldx T2
        lda #0
        sta RECORD+R_EV,x
@n:     inc T6
        jmp @e
@done:  pla
        sta T6
        rts

.code                           ; REMOVEITEM pages the room banks: main RAM
; A = object index: write its 'without' bytes (group file item block) into the clean
; room and tell the platform (HAL_REFRESH)
REMOVEITEM:
        sta T2
        clc
        lda RECORD+R_ITEMS
        adc #<LOADBUF
        sta SRC
        lda RECORD+R_ITEMS+1
        adc #>LOADBUF
        sta SRC+1
        lda RECORD+R_ITEMS+3
        ora RECORD+R_ITEMS+4
        bne :+
        rts
:
        ldy #0
        lda (SRC),y
        sta CNT                 ; items in the block
        jsr INCSRC
@item:  lda CNT
        bne :+
        rts
:
        ldy #0                  ; object index, bx, y lo, y hi, w, h
        lda (SRC),y
        sta T5
        iny
        lda (SRC),y
        sta CC_COL
        iny
        lda (SRC),y
        sta Y16
        iny
        lda (SRC),y
        sta Y16+1
        iny
        lda (SRC),y
        sta SW
        iny
        lda (SRC),y
        sta SH
        lda #6
        jsr ADDSRC
.ifndef ITEMS_SPLIT
        jsr SKIPWH              ; past the 'with' bytes
.endif
        lda T5
        cmp T2
        beq @put
        jsr SKIPWH
        dec CNT
        jmp @item
@put:   lda CC_COL
        pha
        lda SW
        sta CJ
@c:
.ifdef CLEAN_ROWS
        jsr PUTCOL
.else
        ldx CC_COL
        lda VCOLBANK,x
        jsr HAL_PAGE
        clc
        lda VCOLLO,x
        adc Y16
        sta DP
        lda VCOLHI,x
        adc Y16+1
        sta DP+1
        ldy #0
:       lda (SRC),y
        sta (DP),y
        iny
        cpy SH
        bne :-
.endif
        jsr ADDSH
        inc CC_COL
        dec CJ
        bne @c
        pla
        sta CC_COL
        FARRESTORE              ; (called from far code: NEARCALL) - HAL_REFRESH is far code on the BBC
        jmp HAL_REFRESH

.segment "FARCODE"
; ===================================================================== score
; StartScoreRolling: the shown score catches up with the total, then rolls on from there
ROLLSTART:
        jsr GETTOT
        lda ROLL                ; if rollScore < total then rollScore := total
        cmp TOT
        lda ROLL+1
        sbc TOT+1
        lda ROLL+2
        sbc TOT+2
        bcs :+
        jsr TOT2ROLL
:       lda #1
        sta ROLLING
        rts

; TOT = roomScore + suppScore
GETTOT: clc
        lda ROOMSC
        adc SUPP
        sta TOT
        lda ROOMSC+1
        adc SUPP+1
        sta TOT+1
        lda ROOMSC+2
        adc SUPP+2
        sta TOT+2
        rts

TOT2ROLL:
        lda TOT
        sta ROLL
        lda TOT+1
        sta ROLL+1
        lda TOT+2
        sta ROLL+2
        rts

; BumpTheScore, once per update while the score is rolling
BUMP:   lda ROLLING
        beq @rts
        jsr GETTOT
        clc
        lda ROLL
        adc #SCOREINC
        sta ROLL
        bcc :+
        inc ROLL+1
        bne :+
        inc ROLL+2
:       lda ROLL                ; rollScore < total: show it, keep rolling
        cmp TOT
        lda ROLL+1
        sbc TOT+1
        lda ROLL+2
        sbc TOT+2
        SOUNDFREE 21            ; Score Tick (keeps C; the last tick too: the Mac has none)
        bcc @show
        lda #0
        sta ROLLING
        jsr TOT2ROLL
@show:  jmp MAKESTRIP
@rts:   rts

; CalcRoomScore: 500 * (index div 10 + 1) + (roomsPassed div 41) * 2000 per room visited
CALCROOMSCORE:
        lda #0
        sta ROOMSC
        sta ROOMSC+1
        sta ROOMSC+2
        sta T1                  ; T1 = roomsPassed div 41 (0 when negative)
        lda PASSED
        sta T2
        lda PASSED+1
        bmi @q
        sta T5
@d41:   lda T2
        sec
        sbc #41
        tax
        lda T5
        sbc #0
        bcc @q
        sta T5
        stx T2
        inc T1
        bne @d41
@q:     ldx #1                  ; index 1-40
@r:     stx T0
        txa
        jsr VISITED
        beq @n
        lda T0                  ; + 500 * (index div 10 + 1)
        ldx #0
:       cmp #10
        bcc :+
        sbc #10
        inx
        bne :-
:       clc
        lda ROOMSC
        adc PTS500LO,x
        sta ROOMSC
        lda ROOMSC+1
        adc PTS500HI,x
        sta ROOMSC+1
        bcc :+
        inc ROOMSC+2
:       ldx T1                  ; + 2000 * (roomsPassed div 41)
        beq @n
:       clc
        lda ROOMSC
        adc #<2000
        sta ROOMSC
        lda ROOMSC+1
        adc #>2000
        sta ROOMSC+1
        bcc :+
        inc ROOMSC+2
:       dex
        bne :--
@n:     ldx T0
        inx
        cpx #41
        bne @r
        rts
PTS500LO: .byte <500, <1000, <1500, <2000, <2500
PTS500HI: .byte >500, >1000, >1500, >2000, >2500

; A = room 1-40 -> Z=0 if visited.  Clobbers X, Y
VISITED:
        jsr VISBIT
        and VISITS,x
        rts
; A = room 1-40 -> X = byte, A = bit
VISBIT: sec
        sbc #1
        pha
        lsr
        lsr
        lsr
        tax
        pla
        and #7
        tay
        lda BITS,y
        rts

; SetRoomState (G-PlaySetUp.p 842), before the room changes.  A = the side the glider
; leaves by ($FF: Transport, didntExitEntrance := TRUE)
SETROOMSTATE:
        ldx #0
        cmp SIDENO
        beq :+
        inx
:       stx DIDNT
        txa
        beq :+
        lda ROOM                ; roomVisits[roomAt] := TRUE
        jsr VISBIT
        ora VISITS,x
        sta VISITS,x
:       jsr ROLLSTART
        lda ROOMSC              ; oldRoomScore
        pha
        lda ROOMSC+1
        pha
        lda ROOMSC+2
        pha
        jsr CALCROOMSCORE
        pla
        sta T2
        pla
        sta T1
        pla
        cmp ROOMSC              ; old < new?
        lda T1
        sbc ROOMSC+1
        lda T2
        sbc ROOMSC+2
        bcs :+
        lda DIDNT
        beq :+
        jsr TIMEBONUS
:       lda #0
        sta LOOPS
        sta LOOPS+1
        lda LIGHTSOUT           ; lights / air switched on: conditionCode := 0
        ora AIROUT
        bne :+
        ldx ROOM
        sta CONDNOW-1,x
:       rts

; CheckForTimeBonus: (kBonusTimeToBeat - loopsThruRoom) * (roomAt div 5 + 1)
TIMEBONUS:
        lda LOOPS+1
        bne @none
        sec
        lda #<BONUSTIME
        sbc LOOPS
        sta T1
        lda #>BONUSTIME
        sbc #0
        sta T2                  ; T2:T1 = 256 - loops (1..256)
        lda ROOM
        ldx #1
:       cmp #5
        bcc :+
        sbc #5
        inx
        bne :-
:       lda #0
        sta BONUSV
        sta BONUSV+1
        sta BONUSV+2
:       clc
        lda BONUSV
        adc T1
        sta BONUSV
        lda BONUSV+1
        adc T2
        sta BONUSV+1
        dex
        bne :-
        clc
        lda SUPP
        adc BONUSV
        sta SUPP
        lda SUPP+1
        adc BONUSV+1
        sta SUPP+1
        bcc :+
        inc SUPP+2
:       lda #50                 ; shown in the strip for 2 s
        sta BONUST
        BONUSBOX                ; (BBC: the Mac's box instead)
@none:  rts

; the rest of an update: cycle objects, loop counter, score odometer, time bonus message
LOGICEND:
        lda FLTT                ; floatPoints: TickCount > tickStamp -> gone
        beq :+
        dec FLTT
:       jsr MOVEAN              ; MoveAnimates, then MoveCycleObs
        jsr CYMOVE
        STORMTICK               ; (BBC: the windows' lightning)
        inc LOOPS
        bne :+
        inc LOOPS+1
        bne :+
        dec LOOPS+1             ; (stays at $FF00+)
:       SOUNDBASS
        jsr BUMP
        lda BONUST
        beq :+
        dec BONUST
        bne :+
        jmp MAKESTRIP
:       rts

; PushIt (G-PlayActive.p 775), energyKey held: forVel := +-16 while there is energy
PUSHIT: jsr FIREBAND
        lda KEYS_NOW
        and #K_ENERGY
        beq @rts
        lda ENERGY
        ora ENERGY+1
        beq @rts
        lda ENERGY
        bne :+
        dec ENERGY+1
:       dec ENERGY
        SOUND 26                ; Little Tick
        lda #16                 ; (isRight and isForward) or (not isRight and not isForward)
        ldx ISRIGHT
        cpx ISFWD
        beq :+
        lda #<-16
:       sta FORVEL
        jmp MAKESTRIP
@rts:   rts

; FARCODE2: far code that pages no bank and calls only FARCODE that runs with bank 5
; paged (BBC: linked into main RAM; C64: main program)
.segment "FARCODE2"
; a house file freshly loaded (GetHouse): its rooms as in the file - conditions, nothing
; collected, no power switch used
HOUSESTATE:
        ldx #MAXROOMS-1
:       lda ROOMCOND,x
        sta CONDNOW,x
        dex
        bpl :-
        ldx #79
        lda #0
:       sta TOGGLED,x
        sta COLLECTED,x
        dex
        bpl :-
        rts



; FireBand (G-PlayActive.p 805): band key, none in flight, bands left
FIREBAND:
        lda KEYS_NOW
        and #K_BAND
        beq @rts
        lda BANDON
        bne @rts
        lda BANDS
        beq @rts
        dec BANDS
        SOUND 11                ; Fire Band
        lda #1
        sta BANDON
        lda #0
        sta BANDPH
        clc                     ; dest.top := destRect.top + 6
        lda GY
        adc #6
        sta BANDY
        lda GY+1
        adc #0
        sta BANDY+1
        lda ISRIGHT
        beq @left
        clc                     ; right: dest.left := destRect.right, velocity 16
        lda GX
        adc #48
        sta BANDX
        lda GX+1
        adc #0
        sta BANDX+1
        lda #16
        bne @v
@left:  sec                     ; left: destRect.left - 16, velocity -16
        lda GX
        sbc #16
        sta BANDX
        lda GX+1
        sbc #0
        sta BANDX+1
        lda #<-16
@v:     sta BANDV
        lda BANDX               ; whole := dest
        sta BANDWL
        lda BANDX+1
        sta BANDWL+1
        jmp MAKESTRIP
@rts:   rts

; HandleBand (G-PlayActive.p 691), without the enemies (milestone 3)
HANDLEBAND:
        lda BANDON
        beq @rts
        lda BANDWL+1            ; whole.left > 512 or < -16: gone (still moved this pass)
        bmi @neg
        cmp #>513
        bcc @in
        bne @off
        lda BANDWL
        cmp #<513
        bcc @in
        bcs @off
@neg:   cmp #$FF
        bne @off
        lda BANDWL
        cmp #<-16
        bcs @in
@off:   lda #0
        sta BANDON
@in:    inc BANDPH
        lda BANDPH
        cmp #3
        bcc :+
        lda #0
        sta BANDPH
:       lda BANDX               ; whole := dest
        sta BANDWL
        lda BANDX+1
        sta BANDWL+1
        lda BANDV               ; dest moves by velocity
        ldx #0
        cmp #$80
        bcc :+
        dex
:       stx CYW
        clc
        adc BANDX
        sta BANDX
        lda BANDX+1
        adc CYW
        sta BANDX+1
        lda BANDV               ; velocity < 0: whole.left := whole.left + velocity
        bpl :+
        clc
        adc BANDWL
        sta BANDWL
        lda BANDWL+1
        adc #$FF
        sta BANDWL+1
:       jmp BANDHIT             ; the enemies it hits
@rts:   rts
.segment "FARCODE"

; new game: score, counters, room states (G-IdleInput.p StartGame)
STATEINIT:
        jsr HOUSESTATE
        lda #0
        ldx #SUPP_END-SUPP      ; (a dex / bpl loop only works up to 128 bytes: this block grew past that)
:       dex
        sta SUPP,x
        bne :-
        lda #1
        sta PASSED
        lda #$E1                ; RANDOMIZE seed (any non-zero)
        sta RNDL
        lda #$AC
        sta RNDH
        rts
SUPP_END = DIGITS + 8
.assert SUPP_END-SUPP <= 255, error, "STATEINIT clears SUPP .. DIGITS+8 with an 8 bit index"



; FloatTheScore (G-PlayActive.p 64), T0/T1 = amount: shown 30 lines above the glider
; (whereR.top := destRect.top - 30) for 120 ticks.  B&W: the number in font 201 with
; patBic (a white halo) then font 200 with patOr (black) - the platform draws black
; digits in the strip font with a white outline.  Keeps T0, T1, T5.
FLOATSCORE:
        lda T0
        sta NUM
        lda T1
        sta NUM+1
        lda #0
        sta NUM+2
        tax
:       stx FLTN
        jsr DIV10N
        ldx FLTN
        sta FLTD,x
        inx
        cpx #5
        bcs :+
        lda NUM
        ora NUM+1
        bne :-
:       stx FLTN
        lda GX
        sta FLTX
        lda GX+1
        sta FLTX+1
        sec                     ; text top: baseline (top - 30 + 10) less 7 lines,
        lda GY                  ;   less the outline line
        sbc #28
        sta FLTY
        lda GY+1
        sbc #0
        sta FLTY+1
        lda #60                 ; 120 ticks
        sta FLTT
        inc FLTVER
        rts

; AdvanceAFile (G-PlaySetUp.p 552), the score part: suppScore += roomScore, no room of
; the new file visited yet
ADVSCORE:
        jsr CALCROOMSCORE
        clc
        ldx #0
        ldy #3
:       lda SUPP,x
        adc ROOMSC,x
        sta SUPP,x
        inx
        dey
        bne :-
        lda #0
        sta ROOMSC
        sta ROOMSC+1
        sta ROOMSC+2
        ldx #4
:       sta VISITS,x
        dex
        bpl :-
        rts

; ===================================================================== numbers
; NUM (24 bits) in decimal at TX, no leading zeros
PUTDEC: ldx #0
:       stx T5
        jsr DIV10N
        ldx T5
        sta DIGITS,x
        inx
        lda NUM
        ora NUM+1
        ora NUM+2
        bne :-
:       dex
        stx T5
        lda DIGITS,x
        ora #'0'
        jsr HAL_PUTCH
        ldx T5
        bne :-
        rts

; NUM /= 10, A = remainder
DIV10N: ldx #24
        lda #0
:       asl NUM
        rol NUM+1
        rol NUM+2
        rol
        cmp #10
        bcc :+
        sbc #10
        inc NUM
:       dex
        bne :--
        rts
.code
