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

# External libraries.
#
# These are downloaded and built with ExternalContent when they are enabled
# with ENABLE_<NAME>, so that nothing has to be installed beforehand.

include_guard(GLOBAL)

set(FFMPEG_EXTERNALCONTENT "" CACHE FILEPATH "Path to an existing ExternalContent.cmake, to use instead of downloading it.")
mark_as_advanced(FFMPEG_EXTERNALCONTENT)

# Makes the ExternalContent() function available.
macro(_ffmpeg_load_externalcontent)
    if(NOT COMMAND ExternalContent)
        set(_ffmpeg_file "${FFMPEG_EXTERNALCONTENT}")
        if(NOT _ffmpeg_file)
            set(_ffmpeg_commit "2862f9400ddb0e9dc792ae201a5ab60132c6d974")
            set(_ffmpeg_hash "ae5a14e2258d875eafaf4b989839ab44602a1ab523c82261317fdd943eb36161")
            set(_ffmpeg_file "${PROJECT_BINARY_DIR}/ExternalContentFiles/ExternalContent-${_ffmpeg_commit}.cmake")
            file(DOWNLOAD
                "https://raw.githubusercontent.com/Xaymar/cmake-externalcontent/${_ffmpeg_commit}/ExternalContent.cmake"
                "${_ffmpeg_file}"
                EXPECTED_HASH "SHA256=${_ffmpeg_hash}"
                TLS_VERIFY ON
            )
        endif()
        include("${_ffmpeg_file}")
    endif()
endmacro()

function(_ffmpeg_dependency_vulkan)
    _ffmpeg_load_externalcontent()
    # Only the headers are needed, the loader is opened at runtime.
    ExternalContent(
        NAME "vulkan-headers"
        GIT_URL "https://github.com/KhronosGroup/Vulkan-Headers.git"
        GIT_REF "v1.4.372"
        SKIP_CONFIGURE SKIP_BUILD SKIP_INSTALL
    )
    set(include "${vulkan-headers_SOURCE_PATH}/include")
    if(NOT EXISTS "${include}/vulkan/vulkan.h")
        message(FATAL_ERROR "The Vulkan headers could not be downloaded, see above.")
    endif()
    ffmpeg_check_condition(vulkan vulkan/vulkan.h "defined(VK_VERSION_1_4) || (defined(VK_VERSION_1_3) && VK_HEADER_VERSION >= 277)" OPTIONS "-I${include}")
    ffmpeg_check_condition(vulkan_1_4 vulkan/vulkan.h "defined(VK_VERSION_1_5) || (defined(VK_VERSION_1_4) && VK_HEADER_VERSION >= 317)" OPTIONS "-I${include}")
    list(APPEND FFMPEG_INCLUDE_DIRECTORIES "${include}")
    set(FFMPEG_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIRECTORIES}" PARENT_SCOPE)
endfunction()

# Sets up all of the libraries that were enabled. Every supported library has
# a function _ffmpeg_dependency_<name>().
macro(ffmpeg_configure_dependencies)
    # Part of the system, with checks in FFmpegConfigure.cmake.
    set(_ffmpeg_system
        appkit audiotoolbox avfoundation coreimage d3d11va d3d12va dxva2 iconv
        mediafoundation schannel securetransport videotoolbox
    )

    foreach(_ffmpeg_list IN ITEMS
        EXTERNAL_LIBRARY_LIST EXTERNAL_AUTODETECT_LIBRARY_LIST
        HWACCEL_LIBRARY_LIST HWACCEL_AUTODETECT_LIBRARY_LIST
    )
        ffmpeg_get_list(_ffmpeg_names ${_ffmpeg_list})
        foreach(_ffmpeg_name IN LISTS _ffmpeg_names)
            if("${_ffmpeg_name}" IN_LIST _ffmpeg_system)
                continue()
            elseif(COMMAND _ffmpeg_dependency_${_ffmpeg_name})
                ffmpeg_enabled(_ffmpeg_result ${_ffmpeg_name})
                if(_ffmpeg_result)
                    cmake_language(CALL _ffmpeg_dependency_${_ffmpeg_name})
                else()
                    ffmpeg_disable(${_ffmpeg_name})
                endif()
            else()
                _ffmpeg_unsupported(${_ffmpeg_name})
            endif()
        endforeach()
    endforeach()
endmacro()
