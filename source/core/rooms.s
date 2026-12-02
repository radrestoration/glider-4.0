.ifdef BUILD_WIN
OVERLAY = BUILDWIN
ITEMS   = BUILDWIN+3
CYINIT  = BUILDWIN+6
.segment "BUILDJMP"
        jmp OVERLAY_R
        jmp ITEMS_R
        jmp CYINIT_R
.code
.else
OVERLAY = OVERLAY_R
ITEMS   = ITEMS_R
CYINIT  = CYINIT_R
.endif

; ===================================================================== rooms (shared core)
; ===================================================================== new game / rooms
NEWGAME:
        lda #0                  ; the first house file
        sta HOUSE
        jsr HAL_LOADHOUSE
        FARCALL STATEINIT
        lda #STARTLIVES
        sta MORTALS
        lda #1
        sta ROOM
        sta ENTLEFT
        sta ISRIGHT
        jsr BUILDROOM
        jsr RESETGLIDER
        jmp CAMSNAP

; ResetGlider (G-PlayUtils.p 1437)
RESETGLIDER:
        SOUND 2                 ; Beam In
        lda #M_FADEIN
        sta MODE
        lda #0
        sta PHASE
        sta GX+1
        sta GY+1
        lda #1
        sta ISFWD
        jsr FWDSRC
        lda #40
        sta GY
        lda #0
        ldx ENTLEFT
        bne :+
        lda #<464
        ldx #>464
        stx GX+1
:       sta GX
        rts

; srcNum := 0 if isRight else 2
FWDSRC: lda #0
        ldx ISRIGHT
        bne :+
        lda #2
:       sta SRCNUM
        rts

; AdvanceAFile: the next house file (the caller sets the room)
ADVFILE:
        FARCALL ADVSCORE
        inc HOUSE
        lda HOUSE
        jsr HAL_LOADHOUSE
        FARCALL HOUSESTATE
        rts

; the game is over: ROOM = 0 - the house was left (front door, past the last file:
; ClosingAnimation, "Completed the House"); else the last glider was lost.  The Mac
; then WrapItUp: game over, high scores (HAL_GAMEOVER).  The BBC then runs the title program
; (it does not return); the C64 returns and starts a new game
GAMEEND:
        jsr HAL_GAMEOVER
        jsr NEWGAME
        lda #1
        sta ROOMCHG
        rts

; AdvanceARoom / RetreatARoom (G-PlaySetUp.p 1160 / 1212)
ADVANCE:
        lda #S_RIGHT
        FARCALL SETROOMSTATE
        lda #S_LEFT
        sta SIDENO
        inc PASSED
        bne :+
        inc PASSED+1
:       lda #1
        sta ENTLEFT
        inc ROOM
        lda HNROOMS             ; past the last room: the next house file, or the end
        cmp ROOM
        bcs :+
        lda HNEXT
        beq @done
        jsr ADVFILE
        lda #1
        sta ROOM
:       jsr BUILDROOM
        lda #0                  ; ScrollForward: destRect.left := 0
        sta GX
        sta GX+1
        jmp CAMSNAP
@done:  lda #0                  ; roomAt := 0: completed
        sta ROOM
        jmp GAMEEND
RETREAT:
        lda #S_LEFT
        FARCALL SETROOMSTATE
        lda #S_RIGHT
        sta SIDENO
        lda PASSED
        bne :+
        dec PASSED+1
:       dec PASSED
        lda #0
        sta ENTLEFT
        dec ROOM
        beq GAMEEND
        jsr BUILDROOM
        lda #<464               ; ScrollBackward: destRect.left := 464
        sta GX
        lda #>464
        sta GX+1
        jmp CAMSNAP

