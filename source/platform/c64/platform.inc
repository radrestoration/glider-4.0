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
;   $3100-$3101  zero guard (core.inc), $3102-$8701 clean room (64 columns x 344 lines)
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
STRIP_LINES = 8
ROOMBASE = $3102
LOADBUF = $8800
BGSRC   = $8800
BGBANK  = 0
BGROWS  = $C800
STRIPIMG = $CA00

SCREEN_A = $8800
SLOTS_A = $8C00
BITMAP_A = $A000
SCREEN_B = $C000
SLOTS_B = $C400
BITMAP_B = $E000
PTR_A   = $30                   ; sprite pointer of slot 0, bank 2
PTR_B   = $10                   ; bank 3

STRIP_NOROOM = 1                ; prototype: the strip's room field shows the build time
IORAM   = $D800                 ; RAM under the I/O area: the software object renderer (objects.s), run with $01 = $34
ROOMSPERFILE = 1                ; one file per room: its play-time data (items, cycle block, pictures) is laid
                                ; out by tools/c64_assets.py at $8D80-$9FFF of the load buffer, the stretch that
                                ; the screens, sprite slots and bitmap A leave alone, so it stays after the build
ANIM_IO = 1                     ; the enemies' code (core anim.s) comes with the room file of a room with enemies
ANWIN   = $9800                 ; ... at this address of the play-time window (file offset $1000, 2 KB)
MIRCACHE = $9160                ; a room with a mirror (none has enemies too; its data must end below here):
                                ;   the reflection pre-shifted to 8 shifts (8 x 280 bytes, filled at run time)
MIRCOLM = $9A20                 ;   (written by tools/c64_assets.py) 80 clip masks: byte column -8 .. 71
MIRWIN  = $9A70                 ;   mirror.s (build/c64/MIRWIN.bin), to $9FFF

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
CAM_VJUMP = 1                   ; ... vertically straight to its target (camera.s CAMVERT), no pan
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
CIA2TAL = $DD04
CIA2TAH = $DD05
CIA2TBL = $DD06
CIA2TBH = $DD07
CIA2ICR = $DD0D
CIA2CRA = $DD0E
CIA2CRB = $DD0F
SPRTMP  = $C600                 ; under the I/O area: 256 bytes, an unpacked glider image (main.s UNSPR); the object code ends below
BUILD_WIN = 1                   ; OVERLAY / ITEMS / CYINIT (room build only) come with the room file ...
BUILDWIN = $B800                ; ... at this address (file offset $3000; 2 KB to the end of the load buffer)
