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

# Defines the targets of a library from its upstream Makefile.

include_guard(GLOBAL)

include(FFmpegFate)
include(FFmpegMakefile)

# ffmpeg_target_defaults(<target> [PROGRAM])
# Applies the flags that are common to all of FFmpeg. The programs only use the
# public API of the libraries, unlike the tests.
function(ffmpeg_target_defaults TARGET)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "PROGRAM" "" "")
    set(c "$<COMPILE_LANGUAGE:C,OBJC>")
    set(not_nasm "$<NOT:$<COMPILE_LANGUAGE:ASM_NASM>>")
    set(nasm "$<COMPILE_LANGUAGE:ASM_NASM>")

    set_target_properties(${TARGET} PROPERTIES
        C_STANDARD 17
        C_STANDARD_REQUIRED ON
        C_EXTENSIONS OFF
    )
    target_include_directories(${TARGET} PRIVATE
        "${FFMPEG_BINARY_DIR}"
        "${FFMPEG_SOURCE_DIR}"
        ${FFMPEG_INCLUDE_DIRECTORIES}
    )
    foreach(definition IN LISTS FFMPEG_DEFINITIONS)
        target_compile_definitions(${TARGET} PRIVATE "$<${not_nasm}:${definition}>")
    endforeach()
    if(NOT ARG_PROGRAM)
        target_compile_definitions(${TARGET} PRIVATE "$<${c}:HAVE_AV_CONFIG_H>")
    endif()
    foreach(flag IN LISTS FFMPEG_C_FLAGS FFMPEG_WARNING_FLAGS)
        target_compile_options(${TARGET} PRIVATE "$<${c}:${flag}>")
    endforeach()

    if(FFMPEG_ARCH STREQUAL "x86")
        # CMake has no default flags for the build types of nasm.
        if(WIN32)
            set(debug -gcv8)
        else()
            set(debug -g)
        endif()
        target_compile_options(${TARGET} PRIVATE "$<$<AND:${nasm},$<CONFIG:Debug,RelWithDebInfo>>:${debug}>")
        if(FFMPEG_EXTERN_PREFIX)
            target_compile_definitions(${TARGET} PRIVATE "$<${nasm}:PREFIX>")
        endif()
        target_compile_options(${TARGET} PRIVATE "$<${nasm}:-P${FFMPEG_BINARY_DIR}/config.asm>")
        if(APPLE)
            # ld warns about every object without a platform load command.
            set(minos "${CMAKE_OSX_DEPLOYMENT_TARGET}")
            if(NOT minos)
                set(minos 11.0)
            endif()
            string(REPLACE "." "," minos "${minos}")
            target_compile_options(${TARGET} PRIVATE
                "$<${nasm}:SHELL:--pragma \"macho build_version macos,${minos}\">")
        endif()
    endif()

    ffmpeg_enabled(pic pic)
    if(pic)
        set_target_properties(${TARGET} PROPERTIES POSITION_INDEPENDENT_CODE ON)
    endif()
    add_dependencies(${TARGET} ffmpeg-version)
endfunction()

# Finds the source files belonging to a list of object files.
function(_ffmpeg_objects_to_sources OUT DIR)
    set(result "")
    foreach(object IN LISTS ARGN)
        string(REGEX REPLACE "\\.o$" "" base "${DIR}/${object}")
        set(found FALSE)
        if(object MATCHES "\\.gen\\.o$")
            # Written by a program, see ffmpeg_add_generated_source().
            string(REGEX REPLACE "\\.o$" "" name "${object}")
            get_property(extension GLOBAL PROPERTY "FFMPEG_GENERATED_${DIR}/${name}")
            if(NOT "${extension}" STREQUAL "")
                list(APPEND result "${CMAKE_CURRENT_BINARY_DIR}/${name}.${extension}")
                continue()
            endif()
        endif()
        foreach(extension IN ITEMS c asm S m cpp rc)
            if(EXISTS "${base}.${extension}")
                list(APPEND result "${base}.${extension}")
                set(found TRUE)
                if(extension STREQUAL "asm")
                    set_source_files_properties("${base}.asm" PROPERTIES
                        OBJECT_DEPENDS "${FFMPEG_BINARY_DIR}/config.asm;${FFMPEG_BINARY_DIR}/config_components.asm"
                    )
                elseif(extension STREQUAL "rc")
                    enable_language(RC)
                endif()
                break()
            endif()
        endforeach()
        if(NOT found)
            message(FATAL_ERROR "There is no source file for '${object}' in '${DIR}'.")
        endif()
    endforeach()
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

