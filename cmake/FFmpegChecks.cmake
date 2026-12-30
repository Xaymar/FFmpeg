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

# Compiler and system checks, named after their equivalents in configure.
#
# All results are cached in FFMPEG_CHECK_* and are only repeated if the check
# itself or the flags used for it change.

include_guard(GLOBAL)

# Preprocessor definitions used by the checks and by FFmpeg itself.
set(FFMPEG_DEFINITIONS "")

# ffmpeg_try(<out> COMPILE|LINK <source> [EXT <ext>] [DEFINITIONS ...] [LIBRARIES ...])
function(ffmpeg_try OUT KIND SOURCE)
    cmake_parse_arguments(PARSE_ARGV 3 ARG "" "EXT" "DEFINITIONS;LIBRARIES;OPTIONS")
    if(NOT ARG_EXT)
        set(ARG_EXT "c")
    endif()
    if(APPLE AND ARG_EXT MATCHES "^(c|m)$")
        # Anything newer than the deployment target is not available.
        list(PREPEND ARG_OPTIONS -Werror=partial-availability)
    endif()

    string(SHA256 hash "${KIND}|${ARG_EXT}|${SOURCE}|${ARG_DEFINITIONS}|${ARG_LIBRARIES}|${ARG_OPTIONS}|${FFMPEG_DEFINITIONS}|${CMAKE_C_FLAGS}")
    string(SUBSTRING "${hash}" 0 24 hash)
    set(cache "FFMPEG_CHECK_${hash}")

    if(NOT DEFINED ${cache})
        set(dir "${PROJECT_BINARY_DIR}/CMakeFiles/FFmpegChecks")
        set(file "${dir}/${hash}.${ARG_EXT}")
        file(WRITE "${file}" "${SOURCE}\n")

        if(KIND STREQUAL "COMPILE")
            set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
        else()
            set(CMAKE_TRY_COMPILE_TARGET_TYPE EXECUTABLE)
        endif()

        set(definitions "")
        foreach(definition IN LISTS FFMPEG_DEFINITIONS ARG_DEFINITIONS)
            list(APPEND definitions "-D${definition}")
        endforeach()

        set(libraries "")
        if(ARG_LIBRARIES)
            set(libraries LINK_LIBRARIES ${ARG_LIBRARIES})
        endif()

        set(sources "${file}")
        set(standard "")
        if(ARG_EXT STREQUAL "c")
            set(standard C_STANDARD 17 C_STANDARD_REQUIRED ON C_EXTENSIONS OFF)
        else()
            # Without any C code CMake uses its own, wrong rules to compile and
            # archive assembly with clang-cl.
            file(WRITE "${dir}/empty.c" "int ffmpeg_empty;\n")
            list(APPEND sources "${dir}/empty.c")
        endif()

        try_compile(FFMPEG_TRY_${hash} "${dir}/${hash}" SOURCES ${sources}
            COMPILE_DEFINITIONS ${definitions} ${ARG_OPTIONS}
            ${libraries}
            OUTPUT_VARIABLE output
            ${standard}
        )
        # Always is a cache variable before CMake 3.25, so the name has to be
        # unique, and it is of no use after this.
        set(result "${FFMPEG_TRY_${hash}}")
        unset(FFMPEG_TRY_${hash} CACHE)
        if(result)
            set(${cache} TRUE CACHE INTERNAL "")
        else()
            set(${cache} FALSE CACHE INTERNAL "")
            file(APPEND "${dir}/failed.log" "=== ${hash} (${KIND})\n${SOURCE}\n--- ${ARG_DEFINITIONS} ${ARG_OPTIONS} ${ARG_LIBRARIES}\n${output}\n\n")
        endif()
        file(REMOVE_RECURSE "${dir}/${hash}")
    endif()

    set(${OUT} "${${cache}}" PARENT_SCOPE)
endfunction()

function(_ffmpeg_report NAME RESULT)
    if(RESULT)
        message(VERBOSE "Checking for ${NAME} - yes")
    else()
        message(VERBOSE "Checking for ${NAME} - no")
    endif()
