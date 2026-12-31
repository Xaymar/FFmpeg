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

# Creates packages with CPack, in the format that is used on the system.
#
# Archives contain the programs and everything that is needed to use the libraries,
# with the debug information in a second archive that is extracted to the same
# place. Debian packages are split into the programs, libraries, development files
# and debug information.

set(CPACK_PACKAGE_NAME "ffmpeg")
set(CPACK_PACKAGE_VENDOR "FFmpeg")
set(CPACK_PACKAGE_HOMEPAGE_URL "https://ffmpeg.org/")
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "Programs and libraries to decode, encode, filter, mux and demux audio and video")
set(CPACK_VERBATIM_VARIABLES ON)

# Development versions come before the release that they are going to be.
file(STRINGS "${FFMPEG_SOURCE_DIR}/RELEASE" release LIMIT_COUNT 1)
string(REGEX MATCH "^[0-9.]*[0-9]" version "${release}")
set(separator "")
set(commit "")
if(release MATCHES "git" AND GIT_EXECUTABLE)
    execute_process(
        COMMAND "${GIT_EXECUTABLE}" log -1 "--pretty=format:git%cd.%h" --date=format:%Y%m%d
        WORKING_DIRECTORY "${FFMPEG_SOURCE_DIR}"
        OUTPUT_VARIABLE commit ERROR_QUIET
    )
endif()
if(commit)
    set(separator "-")
endif()
set(CPACK_PACKAGE_VERSION "${version}${separator}${commit}")

if(WIN32)
    set(system windows)
elseif(APPLE)
    set(system macos)
else()
    set(system linux)
endif()
if(FFMPEG_ARCH STREQUAL "x86")
    set(architecture x86_64)
else()
    set(architecture arm64)
endif()
set(CPACK_PACKAGE_FILE_NAME "ffmpeg-${CPACK_PACKAGE_VERSION}-${system}-${architecture}")

# The license depends on what is enabled.
get_property(license GLOBAL PROPERTY FFMPEG_LICENSE)
if(license MATCHES "^(L?GPL) version ([0-9.]+)")
    set(license_file "${FFMPEG_SOURCE_DIR}/COPYING.${CMAKE_MATCH_1}v${CMAKE_MATCH_2}")
    install(FILES "${license_file}" "${FFMPEG_SOURCE_DIR}/LICENSE.md"
        DESTINATION "${CMAKE_INSTALL_DOCDIR}" COMPONENT Runtime
    )
endif()

set(CPACK_COMPONENTS_ALL Runtime Development)
ffmpeg_get_list(programs PROGRAM_LIST)
foreach(program IN LISTS programs)
    if(TARGET ${program})
        list(APPEND CPACK_COMPONENTS_ALL Programs)
        break()
    endif()
endforeach()
if(FFMPEG_SEPARATE_DEBUG)
    list(APPEND CPACK_COMPONENTS_ALL Debug)
endif()

