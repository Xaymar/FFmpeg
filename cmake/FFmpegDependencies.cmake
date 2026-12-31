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

# Finds the compiler for C++ that belongs to the one for C, which has to be the
# same kind. FFmpeg itself does not use C++, but some of the libraries do.
function(_ffmpeg_dependency_cxx_compiler OUT)
    set(compiler "${CMAKE_CXX_COMPILER}")
    if(NOT compiler AND MSVC)
        # cl and clang-cl are used for both.
        set(compiler "${CMAKE_C_COMPILER}")
    elseif(NOT compiler)
        get_filename_component(directory "${CMAKE_C_COMPILER}" DIRECTORY)
        get_filename_component(name "${CMAKE_C_COMPILER}" NAME)
        # Includes names like aarch64-linux-gnu-gcc-14 and clang-22.exe.
        if(name MATCHES "^(.*-)?(clang|gcc|cc)(-[0-9.]+)?(\\.exe)?$")
            set(cxx_clang "clang++")
            set(cxx_gcc "g++")
            set(cxx_cc "c++")
            set(name "${CMAKE_MATCH_1}${cxx_${CMAKE_MATCH_2}}${CMAKE_MATCH_3}${CMAKE_MATCH_4}")
            if(EXISTS "${directory}/${name}")
                set(compiler "${directory}/${name}")
            endif()
        endif()
    endif()
    set(${OUT} "${compiler}" PARENT_SCOPE)
endfunction()

# Describes the toolchain to other projects that are built with CMake. Sets
# <out> to the arguments to configure, and <out>_CONFIG to the type of the build.
function(_ffmpeg_dependency_cmake_args OUT)
    # Has to use the same C runtime as FFmpeg on Windows.
    set(type "${CMAKE_BUILD_TYPE}")
    if(NOT type)
        set(type "RelWithDebInfo")
    endif()
    set(args
        -G "${CMAKE_GENERATOR}"
        "-DCMAKE_BUILD_TYPE=${type}"
        "-DCMAKE_INSTALL_LIBDIR=lib"
        # So that the debug information ends up in that of the program.
        "-DCMAKE_POLICY_DEFAULT_CMP0141=NEW"
        # Needed to select the C runtime.
        "-DCMAKE_POLICY_DEFAULT_CMP0091=NEW"
        "-DCMAKE_MSVC_DEBUG_INFORMATION_FORMAT=$<$<CONFIG:Debug,RelWithDebInfo>:Embedded>"
    )
    if(MSVC)
        # CMake does not know how to select this for clang-cl as the assembler
        # for arm64, and fails.
        list(APPEND args "-DCMAKE_ASM_COMPILE_OPTIONS_MSVC_DEBUG_INFORMATION_FORMAT_Embedded=")
    endif()
    if(CMAKE_GENERATOR_PLATFORM)
        list(APPEND args -A "${CMAKE_GENERATOR_PLATFORM}")
    endif()
    if(CMAKE_GENERATOR_TOOLSET)
        list(APPEND args -T "${CMAKE_GENERATOR_TOOLSET}")
    endif()
    if(NOT CMAKE_GENERATOR MATCHES "Visual Studio|Xcode")
        list(APPEND args "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}")
        _ffmpeg_dependency_cxx_compiler(cxx)
        if(cxx)
            list(APPEND args "-DCMAKE_CXX_COMPILER=${cxx}")
        endif()
    endif()
    # Those for C select the architecture, for example.
    foreach(name IN ITEMS COMPILER_TARGET FLAGS)
        if(NOT DEFINED CMAKE_CXX_${name})
            set(CMAKE_CXX_${name} "${CMAKE_C_${name}}")
        endif()
    endforeach()
    foreach(name IN ITEMS
        CMAKE_ASM_COMPILER CMAKE_ASM_FLAGS CMAKE_ASM_NASM_COMPILER
        CMAKE_C_COMPILER_TARGET CMAKE_C_FLAGS CMAKE_CXX_COMPILER_TARGET
        CMAKE_CXX_FLAGS CMAKE_MAKE_PROGRAM
        CMAKE_MSVC_RUNTIME_LIBRARY CMAKE_OSX_ARCHITECTURES
        CMAKE_OSX_DEPLOYMENT_TARGET CMAKE_OSX_SYSROOT CMAKE_RC_COMPILER
        CMAKE_SYSROOT CMAKE_TOOLCHAIN_FILE
    )
        if(NOT "${${name}}" STREQUAL "")
            list(APPEND args "-D${name}=${${name}}")
        endif()
    endforeach()
    if(CMAKE_CROSSCOMPILING AND NOT CMAKE_TOOLCHAIN_FILE)
        list(APPEND args
            "-DCMAKE_SYSTEM_NAME=${CMAKE_SYSTEM_NAME}"
            "-DCMAKE_SYSTEM_PROCESSOR=${CMAKE_SYSTEM_PROCESSOR}"
        )
    endif()
    set(${OUT} "${args}" PARENT_SCOPE)
    set(${OUT}_CONFIG "${type}" PARENT_SCOPE)
