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

# libvpx only has a configure script and makefiles for GNU Make. Builds the
# library with VP8 and VP9 for x86-64 and arm64, but not the programs and tests.
# The settings are the same as those of configure with --enable-pic and
# --enable-vp9-highbitdepth.
#
# SOURCE_DIR is the directory with the source code. The lists of source files are
# read from its makefiles. A script in Perl creates the functions that select the
# code for the processor.

cmake_minimum_required(VERSION 3.21)
project(vpx LANGUAGES C)

include("${CMAKE_CURRENT_LIST_DIR}/../Assembler.cmake")
include(CheckCCompilerFlag)
include(CheckCSourceCompiles)
include(CheckIncludeFile)
include(GNUInstallDirs)
find_package(Perl REQUIRED)

set(CMAKE_C_STANDARD 11)

# Features, with the names from configure

set(arch_names ARM AARCH64 MIPS X86 X86_64 PPC LOONGARCH)
set(have_names
    NEON_ASM NEON NEON_DOTPROD NEON_I8MM SVE SVE2 MIPS32 DSPR2 MSA MIPS64 X86_ASM
    MMX SSE SSE2 SSE3 SSSE3 SSE4_1 AVX AVX2 AVX512 VSX MMI LSX LASX VPX_PORTS
    PTHREAD_H PTHREAD_SETNAME_NP UNISTD_H
)
set(config_names
    DEPENDENCY_TRACKING EXTERNAL_BUILD INSTALL_DOCS INSTALL_BINS INSTALL_LIBS
    INSTALL_SRCS DEBUG GPROF GCOV RVCT GCC MSVS PIC BIG_ENDIAN CODEC_SRCS DEBUG_LIBS
    DEQUANT_TOKENS DC_RECON RUNTIME_CPU_DETECT POSTPROC VP9_POSTPROC MULTITHREAD
    INTERNAL_STATS VP8_ENCODER VP8_DECODER VP9_ENCODER VP9_DECODER VP8 VP9 ENCODERS
    DECODERS STATIC_MSVCRT SPATIAL_RESAMPLING REALTIME_ONLY ONTHEFLY_BITPACKING
    ERROR_CONCEALMENT SHARED STATIC SMALL POSTPROC_VISUALIZER OS_SUPPORT UNIT_TESTS
    WEBM_IO LIBYUV DECODE_PERF_TESTS ENCODE_PERF_TESTS MULTI_RES_ENCODING
    TEMPORAL_DENOISING VP9_TEMPORAL_DENOISING COEFFICIENT_RANGE_CHECKING
    VP9_HIGHBITDEPTH BETTER_HW_COMPATIBILITY EXPERIMENTAL SIZE_LIMIT
    ALWAYS_ADJUST_BPM BITSTREAM_DEBUG MISMATCH_DEBUG FP_MB_STATS EMULATE_HARDWARE
    NON_GREEDY_MV COLLECT_COMPONENT_TIMING
)
set(enabled
    HAVE_VPX_PORTS
    CONFIG_PIC CONFIG_VP8 CONFIG_VP8_ENCODER CONFIG_VP8_DECODER CONFIG_VP9
    CONFIG_VP9_ENCODER CONFIG_VP9_DECODER CONFIG_VP9_HIGHBITDEPTH CONFIG_ENCODERS
    CONFIG_DECODERS CONFIG_MULTITHREAD CONFIG_OS_SUPPORT CONFIG_SPATIAL_RESAMPLING
    CONFIG_STATIC CONFIG_TEMPORAL_DENOISING
)
if(MSVC)
    list(APPEND enabled CONFIG_MSVS)
else()
    list(APPEND enabled CONFIG_GCC)
endif()

if(NOT MSVC)
    check_include_file(unistd.h HAVE_UNISTD_H)
endif()
if(HAVE_UNISTD_H)
    list(APPEND enabled HAVE_UNISTD_H)
