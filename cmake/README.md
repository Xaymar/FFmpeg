# Building FFmpeg with CMake

An alternative to `configure` and `make` that builds natively on every platform, without a POSIX shell. All of the libraries are available, but the programs (`ffmpeg`, `ffprobe` and `ffplay`) are not yet. External libraries for codecs, such as zlib, are not supported yet, so the codecs that need one (PNG, among others) are not built.

```sh
cmake -G Ninja -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build
ctest --test-dir build
cmake --install build --prefix <directory>
```

## Requirements

- CMake 3.21 or newer, and preferably Ninja.
- x86-64: `nasm`. It is looked up in `PATH`, or set `CMAKE_ASM_NASM_COMPILER`.
- arm64: nothing else when using GCC or Clang. MSVC additionally needs `clang-cl` to assemble the GNU syntax.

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
| `ENABLE_VULKAN` | off | Vulkan hardware acceleration, downloads the headers. |
| `FFMPEG_TESTS` | on, off as a subproject | Test programs and FATE. |
| `FFMPEG_SEPARATE_DEBUG` | off | Move the debug information of the shared libraries to files of their own, and install these too. See below. |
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

External libraries are downloaded with [ExternalContent](https://github.com/Xaymar/cmake-externalcontent), and only if they are enabled.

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

| System  | Libraries | Debug information |
| ------- | --------- | ----------------- |
| Windows | `.zip` with DLLs and import libraries | PDB files (CodeView) next to the DLLs, for llvm-mingw as well |
| Linux   | `.tar.xz` | DWARF, in `lib/.debug` |
| Debian, Ubuntu | `ffmpeg-libs` and `ffmpeg-libs-dev` | DWARF, in `/usr/lib/debug/.build-id` (`ffmpeg-libs-dbgsym`) |
| macOS   | `.tar.xz` with frameworks | DWARF, in `.dSYM` bundles next to the frameworks |

Debian packages should be configured with `-DCPACK_GENERATOR=DEB -DCMAKE_INSTALL_PREFIX=/usr`. They depend on the versions of the system they were built on.

CI creates all of these for x86-64 and arm64, with universal frameworks for macOS that were merged by `cmake/scripts/MergeUniversal.cmake`. They are attached to the runs of the CMake workflow.

## How it works

Everything that changes often upstream is read from the existing files, instead of being duplicated:

| File | Purpose |
| ---- | ------- |
| `FFmpegState.cmake` | Reads the lists of features and components and the dependencies between them from `configure` and the sources, and resolves them the same way. |
| `FFmpegConfigure.cmake` | Checks the system and the toolchain. This is the part that mirrors `configure` by hand, with the same names and order. |
| `FFmpegChecks.cmake` | The individual kinds of checks. Failed ones are logged to `CMakeFiles/FFmpegChecks/failed.log`. |
| `FFmpegDependencies.cmake` | External libraries. |
| `FFmpegConfigHeaders.cmake` | Writes `config.h`, `config_components.h`, their assembly variants, the lists of components, `avconfig.h` and `ffversion.h`. |
| `FFmpegMakefile.cmake` | Reads the object files, headers and test programs from the Makefiles. |
| `FFmpegFate.cmake` | Evaluates `tests/fate/*.mak`, to run those tests that need neither the programs nor the samples. |
| `FFmpegLibrary.cmake` | Turns all of that into targets, tests and installation rules. |
| `FFmpegPackage.cmake` | Settings of the packages that CPack creates. |
