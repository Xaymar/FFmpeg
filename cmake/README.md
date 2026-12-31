# Building FFmpeg with CMake

An alternative to `configure` and `make` that builds natively on every platform, without a POSIX shell. All of the libraries and the programs `ffmpeg`, `ffprobe` and `ffplay` are available. External libraries are built from source as well, but only a few are supported so far. All of them are off by default, see [below](#external-libraries).

```sh
cmake -G Ninja -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build
ctest --test-dir build
cmake --install build --prefix <directory>
```

The programs are written to the top of the build directory. `ffplay` needs `-DENABLE_FFPLAY=ON`, see below.

## Requirements

- CMake 3.21 or newer, and preferably Ninja.
- x86-64: `nasm`. It is looked up in `PATH`, or set `CMAKE_ASM_NASM_COMPILER`.
- arm64: nothing else when using GCC or Clang. MSVC additionally needs `clang-cl` to assemble the GNU syntax.
- Tests: a POSIX shell for those that run the programs, which is most of them. On Windows, the one that comes with Git is used. They are left out if there is none, when cross-compiling, and if the path of the source or build directory contains spaces or other special characters.

| System  | Compilers |
| ------- | --------- |
| Windows | LLVM (`clang-cl`), llvm-mingw, MSVC |
| Linux   | LLVM, GCC |
| macOS   | AppleClang |

Only x86-64 and arm64 are supported. Universal binaries for macOS have to be merged from separate builds, see `cmake/scripts/MergeUniversal.cmake`.

## Options

Features are controlled with `ENABLE_<NAME>` and `DISABLE_<NAME>`, using the names of the `--enable-<name>` options of `configure` in upper case. For example, `--enable-shared --disable-avx512` becomes `-DENABLE_SHARED=ON -DDISABLE_AVX512=ON`. Enabling something that is not available or not supported yet is an error.

| Option | Default | |
| ------ | ------- | - |
| `ENABLE_SHARED`, `ENABLE_STATIC` | static | Kinds of libraries to build, both are possible. `BUILD_SHARED_LIBS` changes the default to shared only. |
| `DISABLE_ASM`, `DISABLE_X86ASM`, `DISABLE_INLINE_ASM` | | Build without (some of) the hand-optimized assembly. |
| `DISABLE_AUTODETECT` | | Do not use the APIs of the system for hardware acceleration and TLS automatically. |
| `DISABLE_NETWORK` | | Build without support for network protocols. |
| `ENABLE_FFMPEG`, `ENABLE_FFPROBE`, `DISABLE_...` | on, off as a subproject | Build `ffmpeg` and `ffprobe`. |
| `ENABLE_FFPLAY`, `ENABLE_SDL2` | off | Build `ffplay` and the SDL output device. Either of them downloads SDL2 and builds it as a static library. |
| `ENABLE_VULKAN` | off | Vulkan hardware acceleration, downloads the headers. |
| `ENABLE_ZLIB`, `ENABLE_LIBOPUS`, ... | off | External libraries, see below. PNG needs `ENABLE_ZLIB`. |
| `ENABLE_GPL`, `ENABLE_VERSION3`, `ENABLE_NONFREE` | off | Allow code and libraries under the GPL, licenses that need version 3 of the GPL or LGPL, and those that make it illegal to distribute the result. The license of FFmpeg changes accordingly. |
| `FFMPEG_TESTS` | on, off as a subproject | Test programs and FATE. |
| `FFMPEG_SEPARATE_DEBUG` | off | Move the debug information of the shared libraries and programs to files of their own, and install these too. See below. |
| `FFMPEG_FRAMEWORKS` | off | Build the shared libraries as frameworks on macOS. |
| `CPACK_GENERATOR` | `ZIP` on Windows, otherwise `TXZ` | Format of the packages, `DEB` is supported on Linux as well. |
| `FFMPEG_EXTERNALCONTENT` | | Path to a local copy of `ExternalContent.cmake`. |

### Codecs, formats, filters and other components

All codecs, parsers, bitstream filters, hardware accelerators, muxers, demuxers, protocols, filters and devices are enabled by default. They can be selected with the same names as in `configure`:

| Option | `configure` |
| ------ | ----------- |
| `DISABLE_EVERYTHING` | `--disable-everything` |
| `DISABLE_DECODERS`, `DISABLE_ENCODERS`, `DISABLE_PARSERS`, `DISABLE_BSFS`, `DISABLE_HWACCELS`, `DISABLE_MUXERS`, `DISABLE_DEMUXERS`, `DISABLE_PROTOCOLS`, `DISABLE_FILTERS`, `DISABLE_INDEVS`, `DISABLE_OUTDEVS` | `--disable-decoders`, ... |
| `ENABLE_H264_DECODER`, `DISABLE_AAC_ENCODER`, ... | `--enable-decoder=h264`, `--disable-encoder=aac` |

For example, `-DDISABLE_EVERYTHING=ON -DENABLE_H264_DECODER=ON -DENABLE_H264_PARSER=ON` builds only what is needed to decode H.264. Wildcards are not supported.

Not supported yet:

- Hardcoded tables.
- Devices that need an external library, such as ALSA, PulseAudio and X11.
- The Vulkan codecs and filters, which need a shader compiler. Also the filters for OpenCL, CUDA and Metal.
- The `gfxcapture` filter, which would need a C++ runtime. `ddagrab` is available to capture the screen on Windows.

### External libraries

These are downloaded with [ExternalContent](https://github.com/Xaymar/cmake-externalcontent) when they are enabled, and built with CMake and the same compiler as FFmpeg. Nothing has to be installed for this, and libraries of the system are not used.

| Option | Library | Used for |
| ------ | ------- | -------- |
| `ENABLE_ZLIB` | zlib 1.4 | PNG, APNG, EXR, Flash Screen Video and other codecs, compressed headers in MOV and Matroska, compressed HTTP |
| `ENABLE_BZLIB` | bzip2 1.0.8 | Compressed tracks in Matroska |
| `ENABLE_LZMA` | xz 5.8.5 | Compressed TIFF images |
| `ENABLE_LIBAOM` | libaom 3.15.3 | Encoding and decoding AV1, needs Perl |
| `ENABLE_LIBDAV1D` | dav1d 1.6.0 | Decoding AV1 |
| `ENABLE_LIBMP3LAME` | LAME 3.100 | Encoding MP3 |
| `ENABLE_LIBOPUS` | Opus 1.6.1 | Encoding and decoding Opus |
| `ENABLE_LIBSVTAV1` | SVT-AV1 4.3.0 | Encoding AV1 |
| `ENABLE_LIBVORBIS` | Vorbis 1.3.7 with Ogg 1.3.6 | Encoding and decoding Vorbis |
| `ENABLE_LIBVPX` | libvpx 1.17.0 | Encoding and decoding VP8 and VP9 with 8, 10 and 12 bit, needs Perl |
| `ENABLE_LIBWEBP` | WebP 1.6.0 | Encoding WebP, including animations |
| `ENABLE_LIBX264` | x264, build 165 | Encoding H.264 with 8 and 10 bit, needs `ENABLE_GPL` |
| `ENABLE_LIBX265` | x265 4.2 | Encoding H.265 with 8, 10 and 12 bit, needs `ENABLE_GPL` |
| `ENABLE_SDL2` | SDL 2.32.10 | `ffplay` and the SDL output device |
| `ENABLE_VULKAN` | Vulkan headers 1.4.372 | Vulkan hardware acceleration |

They are always static libraries, which become a part of the shared libraries of FFmpeg. The static libraries of FFmpeg need them to link a program, so they are installed to `lib/ffmpeg`, where both `find_package(FFmpeg)` and pkg-config find them.

SVT-AV1 and x265 have no assembly when they are built with `cl` for arm64, which can not compile it, and so they are a lot slower. `clang-cl` can.

libaom and libvpx need Perl to create some of their files. On Windows, the one that comes with Git is used if there is no other.

x265 is written in C++, so FFmpeg also needs the C++ runtime then. With llvm-mingw it is linked statically.

To add another one, write a function `_ffmpeg_dependency_<name>()` in `FFmpegDependencies.cmake`, using the name from `configure`. A library that has no build system for CMake needs a `CMakeLists.txt` in `cmake/dependencies/<name>`.

SDL2 loads the libraries for windows and sound when it is used, but needs their headers to be built. On Debian and Ubuntu, these are `libx11-dev libxext-dev libxcursor-dev libxi-dev libxrandr-dev libxss-dev libxkbcommon-dev libwayland-dev wayland-protocols libdecor-0-dev libegl-dev libasound2-dev libpulse-dev`. Whatever is missing is left out, with a warning if nothing is left.

## Tests

`ctest` runs the tests of FATE that do not need the samples, with the same commands and references as `make fate`. The label `programs` selects those that run `ffmpeg` or `ffprobe`, and tests can be picked by name with `ctest -R fate-lavf`. Files that several tests use are created by tests called `fate-data-*`, which run first.

The tests are read when configuring for the first time or after the configuration changed, which takes about a minute. `FFMPEG_TESTS=OFF` avoids this.

Not included yet are `checkasm`, and the tests of the programs in `tests/api` and `tools`.

## Using FFmpeg from another project

Both `find_package(FFmpeg COMPONENTS avcodec)` after installing it, and `add_subdirectory()`, provide the targets `FFmpeg::avcodec` and `FFmpeg::avutil`. These refer to the shared libraries if there are any. `FFmpeg::avcodec-static`, `FFmpeg::avcodec-shared` and so on are available to pick one.

With `FFMPEG_FRAMEWORKS`, the libraries are called `libavutil.framework` and so on, so that `#include <libavutil/avutil.h>` works without changes. In Xcode, add them to "Frameworks, Libraries, and Embedded Content" with "Embed & Sign", as they only have an ad hoc signature.

## Packages and debug information

```sh
cmake -G Ninja -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo -DBUILD_SHARED_LIBS=ON -DFFMPEG_SEPARATE_DEBUG=ON
cmake --build build
cpack --config build/CPackConfig.cmake -B packages
```

`RelWithDebInfo` has the same optimizations as `Release`. The debug information is in a package of its own, which debuggers find on their own once it is extracted to the same place as the libraries, or installed:

| System  | Programs and libraries | Debug information |
| ------- | --------- | ----------------- |
| Windows | `.zip` with programs, DLLs and import libraries | PDB files (CodeView) next to the programs and DLLs, for llvm-mingw as well |
| Linux   | `.tar.xz` | DWARF, in `lib/.debug` and `bin/.debug` |
| Debian, Ubuntu | `ffmpeg-programs`, `ffmpeg-libs` and `ffmpeg-libs-dev` | DWARF, in `/usr/lib/debug/.build-id` (`ffmpeg-libs-dbgsym`) |
| macOS   | `.tar.xz` with programs and frameworks | DWARF, in `.dSYM` bundles next to them |

Debian packages should be configured with `-DCPACK_GENERATOR=DEB -DCMAKE_INSTALL_PREFIX=/usr`. They depend on the versions of the system they were built on.

CI creates all of these for x86-64 and arm64, with universal frameworks for macOS that were merged by `cmake/scripts/MergeUniversal.cmake`. They are attached to the runs of the CMake workflow.

## How it works

Everything that changes often upstream is read from the existing files, instead of being duplicated:

| File | Purpose |
| ---- | ------- |
| `FFmpegState.cmake` | Reads the lists of features and components and the dependencies between them from `configure` and the sources, and resolves them the same way. |
| `FFmpegConfigure.cmake` | Checks the system and the toolchain. This is the part that mirrors `configure` by hand, with the same names and order. |
| `FFmpegChecks.cmake` | The individual kinds of checks. Failed ones are logged to `CMakeFiles/FFmpegChecks/failed.log`. |
| `FFmpegDependencies.cmake` | External libraries, with build files in `dependencies` for those that have none for CMake. |
| `FFmpegConfigHeaders.cmake` | Writes `config.h`, `config_components.h`, their assembly variants, the lists of components, `avconfig.h` and `ffversion.h`. |
| `FFmpegMakefile.cmake` | Reads the object files, headers and test programs from the Makefiles. |
| `FFmpegFate.cmake` | Evaluates `tests/Makefile` and `tests/fate/*.mak`, to get the commands of the tests and the rules for the files that they need. |
| `FFmpegTests.cmake` | Adds the tests that do not need the samples to CTest, and builds the tools for them. |
| `FFmpegProgram.cmake` | Turns `fftools/Makefile` into targets for the programs. |
| `FFmpegLibrary.cmake` | Turns all of that into targets, tests and installation rules. |
| `FFmpegPackage.cmake` | Settings of the packages that CPack creates. |
