# Cross-compiles mkxp-z's dependencies for iOS as static libraries and
# installs them into engine/ios/deps/build-<platform>/, where Meson finds them
# through pkg-config. iOS counterpart of the fork's android/deps/Makefile.
#
# Usage (from the folder that holds the dependency sources, see build.sh):
#   make -f Makefile PLATFORM=sim      # arm64 iPhone simulator
#   make -f Makefile PLATFORM=device   # arm64 iPhone
#
# Needs Xcode, CMake < 4, Meson, Ninja, autotools, pkg-config and a host Ruby
# (Ruby's build runs Ruby scripts; it cannot run the iOS miniruby).

PLATFORM ?= sim
IOS_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
MIN_IOS  ?= 15.1

ifeq ($(PLATFORM),sim)
  SDK    := iphonesimulator
  TRIPLE := arm64-apple-ios$(MIN_IOS)-simulator
  OPENSSL_TARGET := iossimulator-xcrun
else ifeq ($(PLATFORM),device)
  SDK    := iphoneos
  TRIPLE := arm64-apple-ios$(MIN_IOS)
  OPENSSL_TARGET := ios64-xcrun
else
  $(error "PLATFORM must be sim or device")
endif

SYSROOT := $(shell xcrun --sdk $(SDK) --show-sdk-path)
XCC     := $(shell xcrun --sdk $(SDK) -f clang)
XCXX    := $(shell xcrun --sdk $(SDK) -f clang++)

SRC_DIR      := $(CURDIR)
BUILD_PREFIX := $(CURDIR)/build-$(PLATFORM)
INCDIR       := $(BUILD_PREFIX)/include
LIBDIR       := $(BUILD_PREFIX)/lib
PKG_CONFIG_LIBDIR := $(LIBDIR)/pkgconfig
NPROC        := $(shell sysctl -n hw.ncpu)

ARCHFLAGS := -target $(TRIPLE) -isysroot $(SYSROOT)
CC      := $(XCC) $(ARCHFLAGS)
CXX     := $(XCXX) $(ARCHFLAGS)
CFLAGS  := -O2 -fPIC -I$(INCDIR) -I$(INCDIR)/SDL2
LDFLAGS := -L$(LIBDIR)

# The build machine is an arm64 Mac too, so autotools would think it is not
# cross-compiling and try to run the iOS test programs. Name another build
# triple so every configure script knows it is a cross build.
BUILD_TRIPLE := x86_64-apple-darwin
HOST_TRIPLE  := aarch64-apple-darwin

CONFIGURE_ENV := \
	CC="$(CC)" CXX="$(CXX)" CPP="$(CC) -E" \
	AR="$(shell xcrun -f ar)" RANLIB="$(shell xcrun -f ranlib)" \
	CFLAGS="$(CFLAGS)" CXXFLAGS="$(CFLAGS)" LDFLAGS="$(LDFLAGS)" \
	PKG_CONFIG_LIBDIR="$(PKG_CONFIG_LIBDIR)" PKG_CONFIG_PATH=
CONFIGURE_ARGS := --host=$(HOST_TRIPLE) --build=$(BUILD_TRIPLE) --prefix="$(BUILD_PREFIX)" \
	--enable-static --disable-shared
CONFIGURE := $(CONFIGURE_ENV) ./configure $(CONFIGURE_ARGS)

# CMake knows iOS natively.
CMAKE_ARGS := \
	-DCMAKE_SYSTEM_NAME=iOS \
	-DCMAKE_OSX_SYSROOT=$(SYSROOT) \
	-DCMAKE_OSX_ARCHITECTURES=arm64 \
	-DCMAKE_OSX_DEPLOYMENT_TARGET=$(MIN_IOS) \
	-DCMAKE_MACOSX_BUNDLE=OFF \
	-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO \
	-DCMAKE_INSTALL_PREFIX="$(BUILD_PREFIX)" \
	-DCMAKE_PREFIX_PATH="$(BUILD_PREFIX)" \
	-DCMAKE_FIND_ROOT_PATH="$(BUILD_PREFIX)" \
	-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
	-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
	-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_C_FLAGS="$(CFLAGS)" \
	-DCMAKE_CXX_FLAGS="$(CFLAGS)" \
	-DCMAKE_POSITION_INDEPENDENT_CODE=ON \
	-DBUILD_SHARED_LIBS=OFF \
	-DCMAKE_POLICY_VERSION_MINIMUM=3.10 \
	-G "Unix Makefiles"
