; ===================================================================== game over (overlay)
; File GOVER, loaded at &3000 (the load buffer) by HAL_GAMEOVER when a game ends, run
; once, then the core starts a new game (which loads the room files again).
; WrapItUp (G-PlaySetUp.p 443): GameOver (268), SortHiScores (G-PlayUtils.p 2316):
; GetName (2234) and WriteScores (2121) when the score makes the table, then
; DrawHiScores (G-GlobalUtils.p 207).
;
; It runs from main RAM &3000-&57FF, so ACCCON X stays clear: everything is drawn on
; the main screen (&5800, shown with the hardware scroll at 0) or into bank 4 (the
; clean room is not needed any more) as the Mac's offscreen "virgin" picture that
; DissBlocks reveals.
;
; Laid out for 320 x 256 (the Mac's screen is 512 x 342), and in our strip font (Mac
; fonts 204 (32 pt score), 16 (table) and dialog 128 are not in our resources):
; - GameOver: the score 4x size at (24, 52), the letters from x 16 (Mac 113): 8 x 36
;   = 288 px, centred; they fall from y 100 as on the Mac (cut off at the bottom).
; - the table: one page, 20 rows of 12 lines (the Mac: two notebook pages, 13 lines).
; - GetName: a plain screen in place of the dialog; typing replaces the old name at
;   first (the dialog had it selected), DELETE rubs out, RETURN is OK.
; Mac 60 Hz ticks -> 50 Hz vsyncs (TICKS).
; Not yet: ClosingAnimation and the idle picture (house completed / WrapItUp), sounds.

.include "gfx.inc"
.include "close_data.inc"
.ifndef PLATFORM_C64
.import __GOVERB_RUN__, __GOVERB_SIZE__
.endif

.segment "GOVERB"
GO_SC:  .res 4                  ; suppScore + roomScore
GO_LV:  .res 2                  ; roomsPassed (0: completed)
LETUP:  .res 1                  ; hasLetUpOnButton
LX:     .res 2
LY:     .res 2
LIDX:   .res 1
LR:     .res 1
BD:     .res 6                  ; letter line, shifted
BM:     .res 6                  ;   and its mask
DV:     .res 2                  ; DissBlocks
BC:     .res 1
FIRST:  .res 1

CLEANBANK: .res 1               ; bank holding the clean picture DISSBLOCKS shows (4: game over, 7: closing)
CL_I:   .res 1                  ; closing animation: frame 1-200
TWX:    .res 1                  ;   twister x (its y is fixed)
TWP:    .res 1                  ;   twister picture 1-3
TGX:    .res 2                  ;   tiny glider (signed)
TGY:    .res 2
BOLTON: .res 1                  ;   a bolt is on the screen
BOLTX0: .res 1                  ;   its byte columns (inclusive)
BOLTX1: .res 1
BLX:    .res 2                  ; BLIT: x, y (signed), width in bytes, rows, mask rows
BLY:    .res 2
BLW:    .res 1
BLH:    .res 1
BLM:    .res 2
BLC:    .res 1                  ;   first byte column (signed), shift 0-7
BLS:    .res 1
BLR:    .res 1                  ;   row
BLI:    .res 1                  ;   byte in the row
BLCC:   .res 1                  ;   its byte column
BLPM:   .res 1                  ;   previous mask / data byte
BLPD:   .res 1
BLOM:   .res 1
BLOD:   .res 1
RC:     .res 1                  ; RESTRECT: first byte column (signed), width, y (signed), rows
RW:     .res 1
RY:     .res 2
RH:     .res 1
BSTART: .res 1                  ; bolt: x of the segment start, dx
BDX:    .res 1
BACC:   .res 2
BSEG:   .res 1
CLT0:   .res 1                  ; closing: TICKS at the start of the frame
BT3:    .res 1
BT4:    .res 1
GFXVARS
SCOREVARS

.segment "GOVER"
GOVERRUN:
.ifndef PLATFORM_C64
        lda #0
        sta SHOWN
        sei                     ; show the main screen, CPU on main RAM, scroll at 0
        lda ACCCON
        and #$FA
        sta ACCCON
        cli
        lda #12
        sta CRTC_A
        lda #>($5800/8)
        sta CRTC_D
        lda #13
        sta CRTC_A
        lda #<($5800/8)
        sta CRTC_D
        lda #4
        sta CLEANBANK
.endif
        lda ROOM                ; 0: the house was completed / left by the front door
        bne :+
        jsr CLOSING
