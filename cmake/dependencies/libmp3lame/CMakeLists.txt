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

# LAME only has a configure script, and makefiles for old versions of Visual
# Studio. Builds the encoder, but not the programs and the decoder. The settings
# are the same as those of its configure script.
#
# SOURCE_DIR is the directory with the source code, and ENABLE_ASM enables the
# code for SSE2.

cmake_minimum_required(VERSION 3.21)
project(lame LANGUAGES C)

option(ENABLE_ASM "Use the code that is optimized for the processor." ON)

include(CheckCSourceCompiles)
include(GNUInstallDirs)

add_library(mp3lame STATIC)
foreach(name IN ITEMS
    VbrTag bitstream encoder fft gain_analysis id3tag lame mpglib_interface newmdct
    presets psymodel quantize quantize_pvt reservoir set_get tables takehiro util
    vbrquantize version
)
    target_sources(mp3lame PRIVATE "${SOURCE_DIR}/libmp3lame/${name}.c")
endforeach()
target_include_directories(mp3lame PRIVATE
    "${SOURCE_DIR}/include" "${SOURCE_DIR}/libmp3lame" "${SOURCE_DIR}/mpglib"
)
target_compile_definitions(mp3lame PRIVATE
    HAVE_ERRNO_H HAVE_FCNTL_H HAVE_INTTYPES_H HAVE_LIMITS_H HAVE_MEMCPY HAVE_STDINT_H
    HAVE_STRCHR LAME_LIBRARY_BUILD STDC_HEADERS ieee754_float32_t=float
)
if(MSVC)
    target_compile_definitions(mp3lame PRIVATE _CRT_SECURE_NO_WARNINGS)
endif()

check_c_source_compiles("
    #if !defined(__x86_64__) && !(defined(_M_X64) && !defined(_M_ARM64EC))
    #error
    #endif
    int main(void) { return 0; }
" X86_64)
if(X86_64)
    target_compile_definitions(mp3lame PRIVATE TAKEHIRO_IEEE754_HACK USE_FAST_LOG)
    if(ENABLE_ASM)
        target_compile_definitions(mp3lame PRIVATE HAVE_XMMINTRIN_H)
        target_sources(mp3lame PRIVATE "${SOURCE_DIR}/libmp3lame/vector/xmm_quantize_sub.c")
    endif()
endif()

install(TARGETS mp3lame ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES "${SOURCE_DIR}/include/lame.h" DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/lame")