CMAKE := PKG_CONFIG_LIBDIR="$(PKG_CONFIG_LIBDIR)" PKG_CONFIG_PATH= cmake .. $(CMAKE_ARGS)

MESON_CROSS := $(BUILD_PREFIX)/meson-cross.txt

REFRESH_CONFIG = \
	for d in $$(brew --prefix automake)/share/automake-*; do \
		if test -f "$$d/config.sub"; then \
			cp -f "$$d/config.sub" config.sub; cp -f "$$d/config.guess" config.guess; break; \
		fi; \
	done

.PHONY: all deps-core init_dirs
all: deps-core $(LIBDIR)/libruby.3.1-static.a $(MESON_CROSS)

init_dirs:
	@mkdir -p $(LIBDIR) $(INCDIR) $(PKG_CONFIG_LIBDIR)

# Meson cross file, used for pixman here and for mkxp-z itself by build.sh.
$(MESON_CROSS): | init_dirs
	@printf '%s\n' \
	  "[binaries]" \
	  "c = ['$(XCC)', '-target', '$(TRIPLE)', '-isysroot', '$(SYSROOT)']" \
	  "cpp = ['$(XCXX)', '-target', '$(TRIPLE)', '-isysroot', '$(SYSROOT)']" \
	  "objc = ['$(XCC)', '-target', '$(TRIPLE)', '-isysroot', '$(SYSROOT)']" \
	  "objcpp = ['$(XCXX)', '-target', '$(TRIPLE)', '-isysroot', '$(SYSROOT)']" \
	  "ar = '$(shell xcrun -f ar)'" \
	  "strip = '$(shell xcrun -f strip)'" \
	  "pkg-config = 'pkg-config'" \
	  "" \
	  "[properties]" \
	  "pkg_config_libdir = '$(PKG_CONFIG_LIBDIR)'" \
	  "" \
	  "[built-in options]" \
	  "c_args = ['-I$(INCDIR)', '-I$(INCDIR)/SDL2']" \
	  "cpp_args = ['-I$(INCDIR)', '-I$(INCDIR)/SDL2']" \
	  "c_link_args = ['-L$(LIBDIR)']" \
	  "cpp_link_args = ['-L$(LIBDIR)']" \
	  "" \
	  "[host_machine]" \
	  "system = 'darwin'" \
	  "subsystem = 'ios'" \
	  "cpu_family = 'aarch64'" \
	  "cpu = 'arm64'" \
	  "endian = 'little'" > $@

# iOS ships zlib, bzip2 and libiconv in the SDK, but no zlib.pc.
$(PKG_CONFIG_LIBDIR)/zlib.pc: | init_dirs
	@printf 'Name: zlib\nDescription: zlib (iOS SDK)\nVersion: 1.2.12\nLibs: -lz\nCflags:\n' > $@

# --- libogg ---------------------------------------------------------------
$(LIBDIR)/libogg.a: | init_dirs
	cd libogg && ./autogen.sh && $(REFRESH_CONFIG) && $(CONFIGURE) && $(MAKE) -j$(NPROC) && $(MAKE) install

# --- libvorbis ------------------------------------------------------------
$(LIBDIR)/libvorbis.a: $(LIBDIR)/libogg.a
	cd libvorbis && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) && $(MAKE) -j$(NPROC) && $(MAKE) install

# --- libtheora ------------------------------------------------------------
$(LIBDIR)/libtheora.a: $(LIBDIR)/libogg.a
	cd libtheora && (test -f configure || ./autogen.sh) && $(REFRESH_CONFIG) && \
	$(CONFIGURE) --with-ogg=$(BUILD_PREFIX) --disable-examples --disable-spec --disable-asm --disable-oggtest --disable-vorbistest && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- libpng ---------------------------------------------------------------
