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

# dav1d only supports Meson, which needs Python. Builds the library for x86-64
# and arm64, but not the programs and tests.
#
# SOURCE_DIR is the directory with the source code. The lists of source files are
# read from src/meson.build.

cmake_minimum_required(VERSION 3.21)
project(dav1d LANGUAGES C)

option(ENABLE_ASM "Build the hand-optimized assembly" ON)

include(CheckCSourceCompiles)
include(CheckIncludeFile)
include(CheckSymbolExists)
include(GNUInstallDirs)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_VISIBILITY_PRESET hidden)

check_c_source_compiles("
#if !defined(__x86_64__) && (!defined(_M_X64) || defined(_M_ARM64EC))
#error no
#endif
int main(void) { return 0; }" X86)
check_c_source_compiles("
#if !defined(__aarch64__) && !defined(_M_ARM64)
#error no
#endif
int main(void) { return 0; }" ARM64)
if(NOT (X86 OR ARM64))
    set(ENABLE_ASM OFF)
endif()

# Assemblers

if(ENABLE_ASM AND X86)
    enable_language(ASM_NASM)
elseif(ENABLE_ASM)
    if(CMAKE_C_COMPILER_ID STREQUAL "MSVC")
        # The assembler is clang-cl, which CMake would set up for MinGW.
        set(CMAKE_C_SIMULATE_ID "MSVC")
        enable_language(ASM)
        unset(CMAKE_C_SIMULATE_ID)
    else()
        enable_language(ASM)
    endif()
    if(MSVC)
        # CMake does not know how to select this for the assembler, and fails.
        foreach(format IN ITEMS Embedded ProgramDatabase EditAndContinue)
            set(CMAKE_ASM_COMPILE_OPTIONS_MSVC_DEBUG_INFORMATION_FORMAT_${format} "")
        endforeach()
    endif()
endif()

# config.h and config.asm

set(config "")
macro(define NAME)
    if(${ARGN})
        string(APPEND config "#define ${NAME} 1\n")
    else()
        string(APPEND config "#define ${NAME} 0\n")
    endif()
endmacro()

set(definitions "")
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    list(APPEND definitions _GNU_SOURCE)
elseif(WIN32)
    list(APPEND definitions _WIN32_WINNT=0x0601 UNICODE _UNICODE __USE_MINGW_ANSI_STDIO=1 _CRT_DECLARE_NONSTDC_NAMES=1)
endif()
list(TRANSFORM definitions PREPEND "-D" OUTPUT_VARIABLE CMAKE_REQUIRED_DEFINITIONS)

set(THREADS_PREFER_PTHREAD_FLAG ON)
if(NOT WIN32)
    find_package(Threads REQUIRED)
    set(CMAKE_REQUIRED_LIBRARIES Threads::Threads ${CMAKE_DL_LIBS})
endif()

foreach(header IN ITEMS io.h pthread_np.h sys/types.h unistd.h)
    string(MAKE_C_IDENTIFIER "HAVE_${header}" name)
    string(TOUPPER "${name}" name)
    check_include_file(${header} ${name})
    define(${name} ${name})
endforeach()
foreach(function IN ITEMS
    aligned_alloc:stdlib.h clock_gettime:time.h dlsym:dlfcn.h
    elf_aux_info:sys/auxv.h getauxval:sys/auxv.h memalign:malloc.h
    posix_memalign:stdlib.h pthread_getaffinity_np:pthread.h
    pthread_setaffinity_np:pthread.h pthread_setname_np:pthread.h
    pthread_set_name_np:pthread.h sigaction:signal.h
)
    string(REPLACE ":" ";" function "${function}")
    list(GET function 1 header)
    list(GET function 0 function)
    string(TOUPPER "HAVE_${function}" name)
    if(WIN32)
        # Never used there, not even if MinGW has them.
        set(${name} FALSE)
    else()
        check_symbol_exists(${function} ${header} ${name})
    endif()
    define(${name} ${name})
endforeach()
check_c_source_compiles("int x = _Generic(0, default: 0); int main(void) { return x; }" HAVE_C11_GENERIC)
define(HAVE_C11_GENERIC HAVE_C11_GENERIC)

define(ARCH_X86 X86)
define(ARCH_X86_64 X86)
define(ARCH_AARCH64 ARM64)
foreach(name IN ITEMS
    ARCH_ARM ARCH_X86_32 ARCH_PPC64LE ARCH_RISCV ARCH_RV32 ARCH_RV64
    ARCH_LOONGARCH ARCH_LOONGARCH32 ARCH_LOONGARCH64 ENDIANNESS_BIG CONFIG_ASM_DEBUG
)
    define(${name} FALSE)
endforeach()
define(CONFIG_8BPC TRUE)
define(CONFIG_16BPC TRUE)
define(CONFIG_LOG TRUE)
define(HAVE_ASM ENABLE_ASM)
define(TRIM_DSP_FUNCTIONS NOT CMAKE_BUILD_TYPE STREQUAL "Debug")
if(APPLE)
    define(PREFIX TRUE)
endif()

# Sets <name> if the assembler supports the code.
function(check_assembler NAME CODE)
    if(NOT DEFINED ${NAME})
        set(directory "${CMAKE_BINARY_DIR}/CMakeFiles/check_assembler")
        file(WRITE "${directory}/${NAME}.S" "${CODE}\n")
        # CMake needs C code to get the rules for clang-cl right.
        file(WRITE "${directory}/empty.c" "int empty;\n")
        set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
        # Not supported for the assembler.
        set(CMAKE_MSVC_DEBUG_INFORMATION_FORMAT "")
        try_compile(TRY_${NAME} "${directory}/${NAME}"
            SOURCES "${directory}/${NAME}.S" "${directory}/empty.c"
        )
        set(${NAME} "${TRY_${NAME}}" CACHE INTERNAL "")
        message(STATUS "Checking the assembler for ${NAME}: ${${NAME}}")
    endif()
endfunction()

if(ARM64)
    set(extensions
        "DOTPROD|udot v0.4s, v0.16b, v0.16b"
        "I8MM|usdot v0.4s, v0.16b, v0.16b"
        "SVE|whilelt p0.s, x0, x1"
        "SVE2|sqrdmulh z0.s, z0.s, z0.s"
    )
    set(level "")
    if(ENABLE_ASM)
        check_assembler(HAVE_AS_FUNC ".func test\n.endfunc")
        check_assembler(HAVE_AS_ARCH_DIRECTIVE ".arch armv8-a")
        if(HAVE_AS_ARCH_DIRECTIVE)
            # Older versions of Clang only support some of the instructions with
            # a level that includes them, and only with an additional extension.
            set(level "armv8-a")
            foreach(entry IN ITEMS 2 4 6)
                check_assembler(HAVE_AS_ARMV8_${entry} ".arch armv8.${entry}-a")
                if(HAVE_AS_ARMV8_${entry})
                    set(level "armv8.${entry}-a")
                endif()
            endforeach()
            check_assembler(HAVE_AS_CRC ".arch ${level}+crc")
            if(HAVE_AS_CRC)
                string(APPEND level "+crc")
            endif()
            string(APPEND config "#define AS_ARCH_LEVEL ${level}\n")
            set(level ".arch ${level}\n")
        endif()
    endif()
    define(HAVE_AS_FUNC HAVE_AS_FUNC)
    define(HAVE_AS_ARCH_DIRECTIVE HAVE_AS_ARCH_DIRECTIVE)
    foreach(entry IN LISTS extensions)
        string(REGEX MATCH "^(.+)\\|(.+)$" _ "${entry}")
        set(name "${CMAKE_MATCH_1}")
        set(code "${CMAKE_MATCH_2}")
        string(TOLOWER "${name}" extension)
        if(ENABLE_ASM)
            check_assembler(HAVE_AS_ARCHEXT_${name}_DIRECTIVE "${level}.arch_extension ${extension}")
            set(prefix "${level}")
            if(HAVE_AS_ARCHEXT_${name}_DIRECTIVE)
                string(APPEND prefix ".arch_extension ${extension}\n")
            endif()
            check_assembler(HAVE_${name} "${prefix}${code}")
        endif()
        define(HAVE_AS_ARCHEXT_${name}_DIRECTIVE HAVE_AS_ARCHEXT_${name}_DIRECTIVE)
        define(HAVE_${name} HAVE_${name})
    endforeach()
else()
    foreach(name IN ITEMS
        HAVE_AS_FUNC HAVE_AS_ARCH_DIRECTIVE HAVE_DOTPROD HAVE_I8MM HAVE_SVE HAVE_SVE2
    )
        define(${name} FALSE)
    endforeach()
endif()
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/config.h" CONTENT "${config}" @ONLY)

if(X86)
    check_c_source_compiles("
#ifndef __AVX__
#error no
#endif
int main(void) { return 0; }" HAVE_AVX_BASELINE)
    set(config "")
    string(APPEND config "%define private_prefix dav1d\n%define STACK_ALIGNMENT 16\n")
    string(APPEND config "%define ARCH_X86_64 1\n%define ARCH_X86_32 0\n%define PIC 1\n")
    if(HAVE_AVX_BASELINE)
        string(APPEND config "%define FORCE_VEX_ENCODING 1\n")
    else()
        string(APPEND config "%define FORCE_VEX_ENCODING 0\n")
    endif()
    if(APPLE)
        string(APPEND config "%define PREFIX 1\n")
    endif()
    file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/config.asm" CONTENT "${config}" @ONLY)
endif()

file(STRINGS "${SOURCE_DIR}/meson.build" version REGEX "^ *version: *'[0-9.]+'" LIMIT_COUNT 1)
string(REGEX MATCH "[0-9.]+" version "${version}")
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/vcs_version.h" CONTENT "#define DAV1D_VERSION \"${version}\"\n" @ONLY)

# Sources

file(READ "${SOURCE_DIR}/src/meson.build" files)
string(REGEX MATCHALL "'[A-Za-z0-9_/]+\\.(c|S|asm)'" files "${files}")
list(TRANSFORM files REPLACE "'" "")
list(REMOVE_DUPLICATES files)
set(common ${files})
list(FILTER common EXCLUDE REGEX "/")
set(templates ${common})
list(FILTER templates INCLUDE REGEX "_tmpl\\.c$")
list(FILTER common EXCLUDE REGEX "_tmpl\\.c$")
if(ENABLE_ASM)
    if(X86)
        list(FILTER files INCLUDE REGEX "^x86/")
    else()
        list(FILTER files INCLUDE REGEX "^arm/(64/|cpu\\.c$)")
        list(FILTER files EXCLUDE REGEX "asm_debug")
    endif()
    list(APPEND common ${files})
endif()
if(WIN32)
    list(APPEND common win32/thread.c)
endif()
list(TRANSFORM common PREPEND "${SOURCE_DIR}/src/")
list(TRANSFORM templates PREPEND "${SOURCE_DIR}/src/")

# Targets

add_library(options INTERFACE)
target_include_directories(options INTERFACE
    "${CMAKE_BINARY_DIR}" "${SOURCE_DIR}" "${SOURCE_DIR}/include/dav1d" "${SOURCE_DIR}/include"
)
set(c "$<COMPILE_LANGUAGE:C>")
foreach(definition IN LISTS definitions)
    target_compile_definitions(options INTERFACE "$<${c}:${definition}>")
endforeach()
if(CMAKE_C_COMPILER_ID STREQUAL "MSVC")
    target_compile_options(options INTERFACE "$<${c}:/experimental:c11atomics>")
elseif(NOT MSVC)
    target_compile_options(options INTERFACE
        "$<$<AND:${c},$<NOT:$<CONFIG:Debug>>>:-fomit-frame-pointer>"
        "$<$<AND:${c},$<NOT:$<CONFIG:Debug>>>:-ffast-math>"
    )
endif()
if(X86 AND ENABLE_ASM)
    # Only nasm needs these, and with a slash at the end.
    target_compile_options(options INTERFACE
        "$<$<COMPILE_LANGUAGE:ASM_NASM>:-I${CMAKE_BINARY_DIR}/>"
        "$<$<COMPILE_LANGUAGE:ASM_NASM>:-I${SOURCE_DIR}/src/>"
    )
endif()

add_library(dav1d STATIC ${common})
target_link_libraries(dav1d PRIVATE $<BUILD_INTERFACE:options>)
# These are compiled once for each bit depth.
foreach(depth IN ITEMS 8 16)
    add_library(dav1d-${depth} OBJECT ${templates})
    target_compile_definitions(dav1d-${depth} PRIVATE BITDEPTH=${depth})
    target_link_libraries(dav1d-${depth} PRIVATE options)
    target_sources(dav1d PRIVATE $<TARGET_OBJECTS:dav1d-${depth}>)
endforeach()

install(TARGETS dav1d ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(DIRECTORY "${SOURCE_DIR}/include/dav1d" DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}" FILES_MATCHING PATTERN "*.h")