:       SOUNDQUIET              ; (far7.s) the thunder done before the disc is read
        jsr LOADSC
        jsr TOTAL
        jsr GAMEOVER
        jsr SORTHI
        bcc @out
        jsr GETNAME
        SOUNDQUIET              ; the carriage return's sound done before the disc is written (a sound playing while the
        jsr SAVESC              ;   DFS works hung the Master: the interrupt pages the ROMs and the shadow RAM)
        jsr DRAWHI
        jsr WAITKEY
@out:
.ifdef PLATFORM_C64
        rts
.else
        jsr EVOFF
        FARCALL CHAIN7          ; (far7.s: runs the title, does not return)

; the game is over and the title program loads over the game next (HAL_GAMEOVER): the vsync
; event handler (EVT) lives in the game's own code, so switch the event off and put the old
; vector back first - a vsync during the disc read would jump into overwritten memory
EVOFF:  lda #13                 ; OSBYTE 13: disable event 4 (vertical sync)
        ldx #4
        ldy #0
        jsr OSBYTE
        sei
        lda OLDEVNT
        sta EVNTV
        lda OLDEVNT+1
        sta EVNTV+1
        cli
        rts
.endif

; ---------------------------------------------------------------- score, rank
; GO_SC = suppScore + roomScore, GO_LV = roomsPassed (0 if completed)
TOTAL:  clc
        ldx #0
        ldy #3
:       lda SUPP,x
        adc ROOMSC,x
        sta GO_SC,x
        inx
        dey
        bne :-
        lda #0
        adc #0
        sta GO_SC+3
        lda PASSED
        sta GO_LV
        lda PASSED+1
        sta GO_LV+1
        lda ROOM
        bne :+
        lda #0
        sta GO_LV
        sta GO_LV+1
:       rts

; SortHiScores: C=1 and GO_RANK if the score makes the table (then it is in it, with an
; empty name)
SORTHI: ldx #0
@r:     stx GO_RANK
        jsr SCENT               ; GO_SC > score[i] (unsigned, 32 bit)?
        ldy #0
        lda (PTR),y
        cmp GO_SC
        iny
        lda (PTR),y
        sbc GO_SC+1
        iny
        lda (PTR),y
        sbc GO_SC+2
        iny
        lda (PTR),y
        sbc GO_SC+3
        bcc @in                 ; score[i] < GO_SC
        ldx GO_RANK
        inx
        cpx #20
        bne @r
        clc
        rts
@in:    ldx #19                 ; entries rank .. 18 -> rank + 1 .. 19
@mv:    cpx GO_RANK
        beq @set
        dex
        stx GO_K
        jsr SCENT
        lda PTR
        sta SRC
        lda PTR+1
        sta SRC+1
        ldy #55
:       lda (SRC),y
        pha
        tya
        clc
        adc #56
        tay
        pla
        sta (SRC),y
        tya
        sec
        sbc #57
        tay
        bpl :-
        ldx GO_K
        jmp @mv
@set:   ldx GO_RANK
        jsr SCENT
        ldy #0
:       lda GO_SC,y
        sta (PTR),y
        iny
        cpy #4
        bne :-
        lda GO_LV
        sta (PTR),y
        iny
        lda GO_LV+1
        sta (PTR),y
        iny
        lda #0                  ; name: '' (GetName fills it)
        sta (PTR),y
        lda ROOM                ; room: its name, or "Completed the House"
        beq @done
        lda RECORD+R_NAME
        cmp #25
        bcc :+
        lda #24
:       ldy #31
        sta (PTR),y
        tax
        beq @rts
        ldx #0
:       lda RECORD+R_NAME+1,x
        iny
        sta (PTR),y
        inx
        cpx RECORD+R_NAME
        beq @rts
        cpx #24
        bne :-
@rts:   sec
        rts
@done:  ldx #0
        ldy #31
:       lda DONESTR,x
        sta (PTR),y
        iny
        inx
        cpx #DONESTR_N
        bne :-
        sec
        rts
DONESTR: PSTR "Completed the House"
DONESTR_N = * - DONESTR

; ---------------------------------------------------------------- GameOver
LETSEQ: .byte 0, 1, 2, 3, 4, 5, 3, 6    ; G a m e O v e r