$(LIBDIR)/libpng.a: $(PKG_CONFIG_LIBDIR)/zlib.pc
	cd libpng && $(REFRESH_CONFIG) && $(CONFIGURE) && $(MAKE) -j$(NPROC) && $(MAKE) install

# --- pixman (Meson) -------------------------------------------------------
$(LIBDIR)/libpixman-1.a: $(MESON_CROSS) $(LIBDIR)/libpng.a
	cd pixman && rm -rf _build && meson setup _build --cross-file "$(MESON_CROSS)" \
		--prefix "$(BUILD_PREFIX)" --libdir lib --default-library static \
		-Darm-simd=disabled -Dneon=disabled -Da64-neon=disabled -Dgtk=disabled -Dlibpng=disabled
	cd pixman && meson compile -C _build && meson install -C _build

# --- PhysicsFS ------------------------------------------------------------
$(LIBDIR)/libphysfs.a: | init_dirs
	cd physfs && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DPHYSFS_BUILD_STATIC=ON -DPHYSFS_BUILD_SHARED=OFF -DPHYSFS_BUILD_TEST=OFF -DPHYSFS_BUILD_DOCS=OFF && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- FreeType -------------------------------------------------------------
$(LIBDIR)/libfreetype.a: $(LIBDIR)/libpng.a
	cd freetype && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=OFF -DFT_DISABLE_ZLIB=OFF && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- SDL2 -----------------------------------------------------------------
# Retrodex changes to SDL for iOS (engine/ios/sdl-patches). Bump the stamp's
# number when a patch changes, so a cached SDL build is rebuilt.
SDL_PATCH_STAMP := $(BUILD_PREFIX)/.sdl-patches-3
$(SDL_PATCH_STAMP): | init_dirs
	touch $@