; leaving by stairs or duct: A/X = target room, Y = side left by.  SetRoomState,
; roomsPassed += target - roomAt; returns with the target pushed (lo, then hi on top)
LEAVE:  sta NUM
        stx NUM+1
        pla                     ; return address under the target
        sta NUM+2
        pla
        tax
        lda NUM
        pha
        lda NUM+1
        pha
        txa
        pha
        lda NUM+2
        pha
        tya
        FARCALL SETROOMSTATE
        tsx                     ; target from the stack: lo at $0104,x, hi at $0103,x
        sec
        lda $0104,x
        sbc ROOM
        sta T0
        lda $0103,x
        sbc #0
        sta T1
        clc
        lda PASSED
        adc T0
        sta PASSED
        lda PASSED+1
        adc T1
        sta PASSED+1
        rts

; A/X = target room (word) -> ROOM, C=0; or C=1 with ROOM = 0: the game ends
; (completed).  Past the last room: the next house file (AdvanceAFile), room - 40
; (stairs: UpAFlight / DownAFlight) or - numberORooms (Transport).  Fixed from the Mac:
; a stairs target that is then still outside the new file ends the game (the Mac
; carried on with a bad roomAt).
SETROOMT:
        ldy #1
        bne SR
SETROOM:
        ldy #0
SR:     sty T2
        cpx #0
        bmi @end                ; roomAt < 0
        bne @over
        cmp #0
        beq @end                ; roomAt = 0: out of the front door
        cmp HNROOMS
        beq @ok
        bcs @over
@ok:    sta ROOM
        clc
        rts
@over:  ldy HNEXT
        beq @end
        sta T0
        stx T1
        lda #40
        ldy T2
        beq :+
        lda HNROOMS
:       sta T2
        sec                     ; target - 40 / - numberORooms
        lda T0
        sbc T2
        pha
        lda T1
        sbc #0
        pha
        jsr ADVFILE
        pla
        tax
        pla
        cpx #0
        bne @end
        cmp #0
        beq @end
        cmp HNROOMS
        beq @ok
        bcc @ok
@end:   lda #0
        sta ROOM
        sec
        rts

; UpAFlight / DownAFlight: A/X = room; ScrollUp/ScrollDown place the glider
UPFLIGHT:
        ldy #S_TOP
        jsr LEAVE
        lda #S_BOTTOM
        sta SIDENO
        pla
        tax
        pla
        jsr SETROOM
        bcc :+
        jmp GAMEEND
:       jsr BUILDROOM
        lda RECORD+R_UPX
        sta GX
        lda RECORD+R_UPX+1
        sta GX+1
        lda #<(FLOORY-20)
        ldx #>(FLOORY-20)
        jmp SETGY
DOWNFLIGHT:
        ldy #S_BOTTOM
        jsr LEAVE
        lda #S_TOP
        sta SIDENO
        pla
        tax
        pla
        jsr SETROOM
        bcc :+
        jmp GAMEEND
:       jsr BUILDROOM
        lda RECORD+R_DOWNX
        sta GX
        lda RECORD+R_DOWNX+1
        sta GX+1
        lda #CEILY+20
        ldx #0
SETGY:  sta GY
        stx GY+1
        lda #1
        sta ROOMCHG
        jmp CAMSNAP

; Transport (G-PlaySetUp.p 1338): A/X = room
TRANSPORT:
        cpx #0
        bne @new
        cmp ROOM
        beq @place
@new:   ldy #$FF                ; (didntExitEntrance := TRUE)
        jsr LEAVE
        lda #S_WHOCARES
        sta SIDENO
        pla
        tax
        pla
        jsr SETROOMT
        bcc :+
        jmp GAMEEND
:
        jsr BUILDROOM
@place: SOUND 16                ; Hey! (after the build: sound and a disc load do not mix)
        lda RECORD+R_DUCTX
        sta GX
        lda RECORD+R_DUCTX+1
        sta GX+1
        lda #CEILY
        ldx #0
        jmp SETGY

; ===================================================================== room build
BUILDROOM:
        jsr HAL_LOADING
        lda #1
        sta ROOMCHG
        ldx ROOM                ; airOut / lightsOut from conditionCode
        lda CONDNOW-1,x
        ldx #0
        ldy #0
        cmp #1
        bne :+
        inx