endfunction()

# CMake forgets all options when the compiler of a build directory changes, so
# start again with a new one.
function(_ffmpeg_dependency_check_compiler NAME)
    set(directory "${CMAKE_BINARY_DIR}/ExternalContentFiles/${NAME}.bin")
    if(NOT EXISTS "${directory}/CMakeCache.txt")
        return()
    endif()
    foreach(language IN ITEMS C CXX)
        file(STRINGS "${directory}/CMakeCache.txt" old REGEX "^CMAKE_${language}_COMPILER:")
        string(REGEX REPLACE "^[^=]*=" "" old "${old}")
        set(new "${ARGN}")
        list(FILTER new INCLUDE REGEX "^-DCMAKE_${language}_COMPILER=")
        string(REGEX REPLACE "^[^=]*=" "" new "${new}")
        if(old AND new AND NOT old STREQUAL new)
            message(STATUS "The compiler changed, building ${NAME} again.")
            file(REMOVE_RECURSE "${directory}")
            return()
        endif()
    endforeach()
endfunction()

# Tries to download the source code a few times, as one of the many servers may
# not respond. ExternalContent continues with what this downloaded, and reports
# the error if it still failed.
function(_ffmpeg_dependency_download NAME)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "GIT_URL;GIT_REF;DOWNLOAD_URL;DOWNLOAD_HASH" "")
    set(directory "${CMAKE_BINARY_DIR}/ExternalContentFiles")
    if(EXISTS "${directory}/${NAME}.src")
        return()
    endif()
    foreach(delay IN ITEMS 5 20)
        if(ARG_GIT_URL)
            ExternalContent(NAME "${NAME}" GIT_URL "${ARG_GIT_URL}" GIT_REF "${ARG_GIT_REF}"
                SKIP_CONFIGURE SKIP_BUILD SKIP_INSTALL
            )
            if(EXISTS "${directory}/${NAME}.src/.git")
                return()
            endif()
        else()
            get_filename_component(file "${ARG_DOWNLOAD_URL}" NAME)
            set(file "${directory}/${NAME}.tmp/${file}")
            file(DOWNLOAD "${ARG_DOWNLOAD_URL}" "${file}" STATUS status)
            if(status MATCHES "^0;")
                return()
            endif()
            file(REMOVE "${file}")
        endif()
        message(STATUS "${NAME} could not be downloaded, trying again in ${delay} seconds.")
        execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep ${delay})
    endforeach()
endfunction()

