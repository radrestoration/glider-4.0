; ===================================================================== the Mac's idle tips and the About box's
; icon slideshow (shared: the BBC title program, the C64 overlay).  The includer provides: IDLEKEY (X = $FF: no
; key down), KEYS, ABKEY (C=1: a key to leave the About page), VSYNC, SHOWMENU, the macro IDLE_PANELPAGE (makes
; IDLE_PANEL readable), ROWLO / ROWHI, SCR SRC T0 T1, gfx.s (PEN OPSTRA XMAXALL INK SCALE TGTOFF), SCRHI, and the
; tools' title_data.inc (IDLE_*, TIP*, ABOUT_*); includes title_idle.inc first and expands IDLEVARS in a BSS
; segment.

; ---------------------------------------------------------------- About: the slideshow (G-IdleUtils.p
; idleFilter) on the page, whose grid shows set ABOUT_SET0 (DITL 228's icons), the 4 sets at ABOUT_ICONS: every
; 90 ticks (ABOUT_SETV frames) screenNum = 1 2 3 0 ..., its 9 icons one by one, 2 frames before each.
; Returns on KEYCHK's key.
ABSHOW: lda #0
        sta SNUM
        sta LETUP
@set:   lda #ABOUT_SETV
        sta ABT
@wait:  jsr VSYNC
        jsr ABKEY
        bcs @rts
        dec ABT
        bne @wait
        lda SNUM
        clc
        adc #1
        and #3
        sta SNUM
        lda #0
        sta ICK
@icon:  jsr VSYNC
        jsr VSYNC
        jsr DRAWICON
        inc ICK
        lda ICK
        cmp #9
        bcc @icon
        bcs @set
@rts:   rts

; ===================================================================== idle tips (the Mac's idle mode:
; G-IdleUtils.p NewMode / DoIdle / DoAnimate; tools/title_assets.py IDLE_* for the layout).  After IDLE_WAIT
; loop passes without a key the black box with a tip replaces the menu panel; a new random tip every
; IDLE_NEW passes (the Mac's 5.3 s); modes 1-3 animate an enemy.  Any key: the menu again (the key does
; nothing else).  Drawn on the screen only: the flyers never meet the box.
; every loop pass: C=1 when the tips are up, or have just gone (the loop then skips the keys)
IDLE:   jsr RAND                ; (the generator moves on every pass: the tips depend on the timing)
        jsr IDLEKEY             ; X = a key down, or $FF (the includer's)
        lda IDLEON
        bne @on
        cpx #$FF
        bne IDLERESET
        lda IDLEW
        bne :+
        dec IDLEW+1
:       dec IDLEW
        lda IDLEW
        ora IDLEW+1
        bne IDLENO
        inc IDLEON
        IDLE_PANELPAGE          ; the panel goes: the picture under it (IDLE_PANEL)
        lda #<IDLE_PANEL
        sta SRC
        lda #>IDLE_PANEL
        sta SRC+1
        lda #IDLE_PW
        sta BW
        lda #0
        sta BSRC
        lda #IDLE_PY
        sta ELN
:       lda ELN
        ldx #IDLE_PC
        jsr PUTLINE
        inc ELN
        lda ELN
        cmp #IDLE_PY + IDLE_PH
        bcc :-
        jsr NEWRAND
        sec
        rts
@on:    cpx #$FF
        bne @wake
        jsr DOIDLE
        sec
        rts
@wake:  lda #0
        sta IDLEON
        jsr SHOWMENU
        jsr KEYS                ; (the key that ended it is no edge later)
        jsr IDLERESET
        sec
        rts
IDLERESET:
        lda #<IDLE_WAIT
        sta IDLEW
        lda #>IDLE_WAIT
        sta IDLEW+1
IDLENO: clc
        rts

; A = 0-255 (8-bit Galois LFSR, never 0)
RAND:   lda RNG
        bne :+
        lda #$5A
:       asl a
        bcc :+
        eor #$1D
:       sta RNG
        rts

; DoIdle: demoCount, NewMode(TRUE) every IDLE_NEW passes, DoAnimate in modes 1-3
DOIDLE: inc DEMOC
        lda DEMOC
        cmp #IDLE_NEW
        bcc :+
        jsr NEWRAND
:       lda DEMOM
        cmp #4
        bcs @rts
        jmp DOANIM
@rts:   rts

; NewMode(TRUE): demoMode = Randomize(lastDemo) + 1
NEWRAND:
        jsr RAND
:       cmp #11
        bcc :+
        sbc #11
        bcs :-                  ; (always)
:       clc
        adc #1
; A = mode 1-11: the box, its 4 lines, the objects of modes 9-11, the enemy of modes 1-3 (drawn by DOANIM)
NEWMODE:
        sta DEMOM
        lda #0
        sta DEMOC
        lda #$80                ; FillRect black: whole bytes 7-32, then px 264-265 of byte 33 (box 56-265)
        sta BSRC
        lda #26
        sta BW
        lda #IDLE_BY
        sta ELN
@box:   lda ELN
        ldx #IDLE_BX / 8
        jsr PUTLINE
        lda (SCR),y
        ora #$C0
        sta (SCR),y
        inc ELN
        lda ELN
        cmp #IDLE_BY + 80
        bcc @box
        lda #0                  ; the text: white
        sta TGTOFF
        sta EK
        lda #1
        sta INK
        sta SCALE
        jsr XMAXALL
        lda DEMOM               ; Y = the first line's index in IDLE_TLO
        sec
        sbc #1
        asl a
        asl a
        sta ELN
        lda #IDLE_BY + 30
        sta EHT
@txt:   ldx #IDLE_BX + 2
        ldy EHT
        jsr PEN
        ldx ELN
        lda IDLE_TLO,x
        pha
        lda IDLE_THI,x
        tax
        pla
        jsr OPSTRA
        lda EHT
        clc
        adc #13
        sta EHT
        inc ELN
        inc EK
        lda EK
        cmp #4
        bcc @txt
        lda DEMOM
        cmp #9
        bcc @enemy
        sbc #9                  ; the two objects (C = 1)
        asl a
        sta EK
        jsr @obj
        inc EK
@obj:   ldx EK
        lda IDLE_OLO,x
        sta SRC
        lda IDLE_OHI,x
        sta SRC+1
        lda IDLE_OW,x
        sta BW
        lda IDLE_OY,x
        sta ELN
        clc
        adc IDLE_OH,x
        sta EEND
        lda #0
        sta BSRC
:       ldx EK
        lda IDLE_OC,x
        tax
        lda ELN
        jsr PUTLINE
        inc ELN
        lda ELN
        cmp EEND
        bcc :-
        rts
@enemy: cmp #4
        bcs @rts
        sbc #0                  ; (C = 0: mode - 1)
        sta EK
        tax
        lda #0
        sta EPH
        lda #IDLE_ENY
        sta EY
        lda IDLE_EV,x
        sta EV
@rts:   rts

; DoAnimate: phase + 1 (past 7: 0, vertOff negated), down by vertOff; the union of the old and the new
; rectangle black, the frame in the new one - drawn line by line, top to bottom, in one go
DOANIM: inc EPH
        lda EPH
        cmp #8
        bcc :+
        lda #0
        sta EPH
        sec
        sbc EV
        sta EV
:       lda EY
        sta EOLD
        clc
        adc EV
        sta EY
        ldx EK
        lda IDLE_EC,x
        sta ECOL
        lda IDLE_EW,x
        sta BW
        lda IDLE_EH,x
        sta EHT
        txa
        asl a
        asl a
        asl a
        adc EPH
        tay
        lda IDLE_FLO,y
        sta SRC
        lda IDLE_FHI,y
        sta SRC+1
        lda EY                  ; first line: min(old, new); end: max(old, new) + height
        cmp EOLD
        bcc :+
        lda EOLD
:       sta ELN
        lda EY
        cmp EOLD
        bcs :+
        lda EOLD
:       clc
        adc EHT
        cmp #IDLE_BY + 80       ; (clipped to the box: the Mac's balloon goes 5 lines below it)
        bcc :+
        lda #IDLE_BY + 80
:       sta EEND
        lda EY
        clc
        adc EHT
        sta EBOT
@l:     lda ELN
        cmp EY
        bcc @blk
        cmp EBOT
        bcs @blk
        lda #0
        beq @go
@blk:   lda #$80
@go:    sta BSRC
        lda ELN
        ldx ECOL
        jsr PUTLINE
        inc ELN
        lda ELN
        cmp EEND
        bcc @l
        rts

; line A, byte column X: BW bytes, from (SRC) on (BSRC = 0) or black ($80); in byte column 33 (the box ends
; at its pixel 1) only the left 2 pixels.  Leaves SCR / Y at the next byte.
PUTLINE:
        stx BCOL
        pha
        lsr a
        lsr a
        lsr a
        tay
        pla
        and #7
        sta T0
        lda #0
        sta T1
        txa
        asl a
        rol T1
        asl a
        rol T1
        asl a
        rol T1
        ora T0
        clc
        adc ROWLO,y
        sta SCR
        lda T1
        adc ROWHI,y
        sta SCR+1
        lda BW
        sta BCNT
        ldy #0
@b:     lda #$FF
        bit BSRC
        bmi @put
        sty BYS
        ldy #0
        lda (SRC),y
        inc SRC
        bne :+
        inc SRC+1
:       ldy BYS
@put:   ldx BCOL
        cpx #(IDLE_BX + 210) / 8
        bne :+
        eor (SCR),y             ; (the screen's pixels 2-7 kept)
        and #$C0
        eor (SCR),y
:       sta (SCR),y
        inc BCOL
        tya
        clc
        adc #8
        tay
        bcc :+
        inc SCR+1
:       dec BCNT
        bne @b
        rts

; icon ICK of set SNUM (bank 4 paged) -> the screen: 4 cell rows of 32 bytes
        .assert <ABOUT_ICONS = 0, error, "DRAWICON: ABOUT_ICONS must be page aligned"
DRAWICON:
        lda SNUM                ; i = SNUM * 9 + ICK; data at ABOUT_ICONS + i * 128
        asl a
        asl a
        asl a
        adc SNUM                ; (C = 0 throughout: i < 36)
        adc ICK
        lsr a                   ; C = i & 1: the low byte $00 / $80
        tax
        lda #0
        ror a
        sta SRC
        txa
        clc
        adc #>ABOUT_ICONS
        sta SRC+1
        ldx ICK
        lda ICDLO,x
        sta DP
        lda ICDHI,x
        sta DP+1
        ldx #4
@row:   ldy #31
:       lda (SRC),y
        sta (DP),y
        dey
        bpl :-
        clc
        lda SRC
        adc #32
        sta SRC
        bcc :+
        inc SRC+1
:       clc
        lda DP
        adc #<320
        sta DP
        lda DP+1
        adc #>320
        sta DP+1
        dex
        bne @row
        rts
ICDLO:
.repeat 9, K
        .byte <(SCRHI * 256 + (ABOUT_ICROW + K / 3 * 4) * 320 + (ABOUT_ICCOL + K .mod 3 * 4) * 8)
.endrepeat
ICDHI:
.repeat 9, K
        .byte >(SCRHI * 256 + (ABOUT_ICROW + K / 3 * 4) * 320 + (ABOUT_ICCOL + K .mod 3 * 4) * 8)
.endrepeat

