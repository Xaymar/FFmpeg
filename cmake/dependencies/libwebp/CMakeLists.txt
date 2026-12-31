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

# Builds WebP with its own CMake project, but corrects an option that clang-cl
# does not support for arm64.
#
# SOURCE_DIR is the directory with the source code.

cmake_minimum_required(VERSION 3.21)
project(libwebp LANGUAGES C)

foreach(name IN ITEMS ANIM_UTILS CWEBP DWEBP EXTRAS GIF2WEBP IMG2WEBP VWEBP WEBPINFO WEBPMUX)
    set(WEBP_BUILD_${name} OFF CACHE BOOL "" FORCE)
endforeach()
add_subdirectory("${SOURCE_DIR}" WebP)

if(MSVC)
    # It adds -mfpu=neon, which is for 32-bit ARM. NEON is always available with
    # 64 bit.
    file(GLOB sources "${SOURCE_DIR}/sharpyuv/*_neon.c" "${SOURCE_DIR}/src/dsp/*_neon.c")
    set_source_files_properties(${sources} DIRECTORY "${SOURCE_DIR}" PROPERTIES COMPILE_FLAGS "")
endif()
