; (shared by the BBC title program and the C64 overlay: the includer provides VSYNC, VSYNC2, ANIMN,
; KEYS (A = edges: 1 up, 2 down, 4 select), HELP, SCORES, SHOWMENU, SPRINIT, STARTGAME)
; ===================================================================== menu loop
LOOP:   jsr VSYNC                ; the glider in one frame, the plane in the next (each drawn while the
        lda #0                   ;   beam is away from them: the C64 has no time for both in one frame)
        jsr ANIMN
        jsr VSYNC2               ; (the next frame - unless the drawing ran into it already)
        lda ANBOTH               ; (close together: both done)
        bne :+
        lda #1
        jsr ANIMN
:

.ifdef IDLE_TIPS                ; (the BBC: the Mac's idle tips after a while without a key)
        jsr IDLE                ; C=1: the tips are up, or have just gone - no keys this pass
        bcs LOOP
.endif
        jsr KEYS                ; A = key edges
        tax
        and #1                  ; up
        beq @dn
        lda MSEL
        jsr INVBAR
        lda MSEL
        bne :+
        lda #MENU_N
:       sec
        sbc #1
        sta MSEL
        jsr INVBAR
        jmp LOOP
@dn:    txa
        and #2
        beq @ok
        lda MSEL
        jsr INVBAR
        ldx MSEL
        inx
        cpx #MENU_N
        bcc :+
        ldx #0
:       stx MSEL
        txa
        jsr INVBAR
        jmp LOOP
@ok:    txa
        and #4
        beq LOOP
        lda MSEL
        beq STARTGAME
        cmp #1
        beq @hi
.ifdef MENU_EXTRA               ; (the BBC's sound / controls items)
        cmp #3
        bcc @help
        jsr MENUEXTRA
        jmp @back
@help:
.endif
        jsr HELP
        jmp @back
@hi:    jsr SCORES
@back:  jsr SHOWMENU
        jsr SPRINIT
        jmp LOOP

