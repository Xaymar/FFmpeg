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

# Merges packages for macOS of different architectures into a universal one.
#
# cmake -DINPUTS=<directory>,<directory> -DOUTPUT=<directory> -P MergeUniversal.cmake
#
# Everything but the binaries has to be the same in all of them. Frameworks and
# programs are signed again (ad hoc) if codesign is available, as they were changed.

cmake_minimum_required(VERSION 3.21)

function(run)
    execute_process(COMMAND ${ARGN} RESULT_VARIABLE result)
    if(NOT result EQUAL 0)
        list(JOIN ARGN " " command)
        message(FATAL_ERROR "Failed with ${result}: ${command}")
    endif()
endfunction()

if(NOT LIPO)
    find_program(LIPO NAMES lipo llvm-lipo REQUIRED)
endif()
find_program(CODESIGN NAMES codesign)

get_filename_component(OUTPUT "${OUTPUT}" ABSOLUTE)
if(EXISTS "${OUTPUT}")
    message(FATAL_ERROR "'${OUTPUT}' already exists.")
endif()
string(REPLACE "," ";" names "${INPUTS}")
set(INPUTS "")
set(files "")
foreach(input IN LISTS names)
    get_filename_component(input "${input}" ABSOLUTE)
    list(APPEND INPUTS "${input}")
    if(NOT IS_DIRECTORY "${input}")
        message(FATAL_ERROR "'${input}' is not a directory.")
    endif()
    file(GLOB_RECURSE found RELATIVE "${input}" "${input}/*")
    list(APPEND files ${found})
    # Includes the symbolic links.
    file(COPY "${input}/" DESTINATION "${OUTPUT}")
endforeach()
list(REMOVE_DUPLICATES files)

set(programs "")
foreach(file IN LISTS files)
    if(IS_SYMLINK "${OUTPUT}/${file}")
        continue()
    endif()
    set(existing "")
    set(hashes "")
    foreach(input IN LISTS INPUTS)
        if(EXISTS "${input}/${file}")
            list(APPEND existing "${input}/${file}")
            if(file MATCHES "Targets\\.cmake$")
                # The policies are those of the version of CMake that was used,
                # which can be another one on each machine.
                file(READ "${input}/${file}" content)
                string(REGEX REPLACE "(cmake_policy\\(VERSION [0-9.]+\\.\\.\\.)[0-9.]+" "\\13.31" content "${content}")
                file(WRITE "${OUTPUT}/${file}" "${content}")
                file(SHA256 "${OUTPUT}/${file}" hash)
            else()
                file(SHA256 "${input}/${file}" hash)
            endif()
            list(APPEND hashes "${hash}")
        elseif(NOT file MATCHES "\\.dSYM/Contents/Resources/Relocations/")
            message(FATAL_ERROR "'${file}' is missing in '${input}'.")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES hashes)
    list(LENGTH hashes count)
    if(count EQUAL 1)
        continue()
    endif()
    list(GET existing 0 first)
    file(READ "${first}" magic LIMIT 4 HEX)
    if(NOT magic STREQUAL "cffaedfe")
        list(POP_BACK existing second)
        execute_process(COMMAND diff "${first}" "${second}")
        message(FATAL_ERROR "'${file}' is not the same for all architectures.")
    endif()
    message(STATUS "Merging ${file}")
    run("${LIPO}" -create ${existing} -output "${OUTPUT}/${file}")
    if(NOT file MATCHES "\\.(framework|dSYM)/")
        list(APPEND programs "${OUTPUT}/${file}")
    endif()
endforeach()

if(CODESIGN)
    # All of the directories are listed, no matter the pattern.
    file(GLOB_RECURSE frameworks LIST_DIRECTORIES TRUE "${OUTPUT}/*")
    list(FILTER frameworks INCLUDE REGEX "\\.framework$")
    # The frameworks first, the programs use them.
    foreach(binary IN LISTS frameworks programs)
        run("${CODESIGN}" --force --sign - "${binary}")
        run("${CODESIGN}" --verify --strict "${binary}")
    endforeach()
endif()