# _ffmpeg_dependency_build(<name> [ARGS <arg>...] <source>...)
# Downloads, builds and installs a library with CMake, <source> is passed on to
# ExternalContent. Projects without a build system for CMake use the one in
# cmake/dependencies/<name>. Sets <name>_INSTALL_PATH.
function(_ffmpeg_dependency_build NAME)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "BUILDSYSTEM_SUFFIX;DOWNLOAD_HASH" "ARGS")
    _ffmpeg_load_externalcontent()
    _ffmpeg_dependency_cmake_args(args)
    _ffmpeg_dependency_check_compiler(${NAME} ${args})
    list(APPEND args
        # The shared libraries of FFmpeg contain these.
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
        ${ARG_ARGS}
    )
    set(source ${ARG_UNPARSED_ARGUMENTS})
    if(ARG_DOWNLOAD_HASH)
        list(APPEND source DOWNLOAD_HASH "SHA256\\;${ARG_DOWNLOAD_HASH}")
    endif()

    set(suffix "")
    set(subdirectory "${ARG_BUILDSYSTEM_SUFFIX}")
    set(directory "${FFMPEG_SOURCE_DIR}/cmake/dependencies/${NAME}")
    if(EXISTS "${directory}/CMakeLists.txt")
        _ffmpeg_dependency_download("${NAME}-source" ${source})
        ExternalContent(NAME "${NAME}-source" ${source} SKIP_CONFIGURE SKIP_BUILD SKIP_INSTALL)
        # Builds it again if one of the files changes.
        set(hash "")
        foreach(file IN ITEMS "${directory}/CMakeLists.txt" "${FFMPEG_SOURCE_DIR}/cmake/dependencies/Assembler.cmake")
            set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${file}")
            file(SHA256 "${file}" file_hash)
            string(APPEND hash "${file_hash}")
        endforeach()
        if(ARG_BUILDSYSTEM_SUFFIX)
            string(REGEX REPLACE "/$" "" suffix "/${ARG_BUILDSYSTEM_SUFFIX}")
        endif()
        list(APPEND args "-DSOURCE_DIR=${${NAME}-source_SOURCE_PATH}${suffix}" "-DBUILD_FILE_HASH=${hash}")
        set(source SKIP_DOWNLOAD SOURCE_PATH "${directory}")
        set(subdirectory "")
    else()
        _ffmpeg_dependency_download("${NAME}" ${source})
    endif()
    ExternalContent(
        NAME "${NAME}"
        ${source}
        BUILDSYSTEM_SUFFIX "${subdirectory}"
        CONFIGURE_ARGS ${args}
        BUILD_ARGS --config "${args_CONFIG}" --parallel
        INSTALL_ARGS --config "${args_CONFIG}"
    )
    set(${NAME}_INSTALL_PATH "${${NAME}_INSTALL_PATH}" PARENT_SCOPE)
endfunction()

# _ffmpeg_dependency_target(<name> <file name>... [INCLUDE <directory>]
#                           [DEFINITIONS <definition>...])
# Creates the target FFmpeg::<name> for a static library that was built with
# _ffmpeg_dependency_build(), and installs it along with those of FFmpeg.
macro(_ffmpeg_dependency_target NAME)
    _ffmpeg_dependency_add_target(${NAME} ${ARGN})
    get_target_property(_ffmpeg_include FFmpeg::${NAME} INTERFACE_INCLUDE_DIRECTORIES)
    list(APPEND FFMPEG_INCLUDE_DIRECTORIES "${_ffmpeg_include}")
    set(FFMPEG_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIRECTORIES}" PARENT_SCOPE)
endmacro()

function(_ffmpeg_dependency_add_target NAME)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "INCLUDE" "DEFINITIONS")
    set(names ${ARG_UNPARSED_ARGUMENTS})
    if(CMAKE_BUILD_TYPE STREQUAL "Debug")
        # Some projects add a suffix. Do not use the file of another build type.
        list(TRANSFORM names APPEND "d" OUTPUT_VARIABLE debug)
        list(PREPEND names ${debug})
    endif()
    find_library(file NAMES ${names} PATHS "${${NAME}_INSTALL_PATH}/lib" NO_DEFAULT_PATH NO_CACHE)
    if(NOT file)
        message(FATAL_ERROR "${NAME} could not be built, see above.")
    endif()
    set(include "${${NAME}_INSTALL_PATH}/include")
    if(ARG_INCLUDE)
        string(APPEND include "/${ARG_INCLUDE}")
    endif()
    add_library(FFmpeg::${NAME} STATIC IMPORTED GLOBAL)
    set_target_properties(FFmpeg::${NAME} PROPERTIES
        IMPORTED_LOCATION "${file}"
        INTERFACE_INCLUDE_DIRECTORIES "${include}"
        INTERFACE_COMPILE_DEFINITIONS "${ARG_DEFINITIONS}"
    )
    # Only needed to link to the static libraries. Has a directory of its own, as
    # the system may have the same library.
    ffmpeg_enabled(static static)
    if(static)
        install(FILES "${file}" DESTINATION "${CMAKE_INSTALL_LIBDIR}/ffmpeg" COMPONENT Development)
        set_property(GLOBAL APPEND PROPERTY FFMPEG_DEPENDENCY_TARGETS "${NAME}")
    endif()
endfunction()

