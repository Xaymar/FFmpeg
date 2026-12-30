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

# Adjusts the default flags of the CMake build types to what FFmpeg expects.

foreach(type IN ITEMS DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
    # FFmpeg never disables assert(), and has its own av_assert() levels.
    string(REGEX REPLACE "(^| )[-/]D ?NDEBUG( |$)" " " CMAKE_C_FLAGS_${type} "${CMAKE_C_FLAGS_${type}}")
endforeach()

# FFmpeg relies on the compiler to remove references to functions that do not
# exist in the current configuration, which only works with some optimization.
if(MSVC)
    # Runtime checks can not be combined with optimizations.
    string(REGEX REPLACE "[-/]RTC[1csu]+" "" CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG}")
    string(REGEX REPLACE "[-/]Od" "" CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG}")
    string(APPEND CMAKE_C_FLAGS_DEBUG " /O1")
    # The same code as in release builds, instead of less inlining and unused
    # functions being kept.
    string(REGEX REPLACE "[-/]Ob1" "/Ob2" CMAKE_C_FLAGS_RELWITHDEBINFO "${CMAKE_C_FLAGS_RELWITHDEBINFO}")
    foreach(kind IN ITEMS EXE SHARED)
        string(REGEX REPLACE "[-/]INCREMENTAL(:[A-Z]+)?" "" CMAKE_${kind}_LINKER_FLAGS_RELWITHDEBINFO "${CMAKE_${kind}_LINKER_FLAGS_RELWITHDEBINFO}")
        string(APPEND CMAKE_${kind}_LINKER_FLAGS_RELWITHDEBINFO " /INCREMENTAL:NO /OPT:REF /OPT:ICF")
    endforeach()
else()
    string(APPEND CMAKE_C_FLAGS_DEBUG " -O1")
    # Upstream uses -O3 for everything but debug builds.
    string(REPLACE "-O2" "-O3" CMAKE_C_FLAGS_RELWITHDEBINFO "${CMAKE_C_FLAGS_RELWITHDEBINFO}")
endif()

# LLVM can write PDB files for MinGW as well, which is what Windows debuggers use.
if(MINGW AND CMAKE_C_COMPILER_ID STREQUAL "Clang")
    foreach(type IN ITEMS DEBUG RELWITHDEBINFO)
        string(APPEND CMAKE_C_FLAGS_${type} " -gcodeview")
        foreach(kind IN ITEMS EXE SHARED)
            # Without a name, it is the one of the output with another extension.
            string(APPEND CMAKE_${kind}_LINKER_FLAGS_${type} " -Wl,--pdb=")
        endforeach()
    endforeach()
endif()
