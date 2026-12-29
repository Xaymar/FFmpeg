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

# Reads the lists of object files, headers and tests from upstream Makefiles.
#
# This understands the subset of make that is used to declare these lists:
# assignments, line continuations, "VAR-$(CONFIG_X) += ..." conditions and
# includes. Rules and recipes are ignored.

include_guard(GLOBAL)

# Splits a file into logical lines, without comments.
function(_ffmpeg_read_make_lines OUT PATH)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${PATH}")
    file(READ "${PATH}" content)
    string(REPLACE "\r" "" content "${content}")
    # These characters have a special meaning in CMake lists. They are only
    # used in recipes, which are ignored anyway.
    string(REPLACE ";" " " content "${content}")
    string(REPLACE "[" " " content "${content}")
    string(REPLACE "]" " " content "${content}")
    string(REGEX REPLACE "[ \t]*\\\\[ \t]*\n[ \t]*" " " content "${content}")
    string(REGEX REPLACE "#[^\n]*" "" content "${content}")
    string(REPLACE "\n" ";" content "${content}")
    set(${OUT} "${content}" PARENT_SCOPE)
endfunction()

# ffmpeg_make_expand(<prefix> <out> <text>)
# Expands all the $(...) references in a text.
function(ffmpeg_make_expand PREFIX OUT TEXT)
    set(text "${TEXT}")
    set(limit 0)
    while(text MATCHES "\\$\\(([^()$]*)\\)")
        set(whole "${CMAKE_MATCH_0}")
        set(name "${CMAKE_MATCH_1}")
        set(value "")
        if(name MATCHES "^!?(CONFIG|HAVE|ARCH)_[A-Z0-9_]+$")
            string(TOLOWER "${name}" lower)
            string(REGEX REPLACE "^(!?)(config|have|arch)_" "\\1" lower "${lower}")
            ffmpeg_enabled(enabled "${lower}")
            if(enabled)
                set(value "yes")
            endif()
        elseif(name MATCHES "^if ([^,]*),(.*)$")
            set(condition "${CMAKE_MATCH_1}")
            set(then "${CMAKE_MATCH_2}")
            string(STRIP "${condition}" condition)
            if(NOT "${condition}" STREQUAL "")
                set(value "${then}")
            endif()
        elseif(name MATCHES "^(and|or) (.*)$")
            set(function "${CMAKE_MATCH_1}")
            string(REPLACE "," ";" arguments "${CMAKE_MATCH_2};")
            set(empty FALSE)
            set(filled "")
            string(REGEX REPLACE ";$" "" arguments "${arguments}")
            # Keep empty elements, these are conditions that are not met.
            foreach(argument IN LISTS arguments)
                string(STRIP "${argument}" argument)
                if("${argument}" STREQUAL "")
                    set(empty TRUE)
                else()
                    set(filled "${argument}")
                endif()
            endforeach()
            if((function STREQUAL "or") OR NOT empty)
                set(value "${filled}")
            endif()
        elseif(name MATCHES "^[A-Za-z0-9_-]+$")
            set(value "${${PREFIX}_${name}}")
        elseif(name MATCHES "^([A-Za-z0-9_-]+):([^=]*)=(.*)$")
            # $(VAR:%.x=%.y) is only used with variables that are not
            # supported here, such as $(COMPAT_OBJS:%=../compat/%).
            if(NOT "${${PREFIX}_${CMAKE_MATCH_1}}" STREQUAL "")
                message(FATAL_ERROR "Unsupported make expression '${whole}'.")
            endif()
        else()
            message(FATAL_ERROR "Unsupported make expression '${whole}'.")
        endif()
        string(REPLACE "${whole}" "${value}" text "${text}")

        math(EXPR limit "${limit} + 1")
        if(limit GREATER 10000)
            message(FATAL_ERROR "Recursive make expression '${TEXT}'.")
        endif()
    endwhile()
    set(${OUT} "${text}" PARENT_SCOPE)
endfunction()

