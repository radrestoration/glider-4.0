; (shared by the BBC title program and the C64 overlay: the includer provides VSYNC, ANIMN,
; KEYS (A = edges: 1 up, 2 down, 4 select), HELP, SCORES, SHOWMENU, SPRINIT, STARTGAME)
; ===================================================================== menu loop
LOOP:   jsr VSYNC                ; the glider in one frame, the plane in the next (each drawn while the
        lda #0                   ;   beam is away from them: the C64 has no time for both in one frame)
        jsr ANIMN
        jsr VSYNC
        lda #1
        jsr ANIMN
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
        jsr HELP
        jmp @back
@hi:    jsr SCORES
@back:  jsr SHOWMENU
        jsr SPRINIT
        jmp LOOP

