; C64 platform constants (see core/core.inc for the contract).  PROTOTYPE.
; Hires bitmap (320 x 200, 1 bpp, every cell black ink on white paper), window 40 x 25
; cells: cell row 0 = status strip, rows 1-24 = room.  Camera in 8 px steps (as on the
; BBC): the view is redrawn into the hidden bitmap a column at a time, then the raster
; IRQ flips VIC banks.
;
; Memory ($01 = $36: BASIC out, KERNAL + I/O in throughout):
;   $0002-$003F  zero page (BASIC's, unused)
;   $0400-$07FF  BSS
;   $0801-$30FF  program
;   $3100-$86FF  clean room: 43 cell rows x 64 cells x 8 lines (ROOMBASE, CLEAN_ROWS)
;   $8800-$8BE7  screen A (VIC bank 2), sprite pointers $8BF8
;   $8C00-$8D7F  sprite slots A (pointers $30-$35)
;   $A000-$BF3F  bitmap A ($9000-$9FFF: VIC sees the character ROM there)
;   $C000-$C3E7  screen B (VIC bank 3), sprite pointers $C3F8
;   $C400-$C57F  sprite slots B (pointers $10-$15)
;   $C800-$C9FF  BGROWS, $CA00-$CB3F strip image, $CB40-$CD3F core FARBSS,
;   $CD40-$CFFF  core FARCODE3 (loaded with the sprite data, copied there by START)
;   $D000-$DAFF  sprite data (RAM under I/O; loaded with the program at $3100, copied
;                there by START, read with $01 = $34)
;   $E000-$FF3F  bitmap B (RAM under the KERNAL: written, never read)
;   $8800-$C7FF  load buffer during a room build (display off): background, then the
;                group file over it; screens + sprite slots are rebuilt afterwards
WIN_COLS = 40
WIN_ROWS = 25
ROOMBASE = $3100                ; the clean room in CELL ROWS (CLEAN_ROWS): cell (row r, column c) = its 8 lines at
CLEAN_ROWS = 1                  ;   ROOMBASE + r * 512 + c * 8 - the bitmap's own layout, so a window row is one block
                                ;   copy (main.s SLICE).  43 rows x 64 cells x 8 = 22,016 bytes: $3100-$86FF
LOADBUF = $8800
BGSRC   = $8800
BGBANK  = 0
BGROWS  = $C800
RUNBUF  = BGROWS                ; (the room build) one overlay run, decoded here before it is written (rooms.s OVERLAY_R)
STRIPIMG = $CA00

SCREEN_A = $8800
SLOTS_A = $8C00
BITMAP_A = $A000
SCREEN_B = $C000
SLOTS_B = $C400
BITMAP_B = $E000
PTR_A   = $30                   ; sprite pointer of slot 0, bank 2
PTR_B   = $10                   ; bank 3

; (STRIP_NOROOM, the prototype's build time in the strip, is gone: the strip shows "Room n" as on the BBC, 2026-11-28)
IORAM   = $D800                 ; RAM under the I/O area: the software object renderer (objects.s), run with $01 = $34
ROOMSPERFILE = 1                ; one file per room: its play-time data (items, cycle block, pictures) is laid
                                ; out by tools/c64_assets.py at $8D80-$9FFF of the load buffer, the stretch that
                                ; the screens, sprite slots and bitmap A leave alone, so it stays after the build
ANIM_IO = 1                     ; the enemies' code (core anim.s) comes with the room file of a room with enemies
; The code modules sit at fixed places in the play-time window ($8D80-$9FFF, stacked from the top: the sound engine,
; the mirror or the vent markers, the enemies, the lightning); the room's data (items, cycle block, pictures, the
; lightning's bolts, the sound scripts) fills the rest, the gaps of the modules a room does not have included
; (tools/c64_assets.py room_window).
LIGHTWIN = $9148                ; storm.s (build/c64/LIGHTWIN.bin): a room with a window, to $93D7 (656 bytes)
ANWIN   = $93D8                 ; the enemies: a jump table, then the code, to $97A7 (976 bytes)
MIRCACHE = $97A8                ; a room with a mirror: the reflection at its pixel shift (280 bytes, filled at run time)
MIRCOLM = $98C0                 ;   (written by tools/c64_assets.py) 80 clip masks: byte column -8 .. 71
MIRWIN  = $9910                 ;   mirror.s (build/c64/MIRWIN.bin), to $9E9E (1423 bytes)
MARK_WIN = 1                    ; vent markers (core marks.s + markhal.s): a window of every room file without a mirror,
MARKWIN = $9D3F                 ;   where the mirror would be (build/c64/MARKWIN.bin), to $9E9E (352 bytes)

; no banks: far / near calls are plain calls (BBC: platform/bbc/platform.inc)
.macro FARCALL target
        jsr target
.endmacro
.macro NEARCALL target
        jsr target
.endmacro
.macro FARRESTORE               ; (see platform/bbc/platform.inc)
.endmacro
CAM_PROPORTIONAL = 1            ; core camera: horizontal view position proportional to the glider
CAM_VMODES = 1                  ; ... vertically: V cycles pan / half-speed pan / jump (camera.s, CAMVMODE)
IRQLINE = 252                   ; raster IRQ in the lower border (NTSC: 263 lines)

; KERNAL
SETMSG  = $FF90
SETLFS  = $FFBA
SETNAM  = $FFBD
LOAD    = $FFD5
IRQEXIT = $EA81                 ; pla/tay/pla/tax/pla/rti
CINV    = $0314
FA      = $BA                   ; last device number

; VIC-II / CIA
VIC     = $D000
SPENA   = $D015
D010    = $D010
D011    = $D011
D012    = $D012
D016    = $D016
D018    = $D018
D019    = $D019
D01A    = $D01A
D01B    = $D01B
D01C    = $D01C
D017    = $D017
D01D    = $D01D
BORDER  = $D020
SPCOL   = $D027
CIA1PRA = $DC00
CIA1PRB = $DC01
CIA1DDRA = $DC02
CIA1DDRB = $DC03
CIA1ICR = $DC0D
CIA2PRA = $DD00
CIA2ICR = $DD0D
SPRTMP  = $C600                 ; under the I/O area: 256 bytes, an unpacked glider image (main.s UNSPR); the object code ends below
ITEMS_SPLIT = 1                 ; the items block of a room file has the headers + 'without' bytes only (the 'with' bytes, which
                                ;   only the room build needs, follow the dark overlay: core rooms.s ITEMS_R)
BUILD_WIN = 1                   ; OVERLAY / ITEMS / CYINIT (room build only) come with the room file ...
BUILDWIN = $B800                ; ... at this address (file offset $3000; 2 KB to the end of the load buffer)

; SOUND n: a sound effect (the Mac's DoTheSound(n)): only the sounds that fit the room files' sound window
; (sound.s, tools/c64_sound.py -> build/c64/sound_ids.inc SNDC_n); the others assemble to nothing
.include "sound_ids.inc"
SNDWIN  = $9E9F                 ; sound.s: the engine (to SNDTAB), in every room file (link.cfg SNDMEM), the room's table after it, to $9FFF
SNDTAB  = $9FC7                 ; the room's table: a word per sound id (the script - 1), written by tools/c64_assets.py (STAB)
SNDNEW  = $8C                   ; (zero page above the linker's: link.cfg ZP) the sound asked for, 0 = none
ISNTSC  = $8E                   ; START: 1 = NTSC (60 IRQs a second: the engine skips 1 in 6)
.macro SOUND n
.ifdef .ident(.sprintf("SNDC_%d", n))
        lda #.ident(.sprintf("SNDC_%d", n))
        sta SNDNEW
.endif
.endmacro
.macro SOUNDFREE n
.ifdef .ident(.sprintf("SNDC_%d", n))
        lda SNDNEW
        bne *+6                 ; (SOUND is 4 bytes)
        SOUND n
.endif
.endmacro
.macro BGFIRST
.endmacro
.macro BGSWITCH
.endmacro
.macro SOUNDMUSIC               ; (the room built: the Mac's DoTheMusic; low priority, sound.s)
        SOUND 29
.endmacro
; BONUSBOX: the Mac's "Time Bonus = n" box (tbbox.s, in the room file's build window at $BF40; no strip message)
.macro BONUSBOX
        jsr TBBOX
.endmacro
.macro STORMFLAG                ; (storm.s) A = the room has a window
        sta HASWIN
.endmacro
.macro STORMSTART               ; (the room build's end) the lightning's vector and first flash
        jsr STORMSET
.endmacro
.macro STORMTICK                ; (once an update) jmp STORM, or rts in a room without a window
        jsr STORMV
.endmacro
.macro SOUNDBASS                ; (once an update: the Mac's DoTheBass, sndeng.s BASS)
        jsr SNDBV
.endmacro
.macro SOUNDBYTE n
.if n = 0
        .byte 0
.elseif .defined(.ident(.sprintf("SNDC_%d", n)))
        .byte .ident(.sprintf("SNDC_%d", n))
.else
        .byte 0
.endif
.endmacro
.macro SOUNDY table
        lda table,y
        sta SNDNEW
.endmacro
; SOUNDQUIET: wait for the sound to end before a disc access (BBC far7.s QUIET; the C64 needs none)
.macro SOUNDQUIET
.endmacro
.macro SOUNDROOM
        jsr SNDROOM
.endmacro
