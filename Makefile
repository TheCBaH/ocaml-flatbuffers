SUBMODULE := flatbuffers
PATCH := patches/ocaml-integration.patch
FLATC := flatc.ocaml
FLATBUFFERS_ARCHIVE := flatbuffers.tar.gz

OCAMLFORMAT := opam exec -- ocamlformat
# Generated fixtures retain the generator's formatting. The other exclusions
# contain cppo directives and are formatted after preprocessing by the build.
OCAMLFORMAT_EXCLUDE := ^ocaml/test/generated/|^ocaml/examples/schema/|^ocaml/lib/(primitives\.ml|primitives\.mli|runtime\.ml)$$
OCAMLFORMAT_FILES := $(shell git ls-files 'ocaml/*.ml' 'ocaml/*.mli' 'ocaml/**/*.ml' 'ocaml/**/*.mli' | grep -Ev '$(OCAMLFORMAT_EXCLUDE)')

.PHONY: all patch flatc deps test test-generator-output test-jsoo test-melange test-consumer-melange test-consumer-jsoo test-wasm generate generate-check format format-check bench bench-js bench-ts clean clean-flatc rebuild-patch update-opam check-opam

all: flatc test

patch:
	@if [ -d $(SUBMODULE)/.git ] || [ -f $(SUBMODULE)/.git ]; then \
		cp src/bfbs_gen_ocaml.cpp src/bfbs_gen_ocaml.h $(SUBMODULE)/src/; \
		if ! git -C $(SUBMODULE) diff HEAD --quiet; then \
			echo "Submodule already has local changes, skipping patch"; \
		else \
			git -C $(SUBMODULE) apply --3way ../$(PATCH); \
			echo "Patch applied"; \
		fi; \
	elif [ -f $(FLATBUFFERS_ARCHIVE) ]; then \
		mkdir -p $(SUBMODULE) && tar xzf $(FLATBUFFERS_ARCHIVE) -C $(SUBMODULE) --strip-components=1; \
		cp src/bfbs_gen_ocaml.cpp src/bfbs_gen_ocaml.h $(SUBMODULE)/src/; \
		patch -p1 -d $(SUBMODULE) < $(PATCH); \
		echo "Patch applied from archive"; \
	else \
		echo "Error: $(SUBMODULE) is not a git repo and no $(FLATBUFFERS_ARCHIVE) found" >&2; \
		exit 1; \
	fi

rebuild-patch:
	@if git -C $(SUBMODULE) diff HEAD --quiet; then \
		echo "Error: submodule has no local changes to capture" >&2; \
		exit 1; \
	fi
	git -C $(SUBMODULE) diff HEAD > $(PATCH)
	@echo "Patch rebuilt: $(PATCH)"

flatc: patch
	mkdir -p $(SUBMODULE)/build
	cd $(SUBMODULE)/build && cmake .. -DFLATBUFFERS_BUILD_TESTS=OFF
	$(MAKE) -C $(SUBMODULE)/build -j$$(nproc 2>/dev/null || sysctl -n hw.ncpu || echo 1) flatc
	cp $(SUBMODULE)/build/flatc $(FLATC)
	./$(FLATC) --version

deps:
	opam install . --deps-only -t -y

test: flatc
	opam exec -- dune test --root . --ignore-promoted-rules
	./ocaml/test/output_naming/test.sh ./$(FLATC)
	./ocaml/test/rejected/test.sh ./$(FLATC)
	./ocaml/test/flags/test.sh ./$(FLATC)
	./ocaml/test/modules/test.sh ./$(FLATC)
	./ocaml/test/mutation/test.sh
	./ocaml/test/types/test.sh
	./ocaml/test/cpp_oracle/test.sh ./$(FLATC)
	./ocaml/test/interop/test.sh ./$(FLATC)

test-generator-output: flatc
	./ocaml/test/output_naming/test.sh ./$(FLATC)
	./ocaml/test/rejected/test.sh ./$(FLATC)
	./ocaml/test/flags/test.sh ./$(FLATC)
	./ocaml/test/modules/test.sh ./$(FLATC)

generate: flatc
	opam exec -- dune build --root . --force @gen-sample @gen-string-union @gen-more-defaults @gen-casing-test @gen-union-vector @gen-struct-vectors @gen-defaults @gen-extension-only @gen-required @gen-names @gen-nested-names @gen-enums @gen-shared-runtime @gen-examples