endfunction()

function(_ffmpeg_includes OUT HEADERS)
    set(text "")
    foreach(header IN LISTS HEADERS)
        string(APPEND text "#include <${header}>\n")
    endforeach()
    set(${OUT} "${text}" PARENT_SCOPE)
endfunction()

function(_ffmpeg_sanitize OUT NAME)
    string(REGEX REPLACE "[^A-Za-z0-9_]" "_" name "${NAME}")
    set(${OUT} "${name}" PARENT_SCOPE)
endfunction()

# ffmpeg_test_code(<out> COMPILE|LINK <headers> <code> [...])
function(ffmpeg_test_code OUT KIND HEADERS CODE)
    _ffmpeg_includes(includes "${HEADERS}")
    ffmpeg_try(result ${KIND} "${includes}int main(void) { ${CODE}; return 0; }" ${ARGN})
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# ffmpeg_test_condition(<out> <headers> <condition> [...])
function(ffmpeg_test_condition OUT HEADERS CONDITION)
    _ffmpeg_includes(includes "${HEADERS}")
    ffmpeg_try(result COMPILE "${includes}#if !(${CONDITION})\n#error unsatisfied\n#endif\nint x;" ${ARGN})
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# ffmpeg_check_cc(<name> <headers> <code> [...])
function(ffmpeg_check_cc NAME HEADERS CODE)
    ffmpeg_test_code(result COMPILE "${HEADERS}" "${CODE}" ${ARGN})
    _ffmpeg_report("${NAME}" "${result}")
    ffmpeg_set("${NAME}" "${result}")
endfunction()

# ffmpeg_check_builtin(<name> <headers> <code> [...])
function(ffmpeg_check_builtin NAME HEADERS CODE)
    ffmpeg_test_code(result LINK "${HEADERS}" "${CODE}" ${ARGN})
    _ffmpeg_report("${NAME}" "${result}")
    ffmpeg_set("${NAME}" "${result}")
endfunction()

# ffmpeg_check_condition(<name> <headers> <condition> [...])
function(ffmpeg_check_condition NAME HEADERS CONDITION)
    ffmpeg_test_condition(result "${HEADERS}" "${CONDITION}" ${ARGN})
    _ffmpeg_report("${NAME}" "${result}")
    ffmpeg_set("${NAME}" "${result}")
endfunction()

# ffmpeg_check_headers(<header>...)
# Only checks if the headers exist. Some of them, such as dxva.h, can not be
# compiled without including others first.
function(ffmpeg_check_headers)
    foreach(header IN LISTS ARGN)
        ffmpeg_try(result COMPILE "#if !__has_include(<${header}>)\n#error missing\n#endif\nint x;")
        _ffmpeg_report("${header}" "${result}")
        _ffmpeg_sanitize(name "${header}")
        ffmpeg_set("${name}" "${result}")
    endforeach()
endfunction()

# ffmpeg_check_run(<name> <source> [...])
# Checks that a program runs successfully.
function(ffmpeg_check_run NAME SOURCE)
    cmake_parse_arguments(PARSE_ARGV 2 ARG "" "" "LIBRARIES")
    string(SHA256 hash "RUN|${SOURCE}|${ARG_LIBRARIES}|${FFMPEG_DEFINITIONS}|${CMAKE_C_FLAGS}")
    string(SUBSTRING "${hash}" 0 24 hash)
    set(cache "FFMPEG_CHECK_${hash}")
    if(NOT DEFINED ${cache})
        ffmpeg_try(result LINK "${SOURCE}" ${ARGN})
        if(result AND ((NOT CMAKE_CROSSCOMPILING) OR CMAKE_CROSSCOMPILING_EMULATOR))
            set(dir "${PROJECT_BINARY_DIR}/CMakeFiles/FFmpegChecks")
            file(WRITE "${dir}/${hash}.c" "${SOURCE}\n")
            set(definitions "")
            foreach(definition IN LISTS FFMPEG_DEFINITIONS)
                list(APPEND definitions "-D${definition}")
            endforeach()
            set(libraries "")
            if(ARG_LIBRARIES)
                set(libraries LINK_LIBRARIES ${ARG_LIBRARIES})
            endif()
            try_run(FFMPEG_RUN_${hash} FFMPEG_TRY_${hash} "${dir}/${hash}" "${dir}/${hash}.c"
                COMPILE_DEFINITIONS ${definitions}
                ${libraries}
            )
            if((NOT FFMPEG_TRY_${hash}) OR NOT ("${FFMPEG_RUN_${hash}}" STREQUAL "0"))
                set(result FALSE)
            endif()
            unset(FFMPEG_RUN_${hash} CACHE)
            unset(FFMPEG_TRY_${hash} CACHE)
            file(REMOVE_RECURSE "${dir}/${hash}")
        endif()
        set(${cache} ${result} CACHE INTERNAL "")
    endif()
    _ffmpeg_report("${NAME}" "${${cache}}")
    ffmpeg_set("${NAME}" "${${cache}}")