function(_ffmpeg_dependency_zlib)
    set(version "1.4")
    _ffmpeg_dependency_build(zlib
        DOWNLOAD_URL "https://github.com/madler/zlib/releases/download/v${version}/zlib-${version}.tar.gz"
        DOWNLOAD_HASH "02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584"
        BUILDSYSTEM_SUFFIX "zlib-${version}/"
        ARGS
            -DZLIB_BUILD_SHARED=OFF
            -DZLIB_BUILD_TESTING=OFF
    )
    # The name depends on the system and the compiler.
    _ffmpeg_dependency_target(zlib z zs libzs)
    ffmpeg_check_lib(zlib zlib.h zlibVersion FFmpeg::zlib)
    ffmpeg_check_run(zlib_gzip "#include <zlib.h>\nint main(void) { return (zlibCompileFlags() & (1 << 17)) != 0; }" LIBRARIES FFmpeg::zlib)
    list(APPEND FFMPEG_DEFINITIONS ZLIB_CONST)
    set(FFMPEG_DEFINITIONS "${FFMPEG_DEFINITIONS}" PARENT_SCOPE)
endfunction()

function(_ffmpeg_dependency_bzlib)
    _ffmpeg_dependency_build(bzlib
        GIT_URL "https://gitlab.com/bzip2/bzip2.git"
        GIT_REF "bzip2-1.0.8"
    )
    _ffmpeg_dependency_target(bzlib bz2)
    ffmpeg_check_lib(bzlib bzlib.h BZ2_bzlibVersion FFmpeg::bzlib)
endfunction()

function(_ffmpeg_dependency_lzma)
    set(version "5.8.5")
    # Only used to decompress TIFF images, which does not use threads.
    _ffmpeg_dependency_build(lzma
        DOWNLOAD_URL "https://github.com/tukaani-project/xz/releases/download/v${version}/xz-${version}.tar.gz"
        DOWNLOAD_HASH "7393bd41ebac79c9817547f27b599a55db5574978f5902453f5a9e6665fec789"
        BUILDSYSTEM_SUFFIX "xz-${version}/"
        ARGS
            -DBUILD_SHARED_LIBS=OFF
            -DXZ_DOC=OFF
            -DXZ_ENCODERS=
            -DXZ_MICROLZMA_ENCODER=OFF
            -DXZ_NLS=OFF
            -DXZ_THREADS=no
            -DXZ_TOOL_LZMADEC=OFF
            -DXZ_TOOL_LZMAINFO=OFF
            -DXZ_TOOL_SCRIPTS=OFF
            -DXZ_TOOL_XZ=OFF
            -DXZ_TOOL_XZDEC=OFF
    )
    _ffmpeg_dependency_target(lzma lzma DEFINITIONS LZMA_API_STATIC)
    ffmpeg_check_lib(lzma lzma.h lzma_version_number FFmpeg::lzma)
endfunction()

# Libraries of the system that most of the others need.
function(_ffmpeg_dependency_system OUT)
    set(result "")
    if(NOT WIN32)
        if(NOT APPLE)
            list(APPEND result m)
        endif()
        find_package(Threads REQUIRED)
        list(APPEND result Threads::Threads)
    endif()
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# Libraries written in C++ need its runtime, but FFmpeg is linked as C. Sets <out>
# to the possible names, of which the first one that works should be used.
function(_ffmpeg_dependency_cxx_runtimes OUT)
    if(MSVC)
        # The object files refer to it, so nothing has to be added.
        set(names "kernel32")
    elseif(APPLE)
        set(names "c++")
    elseif(MINGW)
        # Static, so that the programs do not need more files.
        set(names "-l:libc++.a -l:libunwind.a")
    else()
        set(names "stdc++" "c++")
    endif()
    set(${OUT} "${names}" PARENT_SCOPE)
endfunction()

# Finds Perl, which some libraries need to create source files. Sets <out> to its
# path.
function(_ffmpeg_dependency_perl OUT NAME)
    if(CMAKE_HOST_WIN32)
        # Git for Windows contains it.
        find_program(GIT_EXECUTABLE git)
        mark_as_advanced(GIT_EXECUTABLE)
        get_filename_component(directory "${GIT_EXECUTABLE}" DIRECTORY)
        find_program(PERL_EXECUTABLE perl PATHS "${directory}/../usr/bin")
    endif()
    find_package(Perl)
    if(NOT PERL_FOUND)
        message(FATAL_ERROR "Perl is needed to build ${NAME}.")
    endif()
    set(${OUT} "${PERL_EXECUTABLE}" PARENT_SCOPE)