GAMEOVER:
        lda #VOFF               ; the virgin picture (BBC: bank 4): black, the score in white
        sta TGTOFF
        lda #$FF
        jsr FILL
        lda #1
        sta INK
        lda #4
        sta SCALE
        lda #24
        sta PX0
        lda #0
        sta PX0+1
        lda #52
        sta PY0
        jsr XMAXALL
        ldx #2
:       lda GO_SC,x
        sta NUM,x
        dex
        bpl :-
        jsr NUMSTR
        jsr OPNSTR
        jsr DISSBLOCKS
        lda #0                  ; letters straight onto the screen
        sta TGTOFF
        sta LETUP
        lda #16
        sta LX
        lda #0
        sta LX+1
        sta LY+1
        lda #100
        sta LY
        ldx #0
@one:   stx GO_K
        SOUND 21                ; Score Tick
        lda LETSEQ,x
        jsr BLITLET
        jsr ADD36
        TK 6                    ; Delay(6)
        jsr DELAY
        ldx GO_K
        inx
        cpx #8
        bne @one
        lda #1                  ; 20 times: each letter a little further down and
        sta GO_I                ;   shaken sideways
@step:  jsr KEYCHK
        bcs @wait
        lda #16
        sta LX
        lda #0
        sta LX+1
        lda GO_I                ; top = 100 + i * 8
        asl
        asl
        asl
        clc
        adc #100
        sta LY
        lda #0
        adc #0
        sta LY+1
        ldx #0
@let:   stx GO_K
        lda GO_I                ; dest += Randomize(i * 2 + 1) - i
        asl
        adc #1                  ; (C=0)
        FARCALL RANDOMIZE
        sec
        sbc GO_I
        ldx #0
        cmp #$80
        bcc :+
        dex
:       clc
        adc LX
        sta LX
        txa
        adc LX+1
        sta LX+1
        TK 1                    ; Delay(1)
        jsr DELAY
        ldx GO_K
        lda LETSEQ,x
        jsr BLITLET
        jsr ADD36
        ldx GO_K
        inx
        cpx #8
        bne @let
        inc GO_I
        lda GO_I
        cmp #21
        bne @step
@wait:  lda #0                  ; then 200 ticks, or the key
        sta GO_I
:       jsr KEYCHK
        bcs :+
        TK 1
        jsr DELAY
        inc GO_I
        lda GO_I
.ifdef PLATFORM_C64
        cmp #200
.else
        cmp #167
.endif
        bne :-
:       rts

ADD36:  clc
        lda LX
        adc #36
        sta LX
        bcc :+
        inc LX+1
:       rts

; A = letter 0-6 at LX (signed), LY (16 bit): srcCopy of its 34 x 45 box, clipped
BLITLET:
        sta LIDX
        lda #<LETTERS           ; SRC = LETTERS + letter * 225
        sta SRC
        lda #>LETTERS
        sta SRC+1
        ldx LIDX
        beq @go
:       clc
        lda SRC
        adc #225
        sta SRC
        bcc :+
        inc SRC+1
:       dex
        bne :--
@go:    lda #0
        sta LR
@row:   clc                     ; line LY + LR on the screen?
        lda LY
        adc LR
        sta PY
        lda LY+1
        adc #0
        beq :+
        rts
:
.ifdef PLATFORM_C64
        lda PY                  ; (below the screen: done)
        cmp #SCRH
        bcc :+
        rts
:
.endif
        ldy #4                  ; BD = the 5 bytes, BM = 34 pixels, then shift
:       lda (SRC),y
        sta BD,y
        lda LETMASK,y
        sta BM,y
        dey
        bpl :-
        lda #0
        sta BD+5
        sta BM+5
        lda LX
        and #7
        tax
        beq @put
:       ldy #0
        lsr BD
        ror BD+1
        ror BD+2
        ror BD+3
        ror BD+4
        ror BD+5
        lsr BM
        ror BM+1
        ror BM+2
        ror BM+3
        ror BM+4
        ror BM+5
        dex
        bne :-
@put:   lda LX+1                ; first byte column = LX >> 3 (signed)
        sta T1
        lda LX
        ldx #3
:       lsr T1
        ror
        dex
        bne :-
        ldx LX+1
        bpl :+
        ora #$E0                ; (negative: sign bits)
:       sta T2
        ldx #0
