.PHONY: all test lint format format-check

all: test lint format-check

test:
	nvim --headless --noplugin -u tests/minimal_init.lua \
		-c "PlenaryBustedDirectory tests { minimal_init = 'tests/minimal_init.lua' }"

lint:
	luacheck lua plugin tests

format:
	stylua lua plugin tests

format-check:
	stylua --check lua plugin tests
