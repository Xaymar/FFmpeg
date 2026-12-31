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

# Installs the CMake package, used by find_package(FFmpeg).

include(CMakePackageConfigHelpers)

set(FFMPEG_PACKAGE_DIR "${CMAKE_INSTALL_LIBDIR}/cmake/FFmpeg")
set(FFMPEG_PACKAGE_LIBRARIES "")
foreach(library IN LISTS FFMPEG_LIBRARIES)
    ffmpeg_enabled(enabled ${library})
    if(enabled)
        list(APPEND FFMPEG_PACKAGE_LIBRARIES ${library})
    endif()
endforeach()
ffmpeg_enabled(FFMPEG_PACKAGE_THREADS pthreads)

# External libraries that the static libraries need, as <name>=<file>.
set(FFMPEG_PACKAGE_DEPENDENCIES "")
get_property(dependencies GLOBAL PROPERTY FFMPEG_DEPENDENCY_TARGETS)
foreach(name IN LISTS dependencies)
    get_target_property(file FFmpeg::${name} IMPORTED_LOCATION)
    get_filename_component(file "${file}" NAME)
    list(APPEND FFMPEG_PACKAGE_DEPENDENCIES "${name}=${file}")
endforeach()

configure_package_config_file(
    "${FFMPEG_SOURCE_DIR}/cmake/FFmpegConfig.cmake.in"
    "${FFMPEG_BINARY_DIR}/FFmpegConfig.cmake"
    INSTALL_DESTINATION "${FFMPEG_PACKAGE_DIR}"
    PATH_VARS CMAKE_INSTALL_LIBDIR
)
file(STRINGS "${FFMPEG_SOURCE_DIR}/RELEASE" version LIMIT_COUNT 1)
string(REGEX MATCH "^[0-9.]*[0-9]" version "${version}")
write_basic_package_version_file("${FFMPEG_BINARY_DIR}/FFmpegConfigVersion.cmake"
    VERSION "${version}"
    COMPATIBILITY SameMajorVersion
)
install(FILES
    "${FFMPEG_BINARY_DIR}/FFmpegConfig.cmake"
    "${FFMPEG_BINARY_DIR}/FFmpegConfigVersion.cmake"
    DESTINATION "${FFMPEG_PACKAGE_DIR}" COMPONENT Development
)
install(EXPORT FFmpegTargets NAMESPACE FFmpeg:: DESTINATION "${FFMPEG_PACKAGE_DIR}" COMPONENT Development)
