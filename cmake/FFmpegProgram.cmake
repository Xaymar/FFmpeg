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

# Defines the targets of the programs from fftools/Makefile.

include_guard(GLOBAL)

include(FFmpegLibrary)

# Finds the source files belonging to a list of object files. Those that come
# from other files, such as graph.html.o, are generated.
function(_ffmpeg_program_sources OUT)
    set(result "")
    foreach(object IN LISTS ARGN)
        string(REGEX REPLACE "\\.o$" "" name "${object}")
        if(EXISTS "${FFMPEG_SOURCE_DIR}/${name}.c")
            list(APPEND result "${FFMPEG_SOURCE_DIR}/${name}.c")
        elseif(name MATCHES "\\.(html|css)$" AND EXISTS "${FFMPEG_SOURCE_DIR}/${name}")
            set(output "${FFMPEG_BINARY_DIR}/${name}.c")
            set(script "${FFMPEG_SOURCE_DIR}/cmake/scripts/GenerateResource.cmake")
            add_custom_command(
                OUTPUT "${output}"
                COMMAND "${CMAKE_COMMAND}"
                    "-DINPUT=${FFMPEG_SOURCE_DIR}/${name}" "-DOUTPUT=${output}" -P "${script}"
                DEPENDS "${FFMPEG_SOURCE_DIR}/${name}" "${script}"
                COMMENT "Generating ${name}.c"
                VERBATIM
            )
            list(APPEND result "${output}")
        else()
            message(FATAL_ERROR "There is no source file for '${object}'.")
        endif()
    endforeach()
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# ffmpeg_add_program(<name>)
# Creates the target <name>, which is linked to the shared libraries if there are
# any. It is written to the top of the build directory, just as upstream.
function(ffmpeg_add_program NAME)
    ffmpeg_read_makefile(MK "${FFMPEG_SOURCE_DIR}/fftools/Makefile")
    ffmpeg_make_list(MK objects OBJS-${NAME})
    # See DOFFTOOL in the Makefile.
    list(APPEND objects fftools/cmdutils.o fftools/opt_common.o fftools/${NAME}.o)
    list(REMOVE_DUPLICATES objects)
    _ffmpeg_program_sources(sources ${objects})

    add_executable(${NAME} ${sources})
    ffmpeg_target_defaults(${NAME} PROGRAM)
    set_target_properties(${NAME} PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY "${FFMPEG_BINARY_DIR}"
        PDB_OUTPUT_DIRECTORY "${FFMPEG_BINARY_DIR}"
    )
    ffmpeg_get_library_deps(dependencies ${NAME})
    # All of the enabled libraries are used to print their versions.
    foreach(library IN LISTS FFMPEG_LIBRARIES)
        ffmpeg_enabled(enabled ${library})
        if(enabled)
            list(APPEND dependencies ${library})
        endif()
    endforeach()
    list(REMOVE_DUPLICATES dependencies)
    list(TRANSFORM dependencies PREPEND "FFmpeg::")
    # The headers of libavutil contain code that needs the C library for math.
    ffmpeg_get_extralibs(libraries ${NAME} avutil)
    target_link_libraries(${NAME} PRIVATE ${dependencies} ${libraries})

    if(MSVC)
        # Merged with the manifest that the linker creates.
        target_sources(${NAME} PRIVATE "${FFMPEG_SOURCE_DIR}/fftools/fftools.manifest")
    elseif(WIN32)
        enable_language(RC)
        target_sources(${NAME} PRIVATE "${FFMPEG_SOURCE_DIR}/fftools/fftoolsres.rc")
    endif()

    # Find the shared libraries relative to the program.
    ffmpeg_enabled(shared shared)
    if(shared AND NOT WIN32)
        if(APPLE)
            set(origin "@executable_path")
        else()
            set(origin "\$ORIGIN")
        endif()
        set(directory "${CMAKE_INSTALL_LIBDIR}")
        if(FFMPEG_FRAMEWORKS)
            set(directory "${FFMPEG_INSTALL_FRAMEWORKDIR}")
        endif()
        if(IS_ABSOLUTE "${directory}" OR IS_ABSOLUTE "${CMAKE_INSTALL_BINDIR}")
            get_filename_component(directory "${directory}" ABSOLUTE BASE_DIR "${CMAKE_INSTALL_PREFIX}")
            set_target_properties(${NAME} PROPERTIES INSTALL_RPATH "${directory}")
        elseif(NOT CPACK_GENERATOR STREQUAL "DEB")
            file(RELATIVE_PATH directory "/${CMAKE_INSTALL_BINDIR}" "/${directory}")
            set_target_properties(${NAME} PROPERTIES INSTALL_RPATH "${origin}/${directory}")
        endif()
    endif()

    install(TARGETS ${NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}" COMPONENT Programs)
    if(FFMPEG_SEPARATE_DEBUG)
        ffmpeg_separate_debug(${NAME} "${CMAKE_INSTALL_BINDIR}")
    endif()
endfunction()
