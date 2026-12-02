; ===================================================================== room changes: the Mac's wipes (C64)
; The Mac leaves the old room on the screen while it builds the new one, then wipes the new one in (G-PlaySetUp.p
; ScrollForward / ScrollBackward / ScrollUp / ScrollDown: a 16 px band a tick, a black line at the band's edge);
; Transport and the light switch just draw it.  The C64 cannot keep the old room (the load buffer covers both
; screens: HAL_LOADING fades it out), so the new room comes in over the white screen: its first view is drawn
; with every cell white on white (HAL_ROOMREADY) and WIPEIN gives the cells their black ink band by band, a band
; (2 cell columns / 2 cell rows = 16 px) a frame - the Mac's speed - in the Mac's direction, the strip first.  No
; line at the edge (it would be on the old room's side, which is white here).  Transport and the light switch: a
; cut (all at once); a game's first room: the fade as before (user 2026-12-01: "Room wipes").
; The code is part of every room file's build window and runs there: WIPECOPY (HAL_ROOMREADY) makes bitmap A the
; one shown (SHOWN = 0), so the new room's first view is drawn into bitmap B and the build window in bitmap A's
; last rows is still there when WIPEIN runs (the main loop calls it before any update).  WIPECOPY also copies
; what the room's play needs in every room (link.cfg PLAYCOPY: tbbox.s's drawing loop, the music and the bass)
; to $C800 (BGROWS: used only while a room is built).
.import __PLAYCOPY_LOAD__, __PLAYCOPY_RUN__, __PLAYCOPY_SIZE__

.segment "BUILDWIN"
WIPECOPY:                       ; (two pages, whatever follows the code in the window too)
        ldx #0
        stx SHOWN
:       lda __PLAYCOPY_LOAD__,x
        sta __PLAYCOPY_RUN__,x
        lda __PLAYCOPY_LOAD__+256,x
        sta __PLAYCOPY_RUN__+256,x
        inx
        bne :-
        rts
        .assert __PLAYCOPY_SIZE__ <= 512, error, "WIPECOPY copies 512 bytes"

; (the build window, still)
; the main loop, once the first view of a new room is shown (ROOMON = 0)
WIPEIN: lda #0
        sta SPENA
        lda WVALID              ; no room before (a new game: the overlay cleared it): the fade
        bne :+
        jmp @fade
:
        lda ROOM                ; the same room again (the light switch): a cut
        cmp WROOM
        bne :+
        lda HOUSE
        cmp WROOM+1
        beq @cut
:       ldx SIDENO              ; Transport (S_WHOCARES): a cut; else the side entered by: its wipe
        beq @cut
        dex
        lda WSTL,x
        sta WS
        lda WSTH,x
        sta WS+1
        lda WW0,x
        sta WW
        lda WN0,x
        sta WN
        lda WB0,x
        sta WB
        lda WP0L,x
        sta WP
        lda WP0H,x
        sta WP+1
        ldx #39                 ; the strip (cell row 0) first, with the first band
        lda #$01
:       sta SCREEN_A,x
        sta SCREEN_B,x
        dex
        bpl :-
@band:  lda FRAMES              ; a band a frame
:       cmp FRAMES
        beq :-
        jsr WBAND
        clc
        lda WP
        adc WS
        sta WP
        lda WP+1
        adc WS+1
        sta WP+1
        dec WB
        bne @band
@cut:   lda #$01                ; (all cells black on white: the wipe leaves them so too)
        jsr FILLSCR
        jmp @done
@fade:  ldx #3                  ; the colours, white -> black ink (each a few frames)
:       lda FADEC,x
        jsr FADESTEP
        dex
        bpl :-
@done:  lda ROOM
        sta WROOM
        lda HOUSE
        sta WROOM+1
        lda #1
        sta WVALID
        sta ROOMON
        sta NEWSPR
        rts

; cells WP.. (offset in the screen): WN lines of WW cells, 40 apart -> black ink on white, both screens
WBAND:  clc
        lda WP
        adc #<SCREEN_A
        sta DSTP
        lda WP+1
        adc #>SCREEN_A
        sta DSTP+1
        clc
        lda WP
        adc #<SCREEN_B
        sta SRCP
        lda WP+1
        adc #>SCREEN_B
        sta SRCP+1
        ldx WN
@l:     ldy WW
        dey
        lda #$01
:       sta (DSTP),y
        sta (SRCP),y
        dey
        bpl :-
        clc
        lda DSTP
        adc #40
        sta DSTP
        bcc :+
        inc DSTP+1
:       clc
        lda SRCP
        adc #40
        sta SRCP
        bcc :+
        inc SRCP+1
:       dex
        bne @l
        rts

; by side entered (S_TOP 1 .. S_RIGHT 4): the first band's offset, the step, cells a line, lines, bands
;   S_TOP     (DownAFlight, ScrollDown): bottom up - room rows 23-24, then 21-22 ...
;   S_BOTTOM  (UpAFlight, ScrollUp):     top down - rows 1-2, 3-4 ...
;   S_LEFT    (AdvanceARoom, ScrollForward):  right to left - columns 38-39, 36-37 ...
;   S_RIGHT   (RetreatARoom, ScrollBackward): left to right - columns 0-1, 2-3 ...
WP0L:   .byte <(23 * 40), <40, <(40 + 38), <40
WP0H:   .byte >(23 * 40), >40, >(40 + 38), >40
WSTL:   .byte <-80, <80, <-2, <2
WSTH:   .byte >-80, >80, >-2, >2
WW0:    .byte 40, 40, 2, 2
WN0:    .byte 2, 2, 24, 24
WB0:    .byte 12, 12, 20, 20
.code
