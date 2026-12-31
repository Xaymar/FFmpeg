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

# Moves the debug information of a shared library or program to a separate
# file, and removes it from the binary itself.
#
# cmake -DBINARY=<file> -DNAME=<name> -DOUTPUT=<directory> -DSTRIP=<tool>
#       (-DDSYMUTIL=<tool> | -DOBJCOPY=<tool>) -P SeparateDebug.cmake
#
# Writes <OUTPUT>/<NAME>.dSYM for Mach-O. For ELF, writes the same file to both
# <OUTPUT>/<NAME>.debug and <OUTPUT>/build-id/xx/xxxxxx.debug, which are the two
# places in which debuggers search for it.

function(run)
    execute_process(COMMAND ${ARGN} RESULT_VARIABLE result)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "'${ARGV0}' failed: ${result}")
    endif()
endfunction()

file(REMOVE_RECURSE "${OUTPUT}")
file(MAKE_DIRECTORY "${OUTPUT}")

if(DSYMUTIL)
    run("${DSYMUTIL}" "${BINARY}" -o "${OUTPUT}/${NAME}.dSYM")
    run("${STRIP}" -S -x "${BINARY}")
    return()
endif()

# The build ID is a note called "GNU" of type 3, close to the start of the file.
file(READ "${BINARY}" header LIMIT 65536 HEX)
if(NOT header MATCHES "040000001400000003000000474e5500([0-9a-f][0-9a-f])([0-9a-f]+)")
    message(FATAL_ERROR "'${BINARY}' has no build ID.")
endif()
set(directory "${CMAKE_MATCH_1}")
string(SUBSTRING "${CMAKE_MATCH_2}" 0 38 file)

set(debug "${OUTPUT}/${NAME}.debug")
run("${OBJCOPY}" --only-keep-debug "${BINARY}" "${debug}")
run("${STRIP}" --strip-unneeded "${BINARY}")
run("${OBJCOPY}" "--add-gnu-debuglink=${debug}" "${BINARY}")
file(MAKE_DIRECTORY "${OUTPUT}/build-id/${directory}")
file(CREATE_LINK "${debug}" "${OUTPUT}/build-id/${directory}/${file}.debug" COPY_ON_ERROR)