endif()
if(NOT WIN32)
    set(THREADS_PREFER_PTHREAD_FLAG ON)
    find_package(Threads REQUIRED)
    list(APPEND enabled HAVE_PTHREAD_H)
    set(CMAKE_REQUIRED_LIBRARIES Threads::Threads)
    check_c_source_compiles("
#define _GNU_SOURCE
#include <pthread.h>
int main(void) {
#ifdef __APPLE__
    return pthread_setname_np(\"test\");
#else
    return pthread_setname_np(pthread_self(), \"test\");
#endif
}" HAVE_PTHREAD_SETNAME_NP)
    unset(CMAKE_REQUIRED_LIBRARIES)
    if(HAVE_PTHREAD_SETNAME_NP)
        list(APPEND enabled HAVE_PTHREAD_SETNAME_NP)
    endif()
endif()

# extension(<name> <pattern> <option>...)
# Enables an extension, and the options for the files that end with the pattern.
# Each of them needs the ones before it.
set(rtcd_options "")
set(patterns "")
set(supported ON)
macro(extension NAME PATTERN)
    if(supported AND NOT "${ARGN}" STREQUAL "" AND NOT CMAKE_C_COMPILER_ID STREQUAL "MSVC")
        string(REPLACE ";" " " flags "${ARGN}")
        check_c_compiler_flag("${flags}" SUPPORTS_${NAME})
        set(supported "${SUPPORTS_${NAME}}")
        set(options_${PATTERN} ${ARGN})
        list(APPEND patterns "${PATTERN}")
    endif()
    if(supported)
        list(APPEND enabled HAVE_${NAME})
    else()
        string(TOLOWER "${NAME}" name)
        list(APPEND rtcd_options "--disable-${name}")
    endif()
endmacro()

if(ENABLE_ASM AND X86)
    set(isa x86_64)
    list(APPEND enabled VPX_ARCH_X86_64 HAVE_X86_ASM CONFIG_POSTPROC CONFIG_RUNTIME_CPU_DETECT)
    extension(MMX mmx -mmmx)
    extension(SSE sse -msse)
    extension(SSE2 sse2 -msse2)
    extension(SSE3 sse3 -msse3)
    extension(SSSE3 ssse3 -mssse3)
    extension(SSE4_1 sse4 -msse4.1)
    extension(AVX avx -mavx)
    extension(AVX2 avx2 -mavx2)
    extension(AVX512 avx512 -mavx512f -mavx512cd -mavx512bw -mavx512dq -mavx512vl)
elseif(ENABLE_ASM)
    set(isa arm64)
    list(APPEND enabled VPX_ARCH_ARM VPX_ARCH_AARCH64 CONFIG_RUNTIME_CPU_DETECT)
    extension(NEON neon)
    extension(NEON_DOTPROD neon_dotprod -march=armv8.2-a+dotprod)
    extension(NEON_I8MM neon_i8mm -march=armv8.2-a+dotprod+i8mm)
    if(CMAKE_C_COMPILER_ID STREQUAL "MSVC")
        set(supported OFF)
    elseif(supported)
        set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
        set(CMAKE_REQUIRED_FLAGS "-march=armv8.2-a+dotprod+i8mm+sve")
        # Older versions of GCC do not have the header, and Clang for Windows used
        # to fail with the function.
        check_c_source_compiles("
#ifndef __ARM_NEON_SVE_BRIDGE
#error no
#endif
#include <arm_sve.h>
#include <arm_neon_sve_bridge.h>
void other(void);
svfloat32_t function(svfloat32_t a) { other(); return a; }" SUPPORTS_SVE_BRIDGE)
        unset(CMAKE_REQUIRED_FLAGS)
        unset(CMAKE_TRY_COMPILE_TARGET_TYPE)
        set(supported "${SUPPORTS_SVE_BRIDGE}")
    endif()
    extension(SVE sve -march=armv8.2-a+dotprod+i8mm+sve)
    extension(SVE2 sve2 -march=armv9-a+i8mm+sve2)
else()
    set(isa generic)
endif()

# vpx_config.h, vpx_config.asm, vpx_config.c and vpx_version.h

set(config_h "#ifndef VPX_CONFIG_H\n#define VPX_CONFIG_H\n#define RESTRICT\n")
if(MSVC)
    string(APPEND config_h "#define INLINE __inline\n")
else()
    string(APPEND config_h "#define INLINE inline\n")
endif()
set(config_asm "")
set(config_mk "")
foreach(kind IN ITEMS arch have config)
    foreach(name IN LISTS ${kind}_names)
        string(TOUPPER "${kind}_${name}" name)
        string(REGEX REPLACE "^ARCH_" "VPX_ARCH_" name "${name}")
        if("${name}" IN_LIST enabled)
            set(value 1)
            # The makefiles use an empty value otherwise.
            set(make_${name} "yes")
            string(APPEND config_mk "${name}=yes\n")
        else()
            set(value 0)
        endif()
        string(APPEND config_h "#define ${name} ${value}\n")
        string(APPEND config_asm "${name} equ ${value}\n")
    endforeach()
endforeach()
string(APPEND config_h "#endif\n")
file(CONFIGURE OUTPUT vpx_config.h CONTENT "${config_h}" @ONLY)
file(CONFIGURE OUTPUT vpx_config.asm CONTENT "${config_asm}" @ONLY)
file(CONFIGURE OUTPUT vpx_config.mk CONTENT "${config_mk}" @ONLY)
file(CONFIGURE OUTPUT vpx_config.c CONTENT "#include \"vpx/vpx_codec.h\"
const char *vpx_codec_build_config(void) { return \"CMake\"; }
")

file(STRINGS "${SOURCE_DIR}/CHANGELOG" version LIMIT_COUNT 1)
if(NOT version MATCHES "v(([0-9]+)\\.([0-9]+)\\.([0-9]+))")
    message(FATAL_ERROR "The version of libvpx was not found.")
endif()
file(CONFIGURE OUTPUT vpx_version.h CONTENT "#define VERSION_MAJOR ${CMAKE_MATCH_2}
#define VERSION_MINOR ${CMAKE_MATCH_3}
#define VERSION_PATCH ${CMAKE_MATCH_4}
#define VERSION_EXTRA \"\"
#define VERSION_PACKED ((VERSION_MAJOR<<16)|(VERSION_MINOR<<8)|(VERSION_PATCH))
#define VERSION_STRING_NOSP \"v${CMAKE_MATCH_1}\"
#define VERSION_STRING \" v${CMAKE_MATCH_1}\"
")

foreach(entry IN ITEMS
    vp8_rtcd:vp8/common/rtcd_defs.pl vp9_rtcd:vp9/common/vp9_rtcd_defs.pl
    vpx_dsp_rtcd:vpx_dsp/vpx_dsp_rtcd_defs.pl vpx_scale_rtcd:vpx_scale/vpx_scale_rtcd.pl
)
    string(REPLACE ":" ";" entry "${entry}")
    list(GET entry 0 name)
    list(GET entry 1 file)
    execute_process(
        COMMAND "${PERL_EXECUTABLE}" "${SOURCE_DIR}/build/make/rtcd.pl" --arch=${isa}
            --sym=${name} "--config=${CMAKE_CURRENT_BINARY_DIR}/vpx_config.mk"
            ${rtcd_options} "${SOURCE_DIR}/${file}"
        WORKING_DIRECTORY "${SOURCE_DIR}"
        OUTPUT_VARIABLE output
        RESULT_VARIABLE result
    )
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "${name}.h could not be created.")
    endif()
    file(GENERATE OUTPUT "${name}.h" CONTENT "${output}")
endforeach()

# Sources

# Replaces the variables and functions of a makefile.
function(make_expand OUT VALUE)
    while(VALUE MATCHES "\\$\\(([A-Za-z0-9_-]+)\\)")
        string(REPLACE "${CMAKE_MATCH_0}" "${make_${CMAKE_MATCH_1}}" VALUE "${VALUE}")
    endwhile()
    while(VALUE MATCHES "\\$\\((filter yes|or),([^()]*)\\)")
        set(match "${CMAKE_MATCH_0}")
        set(result "")
        if(CMAKE_MATCH_2 MATCHES "yes")
            set(result "yes")
        endif()
        string(REPLACE "${match}" "${result}" VALUE "${VALUE}")
    endwhile()
    set(${OUT} "${VALUE}" PARENT_SCOPE)
endfunction()

# Reads the lists of files from a makefile, to list_<name>.
macro(make_read FILE)
    file(STRINGS "${SOURCE_DIR}/${FILE}" lines)
    # Contains the state of each condition around the current line.
    set(conditions "")
    foreach(line IN LISTS lines)
        string(REGEX REPLACE "#.*$" "" line "${line}")
        string(STRIP "${line}" line)
        if(line MATCHES "^ *(ifeq|ifneq) +\\((.*)\\)$")
            set(kind "${CMAKE_MATCH_1}")
            make_expand(condition "${CMAKE_MATCH_2}")
            if(NOT condition MATCHES "^ *([^, ]*) *, *([^, ]*) *$")
                message(FATAL_ERROR "Unknown condition in ${FILE}: ${line}")
            endif()
            if("${CMAKE_MATCH_1}" STREQUAL "${CMAKE_MATCH_2}")
                set(condition "ifeq")
            else()
                set(condition "ifneq")
            endif()
            if(condition STREQUAL kind)
                list(APPEND conditions yes)
            else()
                list(APPEND conditions no)
            endif()
        elseif(line MATCHES "^ *else$")
            list(POP_BACK conditions condition)
            if(condition STREQUAL "yes")
                list(APPEND conditions no)
            else()
                list(APPEND conditions yes)
            endif()
        elseif(line MATCHES "^ *endif$")
            list(POP_BACK conditions)
        elseif(NOT "no" IN_LIST conditions AND line MATCHES "^([A-Z0-9_]+_SRCS(_REMOVE)?)-([^ ]+) *\\+= *([^$ ]+)$")
            set(variable "list_${CMAKE_MATCH_1}")
            set(value "${CMAKE_MATCH_4}")
            make_expand(condition "${CMAKE_MATCH_3}")
            if(condition STREQUAL "yes")
                list(APPEND ${variable} "${value}")
            endif()
        endif()
    endforeach()
endmacro()

set(sources "")
foreach(entry IN ITEMS
    vpx:vpx/vpx_codec.mk:API vpx_mem:vpx_mem/vpx_mem.mk:MEM
    vpx_scale:vpx_scale/vpx_scale.mk:SCALE vpx_ports:vpx_ports/vpx_ports.mk:PORTS
    vpx_dsp:vpx_dsp/vpx_dsp.mk:DSP vpx_util:vpx_util/vpx_util.mk:UTIL
    vp8:vp8/vp8_common.mk:VP8_COMMON vp8:vp8/vp8cx.mk:VP8_CX vp8:vp8/vp8dx.mk:VP8_DX
    vp9:vp9/vp9_common.mk:VP9_COMMON vp9:vp9/vp9cx.mk:VP9_CX vp9:vp9/vp9dx.mk:VP9_DX
)
    string(REPLACE ":" ";" entry "${entry}")
    list(GET entry 0 directory)
    list(GET entry 1 file)
    list(GET entry 2 name)
    make_read("${file}")
    set(files "${list_${name}_SRCS}")
    list(REMOVE_ITEM files ${list_${name}_SRCS_REMOVE} x86_abi_support.asm)
    list(FILTER files INCLUDE REGEX "\\.(c|asm)$")
    list(TRANSFORM files PREPEND "${SOURCE_DIR}/${directory}/")
    list(APPEND sources ${files})
endforeach()
list(REMOVE_DUPLICATES sources)

foreach(source IN LISTS sources)
    foreach(pattern IN LISTS patterns)
        if(source MATCHES "_${pattern}\\.c$")
            set_source_files_properties("${source}" PROPERTIES COMPILE_OPTIONS "${options_${pattern}}")
        endif()
    endforeach()
endforeach()

add_library(vpx STATIC ${sources} "${CMAKE_CURRENT_BINARY_DIR}/vpx_config.c")
target_include_directories(vpx PRIVATE "${CMAKE_CURRENT_BINARY_DIR}" "${SOURCE_DIR}")
# Needs a slash at the end.
target_compile_options(vpx PRIVATE
    "$<$<COMPILE_LANGUAGE:ASM_NASM>:-I${CMAKE_CURRENT_BINARY_DIR}/>"
    "$<$<COMPILE_LANGUAGE:ASM_NASM>:-I${SOURCE_DIR}/>"
)
if(WIN32)
    # Its replacement for pthread uses this, but does not include it.
    if(MSVC)
        set(include "/FIerrno.h")
    else()
        set(include "SHELL:-include errno.h")
    endif()
    target_compile_options(vpx PRIVATE "$<$<COMPILE_LANGUAGE:C>:${include}>")
endif()
if(MSVC)
    target_compile_definitions(vpx PRIVATE "$<$<COMPILE_LANGUAGE:C>:_CRT_SECURE_NO_WARNINGS>")
endif()

install(TARGETS vpx ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
foreach(name IN ITEMS
    vp8 vp8cx vp8dx vpx_codec vpx_decoder vpx_encoder vpx_ext_ratectrl
    vpx_frame_buffer vpx_image vpx_integer vpx_tpl
)
    install(FILES "${SOURCE_DIR}/vpx/${name}.h" DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/vpx")
endforeach()