:       cmp #2
        bne :+
        iny
:       stx AIROUT
        sty LIGHTSOUT
        ; background first: the platform may load the group file over it
        jsr ISBLACK
        beq :+
        jsr BACKGROUND
        jmp @grp
:       jsr FILLBLACK
@grp:   lda ROOM                ; the room's file -> LOADBUF: ROOMSPERFILE = 2 (BBC): rooms 2n+1, 2n+2
        sec
        sbc #1
.if ROOMSPERFILE = 2
        lsr
.endif
        jsr HAL_LOADGROUP
        ; this room's record
.if ROOMSPERFILE = 2
        lda ROOM
        sec
        sbc #1
        and #1
        clc
        adc #>LOADBUF
.else
        lda #>LOADBUF           ; (C64: one file per room, the play-time data kept in place)
.endif
        sta PTR+1
        lda #0
        sta PTR
        ldy #0
:       lda (PTR),y
        sta RECORD,y
        iny
        bne :-
        lda RECORD+R_NEV
        sta NEV
        FARCALL DISABLETAKEN
        jsr ISBLACK
        beq @black
        ldx #R_LIT
        jsr OVERLAY
        jsr ITEMS
        jmp @done
@black: lda RECORD+R_DARKLEN
        ora RECORD+R_DARKLEN+1
        beq @done
        ldx #R_DARK
        jsr OVERLAY
@done:  FARCALL CYINIT          ; candles, outlets, grease, drips, toast, ...
        FARCALL ANINIT          ; darts, copters, balloons
        FARCALL MAKESTRIP
        jsr HAL_ROOMREADY
        SOUNDMUSIC              ; (ReadyRoom: DoTheMusic)
        FARRESTORE              ; (LIGHTON calls this from far code: NEARCALL)
        rts

; PackBits from (SRC),Y (Y wraps into SRC+1) to base,X until X = ENDX after a run
; (0: 256 bytes = 4 rows).  Rows never share a run, so X only meets ENDX at a row end.
.macro UNPACK base
        .local pk, rep, lit, l, c1, c3, done
pk:     lda (SRC),y
        iny
        bne c1
        inc SRC+1
c1:     cmp #128
        bcc lit
        beq pk                  ; 128: no-op
        eor #$FF                ; 257-h repeats (C=1)
        adc #1
        sta T0
        lda (SRC),y
        iny
        bne rep
        inc SRC+1
rep:    sta base,x
        inx
        dec T0
        bne rep
        beq done
lit:    sta T0                  ; h+1 literals
        inc T0
l:      lda (SRC),y
        iny
        bne c3
        inc SRC+1
c3:     sta base,x
        inx
        dec T0
        bne l
done:   cpx ENDX
        bne pk
.endmacro

; Z=1: the room is all black (lights out, or its art is not on this disc)
ISBLACK:
        lda LIGHTSOUT
        bne :+
        ldx ROOM
        lda ROOMBG-1,x
        cmp #$FF
        rts
:       lda #0
        rts

; ROOMBG/ROOMTILES: background (PackBits rows, HAL_LOADBG puts it at BGSRC in bank BGBANK).
; 43 blocks of 8 lines: unpack 8 rows (64 bytes each) to BGROWS, then copy each room
; column's 8 bytes down.  The last block has 6 rows; its rows 6-7 are the white padding
; lines 342-343.
BACKGROUND:
        ldx ROOM
        lda ROOMBG-1,x
        jsr HAL_LOADBG
        lda ROOM                ; this room's tileOrder: 3 bytes at ROOMTILES + (ROOM-1)*3,
        sec                     ;   8 x 3 bits, panel 0 lowest -> DIGITS 0-7
        sbc #1
        sta T0
        asl
        adc T0
        tax
        lda ROOMTILES,x
        sta NUM
        lda ROOMTILES+1,x
        sta NUM+1
        lda ROOMTILES+2,x
        sta NUM+2
        ldy #0