endfunction()

function(_ffmpeg_dependency_libaom)
    ffmpeg_enabled(asm asm)
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(asm x86asm)
    endif()
    set(args "")
    if(NOT asm)
        list(APPEND args -DAOM_TARGET_CPU=generic)
    endif()
    _ffmpeg_dependency_perl(perl libaom)
    set(version "3.15.3")
    _ffmpeg_dependency_build(libaom
        DOWNLOAD_URL "https://storage.googleapis.com/aom-releases/libaom-${version}.tar.gz"
        DOWNLOAD_HASH "12c01dc731ed7b5a999e28120b45bf58a002ba3435a4ba2cfbc1e084a27c9c04"
        BUILDSYSTEM_SUFFIX "libaom-${version}/"
        ARGS
            ${args}
            -DBUILD_SHARED_LIBS=OFF
            -DCONFIG_LIBYUV=0
            -DCONFIG_WEBM_IO=0
            -DENABLE_DOCS=OFF
            -DENABLE_EXAMPLES=OFF
            -DENABLE_NASM=ON
            -DENABLE_TESTDATA=OFF
            -DENABLE_TESTS=OFF
            -DENABLE_TOOLS=OFF
            "-DPERL_EXECUTABLE=${perl}"
    )
    _ffmpeg_dependency_target(libaom aom)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libaom aom/aom_codec.h aom_codec_version FFmpeg::libaom ${system})
    get_target_property(include FFmpeg::libaom INTERFACE_INCLUDE_DIRECTORIES)
    ffmpeg_check_struct(aom/aomcx.h "struct aom_roi_map" ref_frame OPTIONS "-I${include}")
endfunction()

function(_ffmpeg_dependency_libdav1d)
    ffmpeg_enabled(asm asm)
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(asm x86asm)
    endif()
    _ffmpeg_dependency_build(libdav1d
        GIT_URL "https://github.com/videolan/dav1d.git"
        GIT_REF "1.6.0"
        ARGS "-DENABLE_ASM=${asm}"
    )
    _ffmpeg_dependency_target(libdav1d dav1d)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libdav1d dav1d/dav1d.h dav1d_version FFmpeg::libdav1d ${system})
endfunction()

function(_ffmpeg_dependency_libopus)
    ffmpeg_disabled(no_asm asm)
    set(args "-DOPUS_DISABLE_INTRINSICS=${no_asm}")
    if(WIN32 AND FFMPEG_ARCH STREQUAL "aarch64" AND NOT no_asm)
        # It can only detect NEON for 32-bit ARM there. This is always available
        # with 64 bit, so use the same definitions as its configure script does
        # without the detection.
        list(APPEND args
            -DOPUS_MAY_HAVE_NEON=OFF
            -DOPUS_PRESUME_NEON=ON
            "-DCMAKE_C_FLAGS=${CMAKE_C_FLAGS} -DOPUS_ARM_MAY_HAVE_NEON_INTR"
        )
    endif()
    _ffmpeg_dependency_build(libopus
        GIT_URL "https://github.com/xiph/opus.git"
        GIT_REF "v1.6.1"
        ARGS ${args}
    )
    _ffmpeg_dependency_target(libopus opus INCLUDE opus)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libopus opus_multistream.h opus_multistream_surround_encoder_create FFmpeg::libopus ${system})
endfunction()

function(_ffmpeg_dependency_libmp3lame)
    ffmpeg_enabled(asm asm)
    set(version "3.100")
    _ffmpeg_dependency_build(libmp3lame
        DOWNLOAD_URL "https://downloads.sourceforge.net/project/lame/lame/${version}/lame-${version}.tar.gz"
        DOWNLOAD_HASH "ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e"
        BUILDSYSTEM_SUFFIX "lame-${version}/"
        ARGS "-DENABLE_ASM=${asm}"
    )
    _ffmpeg_dependency_target(libmp3lame mp3lame)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libmp3lame lame/lame.h lame_set_VBR_quality FFmpeg::libmp3lame ${system})
endfunction()

