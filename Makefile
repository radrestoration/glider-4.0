# Glider 4.0 ports - BBC Master and C64, sharing the engine in source/core.
# `make help` lists the targets.
#
#   data      platform-independent disc data for one house (tools/make_data.py):
#             backgrounds BG0-9, room groups G00-G19, FONT, core_data.inc -> build/data/
#   bbc ...   BBC Master: sprites + tables (tools/bbc_assets.py) -> build/bbc/,
#             program, .dsd
#   c64 ...   C64: tables (tools/c64_assets.py) -> build/c64/, program (HAL stub so far)
# --- External tools: tools.cfg (not checked in - copy tools.cfg.tmpl) can set any of
# them; anything not set is run by its plain name from PATH.  The run-*.sh scripts read
# the same file.
-include tools.cfg
tilde = $(patsubst ~%,$(HOME)%,$(1))
ifneq ($(strip $(CC65_HOME)),)
CC65_HOME := $(call tilde,$(CC65_HOME))
export CC65_HOME
CA65   ?= $(CC65_HOME)/bin/ca65
LD65   ?= $(CC65_HOME)/bin/ld65
endif
CA65   ?= ca65
LD65   ?= ld65
PYTHON ?= python3
C1541  ?= c1541
C1541  := $(patsubst ~/%,$(HOME)/%,$(C1541))
LZSA   ?= lzsa
LZSA   := $(patsubst ~/%,$(HOME)/%,$(LZSA))
export LZSA
override CA65 := $(call tilde,$(CA65))
override LD65 := $(call tilde,$(LD65))
HOUSE  ?= The House