@col:   lda T2
        cmp #40
        bcs @nc                 ; off the screen (or negative)
        sta T0
        lsr                     ; SCR = row + column * 8
        lsr
        lsr
        lsr
        lsr
        sta T1
        lda PY
        lsr
        lsr
        lsr
        tay
        lda T0
        asl
        asl
        asl
        clc
        adc ROWLO,y
        sta SCR
        lda T1
        adc ROWHI,y
        sta SCR+1
        lda PY
        and #7
        tay
        lda BM,x
        eor #$FF
        and (SCR),y
        ora BD,x
        sta (SCR),y
@nc:    inc T2
        inx
        cpx #6
        bne @col
        clc
        lda SRC
        adc #5
        sta SRC
        bcc :+
        inc SRC+1
:       inc LR
        lda LR
        cmp #45
        beq @done
        jmp @row
@done:  rts
LETMASK: .byte $FF, $FF, $FF, $FF, $C0

; DissBlocks: 16 x 16 blocks of the virgin picture (bank 4) onto the screen in the
; Mac's order (10-bit shift register, taps $240), those inside 320 x 256; then all
DISSBLOCKS:
        lda CLEANBANK
        jsr HAL_PAGE
        lda #1
        sta DV
        lda #0
        sta DV+1
@l:     lsr DV+1
        ror DV
        bcc :+
        lda DV+1
        eor #$02
        sta DV+1
        lda DV
        eor #$40
        sta DV
:       lda DV                  ; h = value mod 32 (blocks), < 20
        and #31
        cmp #20
        bcs @next
        sta BC
        lda DV                  ; v = value div 32, < 16
        lsr
        lsr
        lsr
        lsr
        lsr
        sta T0
        lda DV+1
        asl
        asl
        asl
        ora T0
        cmp #BLKROWS
        bcs @next
        asl                     ; cell row v * 2
        tax
        lda BC                  ; + h * 16
        asl
        asl
        asl
        asl
        php
        clc
        adc ROWLO,x
        sta SCR
        lda ROWHI,x
        adc #0
        plp
        adc #0                  ; (h * 16 >= 256)
        sta SCR+1
        jsr BLOCK16
@next:  lda DV
        cmp #1
        bne @l
        lda DV+1
        bne @l
        ldy #0                  ; then the whole picture
        sty SCR
        lda #SCRHI
        sta SCR+1
        ldx #SCRPAGES
@all:   jsr CP256
        dex
        bne @all
        rts

; 16 bytes at SCR and at SCR + 320: the hidden picture (SCR + VOFF pages) -> screen
BLOCK16:
        jsr CP16
        clc
        lda SCR
        adc #<320
        sta SCR
        lda SCR+1
        adc #>320
        sta SCR+1
CP16:   lda SCR
        sta VP
        lda SCR+1
        clc
        adc #VOFF
        sta VP+1
        ldy #15
:       lda (VP),y
        sta (SCR),y
        dey
        bpl :-
        rts
; a page: bank 4 -> screen at SCR, SCR += 256 (Y = 0)
CP256:  lda SCR+1
        clc
        adc #VOFF
        sta VP+1
        lda SCR
        sta VP
:       lda (VP),y
        sta (SCR),y
        iny
        bne :-
        inc SCR+1
        rts

; ---------------------------------------------------------------- GetName
GETNAME:
        lda #0
        sta TGTOFF
        sta INK
        jsr FILL
        lda #1
        sta SCALE
        jsr XMAXALL
        ldx #40
        ldy #64
        jsr PEN
        lda #<STR_HI
        ldx #>STR_HI
        jsr OPSTRA
        ldx GO_RANK             ; rank + 1
        inx
        stx NUM
        lda #0
        sta NUM+1
        sta NUM+2
        jsr NUMSTR
        jsr OPNSTR
        lda #<STR_SC
        ldx #>STR_SC
        jsr OPSTRA
        ldx #2