# ffmpeg_read_makefile(<prefix> <path>)
# Reads all variables of a Makefile to <prefix>_<variable>. May be used several
# times with the same prefix. Values are not expanded, as in make.
macro(ffmpeg_read_makefile PREFIX PATH)
    _ffmpeg_read_makefile("${PREFIX}" "${PATH}")
    foreach(_ffmpeg_name IN LISTS _ffmpeg_changed)
        set(${PREFIX}_${_ffmpeg_name} "${_ffmpeg_value_${_ffmpeg_name}}")
        unset(_ffmpeg_value_${_ffmpeg_name})
    endforeach()
    unset(_ffmpeg_changed)
endmacro()

function(_ffmpeg_read_makefile PREFIX PATH)
    set(changed "")
    set(files "${PATH}")
    while(files)
        list(POP_FRONT files file)
        _ffmpeg_read_make_lines(lines "${file}")
        set(conditions "")
        foreach(line IN LISTS lines)
            if(line MATCHES "^(ifdef|ifndef|ifeq|ifneq)[ \t(]")
                set(active FALSE)
                if(line MATCHES "^(ifdef|ifndef)[ \t]+((CONFIG|HAVE|ARCH)_[A-Z0-9_]+)[ \t]*$")
                    set(kind "${CMAKE_MATCH_1}")
                    ffmpeg_make_expand("${PREFIX}" value "$(${CMAKE_MATCH_2})")
                    if((kind STREQUAL "ifdef") AND ("${value}" STREQUAL "yes"))
                        set(active TRUE)
                    elseif((kind STREQUAL "ifndef") AND ("${value}" STREQUAL ""))
                        set(active TRUE)
                    endif()
                else()
                    message(FATAL_ERROR "${file}: Unsupported condition '${line}'.")
                endif()
                list(APPEND conditions "${active}")
            elseif(line MATCHES "^else[ \t]*$")
                list(POP_BACK conditions active)
                if(active)
                    list(APPEND conditions FALSE)
                else()
                    list(APPEND conditions TRUE)
                endif()
            elseif(line MATCHES "^endif[ \t]*$")
                list(POP_BACK conditions)
            elseif("FALSE" IN_LIST conditions)
                continue()
            elseif(line MATCHES "^(-?)include[ \t]+(.+)$")
                set(optional "${CMAKE_MATCH_1}")
                string(STRIP "${CMAKE_MATCH_2}" include)
                string(REPLACE "$(SRC_PATH)" "${FFMPEG_SOURCE_DIR}" include "${include}")
                string(REPLACE "$(ARCH)" "${FFMPEG_ARCH}" include "${include}")
                if(EXISTS "${include}")
                    list(APPEND files "${include}")
                elseif(NOT optional)
                    message(FATAL_ERROR "${file}: '${include}' does not exist.")
                endif()
            elseif(line MATCHES "^([^ \t:=+?][^:=+?]*)[ \t]*(\\+=|:=|\\?=|=)[ \t]*(.*)$")
                string(STRIP "${CMAKE_MATCH_1}" name)
                set(operator "${CMAKE_MATCH_2}")
                string(STRIP "${CMAKE_MATCH_3}" value)

                # Resolve the condition in the name now, but the value later.
                ffmpeg_make_expand("${PREFIX}" name "${name}")
                if(NOT name MATCHES "^[A-Za-z0-9_-]+$")
                    continue()
                endif()
                if(NOT "${name}" IN_LIST changed)
                    list(APPEND changed "${name}")
                endif()
                if(operator STREQUAL "+=")
                    string(APPEND ${PREFIX}_${name} " ${value}")
                else()
                    set(${PREFIX}_${name} "${value}")
                endif()
            endif()
        endforeach()
    endwhile()

    foreach(name IN LISTS changed)
        set(_ffmpeg_value_${name} "${${PREFIX}_${name}}" PARENT_SCOPE)
    endforeach()
    set(_ffmpeg_changed "${changed}" PARENT_SCOPE)
endfunction()

# ffmpeg_make_list(<prefix> <out> <variable>...)
# Expands variables, including their "VAR-yes" variant, to a CMake list.
function(ffmpeg_make_list PREFIX OUT)
    set(text "")
    foreach(name IN LISTS ARGN)
        string(APPEND text " ${${PREFIX}_${name}} ${${PREFIX}_${name}-yes}")
    endforeach()
    ffmpeg_make_expand("${PREFIX}" text "${text}")
    string(REGEX MATCHALL "[^ \t]+" result "${text}")
    list(REMOVE_DUPLICATES result)
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()
