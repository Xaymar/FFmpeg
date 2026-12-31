# This file is part of FFmpeg.
#
# FFmpeg is free software; you can redistribute it and/or
# modify it under the terms of the GNU Lesser General Public
# License as published by the Free Software Foundation; either
# version 2.1 of the License, or (at your option) any later version.
#
# FFmpeg is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
# Lesser General Public License for more details.
#
# You should have received a copy of the GNU Lesser General Public
# License along with FFmpeg; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA

# x265 has a CMake project, but it only supports one bit depth at a time, and the
# results have to be combined with a script. It also only works for some of the
# compilers, for example it adds options for GCC to clang-cl. This follows it to
# build a single static library that supports 8, 10 and 12 bit.
#
# SOURCE_DIR is the directory with the source code, and VERSION its version.

cmake_minimum_required(VERSION 3.21)
project(x265 LANGUAGES C CXX)

if(CMAKE_CXX_COMPILER_ID STREQUAL "MSVC" AND CMAKE_CXX_COMPILER_ARCHITECTURE_ID STREQUAL "ARM64")
    # The code for NEON is written for GCC and Clang.
    set(ENABLE_ASM OFF)
endif()
include("${CMAKE_CURRENT_LIST_DIR}/../Assembler.cmake")
include(CheckCXXCompilerFlag)
include(CheckCXXSourceCompiles)
include(CheckIncludeFile)
include(CheckSymbolExists)
include(GNUInstallDirs)

set(CMAKE_CXX_STANDARD 98)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)

# x265_config.h

file(STRINGS "${SOURCE_DIR}/CMakeLists.txt" X265_BUILD REGEX "^set\\(X265_BUILD [0-9]+\\)")
string(REGEX REPLACE "^.* ([0-9]+)\\)$" "\\1" X265_BUILD "${X265_BUILD}")
set(ENABLE_ALPHA 0)
set(ENABLE_MULTIVIEW 0)
set(ENABLE_SCC_EXT 0)
configure_file("${SOURCE_DIR}/x265_config.h.in" "${CMAKE_BINARY_DIR}/x265_config.h")

# Options for all of the files

set(cxx "$<COMPILE_LANGUAGE:CXX>")
set(nasm "$<COMPILE_LANGUAGE:ASM_NASM>")
set(gas "$<COMPILE_LANGUAGE:ASM>")
set(definitions __STDC_LIMIT_MACROS=1)
set(options "")

check_include_file(inttypes.h HAVE_INTTYPES_H)
if(HAVE_INTTYPES_H)
    list(APPEND definitions HAVE_INT_TYPES_H=1)
endif()
check_symbol_exists(strtok_r string.h HAVE_STRTOK_R)
if(HAVE_STRTOK_R)
    list(APPEND definitions HAVE_STRTOK_R=1)
endif()
if(APPLE)
    list(APPEND definitions MACOS=1)
elseif(WIN32)
    list(APPEND definitions _WIN32_WINNT=_WIN32_WINNT_WIN7)
endif()
if(X86)
    list(APPEND definitions X265_ARCH_X86=1 X86_64=1 ENABLE_CET=0)
elseif(ARM64)
    list(APPEND definitions X265_ARCH_ARM64=1)
endif()
if(MSVC)
    list(APPEND definitions _CRT_SECURE_NO_WARNINGS)
else()
    list(APPEND options -ffast-math -fno-exceptions)
    if(X86)
        list(APPEND options -mstackrealign)
    endif()
endif()

# Sources, see common/CMakeLists.txt and encoder/CMakeLists.txt

set(sources "")
set(sources_8 "")
set(sources_high "")
foreach(name IN ITEMS
    bitstream common constants cpu cudata dct deblock frame framedata intrapred
    ipfilter loopfilter lowpassdct lowres md5 param piclist picyuv pixel predict
    primitives quant ringmem scaler scalinglist shortyuv slice temporalfilter
    threading threadpool version wavefront yuv
)
    list(APPEND sources common/${name}.cpp)
endforeach()
foreach(name IN ITEMS
    analysis api bitcost dpb encoder entropy frameencoder framefilter level
    motion nal ratecontrol reference sao search sei slicetype threadedme
    weightPrediction
)
    list(APPEND sources encoder/${name}.cpp)
endforeach()
if(WIN32)
    list(APPEND sources common/winxp.cpp)
