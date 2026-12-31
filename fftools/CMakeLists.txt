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

include(FFmpegProgram)

ffmpeg_get_list(programs PROGRAM_LIST)
foreach(program IN LISTS programs)
    ffmpeg_enabled(enabled ${program})
    if(enabled)
        ffmpeg_add_program(${program})
    endif()
endforeach()

if(TARGET ffplay)
    # Not SDL2main, see "#undef main" in cmdutils.h.
    target_link_libraries(ffplay PRIVATE SDL2::SDL2-static)
endif()