endfunction()

# ffmpeg_check_func(<function>... [LIBRARIES ...])
function(ffmpeg_check_func)
    cmake_parse_arguments(PARSE_ARGV 0 ARG "" "" "LIBRARIES")
    foreach(name IN LISTS ARG_UNPARSED_ARGUMENTS)
        ffmpeg_try(result LINK "extern int ${name}();\nint main(void){ ${name}(); }" LIBRARIES ${ARG_LIBRARIES})
        _ffmpeg_report("${name}" "${result}")
        ffmpeg_set("${name}" "${result}")
    endforeach()
endfunction()

function(_ffmpeg_test_func_headers OUT HEADERS FUNCTION)
    _ffmpeg_includes(includes "${HEADERS}")
    ffmpeg_try(result LINK "${includes}#include <stdint.h>\nstatic volatile intptr_t ref;\nint main(void) {\n ref = (intptr_t) ${FUNCTION};\nreturn 0; }" ${ARGN})
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# ffmpeg_check_func_headers(<headers> <function> [...])
function(ffmpeg_check_func_headers HEADERS FUNCTION)
    _ffmpeg_test_func_headers(result "${HEADERS}" "${FUNCTION}" ${ARGN})
    _ffmpeg_report("${FUNCTION}" "${result}")
    ffmpeg_set("${FUNCTION}" "${result}")
    if(result)
        foreach(header IN LISTS HEADERS)
            _ffmpeg_sanitize(name "${header}")
            ffmpeg_enable("${name}")
        endforeach()
    endif()
endfunction()

# ffmpeg_check_lib(<name> <headers> <function> [<library>...])
function(ffmpeg_check_lib NAME HEADERS FUNCTION)
    _ffmpeg_test_func_headers(result "${HEADERS}" "${FUNCTION}" LIBRARIES ${ARGN})
    _ffmpeg_report("${NAME}" "${result}")
    ffmpeg_set("${NAME}" "${result}")
    if(result)
        ffmpeg_enable("${FUNCTION}")
        ffmpeg_set_extralibs("${NAME}" ${ARGN})
    endif()
endfunction()

# ffmpeg_check_type(<headers> <type> [...])
function(ffmpeg_check_type HEADERS TYPE)
    ffmpeg_test_code(result COMPILE "${HEADERS}" "${TYPE} v" ${ARGN})
    _ffmpeg_report("${TYPE}" "${result}")
    _ffmpeg_sanitize(name "${TYPE}")
    ffmpeg_set("${name}" "${result}")
endfunction()

# ffmpeg_check_struct(<headers> <struct> <member> [...])
function(ffmpeg_check_struct HEADERS STRUCT MEMBER)
    ffmpeg_test_code(result COMPILE "${HEADERS}" "const void *p = &((${STRUCT} *)0)->${MEMBER}" ${ARGN})
    _ffmpeg_report("${STRUCT}.${MEMBER}" "${result}")
    _ffmpeg_sanitize(name "${STRUCT}_${MEMBER}")
    ffmpeg_set("${name}" "${result}")
