; ===================================================================== code in bank 7 (BBC)
; Bank 7 is free apart from the packed background at the end (platform.inc BGPACK) and the LZSA2 decoder
; (&BED0): file FAR7, *SRLOADed at &8000 by !BOOT, kept when the title program runs (it uses bank 4 only).
; Reached through FARCALL like bank 5's code: FARJSR picks the bank by the target (below &A400: bank 7).
; The code here may use the shadow RAM bit of ACCCON (it is not fetched from &3000-&7FFF) but must page no bank
; (it would page itself away): a routine that does needs main RAM or bank 5 (NEARCALL / FARRESTORE).
.segment "FAR7"

; shadow screen: white (the first room build shows it)
CLRSHADOW:
        sei
        lda ACCCON
        ora #4
        sta ACCCON
        cli
        lda #$58
        sta PTR+1
        ldy #0
        sty PTR
        tya
:       sta (PTR),y
        iny
        bne :-
        inc PTR+1
        bpl :-
        sei
        lda ACCCON
        and #$FB
        sta ACCCON
        cli
        rts

; (PTR) in main RAM -> (P2) in the shadow RAM, T1:T0 bytes (at least 1)
COPYSH: ldy #0
@l:     lda (PTR),y
        tax
        sei
        lda ACCCON              ; X: the shadow RAM
        ora #4
        sta ACCCON
        txa
        sta (P2),y
        lda ACCCON
        and #$FB
        sta ACCCON
        cli
        iny
        bne @c
        inc PTR+1
        inc P2+1
@c:     lda T0
        bne @d
        dec T1
@d:     dec T0
        lda T0
        ora T1
        bne @l
        rts

; ===================================================================== keys (moved from main RAM, 2026-11-30)
; sets KEYS_NOW (core) from the four control keys (PREF_KEYS); P pause, Q (paused) quit.  INKEY stays in main RAM
; (the game-over overlay calls it too); it pages nothing
KEYS:   lda #0
        sta T5                  ; bit0 P (pause), bit1 Q (edge-detected)
        lda #$37
        jsr INKEY
        bne :+
        lda #1
        sta T5
:       lda #$10
        jsr INKEY
        bne :+
        lda T5
        ora #2
        sta T5
:       lda KEYPREV
        eor #$FF
        and T5
        sta T6
        lda T5
        sta KEYPREV
        lda T6
        lsr
        bcc :+
        lda PAUSED              ; P: pause / go on (the strip says which)
        eor #1
        sta PAUSED
        FARCALL MAKESTRIP
:       lda T6
        and #2
        beq :+
        lda PAUSED              ; Q while paused: end the game (to the title on the BBC)
        beq :+
        jmp GAMEEND
:       lda #0                  ; the four control keys (PREF_KEYS: left, right, energy, band; the title's
        sta KEYS_NOW            ;   key screen changes them)
        ldx #3
@k:     stx T3
        lda PREF_KEYS,x
        jsr INKEY
        bne :+
        ldx T3
        lda KEYS_NOW
        ora KEYMASK,x
        sta KEYS_NOW
:       ldx T3
        dex
        bpl @k
        rts
KEYMASK: .byte K_LEFT, K_RIGHT, K_ENERGY, K_BAND

; ===================================================================== room changes: the Mac's wipes, a cut, or the fade
; The Mac leaves the old room on the screen while it builds the new one (ReadyRoom), then wipes the new one in
; (G-PlaySetUp.p ScrollForward / ScrollBackward / ScrollUp / ScrollDown: a 16 px band a tick, right to left /
; left to right, 18 lines a tick top down / bottom up, a black line at the band's moving edge); Transport and the
; light switch just draw the new room.  Here: FADEOUT (HAL_LOADING) picks what comes (WIPEDIR) and leaves the old
; room shown in the shadow buffer; WIPEIN (main LOOP, the first frame of the new room drawn in the other buffer but
; not yet shown) copies that frame band by band into the shown buffer, where the old room's camera puts it, one
; band a vsync (20 bands of 16 px / 16 of 16 lines); then the flip shows the same picture at the new camera.
; A game's first room: the ink fades (MODE 4's two colours cannot be grey: blue, magenta, cyan, white).
FADEC:  .byte 4, 5, 6, 7        ; physical colours, ink: black -> white
WIPEDIR: .res 1                 ; 0 the fade, $80 a cut, else the side entered by (core SIDENO: S_TOP 1 .. S_RIGHT 4)
WROOM:  .res 2                  ; ROOM and HOUSE built last (the same again: the light switch)
WRX:    .res 1                  ; ACCCON X of the new frame's buffer (0 main / 4 shadow)
WWX:    .res 1                  ;   of the shown buffer
WOX:    .res 1                  ; the shown buffer's camera
WOY:    .res 1
WI:     .res 1                  ; band number
WC0:    .res 1                  ; WCOPY: window cell columns WC0 .. WC0 + WNC - 1, rows WR0 .. WR0 + WNR - 1
WNC:    .res 1
WR0:    .res 1
WNR:    .res 1
WC:     .res 1
WR:     .res 1
WT:     .res 2                  ; the wipe's direction; +1: WSETX's
WBUF:   .res 1                  ; WVLINE / WHLINE
WBIG:   .res 640                ; WCOPY: a band (32 rows x 2 cells or 2 rows x 40)

FADEOUT:
        jsr STORMOFF            ; no lightning going on
        SOUND 99                ; a sound playing stutters while the disc loads: stop it
        ldx #$80                ; the same room again (the light switch: the Mac redraws in place): a cut
        lda ROOM
        cmp WROOM
        bne :+
        lda HOUSE
        cmp WROOM+1
        beq @set
:       ldx SIDENO              ; entered by a side: its wipe; Transport (S_WHOCARES 0): a cut
        bne @set
        ldx #$80
@set:   stx WIPEDIR
        lda ROOM
        sta WROOM
        lda HOUSE
        sta WROOM+1
        lda ROOMON
        beq @white
        lda #0
        sta ROOMON
        rts                     ; the old room stays on the screen while the new one is built
@white: lda #0                  ; no room yet (a new game): the fade
        sta WIPEDIR
        lda #7
        bne SETINK              ; (always) just the white ink

FADEIN: jsr LOADWAIT            ; (the first frame is shown)
        ldy #2
:       lda FADEC,y
        jsr SETINK
        dey
        bpl :-
        lda #0
        jsr SETINK
        lda #1
        sta ROOMON
        rts

; A = physical colour of the ink (logical colour 1: palette entries 8-15), then 3 vsyncs
SETINK: eor #7
        ora #$80
        ldx #0
:       sta ULAPAL
        clc
        adc #$10
        inx
        cpx #8
        bne :-
        lda #3