@tl:    lda NUM
        and #7
        sta DIGITS,y
        ldx #3
:       lsr NUM+2
        ror NUM+1
        ror NUM
        dex
        bne :-
        iny
        cpy #8
        bne @tl
        ldx #63                 ; SRCIDX[c] = tileOrder[c/8]*8 + c mod 8
:       txa
        lsr
        lsr
        lsr
        tay
        lda DIGITS,y
        asl
        asl
        asl
        sta T0
        txa
        and #7
        ora T0
        sta SRCIDX,x
        dex
        bpl :-
        lda #<BGSRC
        sta SRC
        lda #>BGSRC
        sta SRC+1
        lda #0
        sta Y16
        sta Y16+1
        sta SRCY
        BGFIRST                 ; (BBC: the background's first half unpacked to BGSRC)
BG_BLK:   lda #BGBANK
        jsr HAL_PAGE
        BGSWITCH                ; (BBC: at the block where the second half starts)
        ldy SRCY
        ldx #0
        stx ENDX
        UNPACK BGROWS           ; rows 0-3
        lda Y16                 ; last block (line 336): rows 4-5 only
        cmp #<336
        bne :+
        lda Y16+1
        cmp #>336
        bne :+
        lda #128
        sta ENDX
:       UNPACK BGROWS+256       ; rows 4-7
        sty SRCY
        lda ENDX
        beq BG_SCAT
        lda #0                  ; padding lines: white
        ldx #127
:       sta BGROWS+384,x
        dex
        bpl :-
BG_SCAT:  lda #0
        sta CC_COL
BG_SC:    ldx CC_COL
.ifdef CLEAN_ROWS
        lda Y16                 ; (a multiple of 8: line 0 of the cell)
        ldy Y16+1
        jsr CELLP
.else
        lda VCOLBANK,x
        jsr HAL_PAGE
        clc
        lda VCOLLO,x
        adc Y16
        sta DP
        lda VCOLHI,x
        adc Y16+1
        sta DP+1
.endif
        ldy SRCIDX,x
        lda BGROWS,y
        ldx #0
        sta (DP,x)
        tya
        tax
        ldy #1
        lda BGROWS+64,x
        sta (DP),y
        iny
        lda BGROWS+128,x
        sta (DP),y
        iny
        lda BGROWS+192,x
        sta (DP),y
        iny
        lda BGROWS+256,x
        sta (DP),y
        iny
        lda BGROWS+320,x
        sta (DP),y
        iny
        lda BGROWS+384,x
        sta (DP),y
        iny
        lda BGROWS+448,x
        sta (DP),y
        inc CC_COL
        lda CC_COL
        cmp #64
        bne BG_SC
        clc
        lda Y16
        adc #8
        sta Y16
        bcc :+
        inc Y16+1
:       lda Y16
        cmp #<344
        bne :+
        lda Y16+1
        cmp #>344
        bne :+
        rts
:       jmp BG_BLK

; all room bytes black (lines 342-343 white), for lights-out rooms and missing art
FILLBLACK:
.ifdef CLEAN_ROWS
        lda #<ROOMBASE
        sta DP
        lda #>ROOMBASE
        sta DP+1
        ldx #43*2               ; every byte black
        lda #$FF
        ldy #0
:       sta (DP),y
        iny
        bne :-
        inc DP+1
        dex
        bne :-
        ldx #0                  ; lines 342-343 white: lines 6 and 7 of the last cell row
@w:     lda #<342
        ldy #>342
        jsr CELLP               ; A = 6
        tay
        lda #0
        sta (DP),y
        iny
        sta (DP),y
        inx
        cpx #64
        bne @w
        rts
.else
        ldx #0
@c:     lda VCOLBANK,x
        jsr HAL_PAGE
        lda VCOLLO,x
        sta DP
        lda VCOLHI,x
        sta DP+1
        lda #$FF
        ldy #0
:       sta (DP),y              ; lines 0-255
        iny
        bne :-
        inc DP+1
        ldy #342-256-1
:       sta (DP),y              ; lines 256-341
        dey
        bpl :-
        lda #0
        ldy #342-256
        sta (DP),y
        iny
        sta (DP),y
        inx
        cpx #64
        bne @c
        rts
.endif

BUILDCODE
; X = offset of the overlay pointer in RECORD (3 bytes, from the start of the group file)
; Column stream: {skip, len, PackBits for len bytes} ..., 255.  Each byte = value XOR
; the final byte two lines up.  Lines 0-1 read the two bytes before the column: the
; previous column's padding (0) or the platform's zero guard (core.inc).
OVERLAY_R:
        clc
        lda RECORD,x
        adc #<LOADBUF
        sta SRC
        lda RECORD+1,x
        adc #>LOADBUF
        sta SRC+1
        lda #0
        sta CC_COL
@col:
.ifdef CLEAN_ROWS
        lda #0                  ; C64 (cell rows): a run is decoded in RUNBUF, then written to the room; Y16 = its line
        sta Y16
        sta Y16+1
.else
        ldx CC_COL
        lda VCOLBANK,x
        jsr HAL_PAGE
        lda VCOLLO,x
        sta DP
        lda VCOLHI,x
        sta DP+1
.endif
@run:   ldy #0
        lda (SRC),y             ; skip
        cmp #255
        bne :+
        jmp @next
:       clc
.ifdef CLEAN_ROWS
        adc Y16
        sta Y16
        bcc :+
        inc Y16+1
.else
        adc DP
        sta DP
        bcc :+
        inc DP+1
.endif
:       iny
        lda (SRC),y             ; len
        sta CNT
        lda #2
        jsr ADDSRC
        lda CNT
        beq @run
.ifdef CLEAN_ROWS
        jsr OVL_START           ; RUNBUF: the two bytes above the run, DP = RUNBUF + 2
.endif
@seg:   sec                     ; P2 = DP - 2
        lda DP
        sbc #2
        sta P2
        lda DP+1
        sbc #0
        sta P2+1
        ldy #0
        lda (SRC),y
        cmp #128
        bcc @lit
        bne @rep
        lda #1                  ; 128: no-op
        jsr ADDSRC
        jmp @seg
@rep:   eor #$FF                ; 257-h bytes (C=1)
        adc #1
        tax
        iny
        lda (SRC),y
        sta T1
        lda #2
        jsr ADDSRC
        ldy #0
:       lda T1
        eor (P2),y
        sta (DP),y
        iny
        dex
        bne :-
        beq @adv
@lit:   tax                     ; h+1 bytes
        inx
        lda #1
        jsr ADDSRC
        ldy #0
:       lda (SRC),y
        eor (P2),y
        sta (DP),y
        iny
        dex
        bne :-
        tya
        jsr ADDSRC
@adv:   tya                     ; DP += n, CNT -= n
        clc
        adc DP
        sta DP
        bcc :+
        inc DP+1
:       sec
        lda CNT
        sty CNT
        sbc CNT
        sta CNT
        bne @seg
.ifdef CLEAN_ROWS
        lda DP                  ; the run is RUNBUF + 2 .. DP: into the room
        sec
        sbc #2
        sta SH
        lda SRC                 ; (the stream's pointer waits in P2)
        sta P2
        lda SRC+1
        sta P2+1
        lda #<(RUNBUF+2)
        sta SRC
        lda #>(RUNBUF+2)
        sta SRC+1
        jsr PUTCOL
        lda P2
        sta SRC
        lda P2+1
        sta SRC+1
        clc                     ; the next run starts after this one
        lda Y16
        adc SH
        sta Y16
        bcc :+
        inc Y16+1
:
.endif
        jmp @run
@next:  lda #1
        jsr ADDSRC
        inc CC_COL
        lda CC_COL
        cmp #64
        beq :+
        jmp @col
:       rts

.ifdef CLEAN_ROWS
; the run about to be decoded starts at line Y16 of column CC_COL: RUNBUF = the final bytes of the two lines above it (0
; above the room), DP = RUNBUF + 2, where the run goes (it is XORed with the byte two lines up, which this way is two
; bytes back in RUNBUF too)
OVL_START:
        lda #0
        sta RUNBUF
        sta RUNBUF+1
        lda Y16+1
        bne @two
        lda Y16
        beq @rts                ; line 0
        cmp #1
        beq @one                ; line 1: only line 0 is there
@two:   sec                     ; line Y16 - 2
        lda Y16
        sbc #2
        pha
        lda Y16+1
        sbc #0
        tay
        pla
        ldx CC_COL
        jsr GETCLEAN
        sta RUNBUF
@one:   sec                     ; line Y16 - 1
        lda Y16
        sbc #1
        pha
        lda Y16+1
        sbc #0
        tay
        pla
        ldx CC_COL
        jsr GETCLEAN
        sta RUNBUF+1
@rts:   lda #<(RUNBUF+2)        ; (last: CELLP uses DP)
        sta DP
        lda #>(RUNBUF+2)
        sta DP+1
        rts
.endif

; SRC += 1 (changes Z: test a loaded byte before calling, or reload it after)
ENDBUILDCODE
INCSRC: inc SRC
        bne :+
        inc SRC+1
:       rts

; SRC += A
ADDSRC: clc
        adc SRC
        sta SRC
        bcc :+
        inc SRC+1
:       rts

BUILDCODE
; collectibles still in the room: write their 'as drawn' bytes (group file copy)
ITEMS_R:
.ifdef ITEMS_SPLIT
        clc                     ; (the C64: the 'with' bytes are only needed here: item headers + 'with' bytes in a block
        lda RECORD+R_DARK       ;  behind the dark overlay, the room's items block keeps the headers + 'without' bytes)
        adc RECORD+R_DARK+3
        sta SRC
        lda RECORD+R_DARK+1
        adc RECORD+R_DARK+4
        sta SRC+1
        clc
        lda SRC
        adc #<LOADBUF
        sta SRC
        lda SRC+1
        adc #>LOADBUF
        sta SRC+1
.else
        clc
        lda RECORD+R_ITEMS
        adc #<LOADBUF
        sta SRC
        lda RECORD+R_ITEMS+1
        adc #>LOADBUF
        sta SRC+1
.endif
        lda RECORD+R_ITEMS+3    ; block length 0: none
        ora RECORD+R_ITEMS+4
        bne :+
        jmp @rts
:
        ldy #0
        lda (SRC),y
        sta T6                  ; items
        jsr INCSRC
@item:  lda T6
        beq @rts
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
        clc
        lda SRC
        adc #6
        sta SRC
        bcc :+
        inc SRC+1
:       jsr TAKEN               ; Z=0: already collected
        bne @skip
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
.ifndef ITEMS_SPLIT
        jsr SKIPWH              ; past the 'without' bytes
.endif
        jmp @nexti
@skip:  jsr SKIPWH
.ifndef ITEMS_SPLIT
        jsr SKIPWH
.endif
@nexti: dec T6
        jmp @item
@rts:   rts

ENDBUILDCODE
ADDSH:  clc
        lda SRC
        adc SH
        sta SRC
        bcc :+
        inc SRC+1
:       rts
SKIPWH: ldx SW
:       jsr ADDSH
        dex
        bne :-
        rts

; T5 = object index (1-16) in this room -> Z=0 if it has been collected
TAKEN:  lda ROOM
        asl
        tax
        lda T5
        sec
        sbc #1
        cmp #8
        bcc :+
        inx
        sbc #8
:       tay
        lda BITS,y
        and COLLECTED-2,x
        rts
BITS:   .byte 1,2,4,8,16,32,64,128

; ===================================================================== status strip
.segment "FARCODE"
; status strip, one line in the strip font (HAL_PUTCH, x in pixels), after DrawHeadline /
; PopTheScore / UpdateBandNumbers / UpdateBatteryEnergy: room name (or the time bonus),
; score, spare gliders, bands, battery, rooms passed
STRIP_NAMEX = 4
STRIP_NAMEEND = 128             ; the name stops before the score
STRIP_SCOREX = 136
STRIP_LIVESX = 184
STRIP_BANDSX = 214
STRIP_ENERGYX = 242
STRIP_ROOMX = 276
MAKESTRIP:
        lda T6                  ; (called from inside SearchRects' event loop)
        pha
        inc STRIPVER
        jsr HAL_STRIPCLEAR
        lda #STRIP_NAMEX
        ldx #0
        jsr SETTX
        lda PAUSED
        beq :+
        ldx #<TXT_PAUSE
        jsr PUTTXT
        jmp @score
:       lda BONUST
        beq @name
        ldx #<TXT_BONUS
        jsr PUTTXT
        lda BONUSV
        sta NUM
        lda BONUSV+1
        sta NUM+1
        lda BONUSV+2
        sta NUM+2
        jsr PUTDEC
        jmp @score
@name:  ldx #0
@n:     cpx RECORD+R_NAME
        beq @score
        lda TX
        cmp #STRIP_NAMEEND
        bcs @score
        lda RECORD+R_NAME+1,x
        stx T6
        jsr HAL_PUTCH
        ldx T6
        inx
        jmp @n
@score: lda #STRIP_SCOREX
        ldx #0
        jsr SETTX
        lda ROLL
        sta NUM
        lda ROLL+1
        sta NUM+1
        lda ROLL+2
        sta NUM+2
        jsr PUTDEC
        lda #STRIP_LIVESX       ; spare gliders: mortals - 1
        ldx #0
        jsr SETTX
        lda #ICON_GLIDER
        jsr HAL_PUTCH
        ldx MORTALS
        beq :+
        dex
:       txa
        jsr PUTNUM
        lda #STRIP_BANDSX       ; bands, '++' from 100
        ldx #0
        jsr SETTX
        lda #ICON_BAND
        jsr HAL_PUTCH
        lda BANDS
        cmp #100
        bcc :+
        ldx #<TXT_PP
        jsr PUTTXT
        jmp @bat
:       jsr PUTNUM
@bat:   lda #<STRIP_ENERGYX     ; battery, '+++' from 1000
        ldx #>STRIP_ENERGYX
        jsr SETTX
        lda #ICON_BATTERY
        jsr HAL_PUTCH
        lda ENERGY
        cmp #<1000
        lda ENERGY+1
        sbc #>1000
        bcc :+
        ldx #<TXT_PPP
        jsr PUTTXT
        jmp @room
:       lda ENERGY
        sta NUM
        lda ENERGY+1
        sta NUM+1
        lda #0
        sta NUM+2
        jsr PUTDEC
@room:
.ifndef STRIP_NOROOM
        lda #<STRIP_ROOMX       ; "Room n": roomsPassed (0 when negative)
        ldx #>STRIP_ROOMX
        jsr SETTX
        ldx #<TXT_ROOM
        jsr PUTTXT
        lda PASSED
        sta NUM
        lda PASSED+1
        sta NUM+1
        bpl :+
        lda #0
        sta NUM
        sta NUM+1
:       lda #0
        sta NUM+2
        jsr PUTDEC
.endif
        pla
        sta T6
        rts

; A = 0..255 at TX
PUTNUM: sta NUM
        lda #0
        sta NUM+1
        sta NUM+2
        jmp PUTDEC

; X = low byte of a zero-terminated string in TXTPAGE, at TX
PUTTXT:
:       lda TXTPAGE,x
        beq :+
        stx T5
        jsr HAL_PUTCH
        ldx T5
        inx
        bne :-
:       rts

TXTPAGE:
TXT_ROOM = * - TXTPAGE
        .byte "Room ",0
TXT_BONUS = * - TXTPAGE
        .byte "Time Bonus ",0
TXT_PAUSE = * - TXTPAGE
        .byte "Paused: P go, Q quit",0
TXT_PP = * - TXTPAGE
        .byte "++",0
TXT_PPP = * - TXTPAGE
        .byte "+++",0

SETTX:  sta TX
        stx TX+1
        rts

; LINE_X0 .. LINE_X1 (pixels, inclusive), lines LINE_Y and LINE_Y + 1: black into the
; clean room (the grease spill: PenSize(2, 2) into offVirginMap), then HAL_REFRESH.
; Pages the room banks: main RAM code (the BBC: it must not run from bank 5 while another bank is paged -
; a spill line in the left half of a room crashed; found by the soak test 2026-11-27).
.code
HLINE2:
        lda LINE_X0+1           ; clip to the room: 0 .. 511
        bpl :+
        lda #0
        sta LINE_X0
        sta LINE_X0+1
:       lda LINE_X1+1
        cmp #2
        bcc :+
        lda #<511
        sta LINE_X1
        lda #>511
        sta LINE_X1+1
:       lda LINE_X1             ; nothing if x1 < x0
        cmp LINE_X0
        lda LINE_X1+1
        sbc LINE_X0+1
        bcs :+
        rts
:       jsr XCOL                ; T1 = first column, T2 = last
        sta T1
        lda LINE_X1
        ldx LINE_X1+1
        jsr XCOL2
        sta T2
        lda T1
        sta CC_COL
@col:   lda #$FF                ; mask: from x0 in the first column, to x1 in the last
        ldx CC_COL
        cpx T1
        bne :+
        lda LINE_X0
        and #7
        tay
        lda RMASK,y
:       sta T0
        cpx T2
        bne :+
        lda LINE_X1
        and #7
        tay
        lda LMASK,y
        and T0
        sta T0
:
.ifdef CLEAN_ROWS
        lda LINE_Y              ; the two lines: in one cell, or the last of one and the first of the next row's
        ldy LINE_Y+1
        jsr CELLP               ; (X = the column)
        tay
        lda (DP),y
        ora T0
        sta (DP),y
        iny
        cpy #8
        bne :+
        inc DP+1
        inc DP+1
        ldy #0
:       lda (DP),y
        ora T0
        sta (DP),y
.else
        lda VCOLBANK,x
        jsr HAL_PAGE
        clc
        lda VCOLLO,x
        adc LINE_Y
        sta DP
        lda VCOLHI,x
        adc LINE_Y+1
        sta DP+1
        ldy #0
        lda (DP),y
        ora T0
        sta (DP),y
        iny
        lda (DP),y
        ora T0
        sta (DP),y
.endif
        lda CC_COL
        cmp T2
        beq :+
        inc CC_COL
        bne @col
:       lda T1
        sta CC_COL
        sec
        lda T2
        sbc T1
        clc
        adc #1
        sta SW
        lda LINE_Y
        sta Y16
        lda LINE_Y+1
        sta Y16+1
        lda #2
        sta SH
        FARRESTORE              ; (GREASELINE calls this from far code: NEARCALL)
        jmp HAL_REFRESH

; LINE_X0 >> 3 (XCOL) / A:X >> 3 (XCOL2) -> A
XCOL:   lda LINE_X0
        ldx LINE_X0+1
XCOL2:  stx T0
        lsr T0
        ror
        lsr
        lsr
        rts
RMASK:  .byte $FF, $7F, $3F, $1F, $0F, $07, $03, $01     ; pixels from x & 7 rightwards
LMASK:  .byte $80, $C0, $E0, $F0, $F8, $FC, $FE, $FF     ; pixels up to x & 7

; OffAMortal (G-PlaySetUp.p 596)
.code

OFFAMORTAL:
        dec MORTALS
        bne :+
        jmp GAMEEND
:       FARCALL MAKESTRIP
        jmp RESETGLIDER