CORE       := $(wildcard source/core/*.s source/core/*.inc)
DATA_TOOLS := tools/make_data.py tools/font.py tools/render_room.py tools/quickdraw.py tools/furniture.py \
              tools/house.py tools/macres.py tools/pict1.py tools/sprite_image.py
DATA_DONE  := build/data/core_data.inc

BBC_SRC    := $(wildcard source/platform/bbc/*.s source/platform/bbc/*.inc) source/platform/bbc/link.cfg
BBC_PRG    := build/bbc/GLIDER
BBC_TITLE  := build/bbc/TITLE
BBC_DISC   := build/glider-bbc.dsd

C64_SRC    := $(wildcard source/platform/c64/*.s source/platform/c64/*.inc) source/platform/c64/link.cfg
C64_PRG    := build/glider-c64.prg

all: bbc-disk c64 ## everything

help: ## list the targets (this)
	@grep -h -E '^[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | sed -e 's/:.*## /\t/' | expand -t 14

data: $(DATA_DONE) ## shared disc data for HOUSE (default "The House") -> build/data/
$(DATA_DONE): $(DATA_TOOLS)
	$(PYTHON) tools/make_data.py "$(HOUSE)"
	$(PYTHON) tools/make_data.py --all

# ---- BBC Master
build/bbc/bbc_data.inc: tools/bbc_assets.py $(DATA_TOOLS) $(DATA_DONE)
	$(PYTHON) tools/bbc_assets.py

build/bbc/sound_data.inc build/bbc/sound_ids.inc &: tools/sound_pack.py tools/sound_synth.py tools/sound_extract.py
	$(PYTHON) tools/sound_pack.py

bbc: $(BBC_PRG) ## BBC Master program (build/bbc/GLIDER)
$(BBC_PRG): $(CORE) $(BBC_SRC) $(DATA_DONE) build/bbc/bbc_data.inc build/bbc/sound_data.inc
	$(CA65) -g -I source/core -I source/platform/bbc -I build/data -I build/bbc \
	    --bin-include-dir build/data \
	    -o build/bbc/glider.o source/platform/bbc/main.s
	$(LD65) -C source/platform/bbc/link.cfg --dbgfile build/bbc/glider.dbg \
	    -m build/bbc/glider.map -o $@ build/bbc/glider.o

build/bbc/title_zp.inc: $(BBC_PRG) tools/title_zp.py
	$(PYTHON) tools/title_zp.py build/bbc/glider.dbg $@

build/bbc/title_data.inc: tools/title_assets.py tools/font.py tools/lzsa2.py $(DATA_DONE) build/bbc/bbc_data.inc
	$(PYTHON) tools/title_assets.py

bbc-title: $(BBC_TITLE) ## BBC title program (build/bbc/TITLE: menu, high scores, help; chains the game)
$(BBC_TITLE): $(BBC_SRC) source/platform/bbc/title/title.s source/platform/bbc/title/title.cfg build/bbc/title_data.inc build/bbc/title_zp.inc build/bbc/bbc_data.inc
	$(CA65) -g -I source/core -I source/platform/bbc -I build/bbc -I build/data \
	    -o build/bbc/title.o source/platform/bbc/title/title.s
	$(LD65) -C source/platform/bbc/title/title.cfg --dbgfile build/bbc/title.dbg \
	    -m build/bbc/title.map -o $@ build/bbc/title.o

bbc-disk: $(BBC_DISC) ## BBC double-sided .dsd discs: the program on each, every house (glider-bbc.dsd, -2 .. -6)
$(BBC_DISC): $(BBC_PRG) $(BBC_TITLE) source/platform/bbc/make_disc.py
	$(PYTHON) source/platform/bbc/make_disc.py $@

lzsa2-test: bbc-disk ## the 6502 LZSA2 decoder (source/core/lzsa2.s) on every packed disc file
	$(PYTHON) tools/lzsa2_test.py

bbc-title-test: $(BBC_TITLE) ## headless check of the title program: screens pixel-exact, menu keys, flying sprites, chain
	$(PYTHON) source/platform/bbc/title/title_test.py

bbc-gover-test: $(BBC_PRG) ## headless check of the game-over overlay: name entry, SCORES saved, chain to the title
	$(PYTHON) source/platform/bbc/gover_test.py

sound-preview: ## WAV files: the Mac's sounds and their SN76489 conversion, build/sound_preview/ (listen, no emulator)
	$(PYTHON) tools/sound_synth.py

bbc-soak: $(BBC_PRG) ## every room of both houses, random keys / placement / power-on garbage in unloaded RAM (SEED=n)
	$(PYTHON) source/platform/bbc/soak_test.py $(or $(SEED),1)

bbc-test: $(BBC_PRG) ## headless check of the BBC build: every room build + a flight, pixel-exact
	$(PYTHON) source/platform/bbc/sim_test.py $(ROOMS)

# ---- C64
build/c64/c64_data.inc: tools/c64_assets.py tools/make_data.py tools/render_room.py
	$(PYTHON) tools/c64_assets.py

c64: $(C64_PRG) ## C64 program (prototype)
# (no -t c64: strings stay ASCII for the strip font; disc names are plain capitals)
C64_SHARED := $(addprefix source/platform/bbc/,gfx.inc gfx.s scores.s gover.s title_loop.s title_bar.s title_spr.s title_idle.s title_idle.inc)
build/c64/ovl_data.inc: tools/c64_ovl_assets.py tools/title_assets.py tools/font.py tools/lzsa2.py $(DATA_DONE)
	$(PYTHON) tools/c64_ovl_assets.py

build/c64/sound_data.inc build/c64/sound_ids.inc build/c64/sndcommon.bin &: tools/c64_sound.py tools/sound_synth.py tools/sound_extract.py
	$(PYTHON) tools/c64_sound.py

$(C64_PRG): $(CORE) $(C64_SRC) $(DATA_DONE) build/c64/c64_data.inc build/c64/ovl_data.inc build/c64/sound_data.inc $(C64_SHARED)
	$(CA65) -g -I source/core -I source/platform/c64 -I build/data -I build/c64 -I source/platform/bbc \
	    --bin-include-dir build/data --bin-include-dir build/c64 \
	    -o build/c64/glider.o source/platform/c64/main.s
	$(LD65) -C source/platform/c64/link.cfg -m build/c64/glider.map --dbgfile build/c64/glider.dbg -o $@ build/c64/glider.o

C64_D81 := build/glider-c64.d81
c64-disk: $(C64_D81) ## C64 discs: .d81 (The House), and one for every other house that fits (glider-c64-<house>.d81)
$(C64_D81): $(C64_PRG) source/platform/c64/make_disc.py
	$(PYTHON) source/platform/c64/make_disc.py $(C1541) $(C64_D81)

c64-ovl-test: $(C64_PRG) ## headless check of the C64 overlay: title, help, scores, game over + SCORES saved, closing
	$(PYTHON) source/platform/c64/ovl_test.py

c64-test: $(C64_PRG) ## headless check of the C64 build: room builds + a flight, pixel-exact
	$(PYTHON) source/platform/c64/sim_test.py $(ROOMS)

# --- Release zips ------------------------------------------------------
# One per machine: its disc image, its run script (which never builds), tools.cfg.tmpl and the
# README (controls, status) - unzip, optionally copy the template to tools.cfg, run.
ZIP ?= zip
ZIPS := build/zip/glider-bbc.zip build/zip/glider-c64.zip

zips: $(ZIPS) ## both release zips -> build/zip/

zip-bbc: build/zip/glider-bbc.zip ## BBC: the .dsd, run-bbc.sh, tools.cfg.tmpl, README.md

zip-c64: build/zip/glider-c64.zip ## C64: the .d81, run-c64.sh, tools.cfg.tmpl, README.md

build/zip/glider-bbc.zip: $(BBC_DISC) run-bbc.sh tools.cfg.tmpl README.md
build/zip/glider-c64.zip: $(C64_D81) run-c64.sh tools.cfg.tmpl README.md
$(ZIPS):
	@mkdir -p build/zip
	@rm -f $@
	$(ZIP) -j -X $@ $^ $(if $(findstring bbc,$@),$(sort $(wildcard build/glider-bbc-*.dsd)),$(sort $(wildcard build/glider-c64-*.d81)))

# --- Releases (the same rules as ../undead) ------------------------------
# make release                  the release zips, named with the version, plus VERSION.txt inside
#                               each and SHA256SUMS -> build/release/ (committed tree only)
# make publish TAG=v0.1.0-beta1 tag it, push the tag, and a GitHub release with those zips
#                               (gh, logged in); a "-" in the tag makes it a pre-release.
#                               The release notes are that tag's "## vX.Y.Z" section of
#                               CHANGELOG.md. DRY=1 prints what it would do.
# The version is `git describe`: the tag itself on a tagged commit, else tag-N-gHASH.
RELEASE_ZIPS := $(ZIPS)

VERSION := $(shell git describe --tags --always 2>/dev/null)

# The release notes are the "## <TAG>" section of CHANGELOG.md (to the next "## "); publish
# refuses a tag with no section. CHANGELOG.md is kept by hand, newest version first.
NOTES = awk -v t='$(TAG)' '$$0 ~ "^\#\# \\[?" t "\\]?( |$$)" {p=1; next} /^\#\# /{p=0} p' CHANGELOG.md

release: ## versioned zips + SHA256SUMS -> build/release/ (refuses uncommitted changes)
	@git diff --quiet HEAD -- || { echo "release: uncommitted changes - commit first"; exit 1; }
	$(MAKE) $(RELEASE_ZIPS)
	@rm -rf build/release && mkdir -p build/release
	@printf '%s\n' "glider $(VERSION)" "commit $$(git rev-parse HEAD)" "built $$(date -u +%Y-%m-%dT%H:%MZ)" > build/release/VERSION.txt
	@for z in $(RELEASE_ZIPS); do n=$$(basename $$z .zip); cp $$z build/release/$$n-$(VERSION).zip; \
	  $(ZIP) -j -X -q build/release/$$n-$(VERSION).zip build/release/VERSION.txt; done
	cd build/release && sha256sum *.zip > SHA256SUMS
	@ls -l build/release

publish: ## tag TAG=vX.Y.Z[-xxx], push it, and attach build/release/ to a GitHub release (gh)
	@test -n "$(TAG)" || { echo "publish: TAG=vX.Y.Z[-xxx] needed"; exit 1; }
	@git diff --quiet HEAD -- || { echo "publish: uncommitted changes - commit first"; exit 1; }
	@git rev-parse -q --verify "refs/tags/$(TAG)" >/dev/null && { echo "publish: tag $(TAG) exists"; exit 1; } || true
	@$(NOTES) | grep -q '[^[:space:]]' || { echo "publish: CHANGELOG.md has no '## $(TAG)' section with text in it"; exit 1; }
	$(if $(DRY),@echo "would: git tag $(TAG); make release; git push origin $(TAG); gh release create $(TAG) build/release/*.zip build/release/SHA256SUMS --title $(TAG) --notes-file <the '## $(TAG)' section of CHANGELOG.md> $(if $(findstring -,$(TAG)),--prerelease)"; echo "---- release notes ----"; $(NOTES),\
	  git tag $(TAG) && $(MAKE) release && $(NOTES) > build/release/NOTES.md && git push origin $(TAG) && \
	  gh release create $(TAG) build/release/*.zip build/release/SHA256SUMS --title $(TAG) --notes-file build/release/NOTES.md $(if $(findstring -,$(TAG)),--prerelease))

clean: ## remove build products (not the shared data)
	rm -f build/bbc/GLIDER build/bbc/glider.* $(BBC_DISC) $(C64_PRG) build/c64/glider.*

.PHONY: all help data bbc bbc-disk bbc-test c64 c64-disk c64-test c64-ovl-test clean zips zip-bbc zip-c64 release publish
