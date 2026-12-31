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

# Shows what is going to be built.

function(_ffmpeg_summary TITLE)
    set(result "")
    foreach(name IN LISTS ARGN)
        ffmpeg_enabled(enabled ${name})
        if(enabled)
            list(APPEND result ${name})
        endif()
    endforeach()
    list(JOIN result " " result)
    if("${result}" STREQUAL "")
        set(result "none")
    endif()
    message(STATUS "${TITLE}: ${result}")
endfunction()

get_property(license GLOBAL PROPERTY FFMPEG_LICENSE)
message(STATUS "FFmpeg for ${FFMPEG_TARGET_OS} on ${FFMPEG_ARCH}")
message(STATUS "License: ${license}")
_ffmpeg_summary("Libraries" ${FFMPEG_LIBRARIES})
_ffmpeg_summary("Kind" static shared pic)
_ffmpeg_summary("Programs" ffmpeg ffprobe ffplay)
_ffmpeg_summary("Threads" pthreads w32threads)
if(FFMPEG_ARCH STREQUAL "x86")
    ffmpeg_get_list(names ARCH_EXT_LIST_X86_SIMD)
else()
    ffmpeg_get_list(names ARCH_EXT_LIST_ARM)
endif()
_ffmpeg_summary("Assembly" x86asm inline_asm ${names})
ffmpeg_get_list(names HWACCEL_AUTODETECT_LIBRARY_LIST)
ffmpeg_get_list(more HWACCEL_LIBRARY_LIST)
_ffmpeg_summary("Hardware acceleration" ${names} ${more})
ffmpeg_get_list(names EXTERNAL_LIBRARY_LIST)
ffmpeg_get_list(more EXTERNAL_AUTODETECT_LIBRARY_LIST)
_ffmpeg_summary("External libraries" ${names} ${more})