:       lda GO_SC,x
        sta NUM,x
        dex
        bpl :-
        jsr NUMSTR
        jsr OPNSTR
        ldx #40
        ldy #88
        jsr PEN
        lda #<STR_NAME
        ldx #>STR_NAME
        jsr OPSTRA
        ldx #40
        ldy #144
        jsr PEN
        lda #<STR_OK
        ldx #>STR_OK
        jsr OPSTRA
        lda PLAYERNAME          ; playerName (first time: the Mac's default)
        bne @have
        ldx #DEFNAME_N-1
:       lda DEFNAME,x
        sta PLAYERNAME,x
        dex
        bpl :-
@have:  lda #1                  ; selected: the first key typed replaces it
        sta FIRST
.ifdef PLATFORM_C64
        jsr KFLUSH              ; flush the keyboard buffer
.else
        lda #15                 ; flush the keyboard buffer
        ldx #0
        jsr OSBYTE
.endif
@show:  jsr NAMEFLD
.ifdef PLATFORM_C64
@key:   jsr KGETCH              ; (ASCII; RETURN 13, DELETE 127)
.else
@key:   jsr OSRDCH
.endif
        cmp #13
        beq @ok
        cmp #127
        bne @ch
        lda #0
        sta FIRST
        lda PLAYERNAME
        beq @key
        dec PLAYERNAME
        SOUND 27                ; Keystroke
        jmp @show
@ch:    cmp #32
        bcc @key
        cmp #127
        bcs @key
        ldx FIRST
        beq :+
        ldx #0
        stx PLAYERNAME
        stx FIRST
:       ldx PLAYERNAME
        cpx #24
        bcs @key
        inx
        sta PLAYERNAME,x
        stx PLAYERNAME
        SOUND 27
        jmp @show
@ok:    SOUND 28                ; Carriage Return
        ldx GO_RANK             ; hiName[rank] := playerName
        jsr SCENT
        ldy #6
        ldx #0
:       lda PLAYERNAME,x
        sta (PTR),y
        iny
        inx
        cpx #25
        bne :-
        rts
DEFNAME: PSTR "Your name here..."
DEFNAME_N = * - DEFNAME
STR_HI: PSTR "A high score!  Rank "
STR_SC: PSTR "   Score "
STR_NAME: PSTR "Your name:"
STR_OK: PSTR "Type it, then RETURN"

; the name field: cell rows 13-14 white, the name and a cursor at (40, 108)
NAMEFLD:
        ldx #13
        jsr WHITEROW
        ldx #14
        jsr WHITEROW
        ldx #40
        ldy #108
        jsr PEN
        lda #<PLAYERNAME
        ldx #>PLAYERNAME
        jsr OPSTRA
        lda #'_'
        jmp OPUTCH

; ---------------------------------------------------------------- keys, time
; A = vsyncs to wait
DELAY:  clc
        adc TICKS
:       cmp TICKS
        bne :-
        rts

; RETURN or SPACE pressed, having been let go of first (hasLetUpOnButton): C=1
KEYCHK:
.ifdef PLATFORM_C64
        jsr KRETSPC             ; Z=1: RETURN, SPACE or fire down
        beq @down
.else
        lda #$49
        jsr INKEY
        beq @down
        lda #$62
        jsr INKEY
        beq @down
.endif
        lda #1
        sta LETUP
        clc
        rts
@down:  lda LETUP
        cmp #1                  ; C=1 if let go before
        rts

; until RETURN / SPACE (let go first)
WAITKEY:
        lda #0
        sta LETUP
:       jsr KEYCHK
        bcc :-
        rts


; the overlay's own LZSA2 decoder: the one in bank 7 (DEC7) writes main RAM and bank 7 only, and the closing picture goes to bank 4
.ifndef PLATFORM_C64
.define LZSEG "GOVER"
.scope GLZ
.include "lzsa2.s"
.endscope
.undefine LZSEG
.segment "GOVER"          ; (lzsa2.s ends in .code)
.endif

; ---------------------------------------------------------------- ClosingAnimation
; G-PlaySetUp.p 51: the farm picture dissolves in; 200 frames of a twister (1 px left every 4th
; frame, pictures 1 2 3 1 ...), a tiny glider (2 px left, 1 px up every other frame) and, one
; frame in 20, a lightning bolt; RETURN / SPACE ends it.
; The picture (TCLOSE) is unpacked into bank 4 and is what everything is erased from; the
; sprites (TCSPR: mask and data rows, not shifted) are loaded to CSBUF and shifted as they go.
.ifndef PLATFORM_C64
CSBUF   = $4C00
.assert __GOVERB_RUN__+__GOVERB_SIZE__ <= CSBUF, error, "the overlay's variables run into CSBUF"
.endif

CLOSING:
.ifdef PLATFORM_C64
        jsr LOADCLOSE           ; (ovl.s) TCLOSE -> the clean picture, TCSPR -> CSBUF, the screen ready
        jsr DISSBLOCKS
.else
        lda #<CLNAME
        sta FILEBLK
        lda #>CLNAME
        sta FILEBLK+1
        SOUNDQUIET
        ldx #<$8000
        ldy #>$8000
        jsr PACKLD
        lda #4                  ; (the bank 7 decoder cannot write bank 4: this overlay has its own)
        jsr HAL_PAGE
        jsr GLZ::LZSA2
        lda #4
        sta CLEANBANK
        jsr DISSBLOCKS
        lda #<CSNAME
        sta FILEBLK
        lda #>CSNAME
        sta FILEBLK+1
        ldx #<CSBUF
        ldy #>CSBUF
        lda #0
        jsr OSLOAD
.endif
        lda #CL_TW_X
        sta TWX
        lda #<CL_GL_X
        sta TGX
        lda #>CL_GL_X
        sta TGX+1
        lda #CL_GL_Y
        sta TGY
        lda #0
        sta TGY+1
        sta BOLTON
        sta LETUP
        lda #1
        sta CL_I
CLFRAME: lda TICKS
        sta CLT0
        jsr ERASETW             ; the old pictures back to the clean one
        jsr ERASEGL
        lda CL_I                ; twister picture i mod 4 (0: 1), 1 px left on every 4th frame
        and #3
        sta TWP
        bne :+
        lda #1
        sta TWP
        dec TWX
:       sec                     ; glider: 2 px left, (i mod 2) px up
        lda TGX
        sbc #2
        sta TGX
        lda TGX+1
        sbc #0
        sta TGX+1
        lda CL_I
        and #1
        sta T0
        sec
        lda TGY
        sbc T0
        sta TGY
        lda TGY+1
        sbc #0
        sta TGY+1
        lda #20                 ; Randomize(20) = 0: a bolt
        FARCALL RANDOMIZE
        bne :+
        SOUND 17                ; Thunder
        jsr CASTBOLT
:       jsr DRAWTW
        jsr DRAWGL
CLDRAWN:                        ; (the test looks at the screen here)
:       lda TICKS               ; a frame lasts 3 vsyncs (the Mac: 4 of its 60 ticks) from its start,
        sec                     ;   or as long as the drawing took
        sbc CLT0
.ifdef PLATFORM_C64
        cmp #4
.else
        cmp #3
.endif
        bcc :-
        jsr KEYCHK
        bcs @done
        lda BOLTON              ; the bolt lasts one frame: the clean picture back
        beq :+
        lda #0
        sta BOLTON
        lda BOLTX0
        sta RC
        lda BOLTX1
        sec
        sbc BOLTX0
        clc
        adc #1
        sta RW
        lda #CL_BOLT_Y
        sta RY
        lda #0
        sta RY+1
        lda #82
        sta RH
        jsr RESTRECT
:       inc CL_I
        lda CL_I
        cmp #201
        beq @done
        jmp CLFRAME
@done:  lda #4
        sta CLEANBANK
        rts
.ifndef PLATFORM_C64
CLNAME: .byte ":0.TCLOSE",13
CSNAME: .byte ":0.TCSPR",13
.endif

; the twister's rectangle: its byte columns (+1 for the shift), rows
ERASETW:
        lda TWX
        lsr
        lsr
        lsr
        sta RC
        lda #CL_TW_W+1
        sta RW
        lda #CL_TW_Y
        sta RY
        lda #0
        sta RY+1
        lda #CL_TW_H
        sta RH
        jmp RESTRECT

; the tiny glider's (x and y signed, so anything off the screen is skipped)
ERASEGL:
        jsr GLCOL
        sta RC
        lda #CL_GL_W+1
        sta RW
        lda TGY
        sta RY
        lda TGY+1
        sta RY+1
        lda #CL_GL_H
        sta RH
        jmp RESTRECT

; A = TGX >> 3 (arithmetic) as a signed byte column; off the screen far left: -128
GLCOL:  lda TGX
        sta T0
        lda TGX+1
        sta T1
        ldx #3
:       lda T1
        cmp #$80
        ror T1
        ror T0
        dex
        bne :-
        lda T1                  ; beyond a signed byte: clamp
        cmp #$FF
        beq :+
        cmp #0
        beq :+
        lda #$80
        rts
:       lda T0
        rts

DRAWTW: lda TWX
        sta BLX
        lda #0
        sta BLX+1
        lda #CL_TW_Y
        sta BLY
        lda #0
        sta BLY+1
        lda #CL_TW_W
        sta BLW
        lda #CL_TW_H
        sta BLH
        lda #<CSBUF             ; + picture * 2 * W * H
        sta BLM
        lda #>CSBUF
        sta BLM+1
        ldx TWP
:       dex
        bmi @go
        clc
        lda BLM
        adc #<(2*CL_TW_W*CL_TW_H)
        sta BLM
        lda BLM+1
        adc #>(2*CL_TW_W*CL_TW_H)
        sta BLM+1
        jmp :-
@go:    jmp BLIT

DRAWGL: lda TGX
        sta BLX
        lda TGX+1
        sta BLX+1
        lda TGY
        sta BLY
        lda TGY+1
        sta BLY+1
        lda #CL_GL_W
        sta BLW
        lda #CL_GL_H
        sta BLH
        lda #<(CSBUF+CL_GL_OFF)
        sta BLM
        lda #>(CSBUF+CL_GL_OFF)
        sta BLM+1
        ; fall into BLIT

; Masked, shifted draw: BLX / BLY (signed) the top left, BLW bytes wide (mask and data rows of
; W bytes, BLH of them, the data after the mask), BLM the mask rows.  Each row is shifted
; right by x & 7 across W + 1 bytes: screen = (screen AND NOT mask) OR data.  Clipped to the
; screen.
BLIT:   lda BLM
        sta PTR
        sta P2
        lda BLM+1
        sta PTR+1
        sta P2+1
        ldx BLH                 ; P2 = data rows = mask rows + W * H
:       clc
        lda P2
        adc BLW
        sta P2
        bcc :+
        inc P2+1
:       dex
        bne :--
        lda BLX                 ; first byte column and shift
        and #7
        sta BLS
        lda BLX
        sta T0
        lda BLX+1
        sta T1
        ldx #3
:       lda T1
        cmp #$80
        ror T1
        ror T0
        dex
        bne :-
        lda T0
        sta BLC
        lda #0
        sta BLR
@row:   clc
        lda BLY
        adc BLR
        sta T0
        lda BLY+1
        adc #0
        beq :+
        jmp @next               ; above or below the screen
:
.ifdef PLATFORM_C64
        lda T0
        cmp #SCRH
        bcc :+
        jmp @next
:
.endif
        jsr ROWBASE             ; SCR = row T0, byte column BLC
        lda BLC
        sta BLCC
        lda #0
        sta BLPM
        sta BLPD
        sta BLI
@byte:  ldy BLI
        lda #0                  ; this byte of the mask and data row (0 past the end)
        sta T1
        sta T2
        cpy BLW
        bcs :+
        lda (PTR),y
        sta T1
        lda (P2),y
        sta T2
:       lda BLPM                ; this and the previous mask byte empty: nothing to draw
        ora T1
        bne :+
        sta BLPM
        sta BLPD
        jmp @skip
:       lda BLPM                ; ((previous << 8) | this) >> shift: low byte
        sta T5
        lda T1
        sta T6
        lda BLPD
        sta BT3
        lda T2
        sta BT4
        jsr SH16
        lda T1
        sta BLPM
        lda T2
        sta BLPD
        lda BLCC
        bmi @skip
        cmp #40
        bcs @skip
        ldy #0
        lda BLOM
        eor #$FF
        and (SCR),y
        ora BLOD
        sta (SCR),y
@skip:  clc
        lda SCR
        adc #8
        sta SCR
        bcc :+
        inc SCR+1
:       inc BLCC
        inc BLI
        lda BLI
        cmp BLW
        bcc @byte
        beq @byte               ; W + 1 bytes: 0 .. W
        ; (row done)
@next:  clc                     ; next row of the picture
        lda PTR
        adc BLW
        sta PTR
        bcc :+
        inc PTR+1
:       clc
        lda P2
        adc BLW
        sta P2
        bcc :+
        inc P2+1
:       inc BLR
        lda BLR
        cmp BLH
        beq :+
        jmp @row
:       rts

; the mask (T5 << 8 | T6) and the data (BT3 << 8 | BT4) >> BLS -> BLOM, BLOD
SH16:   ldx BLS
        beq @r
:       lsr T5
        ror T6
        lsr BT3
        ror BT4
        dex
        bne :-
@r:     lda T6
        sta BLOM
        lda BT4
        sta BLOD
        rts

; T0 = screen line 0-255 -> SCR = its address at byte column BLC (signed: left of the screen
; gives an address below the screen that is not used)
ROWBASE:
        lda T0
        lsr
        lsr
        lsr
        tax
        lda T0
        and #7
        clc
        adc ROWLO,x
        sta SCR
        lda ROWHI,x
        adc #0
        sta SCR+1
        lda BLC
        sta T1
        lda #0
        bit T1
        bpl :+
        lda #$FF
:       sta T2
        asl T1
        rol T2
        asl T1
        rol T2
        asl T1
        rol T2
        clc
        lda SCR
        adc T1
        sta SCR
        lda SCR+1
        adc T2
        sta SCR+1
        rts

; RC / RW (byte columns, signed start), RY / RH (rows, signed): the clean picture back over
; the rectangle
RESTRECT:
        lda CLEANBANK
        jsr HAL_PAGE
        lda #0
        sta BLR
@row:   clc
        lda RY
        adc BLR
        sta T0
        lda RY+1
        adc #0
        bne @next
.ifdef PLATFORM_C64
        lda T0
        cmp #SCRH
        bcs @next
.endif
        lda RC
        sta BLC
        sta BLCC
        jsr ROWBASE
        ldx RW
@col:   lda BLCC
        bmi @skip
        cmp #40
        bcs @skip
        lda SCR
        sta VP
        lda SCR+1
        clc
        adc #VOFF               ; the clean copy is the screen + VOFF pages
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
:       inc BLCC
        dex
        bne @col
@next:  inc BLR
        lda BLR
        cmp RH
        beq :+
        jmp @row
:       rts

; a bolt (CastBolt): 9 segments of 8 lines from the cloud, each 0-6 px left or right of
; where the last ended (start x = 200 + Randomize(100), finish = start + Randomize(7) - 3)
CASTBOLT:
        lda #1
        sta BOLTON
        lda #100
        FARCALL RANDOMIZE
        clc
        adc #CL_BOLT_X+0
        sta BSTART
        sta BOLTX0
        sta BOLTX1
        lda #CL_BOLT_Y+1
        sta BLY                 ; y of the segment start
        lda #9
        sta BSEG
@seg:   lda #7
        FARCALL RANDOMIZE
        sec
        sbc #3
        sta BDX                 ; signed dx
        clc
        adc BSTART
        sta T5                  ; finish
        cmp BOLTX0
        bcs :+
        sta BOLTX0
:       cmp BOLTX1
        bcc :+
        sta BOLTX1
:       lda BSTART
        cmp BOLTX0
        bcs :+
        sta BOLTX0
:       cmp BOLTX1
        bcc :+
        sta BOLTX1
:       lda BSTART              ; 8 pixels: x = start + (dx * k + 4) >> 3
        sta BACC
        lda #0
        sta BACC+1
        asl BACC
        rol BACC+1
        asl BACC
        rol BACC+1
        asl BACC
        rol BACC+1
        clc
        lda BACC
        adc #4
        sta BACC
        bcc :+
        inc BACC+1
:       lda #1                  ; white ink on the screen
        sta INK
        lda #0
        sta TGTOFF
        sta BLR
@px:    lda BACC+1              ; x = BACC >> 3
        sta T1
        lda BACC
        sta T0
        lsr T1
        ror T0
        lsr T1
        ror T0
        lsr T1
        ror T0
        lda T0
        sta PX
        lda T1
        sta PX+1
        clc
        lda BLY
        adc BLR
        sta PY
        jsr PLOT
        lda BDX                 ; acc += dx (signed)
        ldx #0
        cmp #$80
        bcc :+
        dex
:       clc
        adc BACC
        sta BACC
        txa
        adc BACC+1
        sta BACC+1
        inc BLR
        lda BLR
        cmp #8
        bne @px
        lda T5                  ; the next segment starts where this one ended
        sta BSTART
        clc
        lda BLY
        adc #8
        sta BLY
        dec BSEG
        beq :+
        jmp @seg
:
        lda BOLTX0              ; byte columns, a little wider
        sec
        sbc #2
        bcs :+
        lda #0
:       lsr
        lsr
        lsr
        sta BOLTX0
        lda BOLTX1
        clc
        adc #2
        lsr
        lsr
        lsr
        sta BOLTX1
        rts

.ifndef PLATFORM_C64
; the fault catcher's entry (far7.s CHAIN7 / CATCH7): BRKV points here until the title chains the game; at &4090+
; (GOVERD) it stays intact while the title runs (title below &2E06, TSPR &3000-&3397, its packed screens from &50DF)
.segment "GOVERD"
CATCHS: lda #7
        sta ROMSEL_SH
        sta ROMSEL
        jmp CATCH7
.segment "GOVER"
.endif


.include "gfx.s"
.include "scores.s"
.code