endfunction()

# ffmpeg_check_inline_asm(<name> <code>)
function(ffmpeg_check_inline_asm NAME CODE)
    ffmpeg_enabled(allowed inline_asm)
    set(result FALSE)
    if(allowed OR (NAME STREQUAL "inline_asm"))
        ffmpeg_try(result COMPILE "void foo(void){ __asm__ volatile(${CODE}); }")
    endif()
    _ffmpeg_report("${NAME}" "${result}")
    ffmpeg_set("${NAME}" "${result}")
endfunction()

# ffmpeg_test_as(<out> <code>)
function(ffmpeg_test_as OUT CODE)
    ffmpeg_try(result COMPILE "${CODE}" EXT S)
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# ffmpeg_check_as(<name> <code>)
function(ffmpeg_check_as NAME CODE)
    ffmpeg_test_as(result "${CODE}")
    _ffmpeg_report("${NAME}" "${result}")
    ffmpeg_set("${NAME}" "${result}")
endfunction()

# ffmpeg_check_x86asm(<name> <code>)
function(ffmpeg_check_x86asm NAME CODE)
    string(SHA256 hash "NASM|${CODE}|${CMAKE_ASM_NASM_COMPILER}")
    string(SUBSTRING "${hash}" 0 24 hash)
    set(cache "FFMPEG_CHECK_${hash}")
    if(NOT DEFINED ${cache})
        set(dir "${PROJECT_BINARY_DIR}/CMakeFiles/FFmpegChecks")
        file(WRITE "${dir}/${hash}.asm" "${CODE}\n")
        execute_process(
            COMMAND "${CMAKE_ASM_NASM_COMPILER}" -f "${CMAKE_ASM_NASM_OBJECT_FORMAT}" -Werror -o "${dir}/${hash}.o" "${dir}/${hash}.asm"
            RESULT_VARIABLE result
            OUTPUT_VARIABLE output
            ERROR_VARIABLE output
        )
        file(REMOVE "${dir}/${hash}.o")
        if(result EQUAL 0)
            set(${cache} TRUE CACHE INTERNAL "")
        else()
            set(${cache} FALSE CACHE INTERNAL "")
            file(APPEND "${dir}/failed.log" "=== ${hash} (NASM)\n${CODE}\n---\n${output}\n\n")
        endif()
    endif()
    _ffmpeg_report("${NAME}" "${${cache}}")
    ffmpeg_set("${NAME}" "${${cache}}")
endfunction()

# ffmpeg_check_framework(<framework>)
function(ffmpeg_check_framework FRAMEWORK)
    string(TOLOWER "${FRAMEWORK}" name)
    # Not all of the headers can be used from C.
    ffmpeg_try(result COMPILE "#include <${FRAMEWORK}/${FRAMEWORK}.h>\nint x;" EXT m)
    _ffmpeg_report("${name}" "${result}")
    ffmpeg_set("${name}" "${result}")
    if(result)
        ffmpeg_set_extralibs("${name}" "-framework ${FRAMEWORK}")
    endif()
endfunction()

# ffmpeg_check_cflags(<out> <flag>...)
# Appends those flags to the list that are supported by the C compiler.
function(ffmpeg_check_cflags OUT)
    set(flags "${${OUT}}")
    foreach(flag IN LISTS ARGN)
        # Compilers may only warn about unknown -Wno-x flags later on.
        string(REGEX REPLACE "^-Wno-" "-W" probe "${flag}")
        if(CMAKE_C_COMPILER_ID MATCHES "Clang")
            ffmpeg_try(result COMPILE "int x;" OPTIONS -Werror=unknown-warning-option -Werror=unused-command-line-argument ${probe})
        else()
            ffmpeg_try(result COMPILE "int x;" OPTIONS ${probe})
        endif()
        if(result)
            list(APPEND flags "${flag}")
        endif()
    endforeach()
    set(${OUT} "${flags}" PARENT_SCOPE)
endfunction()
