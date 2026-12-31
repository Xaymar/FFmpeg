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

# Uses an installed package in the way other projects do.
#
# cmake -B <directory> -DCMAKE_PREFIX_PATH=<package> cmake/tests/package
# cmake --build <directory>
# ctest --test-dir <directory>

# PROGRAMS are the ones that have to be part of the package.

cmake_minimum_required(VERSION 3.21)
project(FFmpegPackageTest LANGUAGES C)

set(PROGRAMS "ffmpeg;ffprobe;ffplay" CACHE STRING "Programs to test")

find_package(FFmpeg REQUIRED COMPONENTS avutil swresample swscale avcodec avformat avfilter avdevice)

add_executable(package-test main.c)
target_link_libraries(package-test PRIVATE
    FFmpeg::avdevice FFmpeg::avfilter FFmpeg::avformat FFmpeg::avcodec
    FFmpeg::swscale FFmpeg::swresample FFmpeg::avutil
)
if(WIN32)
    target_link_libraries(package-test PRIVATE dbghelp)
endif()

enable_testing()
add_test(NAME package COMMAND package-test)
if(WIN32)
    get_target_property(directory FFmpeg::avcodec-shared IMPORTED_LOCATION_RELWITHDEBINFO)
    get_filename_component(directory "${directory}" DIRECTORY)
    file(TO_NATIVE_PATH "${directory}" directory)
    string(REPLACE ";" "\\;" path "${directory};$ENV{PATH}")
    set_tests_properties(package PROPERTIES ENVIRONMENT "PATH=${path}")
endif()

# These have to find the libraries on their own.
set(input -f lavfi -i testsrc2=duration=0.2)
set(arguments_ffmpeg -v error ${input} -c:v mpeg4 -f null -)
set(arguments_ffprobe -v error -show_streams ${input})
set(arguments_ffplay -v error -autoexit ${input})
foreach(program IN LISTS PROGRAMS)
    find_program(${program}_PATH NAMES ${program} REQUIRED)
    message(STATUS "Found ${${program}_PATH}")
    add_test(NAME ${program}-version COMMAND "${${program}_PATH}" -version)
    add_test(NAME ${program} COMMAND "${${program}_PATH}" ${arguments_${program}})
    set_tests_properties(${program} PROPERTIES
        ENVIRONMENT "SDL_VIDEODRIVER=dummy;SDL_AUDIODRIVER=dummy"
        TIMEOUT 60
    )
endforeach()
