# Building FFmpeg with CMake

An alternative to `configure` and `make` that builds natively on every platform, without a POSIX shell. This is a work in progress: only **libavutil** is available so far.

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

Only x86-64 and arm64 are supported. Universal binaries for macOS have to be merged from separate builds.

## Options

Features are controlled with `ENABLE_<NAME>` and `DISABLE_<NAME>`, using the names of the `--enable-<name>` options of `configure` in upper case. For example, `--enable-shared --disable-avx512` becomes `-DENABLE_SHARED=ON -DDISABLE_AVX512=ON`. Enabling something that is not available or not supported yet is an error.

| Option | Default | |
| ------ | ------- | - |
| `ENABLE_SHARED`, `ENABLE_STATIC` | static | Kinds of libraries to build, both are possible. `BUILD_SHARED_LIBS` changes the default to shared only. |
| `DISABLE_ASM`, `DISABLE_X86ASM`, `DISABLE_INLINE_ASM` | | Build without (some of) the hand-optimized assembly. |
| `DISABLE_AUTODETECT` | | Do not use the APIs of the system for hardware acceleration automatically. |
| `ENABLE_VULKAN` | off | Vulkan hardware acceleration, downloads the headers. |
| `FFMPEG_TESTS` | on, off as a subproject | Test programs and FATE. |
| `FFMPEG_EXTERNALCONTENT` | | Path to a local copy of `ExternalContent.cmake`. |

External libraries are downloaded with [ExternalContent](https://github.com/Xaymar/cmake-externalcontent), and only if they are enabled.

## Using FFmpeg from another project

Both `find_package(FFmpeg COMPONENTS avutil)` after installing it, and `add_subdirectory()`, provide the target `FFmpeg::avutil`. It refers to the shared library if there is one. `FFmpeg::avutil-static` and `FFmpeg::avutil-shared` are available to pick one.

## How it works

Everything that changes often upstream is read from the existing files, instead of being duplicated:

| File | Purpose |
| ---- | ------- |
| `FFmpegState.cmake` | Reads the lists of features and the dependencies between them from `configure`, and resolves them the same way. |
| `FFmpegConfigure.cmake` | Checks the system and the toolchain. This is the part that mirrors `configure` by hand, with the same names and order. |
| `FFmpegChecks.cmake` | The individual kinds of checks. Failed ones are logged to `CMakeFiles/FFmpegChecks/failed.log`. |
| `FFmpegDependencies.cmake` | External libraries. |
| `FFmpegConfigHeaders.cmake` | Writes `config.h`, `config.asm`, `avconfig.h` and `ffversion.h`. |
| `FFmpegMakefile.cmake` | Reads the object files, headers and tests from the Makefiles. |
| `FFmpegLibrary.cmake` | Turns all of that into targets, tests and installation rules. |
