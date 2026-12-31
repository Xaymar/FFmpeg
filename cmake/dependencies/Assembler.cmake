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

# For libraries with hand-optimized assembly for x86-64 and arm64. Enables the
# language for it, and sets X86 or ARM64, and ENABLE_ASM.

option(ENABLE_ASM "Build the hand-optimized assembly" ON)

include(CheckCSourceCompiles)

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
endif()

# define(<name> <condition>...)
# Adds a definition with the value 0 or 1 to the variable config.
macro(define NAME)
    if(${ARGN})
        string(APPEND config "#define ${NAME} 1\n")
    else()
        string(APPEND config "#define ${NAME} 0\n")
    endif()
endmacro()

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

# define_aarch64_assembler(<extension>|<instruction>...)
# Adds the definitions that dav1d and x264 use to select extensions.
macro(define_aarch64_assembler)
    set(extensions ${ARGN})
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
endmacro()
