CXX := c++
CXXFLAGS := -std=c++20 -Wall -Wextra -Werror -Isrc
SIGN_ID := $(shell security find-identity -p codesigning -v | awk -F'"' '/Developer ID Application/{print $$2; exit}')
ifeq ($(strip $(SIGN_ID)),)
SIGN_ID := -
endif
CMAKE := $(shell command -v cmake || echo /opt/homebrew/bin/cmake)
LLAMA_SRC := third_party/llama.cpp
LLAMA_BUILD := $(LLAMA_SRC)/build
NCPU := $(shell sysctl -n hw.ncpu)
LLAMA_CMAKE_FLAGS := -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
	-DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_OPENMP=OFF \
	-DGGML_BLAS_VENDOR=Apple -DGGML_NATIVE=ON \
	-DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF \
	-DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_COMMON=ON \
	-DLLAMA_BUILD_MTMD=ON -DLLAMA_OPENSSL=OFF -DLLAMA_LLGUIDANCE=OFF
SRC := src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
	src/ports/disk.cpp \
	src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp
PORT_CXX := src/ports/disk.cpp src/ports/mic.cpp src/ports/permissions.cpp \
	src/ports/speech.cpp src/ports/machine.cpp
PORT_MM := src/ports/pasteboard.mm src/ports/field.mm src/ports/permissions.mm src/ports/log.mm \
	src/ports/models.mm
LLAMA_INC := -isystem $(LLAMA_SRC)/include -isystem $(LLAMA_SRC)/ggml/include \
	-isystem $(LLAMA_SRC)/common -isystem $(LLAMA_SRC)/tools/mtmd -isystem $(LLAMA_SRC)/vendor
LLAMA_FORCE := $(LLAMA_BUILD)/ggml/src/ggml-metal/libggml-metal.a \
	$(LLAMA_BUILD)/ggml/src/libggml-cpu.a \
	$(LLAMA_BUILD)/ggml/src/ggml-blas/libggml-blas.a
LLAMA_PLAIN := $(LLAMA_BUILD)/tools/mtmd/libmtmd.a \
	$(LLAMA_BUILD)/common/libllama-common.a \
	$(LLAMA_BUILD)/common/libllama-common-base.a \
	$(LLAMA_BUILD)/src/libllama.a \
	$(LLAMA_BUILD)/ggml/src/libggml.a \
	$(LLAMA_BUILD)/ggml/src/libggml-base.a \
	$(LLAMA_BUILD)/vendor/hash/libvendor-hash.a
LLAMA_LINK := $(foreach lib,$(LLAMA_FORCE),-Wl,-force_load,$(lib)) \
	$(LLAMA_PLAIN) \
	-framework Accelerate -framework Metal -framework MetalKit
FRAMEWORKS := -framework Foundation -framework AppKit -framework ApplicationServices \
	-framework CoreServices -framework AudioToolbox -framework AVFoundation -framework IOKit \
	-framework QuartzCore \
	-framework Carbon

.PHONY: test foundation app app-com-modelo llama-libs modelo-local visual dist dist-com-modelo

define run-visual
	mkdir -p build/visual/app build/visual/lado-a-lado build/visual/referencia
	node scripts/capturar-referencia.mjs
	./tests/visual_app
	./tests/visual_diff
endef

MODELO_DIR := $(HOME)/Library/Application Support/Fala/modelo
# De onde app-com-modelo e dist-com-modelo copiam os dois .gguf. O padrão é o modelo que o Fala! baixou.
MODELO_ORIGEM ?= $(MODELO_DIR)
PROOF_DIR := proof
WEIGHTS_DIR := models

modelo-local:
	mkdir -p "$(MODELO_DIR)"
	ln -sfn "$(CURDIR)/$(PROOF_DIR)/$(WEIGHTS_DIR)/gemma-4-E4B-it-Q4_0.gguf" "$(MODELO_DIR)/gemma-4-E4B-it-Q4_0.gguf"
	ln -sfn "$(CURDIR)/$(PROOF_DIR)/$(WEIGHTS_DIR)/mmproj-gemma-4-E4B-it-BF16.gguf" "$(MODELO_DIR)/mmproj-gemma-4-E4B-it-BF16.gguf"

