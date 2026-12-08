.PHONY: test e2e lint luacheck typecheck format

test:
	nvim --headless --noplugin -u tests/minimal_init.lua \
		-c "PlenaryBustedDirectory tests { minimal_init = 'tests/minimal_init.lua' }"

# Needs Docker: runs against a throwaway PrivateBin container
e2e:
	tests/e2e/run.sh

lint:
	stylua --check lua plugin tests

# Same luacheck as CI, through its Docker image
luacheck:
	docker run --rm -v "$(CURDIR):/data" ghcr.io/lunarmodules/luacheck:v1.2.0 lua plugin tests

# lua-language-server type check of the plugin code (tests are left to luacheck)
typecheck:
	VIMRUNTIME="$$(nvim --clean --headless -c 'lua io.stdout:write(vim.env.VIMRUNTIME)' -c q)" \
		lua-language-server --check="$(CURDIR)" --checklevel=Warning \
		--configpath="$(CURDIR)/.luarc.json" --logpath="$(CURDIR)/.tests/luals"

format:
	stylua lua plugin tests