generate-check: generate check-opam
	@if ! git diff --quiet -- ocaml/test/generated/ ocaml/examples/schema/ '*.opam'; then \
		echo "Error: generated files are out of date:" >&2; \
		git diff --stat -- ocaml/test/generated/ ocaml/examples/schema/ '*.opam'; \
		exit 1; \
	fi
	@echo "Generated files are up to date"

format:
	$(OCAMLFORMAT) -i $(OCAMLFORMAT_FILES)

format-check:
	$(OCAMLFORMAT) --check $(OCAMLFORMAT_FILES)

check-opam:
	@set -eu; \
	SHA=$$(git rev-parse HEAD:flatbuffers); \
	for f in flatbuffers-tools.opam flatbuffers-tools.opam.template; do \
	  grep -q "$$SHA" $$f || \
	    { printf 'Error: %s SHA out of sync (expected %s).\nRun: make update-opam\n' \
	      $$f "$$SHA" >&2; exit 1; }; \
	done

update-opam:
	@set -eu; \
	SHA=$$(git rev-parse HEAD:flatbuffers); \
	URL="https://github.com/google/flatbuffers/archive/$$SHA.tar.gz"; \
	if command -v sha256sum > /dev/null 2>&1; then \
	  CHECKSUM=$$(curl -fsSL "$$URL" | sha256sum | awk '{print $$1}'); \
	else \
	  CHECKSUM=$$(curl -fsSL "$$URL" | shasum -a 256 | awk '{print $$1}'); \
	fi; \
	[ -n "$$CHECKSUM" ] || { echo "Error: failed to compute checksum (curl/shasum failed?)" >&2; exit 1; }; \
	sed -i.bak -E \
	  -e "s|/archive/[a-f0-9]+\.tar\.gz|/archive/$$SHA.tar.gz|" \
	  -e "s|sha256=[a-f0-9]+|sha256=$$CHECKSUM|" \
	  flatbuffers-tools.opam flatbuffers-tools.opam.template; \
	rm -f flatbuffers-tools.opam.bak flatbuffers-tools.opam.template.bak; \
	echo "Updated flatbuffers-tools.opam: $$SHA"

test-jsoo:
	opam exec -- dune build --root . --ignore-promoted-rules ocaml/jsoo/test_jsoo.bc.js ocaml/test/js/core_test.bc.js \
	  ocaml/examples/jsoo/main.bc.js
	node _build/default/ocaml/jsoo/test_jsoo.bc.js
	node _build/default/ocaml/test/js/core_test.bc.js
	node _build/default/ocaml/examples/jsoo/main.bc.js

test-melange:
	opam exec -- dune build --root . --ignore-promoted-rules ocaml/melange/ ocaml/examples/melange/
	node _build/default/ocaml/melange/output/ocaml/melange/test_melange.js
	node _build/default/ocaml/examples/melange/output/ocaml/examples/melange/main.js

test-consumer-melange:
	./ocaml/test/consumer/test.sh melange

test-consumer-jsoo:
	./ocaml/test/consumer/test.sh js

# Needs wasm_of_ocaml, Binaryen and Node 22 or newer.
test-wasm:
	./ocaml/test/consumer/test.sh wasm

bench: flatc
	opam exec -- dune exec --root . --profile=release --display=quiet ocaml/test/bench/fb_bench.exe
	opam exec -- dune exec --root . --profile=release --display=quiet ocaml/test/bench/verify_bench.exe

JS_BENCH := ocaml/jsoo/bench/main.bc.js
MEL_BENCH := ocaml/melange/bench/output/ocaml/melange/bench/main.js

bench-js:
	opam exec -- dune build --root . --profile=release $(JS_BENCH) @ocaml/melange/bench/melange
	for f in $(JS_BENCH) $(MEL_BENCH); do echo "== $$f"; node _build/default/$$f || exit 1; done

bench-ts: flatc
	./ocaml/test/bench/ts/run.sh ./$(FLATC)

clean:
	opam exec -- dune clean
	rm -rf $(SUBMODULE)/build $(FLATC)
	git -C $(SUBMODULE) checkout HEAD -- . 2>/dev/null || true

clean-flatc:
	rm -rf $(SUBMODULE)/build $(FLATC)
	git -C $(SUBMODULE) checkout HEAD -- . 2>/dev/null || true