function(_ffmpeg_dependency_libsvtav1)
    ffmpeg_enabled(asm asm)
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(asm x86asm)
    endif()
    set(c_only ON)
    # cl can not compile the code for NEON, which is written for GCC and Clang.
    if(asm AND NOT (FFMPEG_ARCH STREQUAL "aarch64" AND CMAKE_C_COMPILER_ID STREQUAL "MSVC"))
        set(c_only OFF)
    endif()
    set(args "-DCOMPILE_C_ONLY=${c_only}")
    if(NOT c_only AND FFMPEG_ARCH STREQUAL "aarch64" AND MSVC)
        # It adds options that clang-cl ignores with a warning, which makes the
        # checks for the extensions fail. One of them is needed to get the same
        # results as on x86-64.
        list(APPEND args "-DCMAKE_C_FLAGS=${CMAKE_C_FLAGS} -Wno-unknown-argument /clang:-ffp-contract=off")
    endif()
    _ffmpeg_dependency_build(libsvtav1
        GIT_URL "https://gitlab.com/AOMediaCodec/SVT-AV1.git"
        GIT_REF "v4.3.0"
        ARGS
            -DBUILD_APPS=OFF
            -DBUILD_SHARED_LIBS=OFF
            -DBUILD_TESTING=OFF
            ${args}
            # Only the same compiler could use the library otherwise.
            -DSVT_AV1_LTO=OFF
    )
    _ffmpeg_dependency_target(libsvtav1 SvtAv1Enc INCLUDE svt-av1)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libsvtav1 EbSvtAv1Enc.h svt_av1_enc_init_handle FFmpeg::libsvtav1 ${system})
endfunction()

function(_ffmpeg_dependency_libvorbis)
    _ffmpeg_dependency_build(libogg
        GIT_URL "https://github.com/xiph/ogg.git"
        GIT_REF "v1.3.6"
        ARGS
            -DBUILD_SHARED_LIBS=OFF
            -DBUILD_TESTING=OFF
            -DINSTALL_DOCS=OFF
    )
    _ffmpeg_dependency_target(libogg ogg)
    get_target_property(ogg FFmpeg::libogg IMPORTED_LOCATION)
    _ffmpeg_dependency_build(libvorbis
        GIT_URL "https://github.com/xiph/vorbis.git"
        GIT_REF "v1.3.7"
        ARGS
            -DBUILD_SHARED_LIBS=OFF
            # It is for versions of CMake that current ones do not support.
            -DCMAKE_POLICY_VERSION_MINIMUM=3.5
            "-DOGG_INCLUDE_DIR=${libogg_INSTALL_PATH}/include"
            "-DOGG_LIBRARY=${ogg}"
    )
    set(libvorbisenc_INSTALL_PATH "${libvorbis_INSTALL_PATH}")
    _ffmpeg_dependency_target(libvorbis vorbis)
    _ffmpeg_dependency_target(libvorbisenc vorbisenc)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libvorbis vorbis/codec.h vorbis_info_init FFmpeg::libvorbis FFmpeg::libogg ${system})
    ffmpeg_check_lib(libvorbisenc vorbis/vorbisenc.h vorbis_encode_init
        FFmpeg::libvorbisenc FFmpeg::libvorbis FFmpeg::libogg ${system})
endfunction()

function(_ffmpeg_dependency_libvpx)
    ffmpeg_enabled(asm asm)
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(asm x86asm)
    endif()
    _ffmpeg_dependency_perl(perl libvpx)
    _ffmpeg_dependency_build(libvpx
        GIT_URL "https://github.com/webmproject/libvpx.git"
        GIT_REF "v1.17.0"
        ARGS "-DENABLE_ASM=${asm}" "-DPERL_EXECUTABLE=${perl}"
    )
    _ffmpeg_dependency_target(libvpx vpx)
    _ffmpeg_dependency_system(system)
    foreach(codec IN ITEMS vp8 vp9)
        foreach(type IN ITEMS decoder:dx encoder:cx)
            string(REPLACE ":" ";" type "${type}")
            list(GET type 0 kind)
            list(GET type 1 suffix)
            ffmpeg_enabled(enabled libvpx_${codec}_${kind})
            if(enabled)
                ffmpeg_check_lib(libvpx_${codec}_${kind} "vpx/vpx_${kind}.h;vpx/vp8${suffix}.h"
                    vpx_codec_${codec}_${suffix} FFmpeg::libvpx ${system})
            endif()
        endforeach()
    endforeach()
endfunction()