$(LIBDIR)/libSDL2.a: $(SDL_PATCH_STAMP) | init_dirs
	cd SDL2 && git checkout -- . && \
	for p in $(IOS_DIR)sdl-patches/*.patch; do patch -p1 < "$$p" || exit 1; done && \
	rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF && $(MAKE) -j$(NPROC) && $(MAKE) install

# --- SDL2_image -----------------------------------------------------------
$(LIBDIR)/libSDL2_image.a: $(LIBDIR)/libSDL2.a
	cd SDL2_image && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DSDL2IMAGE_VENDORED=ON -DSDL2IMAGE_JXL=OFF -DSDL2IMAGE_AVIF=OFF -DSDL2IMAGE_WEBP=OFF -DSDL2IMAGE_TIF=OFF \
		-DSDL2IMAGE_BACKEND_IMAGEIO=OFF -DSDL2IMAGE_SAMPLES=OFF -DSDL2IMAGE_TESTS=OFF && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- SDL2_ttf -------------------------------------------------------------
$(LIBDIR)/libSDL2_ttf.a: $(LIBDIR)/libSDL2.a $(LIBDIR)/libfreetype.a
	cd SDL2_ttf && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DSDL2TTF_VENDORED=OFF -DSDL2TTF_SAMPLES=OFF -DSDL2TTF_HARFBUZZ=OFF && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- SDL2_sound -----------------------------------------------------------
$(LIBDIR)/libSDL2_sound.a: $(LIBDIR)/libSDL2.a $(LIBDIR)/libvorbis.a
	cd SDL2_sound && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DSDLSOUND_BUILD_SHARED=OFF -DSDLSOUND_BUILD_STATIC=ON -DSDLSOUND_BUILD_TEST=OFF -DSDLSOUND_DECODER_COREAUDIO=OFF && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- uchardet -------------------------------------------------------------
$(LIBDIR)/libuchardet.a: | init_dirs
	cd uchardet && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DBUILD_BINARY=OFF -DBUILD_STATIC=ON && $(MAKE) -j$(NPROC) && $(MAKE) install

# --- OpenAL Soft (CoreAudio backend) --------------------------------------
$(LIBDIR)/libopenal.a: | init_dirs
	cd openal && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -DLIBTYPE=STATIC -DALSOFT_EXAMPLES=OFF -DALSOFT_UTILS=OFF -DALSOFT_TESTS=OFF \
		-DALSOFT_INSTALL_EXAMPLES=OFF -DALSOFT_INSTALL_UTILS=OFF -DALSOFT_REQUIRE_COREAUDIO=ON && \
	$(MAKE) -j$(NPROC) && $(MAKE) install

# --- FluidSynth (MIDI music) ---------------------------------------------
# Linked in (mkxp-z SHARED_FLUID): an iOS app cannot load its own dylib the
# way Android loads libfluidsynth.so. No glib (osal=cpp11), no audio drivers:
# mkxp-z only asks it for samples. LGPL 2.1, same version as Android.
FLUID_OFF := -Denable-coreaudio=off -Denable-coremidi=off -Denable-aufile=off -Denable-dbus=off \
	-Denable-jack=off -Denable-ladspa=off -Denable-libinstpatch=off -Denable-libsndfile=off \
	-Denable-midishare=off -Denable-network=off -Denable-oss=off -Denable-sdl2=off -Denable-sdl3=off \
	-Denable-pulseaudio=off -Denable-pipewire=off -Denable-readline=off -Denable-openmp=off \
	-Denable-systemd=off -Denable-native-dls=off -Denable-portaudio=off
# The target is the .pc file, written last: a cached libfluidsynth.a from a
# half-finished build must not skip the headers.
$(PKG_CONFIG_LIBDIR)/fluidsynth.pc: | init_dirs
	cd fluidsynth && rm -rf cmakebuild && mkdir cmakebuild && cd cmakebuild && \
	$(CMAKE) -Dosal=cpp11 -Denable-threads=on -Denable-framework=off $(FLUID_OFF) && \
	$(MAKE) -j$(NPROC) libfluidsynth
	cp fluidsynth/cmakebuild/src/libfluidsynth.a $(LIBDIR)/
	mkdir -p $(INCDIR)/fluidsynth
	# fluidsynth.h and fluidsynth/version.h are generated in the build folder.
	cp fluidsynth/cmakebuild/include/fluidsynth.h $(INCDIR)/
	cp fluidsynth/include/fluidsynth/*.h $(INCDIR)/fluidsynth/
	cp fluidsynth/cmakebuild/include/fluidsynth/*.h $(INCDIR)/fluidsynth/
	printf 'prefix=%s\nincludedir=$${prefix}/include\nlibdir=$${prefix}/lib\nName: fluidsynth\nDescription: FluidSynth (iOS, static)\nVersion: 2.5.1\nLibs: -L$${libdir} -lfluidsynth\nLibs.private: -lc++ -lm\nCflags: -I$${includedir}\n' "$(BUILD_PREFIX)" > $(PKG_CONFIG_LIBDIR)/fluidsynth.pc

# SDL_image and SDL_ttf skip their pkg-config files on Apple platforms; Meson
# looks for them (mkxp-z only needs the headers: it is a static library).
$(PKG_CONFIG_LIBDIR)/SDL2_image.pc $(PKG_CONFIG_LIBDIR)/SDL2_ttf.pc: $(LIBDIR)/libSDL2_image.a $(LIBDIR)/libSDL2_ttf.a
	@for n in SDL2_image SDL2_ttf; do f=$(PKG_CONFIG_LIBDIR)/$$n.pc; test -f $$f || \
	  printf 'prefix=%s\nincludedir=$${prefix}/include\nlibdir=$${prefix}/lib\nName: %s\nDescription: %s (iOS, static)\nVersion: 2.8.0\nRequires: sdl2\nLibs: -L$${libdir} -l%s\nCflags: -I$${includedir}/SDL2\n' "$(BUILD_PREFIX)" $$n $$n $$n > $$f; done

deps-core: $(PKG_CONFIG_LIBDIR)/SDL2_image.pc $(PKG_CONFIG_LIBDIR)/SDL2_ttf.pc $(LIBDIR)/libogg.a $(LIBDIR)/libvorbis.a $(LIBDIR)/libtheora.a $(LIBDIR)/libpng.a \
	$(LIBDIR)/libpixman-1.a $(LIBDIR)/libphysfs.a $(LIBDIR)/libfreetype.a \
	$(LIBDIR)/libSDL2.a $(LIBDIR)/libSDL2_image.a $(LIBDIR)/libSDL2_ttf.a \
	$(LIBDIR)/libSDL2_sound.a $(LIBDIR)/libuchardet.a $(LIBDIR)/libopenal.a $(PKG_CONFIG_LIBDIR)/fluidsynth.pc

# --- Ruby (static, extensions linked in) ----------------------------------
# iOS has no system(): Ruby only calls it when it thinks there is no working
# fork(). fork() exists in the SDK (it fails at run time, games never call it).
RUBY_CONFIGURE_ARGS := \
	--disable-shared --enable-static --enable-install-static-library \
	--with-static-linked-ext --disable-rubygems --disable-install-doc \
	--disable-jit-support --disable-dtrace --without-gmp \
	--with-baseruby="$(shell command -v ruby)" \
	--with-out-ext=readline,dbm,gdbm,win32,win32ole,fiddle,pty,openssl,syslog,etc \
	ac_cv_func_fork_works=yes ac_cv_func_vfork_works=no ac_cv_func_daemon=no \
	ac_cv_func_getcontext=no ac_cv_func_setcontext=no \
	ac_cv_func_getentropy=no ac_cv_func_syscall=no ac_cv_func___syscall=no \
	ac_cv_prog_cc_c23=no

# Ruby 3.1 predates clang 16, which turned these warnings into errors, and C23
# (which autoconf 2.72 turns on: ac_cv_prog_cc_c23=no keeps C17).
# Its K&R declarations of getenv()/strerror() clash with the iOS SDK headers,
# the old-style reserved_word() declaration of the parser does not match its
# definition, and dir.c wants <sys/vnode.h>, which only the macOS SDK has (just the
# vnode/filesystem type numbers): borrow that one header. The bundled gems
# (debug, rbs...) are not needed by games and their C extensions want a
# loadable bundle, which iOS does not allow: leave them out. Extensions are
# linked in, so no -bundle_loader either (configure sets it for Darwin).
RUBY_WNO := -Wno-error=incompatible-function-pointer-types -Wno-incompatible-function-pointer-types \
	-Wno-error=implicit-function-declaration -Wno-error=int-conversion -Wno-error=incompatible-pointer-types

$(LIBDIR)/libruby.3.1-static.a: | init_dirs
	cd ruby && (test -f configure || autoreconf -i) && ($(MAKE) distclean >/dev/null 2>&1 || true) && \
	perl -pi -e 's/-bundle_loader [^"]*//' configure.ac configure && \
	sed -i '' -E '/^[[:space:]]*(extern )?char \*(getenv|strerror)\(\);$$/d' dir.c dln.c dln_find.c ruby.c error.c && \
	sed -i '' -e 's|reserved_word(/\*!ANSI{\*/const char \*, unsigned int/\*}!ANSI\*/)|reserved_word(const char *, size_t)|' -e 's|reserved_word(/\*const char \*, unsigned int\*/)|reserved_word(const char *, size_t)|' defs/keywords defs/lex.c.src lex.c.blt && \
	rm -rf .bundle gems/*.gem && printf '# none on iOS\n' > gems/bundled_gems && \
	mkdir -p $(BUILD_PREFIX)/ruby-shim/sys && \
	install -m 0644 "$$(xcrun --sdk macosx --show-sdk-path)/usr/include/sys/vnode.h" $(BUILD_PREFIX)/ruby-shim/sys/vnode.h && \
	$(CONFIGURE_ENV) CFLAGS="$(CFLAGS) $(RUBY_WNO) -I$(BUILD_PREFIX)/ruby-shim" ./configure --host=$(HOST_TRIPLE) --build=$(BUILD_TRIPLE) --target=$(HOST_TRIPLE) \
		--prefix="$(BUILD_PREFIX)" $(RUBY_CONFIGURE_ARGS) && \
	$(MAKE) -j$(NPROC) && $(MAKE) install
