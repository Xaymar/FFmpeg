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
else()
    string(APPEND CMAKE_C_FLAGS_DEBUG " -O1")
    # Upstream uses -O3 for everything but debug builds.
    string(REPLACE "-O2" "-O3" CMAKE_C_FLAGS_RELWITHDEBINFO "${CMAKE_C_FLAGS_RELWITHDEBINFO}")
endif()
