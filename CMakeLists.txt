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

cmake_minimum_required(VERSION 3.21)
project(FFmpeg LANGUAGES C)

set(FFMPEG_SOURCE_DIR "${PROJECT_SOURCE_DIR}")
set(FFMPEG_BINARY_DIR "${PROJECT_BINARY_DIR}")
set(FFMPEG_IS_TOP_LEVEL ${PROJECT_IS_TOP_LEVEL})
list(PREPEND CMAKE_MODULE_PATH "${FFMPEG_SOURCE_DIR}/cmake")

if("${FFMPEG_SOURCE_DIR}" STREQUAL "${FFMPEG_BINARY_DIR}")
    message(FATAL_ERROR "Building inside of the source directory is not supported, use 'cmake -B <directory>'.")
endif()

option(FFMPEG_TESTS "Build the test programs, and run them with CTest" ${FFMPEG_IS_TOP_LEVEL})

get_property(FFMPEG_MULTI_CONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(FFMPEG_IS_TOP_LEVEL AND NOT FFMPEG_MULTI_CONFIG AND NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE "RelWithDebInfo" CACHE STRING "Type of the build" FORCE)
endif()

option(FFMPEG_SEPARATE_DEBUG "Move the debug information of the shared libraries to separate files, and install these" OFF)
option(FFMPEG_FRAMEWORKS "Build the shared libraries as frameworks (macOS only)" OFF)
if(FFMPEG_FRAMEWORKS AND NOT APPLE)
    message(FATAL_ERROR "FFMPEG_FRAMEWORKS is only supported on macOS.")
endif()
set(FFMPEG_INSTALL_FRAMEWORKDIR "Frameworks" CACHE STRING "Directory for the frameworks, relative to the installation prefix")
mark_as_advanced(FFMPEG_INSTALL_FRAMEWORKDIR)

# The kind of package to create, some of the installed files depend on it.
if(WIN32)
    set(CPACK_GENERATOR "ZIP" CACHE STRING "Format of the package that CPack creates")
else()
    set(CPACK_GENERATOR "TXZ" CACHE STRING "Format of the package that CPack creates, such as TXZ or DEB")
endif()

include(GNUInstallDirs)
include(FFmpegBuildTypes)
include(FFmpegConfigure)
include(FFmpegConfigHeaders)
include(FFmpegLibrary)

ffmpeg_configure()
ffmpeg_write_config_headers()
ffmpeg_add_version_target()

if(FFMPEG_TESTS)
    enable_testing()
endif()

# Dependencies come first, this is LIBRARY_LIST from configure in reverse.
ffmpeg_get_list(FFMPEG_LIBRARIES LIBRARY_LIST)
list(REVERSE FFMPEG_LIBRARIES)
foreach(library IN LISTS FFMPEG_LIBRARIES)
    ffmpeg_enabled(enabled ${library})
    if(enabled)
        add_subdirectory(lib${library})
    endif()
endforeach()

add_subdirectory(fftools)
if(FFMPEG_TESTS)
    add_subdirectory(tests)
endif()

include(FFmpegInstall)
include(FFmpegSummary)
if(FFMPEG_IS_TOP_LEVEL)
    include(FFmpegPackage)
endif()