function(_ffmpeg_dependency_libwebp)
    ffmpeg_enabled(asm asm)
    _ffmpeg_dependency_build(libwebp
        GIT_URL "https://github.com/webmproject/libwebp.git"
        GIT_REF "v1.6.0"
        ARGS -DBUILD_SHARED_LIBS=OFF "-DWEBP_ENABLE_SIMD=${asm}"
    )
    set(libsharpyuv_INSTALL_PATH "${libwebp_INSTALL_PATH}")
    set(libwebpmux_INSTALL_PATH "${libwebp_INSTALL_PATH}")
    # The names depend on the compiler.
    _ffmpeg_dependency_target(libsharpyuv sharpyuv libsharpyuv)
    _ffmpeg_dependency_target(libwebp webp libwebp)
    _ffmpeg_dependency_target(libwebpmux webpmux libwebpmux)
    _ffmpeg_dependency_system(system)
    set(libraries FFmpeg::libwebp FFmpeg::libsharpyuv ${system})
    ffmpeg_check_lib(libwebp webp/encode.h WebPGetEncoderVersion ${libraries})
    ffmpeg_enabled(anim libwebp_anim_encoder)
    if(anim)
        ffmpeg_check_lib(libwebp_anim_encoder webp/mux.h WebPAnimEncoderOptionsInit FFmpeg::libwebpmux ${libraries})
    endif()
endfunction()

function(_ffmpeg_dependency_libx264)
    ffmpeg_enabled(asm asm)
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(asm x86asm)
    endif()
    # There are no releases, this is from the branch "stable".
    set(commit "b35605ace3ddf7c1a5d67a2eb553f034aef41d55")
    _ffmpeg_dependency_build(libx264
        DOWNLOAD_URL "https://code.videolan.org/videolan/x264/-/archive/${commit}/x264-${commit}.tar.gz"
        DOWNLOAD_HASH "cd71a7515b0e9a012e1ac9b1f8415bebcaf6fc97d4db32286642ac4c0fbe24f9"
        BUILDSYSTEM_SUFFIX "x264-${commit}/"
        ARGS "-DENABLE_ASM=${asm}"
    )
    _ffmpeg_dependency_target(libx264 x264)
    _ffmpeg_dependency_system(system)
    ffmpeg_check_lib(libx264 "stdint.h;x264.h" x264_encoder_encode FFmpeg::libx264 ${system})
    get_target_property(include FFmpeg::libx264 INTERFACE_INCLUDE_DIRECTORIES)
    ffmpeg_check_condition(libx264_hdr10 "stdint.h;x264.h" "X264_BUILD >= 163" OPTIONS "-I${include}")
    ffmpeg_check_condition(libx264_interlaced_420_8bit "stdint.h;x264.h"
        "X264_INTERLACED && (X264_BIT_DEPTH == 0 || X264_BIT_DEPTH == 8) && (X264_CHROMA_FORMAT == 0 || X264_CHROMA_FORMAT == X264_CSP_I420)"
        OPTIONS "-I${include}")
endfunction()

function(_ffmpeg_dependency_libx265)
    ffmpeg_enabled(asm asm)
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(asm x86asm)
    endif()
    set(version "4.2")
    _ffmpeg_dependency_build(libx265
        GIT_URL "https://bitbucket.org/multicoreware/x265_git.git"
        GIT_REF "${version}"
        BUILDSYSTEM_SUFFIX "source/"
        ARGS "-DENABLE_ASM=${asm}" "-DVERSION=${version}"
    )
    _ffmpeg_dependency_target(libx265 x265)
    _ffmpeg_dependency_system(system)
    _ffmpeg_dependency_cxx_runtimes(runtimes)
    foreach(runtime IN LISTS runtimes)
        ffmpeg_check_lib(libx265 x265.h x265_api_get FFmpeg::libx265 ${runtime} ${system})
        ffmpeg_enabled(found libx265)
        if(found)
            break()
        endif()
    endforeach()
endfunction()