; A = vsyncs to wait
WAITV:  clc
        adc TICKS
        tax
FADEWAIT:
        cpx TICKS               ; (the headless test lets a vsync pass here)
        bne FADEWAIT
        rts

; the first frame of a new room is drawn (BACK), not shown: the wipe / cut (ROOMON := 1), or nothing (the fade
; follows the flip)
WIPEIN: lda WIPEDIR
        bne :+
        rts
:       ldx #1
        stx ROOMON
        dex
        stx WIPEDIR
        cmp #$80
        bne :+
        rts                     ; a cut: the flip shows it
:       sta WT
        ldx SHOWN               ; the old room: the buffer shown, its camera
        lda BCX,x
        sta WOX
        lda BCY,x
        sta WOY
        lda #0
        cpx #0
        beq :+
        lda #4
:       sta WWX
        eor #4
        sta WRX
        lda #0
        sta WI
        lda WT
        cmp #S_LEFT
        bcs @hor
        ; ---- ScrollUp (entered at the bottom: UpAFlight) / ScrollDown (at the top): two cell rows a band
        lda #0
        sta WC0
        lda #40
        sta WNC
        lda #2
        sta WNR
@vb:    lda #1
        jsr WAITV
        lda WI                  ; top down: rows 2i, 2i+1; bottom up: 30-2i, 31-2i
        asl
        ldx WT
        cpx #S_BOTTOM
        beq :+
        eor #$FF
        sec
        adc #30
:       sta WR0
        jsr WCOPY
        ldx WT
        cpx #S_BOTTOM
        bne @dn
        lda WR0                 ; the line under the band (MoveTo(left, bottom)): line 0 of row + 2
        clc
        adc #2
        cmp #32
        bcs @vn
        ldy #0
        bcc @hl
@dn:    ldx WR0                 ; the line over it (top - 1): line 7 of the row above, not over the strip
        beq @vn
        dex
        beq @vn
        txa
        ldy #7
@hl:    jsr WHLINE
@vn:    inc WI
        lda WI
        cmp #16
        bne @vb
        rts
        ; ---- ScrollForward (entered at the left: AdvanceARoom) / ScrollBackward: two cell columns a band
@hor:   lda #0
        sta WR0
        lda #32
        sta WNR
        lda #2
        sta WNC
@hb:    lda #1
        jsr WAITV
        lda WI                  ; right to left: columns 38-2i, 39-2i; left to right: 2i, 2i+1
        asl
        ldx WT
        cpx #S_LEFT
        bne :+
        eor #$FF
        sec
        adc #38
:       sta WC0
        jsr WCOPY
        ldx WT
        cpx #S_LEFT
        bne @bk
        ldx WC0                 ; the line left of the band (MoveTo(left - 1, top)): bit 0 of the column before
        beq @hn
        dex
        lda #$01
        bne @vl
@bk:    lda WC0                 ; right of it (MoveTo(right, top)): bit 7 of the column after
        clc
        adc #2
        cmp #40
        bcs @hn
        tax
        lda #$80
@vl:    jsr WVLINE
@hn:    inc WI
        lda WI
        cmp #20
        bne @hb
        rts

; window cells (WC0.., WR0..) of the new frame (buffer WRX, camera CAMX / CAMY) -> the shown buffer (WWX, WOX / WOY):
; the whole band read into WBIG with the new frame's RAM in, then written with the shown one's (two switches a band);
; along a row the cells follow each other in the screen (the ring wraps at &8000 -> &5800, a page boundary)
WCOPY:  lda WRX
        jsr WSETX
        lda #0
        sta Q5                  ; pass 0: read
        jsr WPASS
        lda WWX
        jsr WSETX
        inc Q5                  ; pass 1: write
        jsr WPASS
        lda #0
        jmp WSETX

WPASS:  lda #<WBIG
        sta SRC
        lda #>WBIG
        sta SRC+1
        lda WR0
        sta WR
@r:     lda WC0
        sta WC
        lda Q5
        bne @d
        clc
        lda WR
        adc CAMY
        tax
        clc
        lda WC
        adc CAMX
        tay
        jsr CELLADDR
        jmp @s
@d:     jsr WDEST
@s:     lda WNC
        sta Q6                  ; cells to go in this row
@c:     ldy #0
        lda Q5
        bne @w
        .repeat 8
        lda (SCR),y
        sta (SRC),y
        iny
        .endrepeat
        jmp @nx
@w:     .repeat 8
        lda (SRC),y
        sta (SCR),y
        iny
        .endrepeat
@nx:    clc
        lda SRC
        adc #8
        sta SRC
        bcc :+
        inc SRC+1
:       clc
        lda SCR
        adc #8
        sta SCR
        bcc :+
        inc SCR+1
        lda SCR+1
        cmp #$80
        bne :+
        lda #$58
        sta SCR+1
:       dec Q6
        beq :+
        jmp @c
:       inc WR
        lda WR
        sec
        sbc WR0
        cmp WNR
        beq :+
        jmp @r
:       rts

; A = 0 / 4: ACCCON X (the CPU's &3000-&7FFF: main / shadow RAM); the display bit is kept
WSETX:  sei
        sta WT+1
        lda ACCCON
        and #$FB
        ora WT+1
        sta ACCCON
        cli
        rts

; window cell WC, WR of the shown buffer -> SCR
WDEST:  clc
        lda WR
        adc WOY
        tax
        clc
        lda WC
        adc WOX
        tay
        jmp CELLADDR

; X = window column, A = bit: a black line down window rows 1-31 of the shown buffer
WVLINE: stx WC
        sta WBUF
        lda WWX
        jsr WSETX
        lda #1
        sta WR
@r:     jsr WDEST
        ldy #7
:       lda (SCR),y
        ora WBUF
        sta (SCR),y
        dey
        bpl :-
        inc WR
        lda WR
        cmp #32
        bne @r
        lda #0
        beq WSETX

; A = window row, Y = line in it: a black line across the shown buffer
WHLINE: sta WR
        sty WBUF
        lda WWX
        jsr WSETX
        lda #0
        sta WC
@c:     jsr WDEST
        ldy WBUF
        lda #$FF
        sta (SCR),y
        inc WC
        lda WC
        cmp #40
        bne @c
        lda #0
        beq WSETX

; ===================================================================== the Mac's "Time Bonus = n" box
; G-PlaySetUp.p CheckForTimeBonus, B&W: (190, 100)-(312, 117) painted black, the rectangle inset 1 framed and the text
; (MoveTo(left + 3, bottom - 4)) XORed - white on black - on the screen, then 30 ticks (25 vsyncs here) before the room
; changes.  Core TIMEBONUS (SetRoomState, before the room build) calls this: the shadow buffer is made the one shown
; (the build uses main RAM) and the box drawn into it, where the room's (190, 100) is - always in the window, but the
; camera's rightmost position starts at x 192.  The text: the strip font (bank 5's FONTD, copied here: the Mac's is
; Palatino 12), its baseline (glyph row 6) on the Mac's.  The strip does not show the message (BONUST := 0).
BOXW    = 122
BOXH    = 17
BXL:    .res 2                  ; the box's left
SPY:    .res 2                  ; HSPAN: line, pixels SPX0 .. SPX1, colour SPC (0 white, $FF black)
SPX0:   .res 2
SPX1:   .res 2
SPC:    .res 1
BXC:    .res 1                  ; text: X kept
BXD:    .res 6                  ; the digits, then 0
FONT7:  .incbin "FONT"          ; build/data/FONT: 94 x 8 glyph rows, then 94 widths
BXTXT:  .byte "Time Bonus = ",0