# ffmpeg_add_generated_source(<name> <source> <program source>)
# Writes a source file with the output of a program that is part of a library,
# such as "$(SUBDIR)a.gen.S: $(SUBDIR)b$(HOSTEXESUF)" in the Makefiles. Has to
# be called before ffmpeg_add_library().
function(ffmpeg_add_generated_source NAME SOURCE PROGRAM)
    get_filename_component(target "${PROGRAM}" NAME_WE)
    set(target "${NAME}-${target}")
    if(NOT TARGET ${target})
        add_executable(${target} "${FFMPEG_SOURCE_DIR}/lib${NAME}/${PROGRAM}")
        ffmpeg_target_defaults(${target})
    endif()
    set(output "${CMAKE_CURRENT_BINARY_DIR}/${SOURCE}")
    get_filename_component(directory "${output}" DIRECTORY)
    file(MAKE_DIRECTORY "${directory}")
    add_custom_command(
        OUTPUT "${output}"
        COMMAND ${target} > "${output}"
        DEPENDS ${target}
        COMMENT "Generating lib${NAME}/${SOURCE}"
        VERBATIM
    )
    string(REGEX MATCH "^(.*)\\.([A-Za-z]+)$" _ "${SOURCE}")
    set_property(GLOBAL PROPERTY "FFMPEG_GENERATED_${FFMPEG_SOURCE_DIR}/lib${NAME}/${CMAKE_MATCH_1}" "${CMAKE_MATCH_2}")
endfunction()

# Reads the version of a library from its headers.
function(_ffmpeg_read_version OUT NAME)
    string(TOUPPER "LIB${NAME}_VERSION" macro)
    foreach(file IN ITEMS version_major.h version.h)
        set(path "${FFMPEG_SOURCE_DIR}/lib${NAME}/${file}")
        if(EXISTS "${path}")
            set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${path}")
            file(STRINGS "${path}" lines REGEX "^#define +${macro}_(MAJOR|MINOR|MICRO) +[0-9]+")
            foreach(line IN LISTS lines)
                string(REGEX MATCH "_(MAJOR|MINOR|MICRO) +([0-9]+)" _ "${line}")
                set(${CMAKE_MATCH_1} "${CMAKE_MATCH_2}")
            endforeach()
        endif()
    endforeach()
    set(${OUT}_MAJOR "${MAJOR}" PARENT_SCOPE)
    set(${OUT} "${MAJOR}.${MINOR}.${MICRO}" PARENT_SCOPE)
endfunction()

