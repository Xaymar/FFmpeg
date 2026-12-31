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

# x264 only has a shell script and a makefile. Builds the library, but not the
# program. This follows configure, without support for OpenCL.
#
# SOURCE_DIR is the directory with the source code.

cmake_minimum_required(VERSION 3.21)
project(x264 LANGUAGES C)

include("${CMAKE_CURRENT_LIST_DIR}/../Assembler.cmake")
include(CheckCCompilerFlag)
include(CheckSymbolExists)
include(GNUInstallDirs)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_VISIBILITY_PRESET hidden)

# config.h

set(config "")
set(definitions "")
if(MSVC)
    list(APPEND definitions _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS)
else()
    list(APPEND definitions _GNU_SOURCE)
    if(WIN32)
        # Selects the functions for output that conform to the standard.
        list(APPEND definitions _POSIX_C_SOURCE=200112L)
    endif()
endif()
list(TRANSFORM definitions PREPEND "-D" OUTPUT_VARIABLE CMAKE_REQUIRED_DEFINITIONS)

if(WIN32)
    set(system WINDOWS)
elseif(APPLE)
    set(system MACOSX)
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(system LINUX)
else()
    message(FATAL_ERROR "Unsupported system '${CMAKE_SYSTEM_NAME}'.")
endif()
define(SYS_${system} TRUE)
if(X86)
    define(ARCH_X86_64 TRUE)
elseif(ARM64)
    define(ARCH_AARCH64 TRUE)
endif()

set(system_libraries "")
if(NOT WIN32)
    set(THREADS_PREFER_PTHREAD_FLAG ON)
    find_package(Threads REQUIRED)
    list(APPEND system_libraries Threads::Threads)
    if(NOT APPLE)
        list(APPEND system_libraries m)
    endif()
endif()
set(CMAKE_REQUIRED_LIBRARIES ${system_libraries})

# check(<name> <headers> <code>)
macro(check NAME HEADERS CODE)
    set(includes "")
    foreach(header IN ITEMS ${HEADERS})
        string(APPEND includes "#include <${header}>\n")
    endforeach()
    check_c_source_compiles("${includes}int main(void) { ${CODE} ; return 0; }" ${NAME})
    define(${NAME} ${NAME})
endmacro()

check(HAVE_LOG2F math.h "volatile float x = 2; return log2f(x)")
check(HAVE_CLOCK_GETTIME time.h "struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t)")
check(HAVE_GETAUXVAL sys/auxv.h "getauxval(AT_HWCAP)")
check(HAVE_ELF_AUX_INFO sys/auxv.h "unsigned long x = 0; elf_aux_info(AT_HWCAP, &x, sizeof(x))")
check(HAVE_SYSCONF unistd.h "sysconf(0)")
check(HAVE_SYNC_FETCH_AND_ADD "" "int x = 0; __sync_fetch_and_add(&x, 1)")
check(HAVE_VECTOREXT stdint.h "uint32_t x __attribute__ ((vector_size (16))) = {0,1,2,3}; (void)x")
if(MSVC)
    # Replaced in osdep.h.
    define(HAVE_STRTOK_R FALSE)
else()
    check(HAVE_STRTOK_R string.h "char *x = 0; strtok_r(x, x, &x)")
endif()
if(system STREQUAL "LINUX")
    check(HAVE_CPU_COUNT sched.h "cpu_set_t x; CPU_ZERO(&x); return CPU_COUNT(&x)")
else()
    define(HAVE_CPU_COUNT FALSE)
endif()
if(system STREQUAL "LINUX" AND X86)
    check(HAVE_THP sys/mman.h "return MADV_HUGEPAGE")
else()
    define(HAVE_THP FALSE)
endif()
define(HAVE_MMAP NOT WIN32)
define(HAVE_MALLOC_H NOT (WIN32 OR APPLE))
define(HAVE_POSIXTHREAD NOT WIN32)
define(HAVE_WIN32THREAD WIN32)
foreach(name IN ITEMS THREAD GPL INTERLACED BITDEPTH8 BITDEPTH10)
    define(HAVE_${name} TRUE)