TBBOX:
        lda #0
        sta BONUST
        jsr SHOWSHADOW          ; (io.s) the shadow buffer shown
        lda BCX+1               ; left = max(190, the window's left)
        asl
        asl
        asl
        cmp #190
        bcs :+
        lda #190
:       sta BXL
        lda #0
        sta BXL+1
        lda #4
        jsr WSETX
        lda #100                ; PaintRect: black
        sta SPY
        lda #0
        sta SPY+1
@fill:  lda #0
        ldx #BOXW-1
        ldy #$FF
        jsr BXSPAN
        inc SPY
        lda SPY
        cmp #100+BOXH
        bne @fill
        lda #101                ; FrameRect of the rectangle inset 1, XOR: white
        jsr BXFRAMEH
        lda #100+BOXH-2
        jsr BXFRAMEH
        lda #102
        sta SPY
@side:  lda #1
        tax
        ldy #0
        jsr BXSPAN
        lda #BOXW-2
        tax
        ldy #0
        jsr BXSPAN
        inc SPY
        lda SPY
        cmp #100+BOXH-2
        bne @side
        lda BONUSV              ; the number: up to 2,304 (256 x (40 div 5 + 1)): 4 digits, no leading zeros
        sta NUM
        lda BONUSV+1
        sta NUM+1
        ldx #0
        ldy #3
@dig:   lda #0
        sta T0
@sub:   lda NUM
        sec
        sbc DECLO,y
        pha
        lda NUM+1
        sbc DECHI,y
        bcc @dd
        sta NUM+1
        pla
        sta NUM
        inc T0
        bne @sub
@dd:    pla
        lda T0
        bne @put
        cpx #0
        bne @put
        cpy #0
        bne @nx
@put:   ora #'0'
        sta BXD,x
        inx
@nx:    dey
        bpl @dig
        lda #0
        sta BXD,x
        clc                     ; the pen: MoveTo(left + 3, bottom - 4); glyph row 6 on the baseline
        lda BXL
        adc #3
        sta BTX
        lda #0
        sta BTX+1
        ldx #0
@t:     lda BXTXT,x
        beq @tdig
        jsr BXCHAR
        inx
        bne @t
@tdig:  ldx #0
@d2:    lda BXD,x
        beq @done
        jsr BXCHAR
        inx
        bne @d2
@done:  lda #0
        jsr WSETX
        lda #25                 ; 30 of the Mac's ticks
        jmp WAITV
DECLO:  .byte <1, <10, <100, <1000
DECHI:  .byte >1, >10, >100, >1000

; A = line: the frame's top / bottom (box columns 1 .. BOXW-2) in white
BXFRAMEH:
        sta SPY
        lda #1
        ldx #BOXW-2
        ldy #0
; A, X = first / last pixel in the box, Y = colour: one span on line SPY
BXSPAN: sty SPC
        clc
        adc BXL
        sta SPX0
        lda #0
        adc BXL+1
        sta SPX0+1
        txa
        clc
        adc BXL
        sta SPX1
        lda #0
        adc BXL+1
        sta SPX1+1
        jmp HSPAN

; A = character, X kept: its glyph at the pen BTX, rows 0-7 on lines 107-114 (row 6 = the Mac's baseline, 113);
; set pixels white (XOR on the black box); the pen moves on by width + 1
BXCHAR: stx BXC
        sec
        sbc #32
        sta T1                  ; glyph index
        lda #107
        sta SPY
        lda #0
        sta SPY+1
        sta T2                  ; row
@row:   lda T1                  ; P2 = FONT7 + index * 8 + row
        asl
        asl
        asl
        sta P2
        lda T1
        lsr
        lsr
        lsr
        lsr
        lsr
        sta P2+1
        clc
        lda P2
        adc T2
        adc #<FONT7
        sta P2
        lda P2+1
        adc #>FONT7
        sta P2+1
        ldy #0
        lda (P2),y
        sta T3
        lda BTX
        sta SPX0
        lda BTX+1
        sta SPX0+1
@px:    asl T3
        bcc @nx
        lda SPX0
        sta SPX1
        lda SPX0+1
        sta SPX1+1
        lda #0
        sta SPC
        jsr HSPAN
@nx:    inc SPX0
        bne :+
        inc SPX0+1
:       lda T3
        bne @px
        inc SPY
        inc T2
        lda T2
        cmp #8
        bne @row
        ldx T1                  ; the pen: + width + 1
        sec
        lda BTX
        adc FONT7+752,x
        sta BTX
        bcc :+
        inc BTX+1
:       ldx BXC
        rts

; one line SPY of room pixels SPX0 .. SPX1 (inclusive, 16 bit) := SPC (0 white, $FF black) in the buffer ACCCON X
; points at (the caller makes sure it is in the window: CELLADDR wraps any cell into the screen ring)
HSPAN:  lda SPY+1               ; Q4 = cell row, Q5 = line in it
        lsr
        lda SPY
        ror
        lsr
        lsr
        sta Q4
        lda SPY
        and #7
        sta Q5
        lda SPX0+1              ; Q6 = first cell column, Q7 = last
        lsr
        lda SPX0
        ror
        lsr
        lsr
        sta Q6
        lda SPX1+1
        lsr
        lda SPX1
        ror
        lsr
        lsr
        sta Q7
@c:     lda #$FF
        sta Q8
        lda Q6
        cmp Q7
        bne :+
        lda SPX1                ; the last cell: bits up to SPX1 & 7
        and #7
        tax
        lda RMSK7,x
        sta Q8
:       lda SPX0+1              ; the first cell: bits from SPX0 & 7 (SPX0 moves on to the next cell below)
        lsr
        lda SPX0
        ror
        lsr
        lsr
        cmp Q6
        bne :+
        lda SPX0
        and #7
        tax
        lda LMSK7,x
        and Q8
        sta Q8
:       ldx Q4
        ldy Q6
        jsr CELLADDR
        ldy Q5
        lda SPC
        eor (SCR),y
        and Q8
        eor (SCR),y
        sta (SCR),y
        inc Q6
        lda Q7
        cmp Q6
        bcs @c
        rts
LMSK7:  .byte $FF, $7F, $3F, $1F, $0F, $07, $03, $01
RMSK7:  .byte $80, $C0, $E0, $F0, $F8, $FC, $FE, $FF

; ===================================================================== the windows' lightning
; The Mac (G-PlayActive.p MonitorStorm / DrawFlipScene, G-PlayUtils.p FrameWindow), B&W: in a room with a window,
; three bolts are made for the window's panes (windowRgn: two rectangles); every Randomize(300) ticks (the first after
; 120 + Randomize(120)) one of them is XORed onto the screen in phases 1, 2 and 3 (on, off, on: PenSize(2, 2),
; LineTo each joint, Move(0, 2) after each), phase 4 fills the panes black on the screen and in the room's working
; copy, then the thunder sounds and the next is scheduled.  Here: STORM (core LOGICEND, once an update) keeps the
; phases; BOLTDRAW (render.s DRAWALL, under the objects) draws the bolt in white into the frame being drawn in
; phases 1 and 3 (the panes are black: XOR = white; a buffer keeps its phase 1 bolt for its phase 3 frame); phase 4
; puts the (black) panes back from the clean room in both buffers (PANESBLACK).  The bolts are made at the first
; flash of a visit (the panes, WININFO, come with the room's cycle pictures, after STORMINIT); Randomize of a width
; over 255: 2 x Randomize(w / 2) + Randomize(2).
STPH:   .res 1                  ; 0 waiting, 1-4 flashing
STWT:   .res 2                  ; the tick of the next flash
STB:    .res 2
STDL:   .res 2
BSTATE: .res 1                  ; the bolt table: 0 no bolts yet, 1-7 the next segment to record, 8 ready
BLTN    = 266                   ; lines of the panes' union, at most (a window is at most 301 high)
.assert 3*BLTN > 768 .and 3*BLTN < 1024, error, "BSTEP clears 3 pages + the rest"
BLT:    .res 3*BLTN             ; the bolt WHICH per line of the union from UT: pane-clipped run x0 (word), pixels (0: none)
WHICH:  .res 1                  ; the bolt, 0-2
BOLTS:  .res 3*8*4              ; per bolt 8 joints: x, y (words)
BTI:    .res 1                  ; scratch
BTJ:    .res 1
BTX:    .res 2                  ; the pen
BTY:    .res 2
BTX1:   .res 2                  ; the segment's end
BTY1:   .res 2
BLDX:    .res 2                  ; Bresenham
BLDY:    .res 2
BERR:   .res 2
BSX:    .res 1
BN:     .res 2
UL:     .res 2                  ; the union of the panes (tempRect)
UT:     .res 2
UR:     .res 2
UB:     .res 2
UTI:    .res 1                  ; its height div 7 (tempInt)
CLW:    .res 8                  ; the window's room pixels: left, right (inclusive), top, bottom
LNV:     .res 1                  ; BPEN: a run is open
LNY:     .res 2                  ;   its upper line
LA0:    .res 2                  ;   the run on LNY
LA1:    .res 2
LB0:    .res 2                  ;   on LNY + 1 (LA0 + 4: LGROW / BROW index them by X / Y = 0 / 4)
LB1:    .res 2
Q2:     .res 1                  ; scratch (the core's T0-T6 are few)
Q3:     .res 1
Q4:     .res 1
Q5:     .res 1
Q6:     .res 1
Q7:     .res 1
Q8:     .res 1

STORMINIT:
        lda #0
        sta STPH
        sta BSTATE
        lda HASWIN
        beq STORMRTS
        lda #120
        ldx #120
; A = base ticks, X = range: the next flash at GTICK + base + Randomize(range)
STSCHED:
        sta STB
        txa
        FARCALL RANDOMIZE
        clc
        adc STB
        sta STDL
        lda #0
        rol a
        sta STDL+1
        clc
        lda GTICK
        adc STDL
        sta STWT
        lda GTICK+1
        adc STDL+1
        sta STWT+1
STORMRTS:
        rts

STORM:  lda HASWIN
        beq STORMRTS
        lda ROOMON              ; (not while a room change is under way)
        beq STORMRTS
        lda STPH
        bne @ph
        lda BSTATE              ; waiting: the bolt's table first, a step an update
        cmp #8
        bcs :+
        jmp BSTEP
:       sec                     ; TickCount > time -> phase 1 (the 16-bit difference's sign: GTICK wraps)
        lda STWT
        sbc GTICK
        lda STWT+1
        sbc GTICK+1
        bpl STORMRTS
        inc STPH
        rts
@ph:    cmp #4
        bcs @end
        inc STPH
        lda STPH
        cmp #4
        bne STORMRTS
        jmp PANESBLACK          ; phase 4: the panes black
@end:   lda #0                  ; whatPhase > 3: 0, the next bolt and time, the thunder
        sta STPH
        lda #3
        FARCALL RANDOMIZE
        cmp WHICH
        sta WHICH
        beq :+
        lda #1                  ; another bolt: its table is made while waiting
        sta BSTATE
:
        lda #150                ; Randomize(300) = 2 x Randomize(150) + Randomize(2)
        FARCALL RANDOMIZE
        sta STB
        lda #2
        FARCALL RANDOMIZE
        lsr a                   ; C = the odd tick
        rol STB                 ; STB = 2 x r + odd (9 bits: C)
        lda #0
        rol a
        sta STB+1
        clc
        lda GTICK
        adc STB
        sta STWT
        lda GTICK+1
        adc STB+1
        sta STWT+1
        SOUND 17                ; Thunder
        rts

; (FADEOUT) no flash going on
STORMOFF:
        lda #0
        sta STPH
        rts

; FrameWindow: three bolts in tempRect (the panes' union): joint 0 at (left + Randomize(width), top), joint j at
; tempInt * j + top, x the last one's + Randomize(4 tempInt) - 2 tempInt, again until left < x < right
MAKEBOLTS:
        ldx #0                  ; union: min left / top, max right / bottom of the two panes
@u:     lda WININFO,x
        sta UL,x
        lda WININFO+1,x
        sta UL+1,x
        inx
        inx
        cpx #8
        bne @u
        ldx #0
@m:     lda WININFO+8,x         ; left, top: the smaller
        cmp UL,x
        lda WININFO+9,x
        sbc UL+1,x
        bvc :+
        eor #$80
:       bpl :+
        lda WININFO+8,x
        sta UL,x
        lda WININFO+9,x
        sta UL+1,x
:       lda UR,x                ; right, bottom: the bigger
        cmp WININFO+12,x
        lda UR+1,x
        sbc WININFO+13,x
        bvc :+
        eor #$80
:       bpl :+
        lda WININFO+12,x
        sta UR,x
        lda WININFO+13,x
        sta UR+1,x
:       inx
        inx
        cpx #4
        bne @m
        sec                     ; tempInt = (bottom - top) div 7
        lda UB
        sbc UT
        sta T0
        lda UB+1
        sbc UT+1
        sta T1
        ldx #0
:       lda T0
        sec
        sbc #7
        tay
        lda T1
        sbc #0
        bcc :+
        sta T1
        sty T0
        inx
        bne :-
:       stx UTI
        lda #0
        sta BTI                 ; bolt
@bolt:  lda BTI                 ; Y = the bolt's first byte
        asl
        asl
        asl
        asl
        asl
        tay
        sty BTJ
        sec                     ; x0 = left + Randomize(right - left)
        lda UR
        sbc UL
        sta BN
        lda UR+1
        sbc UL+1
        sta BN+1
        jsr RANDW
        clc
        ldy BTJ
        lda BN
        adc UL
        sta BOLTS,y
        lda BN+1
        adc UL+1
        sta BOLTS+1,y
        lda UT
        sta BOLTS+2,y
        lda UT+1
        sta BOLTS+3,y
        lda #1
        sta Q7                  ; joint
@joint: lda UTI                 ; Randomize(tempInt * 4) - tempInt * 2
        asl
        asl
        bne :+
        lda #1                  ; (Randomize(0) = 0)
:       sta BN
        lda #0
        sta BN+1
        jsr RANDW
        lda UTI
        asl
        sta T6
        sec
        lda BN
        sbc T6
        sta T6
        lda #0
        sbc #0
        sta T5                  ; T5:T6 = the step (signed)
        ldy BTJ
        clc
        lda BOLTS,y
        adc T6
        sta BOLTS+4,y
        lda BOLTS+1,y
        adc T5
        sta BOLTS+5,y
        lda UL                  ; left < x < right, else again
        cmp BOLTS+4,y
        lda UL+1
        sbc BOLTS+5,y
        bvc :+
        eor #$80
:       bpl @joint
        lda BOLTS+4,y
        cmp UR
        lda BOLTS+5,y
        sbc UR+1
        bvc :+
        eor #$80
:       bpl @joint
        lda UTI                 ; y = tempInt * joint + top
        ldx Q7
        lda #0
        sta T5
        clc
:       adc UTI
        bcc :+
        inc T5
        clc
:       dex
        bne :--
        adc UT
        sta BOLTS+6,y
        lda T5
        adc UT+1
        sta BOLTS+7,y
        tya
        clc
        adc #4
        sta BTJ
        inc Q7
        lda Q7
        cmp #8
        beq :+
        jmp @joint
:       inc BTI
        lda BTI
        cmp #3
        beq :+
        jmp @bolt
:       lda #3
        FARCALL RANDOMIZE
        sta WHICH
        rts

; BN = range (16 bit, under 512) -> BN = a random number below it
RANDW:  lda BN+1
        bne :+
        lda BN
        FARCALL RANDOMIZE
        sta BN
        rts
:       lsr BN+1                ; 2 x Randomize(range / 2) + Randomize(2)
        ror BN
        lda BN
        FARCALL RANDOMIZE
        sta BN
        lda #2
        FARCALL RANDOMIZE
        lsr a
        rol BN
        lda #0
        rol a
        sta BN+1
        rts

; phase 4: FillRgn(windowRgn, black) on the screen and the room's copy.  Our panes are all black in the clean room
; (checked for every window of both houses against tools/render_room.py), so that is the clean room put back: HAL_REFRESH
; of both panes (each under 256 lines; two pending become their union, or a full redraw) - it also takes the bolt
; out of the buffer that has it.
PANESBLACK:
        ldx #0
        jsr @pane
        ldx #8
@pane:  lda WININFO+1,x         ; columns l div 8 .. (r - 1) div 8
        lsr
        lda WININFO,x
        ror
        lsr
        lsr
        sta CC_COL
        sec
        lda WININFO+4,x
        sbc #1
        sta Q2
        lda WININFO+5,x
        sbc #0
        lsr
        lda Q2
        ror
        lsr
        lsr
        sec
        sbc CC_COL
        clc
        adc #1
        sta SW
        lda WININFO+2,x         ; lines t .. b - 1
        sta Y16
        lda WININFO+3,x
        sta Y16+1
        sec
        lda WININFO+6,x
        sbc WININFO+2,x
        sta SH
        txa
        pha
        FARCALL HAL_REFRESH
        pla
        tax
        rts

; while waiting (STORM): BSTATE 0: the bolts (MAKEBOLTS); 1: the table emptied, the pen at joint 0; 1-7: segment
; BSTATE recorded (LineTo the joint, Move(0, 2)); after 7 the last lines; 8: ready
BSTEP:  lda BSTATE
        bne :+
        jsr MAKEBOLTS
        lda #1
        sta BSTATE
        rts
:       cmp #1
        bne @seg
        ldx #0                  ; empty: 3 pages + the rest (exactly 3 * BLTN bytes)
        txa
:       sta BLT,x
        sta BLT+256,x
        sta BLT+512,x
        inx
        bne :-
        ldx #3*BLTN-768
:       sta BLT+767,x
        dex
        bne :-
        sta LNV
        lda WHICH               ; the pen: joint 0
        asl
        asl
        asl
        asl
        asl
        tay
        lda BOLTS,y
        sta BTX
        lda BOLTS+1,y
        sta BTX+1
        lda BOLTS+2,y
        sta BTY
        lda BOLTS+3,y
        sta BTY+1
@seg:   lda WHICH               ; LineTo(joint BSTATE), Move(0, 2)
        asl
        asl
        asl
        sta Q2
        lda BSTATE
        clc
        adc Q2
        asl
        asl
        tay
        lda BOLTS,y
        sta BTX1
        lda BOLTS+1,y
        sta BTX1+1
        lda BOLTS+2,y
        sta BTY1
        lda BOLTS+3,y
        sta BTY1+1
        jsr BLINE
        clc
        lda BTY
        adc #2
        sta BTY
        bcc :+
        inc BTY+1
:       inc BSTATE
        lda BSTATE
        cmp #8
        bne :+
        jmp BFLUSHALL
:       rts

; (render.s DRAWALL, the buffer BACK with ACCCON X set for it) phases 1 and 3: the bolt's table, the lines and pixels
; in the window, white
BOLTDRAW:
        lda HASWIN
        beq @no
        lda STPH
        cmp #1
        beq :+
        cmp #3
        beq :+
@no:    rts
:       lda CAMX                ; the window in room pixels: x CAMX*8 .. +319, y CAMY*8 + 8 .. +255
        asl
        asl
        asl
        sta CLW
        lda #0
        rol a
        sta CLW+1
        clc
        lda CLW
        adc #<319
        sta CLW+2
        lda CLW+1
        adc #>319
        sta CLW+3
        lda CAMY                ; (CLW+4 / +6: the first / last line)
        asl
        asl
        asl
        clc
        adc #STRIP_LINES
        sta CLW+4
        lda #0
        sta CLW+5
        lda CLW+4
        clc
        adc #255-STRIP_LINES
        sta CLW+6
        lda #0
        adc #0
        sta CLW+7
        lda UT                  ; SPY = max(UT, the window's first line); BN = lines to go = min(UB - 1, last) - SPY + 1
        sta SPY
        lda UT+1
        sta SPY+1
        lda SPY
        cmp CLW+4
        lda SPY+1
        sbc CLW+5
        bcs :+
        lda CLW+4
        sta SPY
        lda CLW+5
        sta SPY+1
:       sec
        lda UB
        sbc #1
        sta BN
        lda UB+1
        sbc #0
        sta BN+1
        lda CLW+6
        cmp BN
        lda CLW+7
        sbc BN+1
        bcs :+
        lda CLW+6
        sta BN
        lda CLW+7
        sta BN+1
:       sec                     ; (last - SPY + 1)
        lda BN
        sbc SPY
        sta BN
        lda BN+1
        sbc SPY+1
        sta BN+1
        bpl :+
        rts
:       inc BN
        bne :+
        inc BN+1
:       sec                     ; P2 = BLT + (SPY - UT) * 3
        lda SPY
        sbc UT
        sta Q2
        lda SPY+1
        sbc UT+1
        sta Q3
        lda Q2
        asl
        sta P2
        lda Q3
        rol
        sta P2+1
        clc
        lda P2
        adc Q2
        sta P2
        lda P2+1
        adc Q3
        sta P2+1
        clc
        lda P2
        adc #<BLT
        sta P2
        lda P2+1
        adc #>BLT
        sta P2+1
@line:  ldy #2
        lda (P2),y
        beq @next
        sec                     ; SPX1 = x0 + n - 1, SPX0 = x0; then clipped to the window
        sbc #1
        ldy #0
        clc
        adc (P2),y
        sta SPX1
        lda (P2),y
        sta SPX0
        iny
        lda (P2),y
        sta SPX0+1
        adc #0
        sta SPX1+1
        lda SPX0
        cmp CLW
        lda SPX0+1
        sbc CLW+1
        bcs :+
        lda CLW
        sta SPX0
        lda CLW+1
        sta SPX0+1
:       lda CLW+2
        cmp SPX1
        lda CLW+3
        sbc SPX1+1
        bcs :+
        lda CLW+2
        sta SPX1
        lda CLW+3
        sta SPX1+1
:       lda SPX1
        cmp SPX0
        lda SPX1+1
        sbc SPX0+1
        bcc @next
        lda #0
        sta SPC
        jsr HSPAN
@next:  clc
        lda P2
        adc #3
        sta P2
        bcc :+
        inc P2+1
:       inc SPY
        bne :+
        inc SPY+1
:       lda BN
        bne :+
        dec BN+1
:       dec BN
        lda BN
        ora BN+1
        beq :+
        jmp @line
:       rts

; the pen (2 x 2) from BTX, BTY to BTX1, BTY1 (Bresenham, every pen position; BTX / BTY end at the end point)
BLINE:  sec                     ; BLDX = |dx|, BSX = sign
        lda BTX1
        sbc BTX
        sta BLDX
        lda BTX1+1
        sbc BTX+1
        sta BLDX+1
        ldx #1
        bcs :+
        ldx #$FF
        sec
        lda #0
        sbc BLDX
        sta BLDX
        lda #0
        sbc BLDX+1
        sta BLDX+1
:       stx BSX
        sec                     ; BLDY = dy (the joints go down: >= 0 - the Move(0, 2) can make it -1 .. -2)
        lda BTY1
        sbc BTY
        sta BLDY
        lda BTY1+1
        sbc BTY+1
        sta BLDY+1
        bpl :+
        lda #0                  ; (going up 1-2 lines: drawn as level - the next joint is that much lower)
        sta BLDY
        sta BLDY+1
:       lda BLDX                 ; BN = steps = max(BLDX, BLDY); BERR = steps / 2
        cmp BLDY
        lda BLDX+1
        sbc BLDY+1
        bcc @ymaj
        lda BLDX
        sta BN
        lda BLDX+1
        sta BN+1
        jmp @go
@ymaj:  lda BLDY
        sta BN
        lda BLDY+1
        sta BN+1
@go:    lda BN+1
        lsr
        sta BERR+1
        lda BN
        ror
        sta BERR
@p:     jsr BPEN
        lda BN
        ora BN+1
        beq @rts
        lda BN
        bne :+
        dec BN+1
:       dec BN
        lda BLDX                 ; x-major (BLDX >= BLDY): x every step, y when the error runs out; y-major the other way
        cmp BLDY
        lda BLDX+1
        sbc BLDY+1
        bcc @ys
        jsr BSTEPX
        sec
        lda BERR
        sbc BLDY
        sta BERR
        lda BERR+1
        sbc BLDY+1
        sta BERR+1
        bpl @p
        jsr BSTEPY
        clc
        lda BERR
        adc BLDX
        sta BERR
        lda BERR+1
        adc BLDX+1
        sta BERR+1
        jmp @p
@ys:    jsr BSTEPY
        sec
        lda BERR
        sbc BLDX
        sta BERR
        lda BERR+1
        sbc BLDX+1
        sta BERR+1
        bpl @p
        jsr BSTEPX
        clc
        lda BERR
        adc BLDY
        sta BERR
        lda BERR+1
        adc BLDY+1
        sta BERR+1
        jmp @p
@rts:   lda BTX1                ; (the pen ends at the end point)
        sta BTX
        lda BTX1+1
        sta BTX+1
        lda BTY1
        sta BTY
        lda BTY1+1
        sta BTY+1
        rts
BSTEPX: lda BSX
        bmi :+
        inc BTX
        bne @r
        inc BTX+1
@r:     rts
:       lda BTX
        bne :+
        dec BTX+1
:       dec BTX
        rts
BSTEPY: inc BTY
        bne :+
        inc BTY+1
:       rts

; the pen at BTX, BTY covers x, x+1 on lines y and y+1.  The pen positions come in order, y never goes back and x moves
; by at most 1, so each line's pixels are one run: LA0..LA1 on line LNY and LB0..LB1 on LNY + 1 grow until y moves on,
; then a finished line is clipped to its pane and recorded once (BFLUSHA / BFLUSHB -> BROW)
BPEN:   lda LNV
        beq @new
        lda BTY                 ; y = LNY: both lines grow
        cmp LNY
        bne @nx
        lda BTY+1
        cmp LNY+1
        bne @nx
        ldx #0
        jsr LGROW
        ldx #4
        jmp LGROW
@nx:    clc                     ; y = LNY + 1: line LNY done, LNY + 1 becomes the upper one
        lda LNY
        adc #1
        sta Q2
        lda LNY+1
        adc #0
        cmp BTY+1
        bne @far
        lda Q2
        cmp BTY
        bne @far
        jsr BFLUSHA
        ldx #3
:       lda LB0,x
        sta LA0,x
        dex
        bpl :-
        lda BTY
        sta LNY
        lda BTY+1
        sta LNY+1
        ldx #0
        jsr LGROW
        jmp @pen
@far:   jsr BFLUSHA             ; further down (the Move(0, 2) gap): both done
        jsr BFLUSHB
@new:   lda #1
        sta LNV
        lda BTY
        sta LNY
        lda BTY+1
        sta LNY+1
        jsr @pen
        ldx #3
:       lda LB0,x
        sta LA0,x
        dex
        bpl :-
        rts
@pen:   lda BTX                 ; LB := x .. x + 1
        sta LB0
        clc
        adc #1
        sta LB1
        lda BTX+1
        sta LB0+1
        adc #0
        sta LB1+1
        rts

; X = 0: LA0..LA1, 4: LB0..LB1 := its union with x .. x + 1
LGROW:  lda BTX
        cmp LA0,x
        lda BTX+1
        sbc LA0+1,x
        bcs :+
        lda BTX
        sta LA0,x
        lda BTX+1
        sta LA0+1,x
:       clc
        lda BTX
        adc #1
        sta Q2
        lda BTX+1
        adc #0
        sta Q3
        lda LA1,x
        cmp Q2
        lda LA1+1,x
        sbc Q3
        bcs :+
        lda Q2
        sta LA1,x
        lda Q3
        sta LA1+1,x
:       rts

; the end of the bolt: the lines still open
BFLUSHALL:
        lda LNV
        beq :+
        lda #0
        sta LNV
        jsr BFLUSHA
        jmp BFLUSHB
:       rts

BFLUSHA:
        lda LNY
        sta SPY
        lda LNY+1
        sta SPY+1
        ldx #0
        beq BROW
BFLUSHB:
        clc
        lda LNY
        adc #1
        sta SPY
        lda LNY+1
        adc #0
        sta SPY+1
        ldx #4
; line SPY, pixels LA0,x .. LA1,x: clipped to the pane on that line, into the table (BLT)
BROW:   stx Q4
        ldx #0                  ; the pane: t <= y < b
        jsr @in
        bcc @got
        ldx #8
        jsr @in
        bcc @got
@rts:   rts
@got:   ldy Q4
        lda WININFO,x           ; SPX0 = max(run start, l), SPX1 = min(run end, r - 1)
        sta SPX0
        lda WININFO+1,x
        sta SPX0+1
        lda LA0,y
        cmp SPX0
        lda LA0+1,y
        sbc SPX0+1
        bmi :+
        lda LA0,y
        sta SPX0
        lda LA0+1,y
        sta SPX0+1
:       sec
        lda WININFO+4,x
        sbc #1
        sta SPX1
        lda WININFO+5,x
        sbc #0
        sta SPX1+1
        lda SPX1
        cmp LA1,y
        lda SPX1+1
        sbc LA1+1,y
        bmi :+
        lda LA1,y
        sta SPX1
        lda LA1+1,y
        sta SPX1+1
:       lda SPX1                ; empty: SPX1 < SPX0
        cmp SPX0
        lda SPX1+1
        sbc SPX0+1
        bmi @rts
        sec                     ; P2 = BLT + (SPY - UT) * 3
        lda SPY
        sbc UT
        sta Q2
        lda SPY+1
        sbc UT+1
        sta Q3
        lda Q2
        asl
        sta P2
        lda Q3
        rol
        sta P2+1
        clc
        lda P2
        adc Q2
        sta P2
        lda P2+1
        adc Q3
        sta P2+1
        clc
        lda P2
        adc #<BLT
        sta P2
        lda P2+1
        adc #>BLT
        sta P2+1
        ldy #0
        lda SPX0
        sta (P2),y
        iny
        lda SPX0+1
        sta (P2),y
        iny
        sec
        lda SPX1
        sbc SPX0
        clc
        adc #1
        sta (P2),y
        rts
; X = pane offset in WININFO: C = 0 when its t <= SPY < b
@in:    lda SPY
        cmp WININFO+2,x
        lda SPY+1
        sbc WININFO+3,x
        bmi @no
        lda SPY
        cmp WININFO+6,x
        lda SPY+1
        sbc WININFO+7,x
        bpl @no
        clc
        rts
@no:    sec
        rts

; ===================================================================== no sound during disc access
; The vsync event's sound engine pages ROMs and the shadow RAM; while the DFS reads or writes that hung the Master
; (the high-score save, with the carriage return's sound still playing).  QUIET: wait up to ~1 s for the sound
; to end, then stop it; returns with the engine idle (or after a timeout: the vsync event may be off).
QUIET:  lda #4
        sta QTN
@try:   ldx #0
        ldy #0
@w:     lda SNDNEW
        ora SNDCUR
        beq @rts
        dex
        bne @w
        dey
        bne @w
        dec QTN
        beq @rts
        lda QTN
        cmp #1
        bne @try
        lda #SNDID_99           ; the last try: stop it
        sta SNDNEW
        bne @try
@rts:   rts
QTN:    .res 1

; ---------------------------------------------------------------- chain to the title, with a fault catcher
; (user 2026-11-29: "Bad program" after the high scores - BASIC says that for any BRK once the game has
; overwritten its program, so the real error is lost.)  CHAIN7 (from gover.s, the game over) points BRKV at
; CATCHS (main RAM, pages this bank, CATCH7) and runs the title; title.s STARTGAME puts the old vector
; back (PREF_OLDBRK) before the game loads.  Any error in *RUN TITLE or in the title shows its number, message
; and the address of the BRK (a message from a sideways ROM may read as garbage: the MOS pages the language).
CHAIN7: sei
        lda BRKV
        sta PREF_OLDBRK
        lda BRKV+1
        sta PREF_OLDBRK+1
        ldx #CATCHT_N - 1       ; the entry into &07F0: the end of the language workspace, which neither the
:       lda CATCHT,x            ;   title nor anything it loads touches (it was in GOVER's data at &46BF, under
        sta CATCHS,x            ;   the title's TABOUT once that came)
        dex
        bpl :-
        lda #<CATCHS
        sta BRKV
        lda #>CATCHS
        sta BRKV+1
        cli
        ldx #<CMDT
        ldy #>CMDT
        jsr OSCLI
        ldx #MSGRET-MSGS        ; (the title returned: should not happen)
        jsr CPRINT
        jmp CHALT
CMDT:   .byte "RUN TITLE",13
CATCHS = $07F0                  ; (link.cfg: LOW ends at &07EF)
CATCHT: lda #7                  ; (copied to CATCHS)
        sta ROMSEL_SH
        sta ROMSEL
        jmp CATCH7
CATCHT_N = * - CATCHT
        .assert CATCHT_N <= 16, error, "CATCHS: 16 bytes at &07F0"

CATCH7: ldx #$FF
        txs
        lda ACCCON              ; main RAM for the CPU and the display
        and #$FA
        sta ACCCON
        ldx #MSGERR-MSGS
        jsr CPRINT
        ldy #0
        lda ($FD),y             ; the error number
        jsr CHEX
        ldx #MSGAT-MSGS
        jsr CPRINT
        lda $FD                 ; the BRK itself: one before the error number
        sec
        sbc #1
        tax
        lda $FE
        sbc #0
        jsr CHEX
        txa
        jsr CHEX
        ldx #MSGNL-MSGS
        jsr CPRINT
        ldy #1                  ; the message
:       lda ($FD),y
        beq :+
        jsr OSWRCH
        iny
        bne :-
:       ldx #MSGEND-MSGS
        jsr CPRINT
CHALT:  jmp CHALT

CHEX:   pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @dig
        pla
        and #15
@dig:   cmp #10
        bcc :+
        adc #6
:       adc #'0'
        jmp OSWRCH

; X = offset of a 0-terminated message in MSGS
CPRINT: lda MSGS,x
        beq :+
        jsr OSWRCH
        inx
        bne CPRINT
:       rts

MSGS:
MSGERR: .byte 22,7,"Glider: error &",0
MSGAT:  .byte " at &",0
MSGNL:  .byte 13,10,0
MSGEND: .byte 13,10,10,"Please note this down for the port.",0
MSGRET: .byte 22,7,"Glider: the title program returned.",0

; ===================================================================== the house files (2026-12-01: every house)
; One disc file per house file (tools/bbc_assets.py house_files): H<chain letter><file> on drive 0 or 2 (the title's
; PREF_HOUSE / PREF_HDRV): [the chain's high scores, SCLEN bytes, in file 0] the header (HDR_SIZE), the room index
; (per room: offset 3 bytes, length 2), then each room's LZSA2 block.  The file stays open while its rooms are played
; (HFH); a room's block is read byte by byte (OSBGET: any DFS) to end at ROOMPACKEND and unpacked to LOADBUF.
.zeropage
HFPTR:  .res 4                  ; OSARGS: the file pointer
.segment "FAR7"
HFH:    .byte 0                 ; the open house file's handle (0: none)
HFIDX:  .res 5 * MAXROOMS       ; its room index
HFNAME: .byte ":0.HA0", 13

; HOUSE = the chain's file -> open it (the one before closed), header -> HDR, index -> HFIDX
HOPEN:  jsr HCLOSE
        lda #$FF
        sta CACHEDGRP
        ldx HOUSE               ; PREF_HDRV bit HOUSE: drive 2, else 0
        lda #1
:       dex
        bmi :+
        asl a
        bne :-
:       and PREF_HDRV
        beq :+
        lda #2
:       ora #'0'
        sta HFNAME+1
        lda PREF_HOUSE
        clc
        adc #'A'
        sta HFNAME+4
        lda HOUSE
        ora #'0'
        sta HFNAME+5
        lda #$40                ; open for reading
        ldx #<HFNAME
        ldy #>HFNAME
        jsr OSFIND
        sta HFH
        lda #0                  ; the header: after the scores in file 0
        sta HFPTR+2
        sta HFPTR+3
        ldx #<SCLEN
        ldy #>SCLEN
        lda HOUSE
        beq :+
        ldx #0
        ldy #0
:       stx HFPTR
        sty HFPTR+1
        jsr HSEEK
        ldx #0
:       jsr OSBGET
        sta HDR,x
        inx
        cpx #HDR_SIZE
        bne :-
        ldx #0
:       jsr OSBGET
        sta HFIDX,x
        inx
        cpx #5 * MAXROOMS
        bne :-
        rts

; the house file closed (no room is cached any more)
HCLOSE: lda HFH
        beq :+
        tay
        lda #0
        sta HFH
        jsr OSFIND
        lda #$FF                ; (the filing system paged its ROM)
        sta CURBANK
:       rts

; PTR := HFPTR
HSEEK:  ldy HFH
        ldx #HFPTR
        lda #1
        jmp OSARGS

; A = room - 1 -> its block -> unpacked to LOADBUF (not if it is there already: a block whose data ran past &5800
; leaves nothing to reuse there once the screen is drawn)
HROOM:  cmp CACHEDGRP
        bne :+
        rts
:       sta CACHEDGRP
        sta HFPTR+3             ; (scratch) X = room * 5
        asl a
        asl a
        adc HFPTR+3
        tax
        lda HFIDX,x
        sta HFPTR
        lda HFIDX+1,x
        sta HFPTR+1
        lda HFIDX+2,x
        sta HFPTR+2
        lda #0
        sta HFPTR+3
        sec                     ; DP = ROOMPACKEND - length: where it goes
        lda #<ROOMPACKEND
        sbc HFIDX+3,x
        sta DP
        lda #>ROOMPACKEND
        sbc HFIDX+4,x
        sta DP+1
        lda HFIDX+3,x           ; T0:T1 = bytes to read
        sta T0
        lda HFIDX+4,x
        sta T1
        jsr HSEEK
        ldy HFH
        ldx #0                  ; (X: the byte in the page of DP)
@rd:    lda T0
        ora T1
        beq @done
        jsr OSBGET
        sta (DP,x)
        inc DP
        bne :+
        inc DP+1
:       lda T0
        bne :+
        dec T1
:       dec T0
        jmp @rd
@done:  lda #$FF                ; (the filing system paged its ROM)
        sta CURBANK
        sec                     ; the block starts at (end - 2) - its length
        lda #<(ROOMPACKEND-2)
        sbc ROOMPACKEND-2
        sta SRC
        lda #>(ROOMPACKEND-2)
        sbc ROOMPACKEND-1
        sta SRC+1
        lda #<LOADBUF
        sta DP
        lda #>LOADBUF
        sta DP+1
        jsr LZSA2               ; (bank 7: the decoder is here too)
        lda DP+1                ; ran past &5800: no reuse
        cmp #>PACKEND
        bcc :+
        lda #$FF
        sta CACHEDGRP
:       rts