# Limits the exports of a shared library to its public symbols.
function(_ffmpeg_export_symbols TARGET NAME MAJOR)
    set(source "${FFMPEG_SOURCE_DIR}/lib${NAME}/lib${NAME}.v")
    set(script "${CMAKE_CURRENT_BINARY_DIR}/lib${NAME}.ver")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${source}")
    file(READ "${source}" content)
    string(REPLACE "MAJOR" "${MAJOR}" content "${content}")
    _ffmpeg_write_if_different("${script}" "${content}")

    if(WIN32)
        set(def "${CMAKE_CURRENT_BINARY_DIR}/${NAME}-${MAJOR}.def")
        set(objects "${CMAKE_CURRENT_BINARY_DIR}/${NAME}-$<CONFIG>.objs")
        # Response files treat backslashes as escapes.
        file(GENERATE OUTPUT "${objects}" CONTENT "\"$<JOIN:$<TARGET_OBJECTS:${NAME}-objects>,\"\n\">\"\n")

        if(CMAKE_NM)
            set(tool "-DNM=${CMAKE_NM}")
        else()
            get_filename_component(directory "${CMAKE_LINKER}" DIRECTORY)
            find_program(FFMPEG_DUMPBIN NAMES dumpbin HINTS "${directory}")
            mark_as_advanced(FFMPEG_DUMPBIN)
            if(NOT FFMPEG_DUMPBIN)
                message(FATAL_ERROR "Neither nm nor dumpbin were found, one of them is required to build shared libraries.")
            endif()
            set(tool "-DDUMPBIN=${FFMPEG_DUMPBIN}")
        endif()

        add_custom_command(
            OUTPUT "${def}"
            COMMAND "${CMAKE_COMMAND}"
                "-DVERSION_SCRIPT=${script}" "-DOBJECTS=${objects}" "-DOUTPUT=${def}" "${tool}"
                -P "${FFMPEG_SOURCE_DIR}/cmake/scripts/GenerateDef.cmake"
            DEPENDS
                "${script}" "${FFMPEG_SOURCE_DIR}/cmake/scripts/GenerateDef.cmake"
                ${NAME}-objects "$<TARGET_OBJECTS:${NAME}-objects>"
            COMMENT "Generating ${NAME}-${MAJOR}.def"
            VERBATIM
        )
        target_sources(${TARGET} PRIVATE "${def}")
    elseif(APPLE)
        if(NOT content MATCHES "global:([^:]*)local:")
            message(FATAL_ERROR "${source}: No global symbols found.")
        endif()
        string(REGEX MATCHALL "[A-Za-z0-9_*]+" symbols "${CMAKE_MATCH_1}")
        list(TRANSFORM symbols PREPEND "_")
        list(JOIN symbols "\n" symbols)
        set(script "${CMAKE_CURRENT_BINARY_DIR}/lib${NAME}.symbols")
        _ffmpeg_write_if_different("${script}" "${symbols}\n")
        target_link_options(${TARGET} PRIVATE "LINKER:-exported_symbols_list,${script}")
    else()
        target_link_options(${TARGET} PRIVATE "LINKER:--version-script,${script}")
    endif()
    set_property(TARGET ${TARGET} APPEND PROPERTY LINK_DEPENDS "${script}")
endfunction()

function(_ffmpeg_library_usage TARGET)
    get_target_property(framework ${TARGET} FRAMEWORK)
    if(framework)
        # CMake turns this into -F, which finds <libavutil/avutil.h> as well.
        get_target_property(name ${TARGET} OUTPUT_NAME)
        set(include "${FFMPEG_INSTALL_FRAMEWORKDIR}/${name}.framework")
    else()
        set(include "${CMAKE_INSTALL_INCLUDEDIR}")
    endif()
    target_include_directories(${TARGET} INTERFACE
        "$<BUILD_INTERFACE:${FFMPEG_BINARY_DIR}>"
        "$<BUILD_INTERFACE:${FFMPEG_SOURCE_DIR}>"
        "$<INSTALL_INTERFACE:${include}>"
    )
    install(TARGETS ${TARGET} EXPORT FFmpegTargets
        RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}" COMPONENT Runtime
        LIBRARY DESTINATION "${CMAKE_INSTALL_LIBDIR}" COMPONENT Runtime NAMELINK_COMPONENT Development
        ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}" COMPONENT Development
        FRAMEWORK DESTINATION "${FFMPEG_INSTALL_FRAMEWORKDIR}" COMPONENT Runtime
    )
endfunction()

