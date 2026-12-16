# oznos — verification targets.
#
# Everything here is read-only and safe to run against a live session: the
# checks validate the files in this repo, they never apply them.
#
# `make check` is what CI runs and what you should run before pushing. Both of
# its config checks catch a class of breakage this project has actually shipped:
# a Lua config that fails to parse takes the whole session down at login, and a
# QML error makes Quickshell fall back to the last-good config while spraying
# errors on screen.

SHELL := /bin/bash
DOTFILES := dotfiles
BAR := $(DOTFILES)/quickshell/bar

.PHONY: check hypr qml shell python themes colors refs clean-check

check: hypr qml shell python themes colors refs
	@echo
	@echo "  all checks passed"

## Hyprland config parses (catches bad dispatchers, unknown keys, Lua errors)
# CI containers run as root, which Hyprland refuses without the override flag.
# It only parses the config here and never starts a session. It also aborts
# without XDG_RUNTIME_DIR, so fall back to the temp dir when there isn't one.
hypr:
	@echo "▎ Hyprland config"
	@command -v Hyprland >/dev/null || { echo "  skipped — Hyprland not installed"; exit 0; }
	@tmp=$$(mktemp -d); \
	 mkdir -p $$tmp/hypr; \
	 cp -r $(DOTFILES)/hypr/. $$tmp/hypr/; \
	 root=$$([ $$(id -u) -eq 0 ] && echo --i-am-really-stupid); \
	 out=$$(XDG_CONFIG_HOME=$$tmp XDG_RUNTIME_DIR="$${XDG_RUNTIME_DIR:-$$tmp}" \
	        timeout 60 Hyprland $$root --verify-config 2>&1); \
	 rm -rf $$tmp; \
	 res=$$(echo "$$out" | sed -n '/Config parsing result/,$$p'); \
	 echo "$$res" | grep -q "config ok" \
	   && echo "  ok" \
	   || { echo "$${res:-$$out}"; exit 1; }

## Every QML file loads, and the shell resolves all its imports
qml:
	@echo "▎ Quickshell config"
	@command -v qs >/dev/null || { echo "  skipped — quickshell not installed"; exit 0; }
	@out=$$(cd $(BAR) && timeout 60 qs -p shell.qml 2>&1 \
	        | grep -iE "^.*(ERROR|Failed to load)" \
	        | grep -viE "qt\.svg|Could not load icon"); \
	 [ -z "$$out" ] && echo "  ok" || { echo "$$out"; exit 1; }

## Shell scripts are syntactically valid; shellcheck when available
shell:
	@echo "▎ Shell scripts"
	@fail=0; \
	 while read -r f; do \
	   bash -n "$$f" || fail=1; \
	 done < <(find . -name '*.sh' -not -path './.git/*'); \
	 [ $$fail -eq 0 ] && echo "  ok" || exit 1
	@command -v shellcheck >/dev/null && \
	   { find . -name '*.sh' -not -path './.git/*' -print0 \
	     | xargs -0 shellcheck -S warning -e SC1091 && echo "  shellcheck ok"; } \
	   || echo "  shellcheck not installed — skipped"

## Python compiles
python:
	@echo "▎ Python"
	@find . -name '*.py' -not -path './.git/*' -print0 \
	  | xargs -0 -r python3 -m py_compile && echo "  ok"

## The theme catalogue is well-formed and every theme has every slot
themes:
	@echo "▎ Theme catalogue"
	@python3 scripts/check-themes.py $(BAR)/themes.json

## Theme.derive() returns real colors, not hex strings
colors:
	@echo "▎ Theme colour typing"
	@python3 scripts/check-theme-colors.py $(BAR)/Theme.qml

## Scripts spawned by QML Process elements actually exist
refs:
	@echo "▎ Script references"
	@python3 scripts/check-script-refs.py .

clean-check:
	@find . -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