app: Fala.app/Contents/MacOS/Fala

$(LLAMA_BUILD)/.stamp: $(LLAMA_SRC)/CMakeLists.txt
	$(CMAKE) -S $(LLAMA_SRC) -B $(LLAMA_BUILD) $(LLAMA_CMAKE_FLAGS)
	$(CMAKE) --build $(LLAMA_BUILD) --target mtmd llama-common llama -j $(NCPU)
	touch $@

llama-libs: $(LLAMA_BUILD)/.stamp

SHELL_MM := src/shell/main.mm src/shell/draw.mm src/shell/card_view.mm src/shell/tray_window.mm src/shell/menu_bar.mm

build/icone: scripts/icone.swift
	mkdir -p build
	swiftc -O -framework AppKit -o build/icone scripts/icone.swift

build/AppIcon.icns: build/icone
	./build/icone build/AppIcon.icns

Fala.app/Contents/MacOS/Fala: Makefile $(SHELL_MM) src/shell/tokens.h src/shell/draw.h src/shell/card_view.h \
	src/shell/tray_window.h src/shell/menu_bar.h src/shell/Info.plist src/shell/Fala.entitlements \
	$(PORT_CXX) $(PORT_MM) src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
	src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
	src/fala/*.hpp src/ports/*.hpp src/surfaces/*.hpp $(LLAMA_BUILD)/.stamp build/AppIcon.icns
	mkdir -p Fala.app/Contents/MacOS Fala.app/Contents/Resources
	cp build/AppIcon.icns Fala.app/Contents/Resources/AppIcon.icns
	$(CXX) $(CXXFLAGS) $(LLAMA_INC) -fobjc-arc -o Fala.app/Contents/MacOS/Fala $(SHELL_MM) \
		src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
		src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
		$(PORT_CXX) $(PORT_MM) $(FRAMEWORKS) $(LLAMA_LINK)
	cp src/shell/Info.plist Fala.app/Contents/Info.plist
	rm -rf Fala.app/Contents/Resources/modelo
	codesign --force --sign "$(SIGN_ID)" --timestamp=none --options runtime \
		--entitlements src/shell/Fala.entitlements Fala.app

# O mesmo app, com o modelo dentro do pacote: abre sem a janela de download e sem rede.
app-com-modelo: app
	scripts/embarcar-modelo.sh Fala.app "$(MODELO_ORIGEM)"
	codesign --force --sign "$(SIGN_ID)" --timestamp=none --options runtime \
		--entitlements src/shell/Fala.entitlements Fala.app

test: tests/take_fake tests/ports_fake tests/download_model tests/field_host tests/activate_pid tests/take_machine tests/paste_wait tests/exit_model tests/visual_app tests/visual_diff
	./tests/take_fake
	./tests/ports_fake
	./tests/download_model
	./tests/take_machine
	./tests/paste_wait
	./tests/exit_model
	./tests/exit_model durante-a-carga
	scripts/check-network.sh
	python3 scripts/check-surfaces.py
	$(run-visual)

visual: tests/visual_app tests/visual_diff
	$(run-visual)

tests/visual_app: tests/visual_app.mm tests/visual_estados.h src/shell/draw.mm src/shell/card_view.mm \
	src/shell/tray_window.mm src/shell/menu_bar.mm src/shell/draw.h src/shell/card_view.h src/shell/tray_window.h \
	src/shell/menu_bar.h src/shell/tokens.h src/ports/log.mm \
	src/surfaces/notch.cpp src/surfaces/gate.cpp src/fala/plain.cpp src/fala/*.hpp src/surfaces/*.hpp
	$(CXX) $(CXXFLAGS) -I. -fobjc-arc -Wl,-dead_strip -o $@ tests/visual_app.mm \
		src/shell/draw.mm src/shell/card_view.mm src/shell/tray_window.mm src/shell/menu_bar.mm \
		src/surfaces/notch.cpp src/surfaces/gate.cpp src/fala/plain.cpp src/ports/log.mm \
		-framework AppKit -framework QuartzCore -framework Carbon

tests/visual_diff: tests/visual_diff.mm tests/visual_estados.h
	$(CXX) $(CXXFLAGS) -I. -fobjc-arc -o $@ tests/visual_diff.mm -framework ImageIO -framework CoreGraphics -framework CoreFoundation -framework Foundation

tests/take_fake: tests/take_fake.cpp $(SRC) src/fala/*.hpp src/surfaces/*.hpp
	$(CXX) $(CXXFLAGS) -o $@ tests/take_fake.cpp $(SRC) -framework CoreServices

tests/download_model: tests/download_model.mm tests/model_http.py src/ports/models.mm src/ports/models.hpp src/ports/log.mm src/fala/plain.cpp
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/download_model.mm src/ports/models.mm src/ports/log.mm src/fala/plain.cpp -framework Foundation

tests/ports_fake: tests/ports_fake.cpp tests/focus.mm $(PORT_CXX) $(PORT_MM) src/fala/plain.cpp src/ports/*.hpp $(LLAMA_BUILD)/.stamp
	$(CXX) $(CXXFLAGS) $(LLAMA_INC) -fobjc-arc -o $@ tests/ports_fake.cpp tests/focus.mm src/fala/plain.cpp $(PORT_CXX) $(PORT_MM) $(FRAMEWORKS) $(LLAMA_LINK)

tests/field_host: tests/field_host.mm
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/field_host.mm -framework Cocoa

tests/paste_wait: tests/paste_wait.mm tests/focus.mm tests/field_host src/ports/pasteboard.mm src/fala/plain.cpp \
	src/ports/pasteboard.hpp src/fala/*.hpp
	$(CXX) $(CXXFLAGS) -I. -fobjc-arc -o $@ tests/paste_wait.mm tests/focus.mm src/ports/pasteboard.mm src/fala/plain.cpp \
		-framework AppKit -framework ApplicationServices -framework Carbon

tests/activate_pid: tests/activate_pid.mm tests/focus.mm
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/activate_pid.mm tests/focus.mm -framework AppKit -framework ApplicationServices

tests/exit_model: tests/exit_model.cpp $(PORT_CXX) $(PORT_MM) src/fala/plain.cpp src/ports/*.hpp $(LLAMA_BUILD)/.stamp
	$(CXX) $(CXXFLAGS) $(LLAMA_INC) -fobjc-arc -o $@ tests/exit_model.cpp src/fala/plain.cpp \
		$(PORT_CXX) $(PORT_MM) $(FRAMEWORKS) $(LLAMA_LINK)

tests/take_machine: tests/take_machine.cpp tests/focus.mm tests/activate_pid $(PORT_CXX) $(PORT_MM) \
	src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
	src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
	src/fala/*.hpp src/ports/*.hpp $(LLAMA_BUILD)/.stamp
	$(CXX) $(CXXFLAGS) $(LLAMA_INC) -fobjc-arc -o $@ tests/take_machine.cpp tests/focus.mm \
		src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
		src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
		$(PORT_CXX) $(PORT_MM) $(FRAMEWORKS) $(LLAMA_LINK)

foundation:
	scripts/check-foundation.sh

dist: $(LLAMA_BUILD)/.stamp build/AppIcon.icns
	SIGN_ID="$(SIGN_ID)" CXX="$(CXX)" CXXFLAGS="$(CXXFLAGS)" LLAMA_INC="$(LLAMA_INC)" \
		SHELL_MM="$(SHELL_MM)" PORT_CXX="$(PORT_CXX)" PORT_MM="$(PORT_MM)" \
		FRAMEWORKS="$(FRAMEWORKS)" LLAMA_LINK="$(LLAMA_LINK)" \
		scripts/dist.sh

dist-com-modelo: $(LLAMA_BUILD)/.stamp build/AppIcon.icns
	SIGN_ID="$(SIGN_ID)" CXX="$(CXX)" CXXFLAGS="$(CXXFLAGS)" LLAMA_INC="$(LLAMA_INC)" \
		SHELL_MM="$(SHELL_MM)" PORT_CXX="$(PORT_CXX)" PORT_MM="$(PORT_MM)" \
		FRAMEWORKS="$(FRAMEWORKS)" LLAMA_LINK="$(LLAMA_LINK)" \
		MODELO_EMBARCADO=1 MODELO_ORIGEM="$(MODELO_ORIGEM)" \
		scripts/dist.sh