# Moves the debug information of a shared library or a program into a file of
# its own, in the format and place where the debuggers of the system expect it.
# This is relative to where the library or program is installed to.
function(ffmpeg_separate_debug TARGET DIRECTORY)
    if(WIN32)
        # The linker already writes a PDB file. Debuggers search for it next to
        # the binary, so there is no need to store the path of the build.
        if(MSVC)
            target_link_options(${TARGET} PRIVATE "LINKER:/PDBALTPATH:%_PDB%")
        endif()
        install(FILES "$<TARGET_FILE_DIR:${TARGET}>/$<TARGET_FILE_BASE_NAME:${TARGET}>.pdb"
            DESTINATION "${DIRECTORY}" COMPONENT Debug
        )
        return()
    endif()

    set(output "${CMAKE_CURRENT_BINARY_DIR}/debug/${TARGET}")
    if(APPLE)
        find_program(FFMPEG_DSYMUTIL NAMES dsymutil REQUIRED)
        mark_as_advanced(FFMPEG_DSYMUTIL)
        set(tool "-DDSYMUTIL=${FFMPEG_DSYMUTIL}")
    else()
        target_link_options(${TARGET} PRIVATE "LINKER:--build-id=sha1")
        set(tool "-DOBJCOPY=${CMAKE_OBJCOPY}")
    endif()
    get_target_property(framework ${TARGET} FRAMEWORK)
    if(framework)
        get_target_property(name ${TARGET} OUTPUT_NAME)
        string(APPEND name ".framework")
    else()
        set(name "$<TARGET_FILE_NAME:${TARGET}>")
    endif()
    add_custom_command(TARGET ${TARGET} POST_BUILD
        COMMAND "${CMAKE_COMMAND}"
            "-DBINARY=$<TARGET_FILE:${TARGET}>" "-DNAME=${name}" "-DOUTPUT=${output}"
            "-DSTRIP=${CMAKE_STRIP}" "${tool}"
            -P "${FFMPEG_SOURCE_DIR}/cmake/scripts/SeparateDebug.cmake"
        COMMENT "Separating the debug information of ${TARGET}"
        VERBATIM
    )
    if(APPLE)
        install(DIRECTORY "${output}/${name}.dSYM" DESTINATION "${DIRECTORY}" COMPONENT Debug)
    elseif(CPACK_GENERATOR STREQUAL "DEB")
        # For files that are part of the system.
        install(DIRECTORY "${output}/build-id/" DESTINATION "lib/debug/.build-id" COMPONENT Debug)
    else()
        # Found relative to the binary, no matter where that is.
        install(FILES "${output}/${name}.debug" DESTINATION "${DIRECTORY}/.debug" COMPONENT Debug)
    endif()
endfunction()

