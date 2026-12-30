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

# Runs a single FATE test and compares the output with the reference.
# Usage: cmake -DOUTPUT=... [-DREFERENCE=...] -P RunFate.cmake -- <command>...

cmake_minimum_required(VERSION 3.21)

set(command "")
set(found FALSE)
math(EXPR last "${CMAKE_ARGC} - 1")
foreach(index RANGE ${last})
    if(found)
        # Quoted, as lists can not be used for empty arguments.
        set(argument "${CMAKE_ARGV${index}}")
        if("${argument}" STREQUAL "\"\"")
            set(argument "")
        endif()
        string(APPEND command " [==[${argument}]==]")
    elseif("${CMAKE_ARGV${index}}" STREQUAL "--")
        set(found TRUE)
    endif()
endforeach()

set(ENV{LC_ALL} C)
cmake_language(EVAL CODE "execute_process(
    COMMAND ${command}
    OUTPUT_FILE [==[${OUTPUT}]==]
    ERROR_VARIABLE errors
    RESULT_VARIABLE result
)")
if(NOT result EQUAL 0)
    message(FATAL_ERROR "The test failed with '${result}':\n${errors}")
endif()

if(MD5)
    # Line endings depend on the system.
    file(READ "${OUTPUT}" text)
    string(REPLACE "\r" "" text "${text}")
    string(MD5 hash "${text}")
    file(WRITE "${OUTPUT}" "${hash}\n")
endif()

if(REFERENCE)
    # Same as "diff -b": ignore changes in the amount of whitespace.
    foreach(name IN ITEMS REFERENCE OUTPUT)
        file(READ "${${name}}" text)
        string(REPLACE "\r" "" text "${text}")
        string(REGEX REPLACE "[ \t]+" " " text "${text}")
        string(REPLACE " \n" "\n" text "${text}")
        string(REGEX REPLACE "[ \n]+$" "" ${name}_TEXT "${text}")
    endforeach()
    if(NOT "${REFERENCE_TEXT}" STREQUAL "${OUTPUT_TEXT}")
        find_program(DIFF NAMES diff)
        if(DIFF)
            execute_process(COMMAND "${DIFF}" -u -b "${REFERENCE}" "${OUTPUT}")
        endif()
        message(FATAL_ERROR "'${OUTPUT}' does not match the reference '${REFERENCE}'.")
    endif()
endif()
