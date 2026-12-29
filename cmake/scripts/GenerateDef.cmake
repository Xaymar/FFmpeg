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

# Native equivalent of compat/windows/makedef.
# Creates a module definition file with the symbols that a version script makes
# public, from those that actually exist in the object files.
# Usage: cmake -DVERSION_SCRIPT=... -DOBJECTS=<response file> -DOUTPUT=...
#              (-DNM=... | -DDUMPBIN=...) -P GenerateDef.cmake

cmake_minimum_required(VERSION 3.21)

file(READ "${VERSION_SCRIPT}" script)
if(NOT script MATCHES "global:([^:]*)local:")
    message(FATAL_ERROR "${VERSION_SCRIPT}: No global symbols found.")
endif()
string(REGEX MATCHALL "[A-Za-z0-9_*]+" patterns "${CMAKE_MATCH_1}")
list(TRANSFORM patterns REPLACE "[*]" ".*")
list(JOIN patterns "|" patterns)

if(NM)
    execute_process(
        COMMAND "${NM}" --defined-only -g "@${OBJECTS}"
        OUTPUT_VARIABLE output RESULT_VARIABLE result
    )
    # <address> <type> <name>
    set(regex "[0-9A-Fa-f]+ [A-Za-z] ([^ \r\n]+)")
elseif(DUMPBIN)
    execute_process(
        COMMAND "${DUMPBIN}" /nologo /symbols "@${OBJECTS}"
        OUTPUT_VARIABLE output RESULT_VARIABLE result
    )
    # <index> <value> SECT<n> <type> [()] External | <name>
    set(regex "SECT[0-9A-Fa-f]+ [^|\r\n]* External +\\| ([^ \r\n]+)")
else()
    message(FATAL_ERROR "Either NM or DUMPBIN is required.")
endif()
if(NOT result EQUAL 0)
    message(FATAL_ERROR "Unable to read the symbols of the object files: ${result}")
endif()

string(REPLACE ";" "" output "${output}")
string(REPLACE "[" "" output "${output}")
string(REPLACE "]" "" output "${output}")
string(REGEX MATCHALL "${regex}" lines "${output}")
set(symbols "")
foreach(line IN LISTS lines)
    string(REGEX MATCH "${regex}" _ "${line}")
    if("${CMAKE_MATCH_1}" MATCHES "^(${patterns})$")
        string(REGEX MATCH "${regex}" _ "${line}")
        list(APPEND symbols "    ${CMAKE_MATCH_1}")
    endif()
endforeach()
if("${symbols}" STREQUAL "")
    message(FATAL_ERROR "None of the object files contain a public symbol.")
endif()
list(SORT symbols)
list(REMOVE_DUPLICATES symbols)
list(JOIN symbols "\n" symbols)
file(WRITE "${OUTPUT}" "EXPORTS\n${symbols}\n")