endforeach()
foreach(name IN ITEMS
    ALTIVEC ALTIVEC_H ARMV6 ARMV6T2 ARM_INLINE_ASM AVS BEOSTHREAD FFMS GPAC
    INTEL_DISPATCHER LAVF LSMASH LSX MSA OPENCL SWSCALE VSX WINRT
)
    define(HAVE_${name} FALSE)
endforeach()
if(MSVC)
    string(APPEND config "#define fseek _fseeki64\n#define ftell _ftelli64\n")
else()
    string(APPEND config "#define fseek fseeko\n#define ftell ftello\n")
endif()

# The stack

set(stack_alignment 16)
set(options "")
if(X86 AND NOT MSVC)
    check_c_compiler_flag(-mpreferred-stack-boundary=6 HAVE_STACK_BOUNDARY)
    check_c_compiler_flag(-mstack-alignment=64 HAVE_STACK_ALIGNMENT)
    if(HAVE_STACK_BOUNDARY)
        list(APPEND options -mpreferred-stack-boundary=6)
        set(stack_alignment 64)
    elseif(HAVE_STACK_ALIGNMENT)
        list(APPEND options -mstack-alignment=64)
        set(stack_alignment 64)
    endif()
endif()
string(APPEND config "#define STACK_ALIGNMENT ${stack_alignment}\n")

# Assembly

if(X86 AND ENABLE_ASM)
    check(HAVE_X86_INLINE_ASM "" "__asm__(\"pabsw %xmm0, %xmm0\")")
    define(HAVE_MMX TRUE)
else()
    define(HAVE_X86_INLINE_ASM FALSE)
    define(HAVE_MMX FALSE)
endif()
if(ARM64 AND ENABLE_ASM)
    define(HAVE_AARCH64 TRUE)
    define(HAVE_NEON TRUE)
    define_aarch64_assembler(
        "DOTPROD|udot v0.4s, v0.16b, v0.16b"
        "I8MM|usdot v0.4s, v0.16b, v0.16b"
        "SVE|ptrue p0.b, vl16"
        "SVE2|smlalb z10.s, z2.h, z1.h"
    )
else()
    foreach(name IN ITEMS AARCH64 NEON AS_FUNC DOTPROD I8MM SVE SVE2)
        define(HAVE_${name} FALSE)
    endforeach()
endif()
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/config.h" CONTENT "${config}" @ONLY)

# x264_config.h, with the same values as from version.sh without a repository

file(STRINGS "${SOURCE_DIR}/x264.h" version REGEX "^#define X264_BUILD ")
string(REGEX MATCH "[0-9]+" version "${version}")
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/x264_config.h" CONTENT
"#define X264_GPL           1
#define X264_INTERLACED    1
#define X264_BIT_DEPTH     0
#define X264_CHROMA_FORMAT 0
#define X264_VERSION \"\"
#define X264_POINTVER \"0.${version}.x\"
" @ONLY)

# Sources, see the Makefile. All but the common ones are built for each depth.

set(common common/osdep.c common/base.c common/cpu.c common/tables.c encoder/api.c)
set(templates
    common/bitstream.c common/cabac.c common/common.c common/dct.c
    common/deblock.c common/frame.c common/macroblock.c common/mc.c
    common/mvpred.c common/pixel.c common/predict.c common/quant.c
    common/rectangle.c common/set.c common/threadpool.c common/vlc.c
    encoder/analyse.c encoder/cabac.c encoder/cavlc.c encoder/encoder.c
    encoder/lookahead.c encoder/macroblock.c encoder/me.c
    encoder/ratecontrol.c encoder/set.c
)
set(templates_8 "")
set(templates_10 "")
if(WIN32)
    list(APPEND common common/win32thread.c)
