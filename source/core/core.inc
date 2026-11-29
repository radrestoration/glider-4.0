; Glider 4.0 - shared engine (source/core): constants and the HAL contract.
;
; The core is assembled into each platform's program (platform main.s .includes
; core.inc, then its own platform.inc, then the core .s files).  It holds the game rules
; (G-PlayActive.p / G-PlaySetUp.p, see logic.s and rooms.s), the room build from the
; platform-independent disc data (tools/make_data.py) and the camera target.
;
; The platform provides (platform.inc):
;   WIN_COLS, WIN_ROWS   visible window in cells (BBC 40 x 32)
;   STRIP_LINES          status strip height at the top of the window
;   LOADBUF              where HAL_LOADGROUP puts a group file (page aligned); it must
;                        stay intact while the room is played (the platform may cache it)
;   BGROWS               512-byte scratch buffer for the room build (page aligned)
;   BGSRC, BGBANK        where HAL_LOADBG leaves the packed background
;   VCOLLO/VCOLHI/VCOLBANK (tables, 64 entries): clean room column c, 344 lines,
;                        column-major, at VCOL(c) in bank VCOLBANK(c).  The two bytes
;                        before each column must read 0 (the previous column's padding
;                        lines 342-343, or a zero guard the platform sets at start-up)
; and the routines:
;   HAL_PAGE        A = bank tag from VCOLBANK / BGBANK: make it readable/writable
;                   (keep X, Y)
;   HAL_LOADING     about to load (BBC: show the shadow screen, main RAM is the buffer)
;   HAL_LOADGROUP   A = group number (0-19): load group file G<nn> to LOADBUF
;   HAL_LOADBG      A = background 0-9: packed rows at BGSRC in bank BGBANK
;   HAL_ROOMREADY   the clean room is complete (invalidate screen buffers etc.)
;   HAL_STRIPCLEAR  blank status strip
;   HAL_PUTCH       A = ASCII character (or strip icon 123-125): draw it in the strip
;                   font (build/data/FONT, tools/font.py) at strip pixel x TX (16 bits);
;                   TX += width + 1
;   HAL_REFRESH     clean-room bytes changed (a collected item): columns CC_COL ..
;                   +SW-1, lines Y16 .. +SH-1 - bring the screen up to date
; Optional platform flags: STRIP_NOROOM (the strip's "Room n" field is the platform's),
; NO_ITEM_REMOVE (the group file is not kept after the build: a collected item stays
; drawn until the room is entered again).
; The platform calls: NEWGAME, LOGIC (one update, after setting KEYS_NOW), CAMERA,
; ADVANCE (test key), GLIDERIMG (what to draw), and reads GX/GY/ISRIGHT/CAMX/CAMY/
; STRIPVER.

FLOORY  = 325                   ; kFloorVert
FLOORLIM = 330                  ; kFloorLimit
CEILY   = 24                    ; kCeilingVert
; vertical camera (camera.s, user 2026-11-26): it stays put until the glider, moving down, passes
; 3/5 of the way down the window (or, moving up, 3/5 of the way up); then it goes as far down (up)
; as it can - to the floor (ceiling), keeping the glider CAM_MARGIN lines inside the window - so
; what is coming is in view
CAM_MARGIN = 16
STARTLIVES = 5                  ; mortals := 5 (G-IdleInput.p)

; glider modes (G-Globals.p)
M_NORMAL = 0
M_FADEIN = 1
M_FADEOUT = 2
M_RT2LF = 3
M_LF2RT = 4
M_BURN  = 5
M_ASCEND = 6
M_DESCEND = 7
M_SHRED = 8
; effect codes (G-Globals.p)
E_CRASH = 1
E_LIFT  = 2
E_DROP  = 3
E_MOVE  = 4
E_TURNL = 6
E_BURN  = 5                     ; candle
E_TURNR = 7
E_AWARD = 8                     ; clock
E_EXTRA = 9                     ; folded paper: extra glider
E_SLIDE = 10                    ; grease spilt
E_TRICK = 11                    ; bonus rect
E_ENERGIZE = 12                 ; battery
E_BAND  = 13                    ; rubber bands
E_PLAY  = 14                    ; guitar
E_LIGHT = 15                    ; light switch
E_ZAP   = 16                    ; outlet
E_AIRON = 17                    ; thermostat
E_SHRED = 18
E_TOGGLE = 19                   ; power switch
E_SPILL = 21                    ; grease standing
E_ASCEND = 22
E_DESCEND = 23
E_STEAM = 24                    ; tea kettle

; room record (tools/make_data.py)
R_BACK  = 0
R_TILES = 1
R_LEFTOPEN = 9
R_RIGHTOPEN = 10
R_ANKIND = 11                   ; animateKind (0 dart, 1 copter, 2 balloon)
R_ANNUM = 12                    ; animateNumber
R_ANDELAY = 13                  ; animateDelay (2 bytes)
R_COND  = 15
R_LIT   = 16
R_DARK  = 21
R_DARKLEN = 24
R_ITEMS = 26
R_NEV   = 31
R_DUCTX = 32
R_UPX   = 34
R_DOWNX = 36
R_NAME  = 38
R_EV    = 64

; HAL_GAMEOVER: the game is over (ROOM = 0: the house was completed / left), score =
;   SUPP + ROOMSC, rooms passed PASSED, the room's name in RECORD (R_NAME): game over
;   screen, high scores.  Returns; the core starts a new game.
; KEYS_NOW bits (set by the platform)
K_LEFT  = 1
K_RIGHT = 2
K_ENERGY = 4                    ; battery boost (Mac default: Return)
K_BAND  = 8                     ; fire a band (Mac default: Space) - not used yet

; sideYouCantExit (G-Globals.p)
S_WHOCARES = 0
S_TOP   = 1
S_BOTTOM = 2
S_LEFT  = 3
S_RIGHT = 4

ICON_GLIDER = 123               ; strip font icons (tools/font.py)
ICON_BAND = 124
ICON_BATTERY = 125

BONUSTIME = 256                 ; kBonusTimeToBeat
SCOREINC = 37                   ; score odometer step per update (kFastScoreIncrement)

; Code only the room build runs (OVERLAY, ITEMS, CYINIT with CYSETUP): BUILDCODE .. ENDBUILDCODE.  The C64 (BUILD_WIN)
; does not keep it: it comes with the room file (tools/c64_assets.py add_code) at BUILDWIN, behind a jump table;
; the entries keep their names (equates).
.macro BUILDCODE
.ifdef BUILD_WIN
        .pushseg
        .segment "BUILDWIN"
.endif
.endmacro
.macro ENDBUILDCODE
.ifdef BUILD_WIN
        .popseg
.endif
.endmacro
