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

# bzip2 only has makefiles. Builds the library, but not the programs.
#
# SOURCE_DIR is the directory with the source code.

cmake_minimum_required(VERSION 3.21)
project(bzip2 LANGUAGES C)

include(GNUInstallDirs)

add_library(bz2 STATIC)
foreach(name IN ITEMS blocksort bzlib compress crctable decompress huffman randtable)
    target_sources(bz2 PRIVATE "${SOURCE_DIR}/${name}.c")
endforeach()
target_compile_definitions(bz2 PRIVATE _FILE_OFFSET_BITS=64)
if(MSVC)
    target_compile_definitions(bz2 PRIVATE _CRT_SECURE_NO_WARNINGS)
endif()

install(TARGETS bz2 ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES "${SOURCE_DIR}/bzlib.h" DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}")