endif()
if(X86 AND ENABLE_ASM)
    list(APPEND common common/x86/cpu-a.asm)
    foreach(name IN ITEMS bitstream cabac const dct deblock mc pixel predict quant)
        list(APPEND templates common/x86/${name}-a.asm)
    endforeach()
    list(APPEND templates
        common/x86/dct-64.asm common/x86/mc-a2.asm common/x86/trellis-64.asm
        common/x86/mc-c.c common/x86/predict-c.c
    )
    set(templates_8 common/x86/sad-a.asm)
    set(templates_10 common/x86/sad16-a.asm)
elseif(ARM64 AND ENABLE_ASM)
    foreach(name IN ITEMS bitstream cabac dct deblock mc pixel predict quant)
        list(APPEND templates common/aarch64/${name}-a.S)
    endforeach()
    list(APPEND templates
        common/aarch64/asm-offsets.c common/aarch64/mc-c.c common/aarch64/predict-c.c
    )
    if(HAVE_SVE)
        foreach(name IN ITEMS dct deblock mc pixel)
            list(APPEND templates common/aarch64/${name}-a-sve.S)
        endforeach()
    endif()
    if(HAVE_SVE2)
        list(APPEND templates common/aarch64/dct-a-sve2.S)
    endif()
endif()
foreach(list IN ITEMS common templates templates_8 templates_10)
    list(TRANSFORM ${list} PREPEND "${SOURCE_DIR}/")
endforeach()

# Targets

set(c "$<COMPILE_LANGUAGE:C>")
set(nasm "$<COMPILE_LANGUAGE:ASM_NASM>")
set(gas "$<COMPILE_LANGUAGE:ASM>")

add_library(options INTERFACE)
target_include_directories(options INTERFACE "${CMAKE_BINARY_DIR}" "${SOURCE_DIR}")
foreach(definition IN LISTS definitions)
    target_compile_definitions(options INTERFACE "$<${c}:${definition}>")
endforeach()
if(NOT MSVC)
    list(APPEND options
        "$<$<NOT:$<CONFIG:Debug>>:-fomit-frame-pointer>"
        "$<$<NOT:$<CONFIG:Debug>>:-ffast-math>"
        -fno-tree-vectorize
    )
endif()
foreach(option IN LISTS options)
    target_compile_options(options INTERFACE "$<${c}:${option}>")
endforeach()
if(ENABLE_ASM)
    target_compile_definitions(options INTERFACE
        "$<$<OR:${nasm},${gas}>:STACK_ALIGNMENT=${stack_alignment}>"
        "$<${nasm}:ARCH_X86_64=1>"
        "$<$<AND:$<OR:${nasm},${gas}>,$<NOT:$<BOOL:${WIN32}>>>:PIC>"
        "$<$<AND:$<OR:${nasm},${gas}>,$<BOOL:${APPLE}>>:PREFIX>"
    )
    if(X86)
        # These need a slash at the end.
        target_compile_options(options INTERFACE
            "$<${nasm}:-I${CMAKE_BINARY_DIR}/>"
            "$<${nasm}:-I${SOURCE_DIR}/>"
            "$<${nasm}:-I${SOURCE_DIR}/common/x86/>"
        )
    endif()
endif()

add_library(x264 STATIC ${common})
target_link_libraries(x264 PRIVATE $<BUILD_INTERFACE:options>)
foreach(depth IN ITEMS 8 10)
    set(high 0)
    if(depth GREATER 8)
        set(high 1)
    endif()
    add_library(x264-${depth} OBJECT ${templates} ${templates_${depth}})
    target_compile_definitions(x264-${depth} PRIVATE
        BIT_DEPTH=${depth}
        "$<$<NOT:${nasm}>:HIGH_BIT_DEPTH=${high}>"
        "$<${nasm}:private_prefix=x264_${depth}>"
    )
    target_link_libraries(x264-${depth} PRIVATE options)
    target_sources(x264 PRIVATE $<TARGET_OBJECTS:x264-${depth}>)
endforeach()

install(TARGETS x264 ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES "${SOURCE_DIR}/x264.h" "${CMAKE_BINARY_DIR}/x264_config.h" DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}")