endif()

if(ENABLE_ASM)
    list(APPEND definitions ENABLE_ASSEMBLY=1)
endif()
if(ENABLE_ASM AND X86)
    foreach(name IN ITEMS
        blockcopy8 const-a cpu-a dct8 loopfilter mc-a mc-a2 pixel-a pixel-util8
        pixeladd8 seaintegral ssd-a
    )
        list(APPEND sources common/x86/${name}.asm)
    endforeach()
    foreach(name IN ITEMS
        h-ipfilter8 intrapred8 intrapred8_allangs ipfilter8 sad-a v4-ipfilter8
    )
        list(APPEND sources_8 common/x86/${name}.asm)
    endforeach()
    foreach(name IN ITEMS
        h-ipfilter16 h4-ipfilter16 intrapred16 ipfilter16 sad16-a v4-ipfilter16
    )
        list(APPEND sources_high common/x86/${name}.asm)
    endforeach()
    list(APPEND sources common/x86/asm-primitives.cpp common/vec/vec-primitives.cpp)
    foreach(entry IN ITEMS sse3:sse3 ssse3:ssse3 sse41:sse4.1)
        string(REPLACE ":" ";" entry "${entry}")
        list(GET entry 0 name)
        list(GET entry 1 extension)
        list(APPEND sources common/vec/dct-${name}.cpp)
        if(NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
            set_source_files_properties("${SOURCE_DIR}/common/vec/dct-${name}.cpp" PROPERTIES COMPILE_OPTIONS "-m${extension}")
        endif()
    endforeach()
elseif(ENABLE_ASM)
    # The extensions are detected at runtime, and each one needs those before it.
    list(APPEND definitions AARCH64_RUNTIME_CPU_DETECT=1 AUTO_VECTORIZE=1)
    set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
    macro(extension NAME ARCH)
        foreach(source IN ITEMS ${ARGN})
            list(APPEND sources common/aarch64/${source})
            set_source_files_properties("${SOURCE_DIR}/common/aarch64/${source}" PROPERTIES COMPILE_OPTIONS "-march=${ARCH}")
        endforeach()
        list(APPEND definitions HAVE_${NAME}=1)
    endmacro()
    set(sve_code "
#include <arm_sve.h>
void other();
svfloat32_t function(svfloat32_t a) { other(); return a; }")
    set(sve_bridge_code "
#include <arm_neon.h>
#ifndef __ARM_NEON_SVE_BRIDGE
#error no
#endif
#include <arm_sve.h>
#include <arm_neon_sve_bridge.h>
int x;")

    extension(NEON armv8-a
        arm64-utils.cpp asm-primitives.cpp dct-prim.cpp filter-prim.cpp
        intrapred-prim.cpp loopfilter-prim.cpp pixel-prim.cpp sao-prim.cpp
        asm.S blockcopy8.S dct.S intrapred.S mc-a-common.S mc-a.S p2s-common.S
        p2s.S pixel-util-common.S pixel-util.S sad-a.S ssd-a-common.S ssd-a.S
    )
    set(arch armv8.2-a+dotprod)
    check_cxx_compiler_flag(-march=${arch} HAVE_NEON_DOTPROD)
    if(HAVE_NEON_DOTPROD)
        extension(NEON_DOTPROD ${arch}
            filter-neon-dotprod.cpp pixel-prim-neon-dotprod.cpp
            sad-neon-dotprod.S ssd-neon-dotprod.S
        )
        set(arch armv8.2-a+dotprod+i8mm)
        check_cxx_compiler_flag(-march=${arch} HAVE_NEON_I8MM)
    endif()
    if(HAVE_NEON_I8MM)
        extension(NEON_I8MM ${arch} filter-neon-i8mm.cpp)
        set(arch armv8.2-a+dotprod+i8mm+sve)
        set(CMAKE_REQUIRED_FLAGS "-march=${arch}")
        # Clang for Windows used to fail with this.
        check_cxx_source_compiles("${sve_code}" HAVE_SVE)
        check_cxx_source_compiles("${sve_bridge_code}" HAVE_SVE_BRIDGE)
        unset(CMAKE_REQUIRED_FLAGS)
    endif()
    if(HAVE_SVE)
        extension(SVE ${arch} asm-sve.S p2s-sve.S pixel-util-sve.S ssd-a-sve.S)
        if(HAVE_SVE_BRIDGE)
            extension(SVE_BRIDGE ${arch}
                dct-prim-sve.cpp filter-prim-sve.cpp pixel-prim-sve.cpp sao-prim-sve.cpp
            )
        endif()
        set(arch armv9-a+i8mm+sve2)
        check_cxx_compiler_flag(-march=${arch} HAVE_SVE2)
    endif()
    if(HAVE_SVE2)
        extension(SVE2 ${arch} mc-a-sve2.S pixel-util-sve2.S)
        if(HAVE_SVE_BRIDGE)
            extension(SVE2 ${arch} sao-prim-sve2.cpp)
        endif()
        set(arch armv9-a+i8mm+sve2-bitperm)
        check_cxx_compiler_flag(-march=${arch} HAVE_SVE2_BITPERM)
    endif()
    if(HAVE_SVE2_BITPERM)
        extension(SVE2_BITPERM ${arch} pixel-util-sve2-bitperm.S)
    endif()
    unset(CMAKE_TRY_COMPILE_TARGET_TYPE)

    if(MSVC)
        # Includes this inside of a namespace, which fails with the headers of the
        # Windows SDK, so include it earlier.
        set_source_files_properties("${SOURCE_DIR}/common/cpu.cpp" PROPERTIES COMPILE_OPTIONS "/DNOMINMAX;/FIwindows.h")
    endif()
endif()
foreach(list IN ITEMS sources sources_8 sources_high)
    list(TRANSFORM ${list} PREPEND "${SOURCE_DIR}/")
endforeach()

# Targets

add_library(x265 STATIC)
foreach(depth IN ITEMS 8 10 12)
    set(depth_sources ${sources})
    if(depth EQUAL 8)
        # Contains the public functions, which select one of the others.
        set(high 0)
        set(namespace x265)
        set(api EXPORT_C_API=1 LINKED_10BIT=1 LINKED_12BIT=1)
        list(APPEND depth_sources ${sources_8})
    else()
        set(high 1)
        set(namespace x265_${depth}bit)
        set(api EXPORT_C_API=0)
        list(APPEND depth_sources ${sources_high})
    endif()
    set(target x265-${depth})
    add_library(${target} OBJECT ${depth_sources})
    target_include_directories(${target} PRIVATE
        "${CMAKE_BINARY_DIR}" "${SOURCE_DIR}" "${SOURCE_DIR}/common" "${SOURCE_DIR}/encoder"
    )
    target_compile_definitions(${target} PRIVATE HIGH_BIT_DEPTH=${high} X265_NS=${namespace})
    foreach(definition IN LISTS definitions api ITEMS X265_DEPTH=${depth} X265_VERSION=${VERSION})
        target_compile_definitions(${target} PRIVATE "$<${cxx}:${definition}>")
    endforeach()
    foreach(option IN LISTS options)
        target_compile_options(${target} PRIVATE "$<${cxx}:${option}>")
    endforeach()
    if(ENABLE_ASM)
        target_compile_definitions(${target} PRIVATE
            "$<$<OR:${nasm},${gas}>:BIT_DEPTH=${depth}>"
            "$<$<OR:${gas},$<AND:${nasm},$<NOT:$<BOOL:${WIN32}>>>>:PIC>"
        )
    endif()
    if(ENABLE_ASM AND X86)
        set(aligned_stack 1)
        if(CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
            set(aligned_stack 0)
        endif()
        target_compile_definitions(${target} PRIVATE
            "$<${nasm}:ARCH_X86_64=1>"
            "$<${nasm}:ENABLE_CET=0>"
            "$<${nasm}:HAVE_ALIGNED_STACK=${aligned_stack}>"
            "$<$<AND:${nasm},$<BOOL:${APPLE}>>:PREFIX>"
        )
        # Needs a slash at the end.
        target_compile_options(${target} PRIVATE "$<${nasm}:-I${SOURCE_DIR}/common/x86/>")
    endif()
    target_sources(x265 PRIVATE $<TARGET_OBJECTS:${target}>)
endforeach()
set_target_properties(x265 PROPERTIES LINKER_LANGUAGE CXX)

install(TARGETS x265 ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES "${SOURCE_DIR}/x265.h" "${CMAKE_BINARY_DIR}/x265_config.h" DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}")
