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
PORT_CXX := src/ports/disk.cpp src/ports/mic.cpp src/ports/permissions.cpp src/ports/models.cpp \
	src/ports/speech.cpp src/ports/machine.cpp
PORT_MM := src/ports/pasteboard.mm src/ports/field.mm src/ports/permissions.mm
FRAMEWORKS := -framework Foundation -framework AppKit -framework ApplicationServices \
	-framework CoreServices -framework AudioToolbox -framework AVFoundation -framework IOKit \
	-framework QuartzCore \
	-framework Carbon

.PHONY: test foundation app llama-libs

app: Fala.app/Contents/MacOS/Fala

llama-libs:
	$(CMAKE) -S $(LLAMA_SRC) -B $(LLAMA_BUILD) $(LLAMA_CMAKE_FLAGS)
	$(CMAKE) --build $(LLAMA_BUILD) --target mtmd llama-common llama -j $(NCPU)

Fala.app/Contents/MacOS/Fala: Makefile src/shell/main.mm src/shell/Info.plist tests/libfala_memory_audio.dylib \
	$(PORT_CXX) $(PORT_MM) src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
	src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
	src/fala/*.hpp src/ports/*.hpp src/surfaces/*.hpp | llama-libs
	mkdir -p Fala.app/Contents/MacOS
	$(CXX) $(CXXFLAGS) -fobjc-arc -o Fala.app/Contents/MacOS/Fala src/shell/main.mm \
		src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
		src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
		$(PORT_CXX) $(PORT_MM) $(FRAMEWORKS)
	cp src/shell/Info.plist Fala.app/Contents/Info.plist
	cp tests/libfala_memory_audio.dylib Fala.app/Contents/MacOS/libfala_memory_audio.dylib
	codesign --force --sign "$(SIGN_ID)" --timestamp=none Fala.app/Contents/MacOS/libfala_memory_audio.dylib
	codesign --force --sign "$(SIGN_ID)" --timestamp=none Fala.app

test: tests/take_fake tests/ports_fake tests/field_host tests/activate_pid tests/take_machine
	./tests/take_fake
	./tests/ports_fake
	./tests/take_machine
	python3 scripts/check-surfaces.py

tests/libfala_memory_audio.dylib: src/ports/memory_audio.c
	$(CC) -dynamiclib -o $@ src/ports/memory_audio.c

tests/take_fake: tests/take_fake.cpp $(SRC) src/fala/*.hpp src/surfaces/*.hpp
	$(CXX) $(CXXFLAGS) -o $@ tests/take_fake.cpp $(SRC) -framework CoreServices

tests/ports_fake: tests/ports_fake.cpp tests/focus.mm $(PORT_CXX) $(PORT_MM) src/fala/plain.cpp src/ports/*.hpp
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/ports_fake.cpp tests/focus.mm src/fala/plain.cpp $(PORT_CXX) $(PORT_MM) $(FRAMEWORKS)

tests/field_host: tests/field_host.mm
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/field_host.mm -framework Cocoa

tests/activate_pid: tests/activate_pid.mm tests/focus.mm
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/activate_pid.mm tests/focus.mm -framework AppKit

tests/take_machine: tests/take_machine.cpp tests/focus.mm tests/activate_pid tests/libfala_memory_audio.dylib $(PORT_CXX) $(PORT_MM) \
	src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
	src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
	src/fala/*.hpp src/ports/*.hpp
	$(CXX) $(CXXFLAGS) -fobjc-arc -o $@ tests/take_machine.cpp tests/focus.mm \
		src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
		src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
		$(PORT_CXX) $(PORT_MM) $(FRAMEWORKS)

foundation:
	scripts/check-foundation.sh