# Only used by ffplay, so this is always a static library.
function(_ffmpeg_dependency_sdl2)
    _ffmpeg_load_externalcontent()
    _ffmpeg_dependency_cmake_args(args)
    _ffmpeg_dependency_check_compiler(sdl2 ${args})
    set(version "2.32.10")
    ExternalContent(
        NAME "sdl2"
        DOWNLOAD_URL "https://github.com/libsdl-org/SDL/releases/download/release-${version}/SDL2-${version}.tar.gz"
        DOWNLOAD_HASH "SHA256;5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165"
        BUILDSYSTEM_SUFFIX "SDL2-${version}/"
        CONFIGURE_ARGS
            ${args}
            -DSDL_SHARED=OFF
            -DSDL_STATIC=ON
            -DSDL_STATIC_PIC=ON
            -DSDL_TEST=OFF
            -DSDL_LIBC=ON
            -DSDL_CCACHE=OFF
            -DSDL2_DISABLE_UNINSTALL=ON
        BUILD_ARGS --config "${args_CONFIG}" --parallel
        INSTALL_ARGS --config "${args_CONFIG}"
    )
    set(SDL2_DIR "${sdl2_INSTALL_PATH}/lib/cmake/SDL2")
    if(NOT EXISTS "${SDL2_DIR}/SDL2Config.cmake")
        set(SDL2_DIR "${sdl2_INSTALL_PATH}/cmake")
    endif()
    if(NOT EXISTS "${SDL2_DIR}/SDL2Config.cmake")
        message(FATAL_ERROR "SDL2 could not be built, see above.")
    endif()
    find_package(SDL2 CONFIG REQUIRED PATHS "${SDL2_DIR}" NO_DEFAULT_PATH)
    set_target_properties(SDL2::SDL2-static PROPERTIES IMPORTED_GLOBAL ON)

    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        # These are opened at runtime, but SDL2 needs the headers for them.
        set(header "${sdl2_INSTALL_PATH}/include/SDL2/SDL_config.h")
        file(STRINGS "${header}" drivers REGEX "^#define SDL_VIDEO_DRIVER_(X11|WAYLAND) 1")
        if(NOT drivers)
            message(WARNING "SDL2 was built without support for X11 and Wayland, so ffplay will not be able to open a window. Install the headers for these (libx11-dev libxext-dev, or libwayland-dev libxkbcommon-dev libegl-dev), and then use a new build directory.")
        endif()
        file(STRINGS "${header}" drivers REGEX "^#define SDL_AUDIO_DRIVER_(ALSA|PULSEAUDIO|PIPEWIRE) 1")
        if(NOT drivers)
            message(WARNING "SDL2 was built without support for ALSA, PulseAudio and PipeWire, so ffplay will have no sound. Install the headers for these (such as libasound2-dev or libpulse-dev), and then use a new build directory.")
        endif()
    endif()
endfunction()

# Some libraries change the license of FFmpeg, which has to be allowed first. See
# die_license_disabled() in configure.
function(_ffmpeg_dependency_check_license)
    foreach(entry IN ITEMS
        gpl:EXTERNAL_LIBRARY_GPL_LIST gpl:EXTERNAL_LIBRARY_GPLV3_LIST
        version3:EXTERNAL_LIBRARY_VERSION3_LIST version3:EXTERNAL_LIBRARY_GPLV3_LIST
        nonfree:HWACCEL_LIBRARY_NONFREE_LIST
    )
        string(REPLACE ":" ";" entry "${entry}")
        list(GET entry 0 license)
        list(GET entry 1 list)
        ffmpeg_enabled(allowed ${license})
        ffmpeg_get_list(names ${list})
        foreach(name IN LISTS names)
            ffmpeg_enabled(enabled ${name})
            if(enabled AND NOT allowed)
                string(TOUPPER "${license}" option)
                message(FATAL_ERROR "${name} changes the license of FFmpeg, which has to be allowed with -DENABLE_${option}=ON.")
            endif()
        endforeach()
    endforeach()
    # These are only a problem in combination with the GPL.
    ffmpeg_enabled(gpl gpl)
    ffmpeg_enabled(nonfree nonfree)
    ffmpeg_get_list(names EXTERNAL_LIBRARY_NONFREE_LIST)
    foreach(name IN LISTS names)
        ffmpeg_enabled(enabled ${name})
        if(enabled AND gpl AND NOT nonfree)
            message(FATAL_ERROR "${name} is incompatible with the GPL, so the result can not be distributed. This has to be allowed with -DENABLE_NONFREE=ON.")
        endif()
    endforeach()
endfunction()

# Sets up all of the libraries that were enabled. Every supported library has
# a function _ffmpeg_dependency_<name>().
macro(ffmpeg_configure_dependencies)
    _ffmpeg_dependency_check_license()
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