if(CPACK_GENERATOR STREQUAL "DEB")
    set(CPACK_DEB_COMPONENT_INSTALL ON)
    set(CPACK_COMPONENTS_GROUPING IGNORE)
    set(CPACK_PACKAGING_INSTALL_PREFIX "/usr")
    set(CPACK_DEBIAN_FILE_NAME DEB-DEFAULT)
    set(CPACK_DEBIAN_PACKAGE_MAINTAINER "Xaymar <info@xaymar.com>")
    set(CPACK_DEBIAN_PACKAGE_VERSION "${version}")
    if(commit)
        string(APPEND CPACK_DEBIAN_PACKAGE_VERSION "~${commit}")
    endif()
    set(depends "(= ${CPACK_DEBIAN_PACKAGE_VERSION})")

    # The packages of the distribution contain files with the same names.
    set(runtime "")
    set(development "")
    set(directories "")
    foreach(library IN LISTS FFMPEG_PACKAGE_LIBRARIES)
        _ffmpeg_read_version(library_version ${library})
        list(APPEND runtime "lib${library}${library_version_MAJOR}")
        list(APPEND development "lib${library}-dev")
        list(APPEND directories "${FFMPEG_BINARY_DIR}/lib${library}")
    endforeach()
    list(JOIN runtime ", " runtime)
    list(JOIN development ", " development)

    set(CPACK_DEBIAN_RUNTIME_PACKAGE_NAME "ffmpeg-libs")
    set(CPACK_DEBIAN_RUNTIME_PACKAGE_SECTION "libs")
    set(CPACK_DEBIAN_RUNTIME_PACKAGE_CONFLICTS "${runtime}")
    set(CPACK_DEBIAN_RUNTIME_PACKAGE_SHLIBDEPS ON)
    set(CPACK_DEBIAN_PACKAGE_SHLIBDEPS_PRIVATE_DIRS ${directories})
    set(CPACK_DEBIAN_PACKAGE_GENERATE_SHLIBS ON)
    set(CPACK_DEBIAN_PACKAGE_GENERATE_SHLIBS_POLICY ">=")
    set(CPACK_COMPONENT_RUNTIME_DESCRIPTION "Shared libraries.")

    # The libraries are found through their package.
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_NAME "ffmpeg-programs")
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_SECTION "video")
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_DEPENDS "ffmpeg-libs ${depends}")
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_PROVIDES "ffmpeg")
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_CONFLICTS "ffmpeg")
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_REPLACES "ffmpeg")
    set(CPACK_DEBIAN_PROGRAMS_PACKAGE_SHLIBDEPS ON)
    set(CPACK_COMPONENT_PROGRAMS_DESCRIPTION "Command line programs.")

    set(CPACK_DEBIAN_DEVELOPMENT_PACKAGE_NAME "ffmpeg-libs-dev")
    set(CPACK_DEBIAN_DEVELOPMENT_PACKAGE_SECTION "libdevel")
    set(CPACK_DEBIAN_DEVELOPMENT_PACKAGE_DEPENDS "ffmpeg-libs ${depends}")
    set(CPACK_DEBIAN_DEVELOPMENT_PACKAGE_CONFLICTS "${development}")
    set(CPACK_COMPONENT_DEVELOPMENT_DESCRIPTION "Headers and other files for development.")

    set(CPACK_DEBIAN_DEBUG_PACKAGE_NAME "ffmpeg-libs-dbgsym")
    set(CPACK_DEBIAN_DEBUG_PACKAGE_SECTION "debug")
    set(CPACK_DEBIAN_DEBUG_PACKAGE_DEPENDS "ffmpeg-libs ${depends}")
    set(CPACK_COMPONENT_DEBUG_DESCRIPTION "Debug information for the libraries and programs.")

    if(license_file)
        foreach(package IN LISTS CPACK_COMPONENTS_ALL)
            string(TOUPPER "${package}" name)
            install(FILES "${license_file}" RENAME copyright
                DESTINATION "share/doc/${CPACK_DEBIAN_${name}_PACKAGE_NAME}" COMPONENT ${package}
            )
        endforeach()
    endif()
else()
    set(CPACK_ARCHIVE_COMPONENT_INSTALL ON)
    set(CPACK_COMPONENTS_GROUPING ONE_PER_GROUP)
    set(CPACK_COMPONENT_INCLUDE_TOPLEVEL_DIRECTORY ON)
    set(CPACK_COMPONENT_PROGRAMS_GROUP main)
    set(CPACK_COMPONENT_RUNTIME_GROUP main)
    set(CPACK_COMPONENT_DEVELOPMENT_GROUP main)
    set(CPACK_COMPONENT_DEBUG_GROUP debug)
    set(CPACK_ARCHIVE_MAIN_FILE_NAME "${CPACK_PACKAGE_FILE_NAME}")
    set(CPACK_ARCHIVE_DEBUG_FILE_NAME "${CPACK_PACKAGE_FILE_NAME}-debug")
    set(CPACK_ARCHIVE_THREADS 0)
endif()

include(CPack)