# Writes the pkg-config file, see ffbuild/pkgconfig_generate.sh.
function(_ffmpeg_write_pkgconfig NAME DESCRIPTION VERSION REQUIRES)
    set(libs "")
    foreach(library IN LISTS ARGN)
        if(library STREQUAL "Threads::Threads")
            string(APPEND libs " ${CMAKE_THREAD_LIBS_INIT}")
            if(NOT CMAKE_THREAD_LIBS_INIT)
                string(APPEND libs " -pthread")
            endif()
        elseif((library MATCHES "^-") OR (IS_ABSOLUTE "${library}"))
            string(APPEND libs " ${library}")
        else()
            string(APPEND libs " -l${library}")
        endif()
    endforeach()
    ffmpeg_enabled(shared shared)
    if(shared)
        set(public "")
        set(private "${libs}")
        set(requires "")
        set(requires_private "${REQUIRES}")
    else()
        set(requires "${REQUIRES}")
        set(requires_private "")
        set(public "${libs}")
        set(private "")
    endif()

    # Relative to the file itself, as the prefix can be changed on install.
    foreach(kind IN ITEMS LIBDIR INCLUDEDIR)
        if(IS_ABSOLUTE "${CMAKE_INSTALL_${kind}}")
            set(${kind} "${CMAKE_INSTALL_${kind}}")
        else()
            set(${kind} "\${prefix}/${CMAKE_INSTALL_${kind}}")
        endif()
    endforeach()
    if(IS_ABSOLUTE "${CMAKE_INSTALL_LIBDIR}")
        set(prefix "${CMAKE_INSTALL_PREFIX}")
    else()
        file(RELATIVE_PATH prefix "${CMAKE_CURRENT_BINARY_DIR}/${CMAKE_INSTALL_LIBDIR}/pkgconfig" "${CMAKE_CURRENT_BINARY_DIR}")
        string(REGEX REPLACE "/$" "" prefix "\${pcfiledir}/${prefix}")
    endif()

    set(library "-L\${libdir} -l${NAME}")
    set(cflags "-I\${includedir}")
    if(FFMPEG_FRAMEWORKS)
        set(LIBDIR "\${prefix}/${FFMPEG_INSTALL_FRAMEWORKDIR}")
        set(INCLUDEDIR "${LIBDIR}")
        set(library "-F\${libdir} -framework lib${NAME}")
        set(cflags "-F\${includedir}")
    endif()

    file(CONFIGURE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/lib${NAME}.pc" CONTENT
"prefix=${prefix}
exec_prefix=\${prefix}
libdir=${LIBDIR}
includedir=${INCLUDEDIR}

Name: lib${NAME}
Description: ${DESCRIPTION}
Version: ${VERSION}
Requires: ${requires}
Requires.private: ${requires_private}
Conflicts:
Libs: ${library}${public}
Libs.private:${private}
Cflags: ${cflags}
" @ONLY)
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/lib${NAME}.pc" DESTINATION "${CMAKE_INSTALL_LIBDIR}/pkgconfig" COMPONENT Development)
endfunction()

# Adds the tests from tests/fate that run the programs of a library.
function(_ffmpeg_add_fate NAME)
    set(files ${ARGN})
    if(EXISTS "${FFMPEG_SOURCE_DIR}/tests/fate/lib${NAME}.mak")
        list(PREPEND files "lib${NAME}.mak")
    endif()
    ffmpeg_fate_load(tests ${files})
    set(outputs "${FFMPEG_BINARY_DIR}/tests/data/fate")

    set(added "")
    foreach(test IN LISTS tests)
        ffmpeg_fate_get_raw(command ${test} CMD)
        if(NOT command MATCHES "^(run|cat|\\$)")
            # Most of the tests need the ffmpeg program, skip these early.
            continue()
        endif()
        ffmpeg_fate_get(command ${test} CMD)
        string(REGEX REPLACE "^fate-" "" name "${test}")

        set(options "")
        if(command MATCHES "^(.*) \\| do_md5sum \\| cut -d *\" *\" -f1$")
            set(command "${CMAKE_MATCH_1}")
            list(APPEND options "-DMD5=ON")
        endif()
        if(command MATCHES "^cat (tests/data/fate/[^ ]+)$")
            # Written by another test.
            set(command "${CMAKE_COMMAND}" -E cat "${FFMPEG_BINARY_DIR}/${CMAKE_MATCH_1}")
        elseif(command MATCHES "^run(echo)? lib${NAME}/(tests/)?([A-Za-z0-9_]+) *(.*)$")
            set(target "${NAME}-test-${CMAKE_MATCH_3}")
            set(arguments "${CMAKE_MATCH_4}")
            if(NOT TARGET ${target})
                # Depends on something that is disabled.
                continue()
            endif()
            # RunFate.cmake turns these back into empty arguments.
            string(REGEX REPLACE "(^| )\"\"" "\\1\\\\\"\\\\\"" arguments "${arguments}")
            separate_arguments(arguments UNIX_COMMAND "${arguments}")
            set(command ${CMAKE_CROSSCOMPILING_EMULATOR} "$<TARGET_FILE:${target}>" ${arguments})
        else()
            message(VERBOSE "The command of ${test} is not supported: ${command}")
            continue()
        endif()

        ffmpeg_fate_get(reference ${test} REF)
        ffmpeg_fate_get(comparison ${test} CMP)
        if("${reference}" STREQUAL "/dev/null")
            # Does not exist on all systems.
            file(TOUCH "${outputs}/empty")
            list(APPEND options "-DREFERENCE=${outputs}/empty")
        elseif("${comparison}" STREQUAL "")
            if("${reference}" STREQUAL "")
                set(reference "${FFMPEG_SOURCE_DIR}/tests/ref/fate/${name}")
            endif()
            list(APPEND options "-DREFERENCE=${reference}")
        elseif(NOT "${comparison}" STREQUAL "null")
            message(WARNING "The comparison of ${test} is not supported: ${comparison}")
            continue()
        endif()

        add_test(NAME ${test}
            COMMAND "${CMAKE_COMMAND}" "-DOUTPUT=${outputs}/${name}" ${options}
                -P "${FFMPEG_SOURCE_DIR}/cmake/scripts/RunFate.cmake"
                -- ${command}
            WORKING_DIRECTORY "${FFMPEG_BINARY_DIR}"
        )
        set_tests_properties(${test} PROPERTIES LABELS "fate;lib${NAME}")
        list(APPEND added ${test})
    endforeach()

    foreach(test IN LISTS added)
        ffmpeg_fate_get_dependencies(dependencies ${test})
        foreach(dependency IN LISTS dependencies)
            if("${dependency}" IN_LIST added)
                set_property(TEST ${test} APPEND PROPERTY DEPENDS ${dependency})
            endif()
        endforeach()
    endforeach()
endfunction()

# ffmpeg_add_library(<name> [<file>...])
# Creates the targets <name>-static and/or <name>-shared, and FFmpeg::<name> as
# an alias for the preferred one of these. Shared libraries take precedence.
# The files are those in tests/fate with tests for it, next to lib<name>.mak.
function(ffmpeg_add_library NAME)
    set(dir "${FFMPEG_SOURCE_DIR}/lib${NAME}")

    ffmpeg_read_makefile(MK "${dir}/Makefile")
    if(EXISTS "${dir}/${FFMPEG_ARCH}/Makefile")
        ffmpeg_read_makefile(MK "${dir}/${FFMPEG_ARCH}/Makefile")
    endif()
    # As INTRINSICS in the Makefile, such as neon.
    ffmpeg_get_list(intrinsics INTRINSICS_LIST)
    foreach(name IN LISTS intrinsics)
        ffmpeg_enabled(enabled ${name})
        string(REGEX REPLACE "^intrinsics_" "" subdir "${name}")
        if(enabled AND EXISTS "${dir}/${subdir}/Makefile")
            ffmpeg_read_makefile(MK "${dir}/${subdir}/Makefile")
        endif()
    endforeach()
    ffmpeg_read_makefile(MK "${FFMPEG_SOURCE_DIR}/ffbuild/arch.mak")

    ffmpeg_make_list(MK objects OBJS)
    ffmpeg_make_list(MK static_objects STLIBOBJS)
    ffmpeg_make_list(MK shared_objects SHLIBOBJS)
    ffmpeg_make_list(MK headers HEADERS)
    ffmpeg_make_list(MK tests TESTPROGS)
    list(TRANSFORM tests PREPEND "tests/")
    ffmpeg_make_list(MK development DEVPROGS)
    list(APPEND tests ${development})
    _ffmpeg_objects_to_sources(sources "${dir}" ${objects})
    _ffmpeg_objects_to_sources(static_sources "${dir}" ${static_objects})
    _ffmpeg_read_version(version ${NAME})
    # Components have their own dependencies on top of those of the library.
    set(components "")
    string(TOUPPER "${NAME}_COMPONENTS_LIST" list)
    get_property(known GLOBAL PROPERTY "FFMPEG_LIST_${list}" SET)
    if(known)
        ffmpeg_get_list(all ${list})
        foreach(component IN LISTS all)
            ffmpeg_enabled(enabled ${component})
            if(enabled)
                list(APPEND components ${component})
            endif()
        endforeach()
    endif()
    ffmpeg_get_extralibs(libraries ${NAME} ${components})


    # Other libraries of FFmpeg that this one uses.
    ffmpeg_get_library_deps(dependencies ${NAME})
    set(requires "")
    foreach(entry IN LISTS dependencies)
        _ffmpeg_read_version(dependency_version ${entry})
        list(APPEND requires "lib${entry} >= ${dependency_version}")
    endforeach()
    list(JOIN requires ", " requires)
    set(static_dependencies ${dependencies})
    list(TRANSFORM static_dependencies APPEND "-static")
    set(shared_dependencies ${dependencies})
    list(TRANSFORM shared_dependencies APPEND "-shared")

    ffmpeg_enabled(shared shared)
    ffmpeg_enabled(static static)
    if(NOT (shared OR static))
        message(FATAL_ERROR "Both static and shared libraries are disabled.")
    endif()

    # Both kinds of libraries share the same object files, just as upstream.
    add_library(${NAME}-objects OBJECT ${sources})
    ffmpeg_target_defaults(${NAME}-objects)
    foreach(dependency IN LISTS dependencies)
        # Only for the include directories of external libraries, and ordering.
        add_dependencies(${NAME}-objects ${dependency}-objects)
    endforeach()
    # Some of the assembly includes files relative to itself.
    if(FFMPEG_ARCH STREQUAL "x86")
        target_include_directories(${NAME}-objects PRIVATE "${dir}/x86")
    endif()

    # Test programs use internal functions, and need the static library.
    if(static OR FFMPEG_TESTS)
        add_library(${NAME}-static STATIC "$<TARGET_OBJECTS:${NAME}-objects>" ${static_sources})
        ffmpeg_target_defaults(${NAME}-static)
        if(FFMPEG_ARCH STREQUAL "x86")
            target_include_directories(${NAME}-static PRIVATE "${dir}/x86")
        endif()
        target_link_libraries(${NAME}-static INTERFACE ${static_dependencies} ${libraries})
        set_target_properties(${NAME}-static PROPERTIES OUTPUT_NAME "${NAME}" LINKER_LANGUAGE C)
        if(WIN32 AND shared AND NOT MINGW)
            # Would have the same name as the import library.
            set_target_properties(${NAME}-static PROPERTIES OUTPUT_NAME "${NAME}-static")
        endif()
        if(static)
            _ffmpeg_library_usage(${NAME}-static)
            add_library(FFmpeg::${NAME}-static ALIAS ${NAME}-static)
        endif()
    endif()

    if(shared)
        _ffmpeg_objects_to_sources(shared_sources "${dir}" ${shared_objects})
        add_library(${NAME}-shared SHARED "$<TARGET_OBJECTS:${NAME}-objects>" ${shared_sources})
        ffmpeg_target_defaults(${NAME}-shared)
        target_link_libraries(${NAME}-shared PUBLIC ${shared_dependencies} PRIVATE ${libraries})
        set_target_properties(${NAME}-shared PROPERTIES OUTPUT_NAME "${NAME}" LINKER_LANGUAGE C)
        if(WIN32)
            # The programs have to find them in their own directory.
            set_target_properties(${NAME}-shared PROPERTIES
                RUNTIME_OUTPUT_NAME "${NAME}-${version_MAJOR}"
                RUNTIME_OUTPUT_DIRECTORY "${FFMPEG_BINARY_DIR}"
                PDB_OUTPUT_DIRECTORY "${FFMPEG_BINARY_DIR}"
                PREFIX ""
            )
        else()
            set_target_properties(${NAME}-shared PROPERTIES VERSION "${version}" SOVERSION "${version_MAJOR}")
            if(APPLE)
                # Finds the other libraries in the same directory.
                set(origin "@loader_path")
                if(FFMPEG_FRAMEWORKS)
                    set(origin "@loader_path/../../..")
                    # Has to have the same name as the directory in the includes.
                    set_target_properties(${NAME}-shared PROPERTIES
                        OUTPUT_NAME "lib${NAME}"
                        FRAMEWORK ON
                        FRAMEWORK_VERSION "${version_MAJOR}"
                        MACOSX_FRAMEWORK_IDENTIFIER "org.ffmpeg.lib${NAME}"
                        MACOSX_FRAMEWORK_BUNDLE_VERSION "${version}"
                        MACOSX_FRAMEWORK_SHORT_VERSION_STRING "${version}"
                    )
                endif()
                set_target_properties(${NAME}-shared PROPERTIES
                    INSTALL_RPATH "${origin}"
                    MACHO_CURRENT_VERSION "${version}"
                    MACHO_COMPATIBILITY_VERSION "${version_MAJOR}"
                )
            else()
                set_target_properties(${NAME}-shared PROPERTIES INSTALL_RPATH "\$ORIGIN")
                target_link_options(${NAME}-shared PRIVATE
                    "LINKER:-Bsymbolic" "LINKER:--as-needed" "LINKER:-z,noexecstack"
                )
            endif()
        endif()
        _ffmpeg_export_symbols(${NAME}-shared ${NAME} ${version_MAJOR})
        _ffmpeg_library_usage(${NAME}-shared)
        if(FFMPEG_SEPARATE_DEBUG)
            if(WIN32)
                set(destination "${CMAKE_INSTALL_BINDIR}")
            elseif(FFMPEG_FRAMEWORKS)
                set(destination "${FFMPEG_INSTALL_FRAMEWORKDIR}")
            else()
                set(destination "${CMAKE_INSTALL_LIBDIR}")
            endif()
            ffmpeg_separate_debug(${NAME}-shared "${destination}")
        endif()
        add_library(FFmpeg::${NAME}-shared ALIAS ${NAME}-shared)
        add_library(FFmpeg::${NAME} ALIAS ${NAME}-shared)
    else()
        add_library(FFmpeg::${NAME} ALIAS ${NAME}-static)
    endif()

    list(TRANSFORM headers PREPEND "${dir}/")
    if(NAME STREQUAL "avutil")
        list(APPEND headers
            "${FFMPEG_BINARY_DIR}/libavutil/avconfig.h"
            "${FFMPEG_BINARY_DIR}/libavutil/ffversion.h"
        )
    endif()
    if(shared AND FFMPEG_FRAMEWORKS)
        # With Ninja, headers are only copied before a file of the same target is
        # compiled, but all of them can be part of the object library.
        set(source "${CMAKE_CURRENT_BINARY_DIR}/framework.c")
        _ffmpeg_write_if_different("${source}" "typedef int ffmpeg_framework;\n")
        target_sources(${NAME}-shared PRIVATE ${headers} "${source}")
        set_target_properties(${NAME}-shared PROPERTIES PUBLIC_HEADER "${headers}")
    endif()
    if(static OR NOT FFMPEG_FRAMEWORKS)
        install(FILES ${headers} DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/lib${NAME}" COMPONENT Development)
    endif()
    _ffmpeg_write_pkgconfig(${NAME} "${MK_DESC}" "${version}" "${requires}" ${libraries})

    if(FFMPEG_TESTS)
        foreach(path IN LISTS tests)
            get_filename_component(test "${path}" NAME)
            set(target "${NAME}-test-${test}")
            add_executable(${target} "${dir}/${path}.c")
            ffmpeg_target_defaults(${target})
            target_link_libraries(${target} PRIVATE ${NAME}-static)
            set_target_properties(${target} PROPERTIES
                OUTPUT_NAME "${test}"
                RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/tests"
            )
        endforeach()
        _ffmpeg_add_fate(${NAME} ${ARGN})
    endif()
endfunction()
