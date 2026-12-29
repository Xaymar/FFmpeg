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

# Feature state, equivalent to the enable/disable logic of configure.
#
# Every feature (CONFIG_*, HAVE_* and ARCH_*) has a state of "yes", "no" or
# unset, and is identified by the name that configure uses for it. The names
# and the dependencies between them are read from configure itself, so that
# they never have to be maintained twice.

include_guard(GLOBAL)

# ffmpeg_load_configure(<path>)
# Reads all the "NAME_LIST" and "name_deps" style variables from configure.
function(ffmpeg_load_configure PATH)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${PATH}")
    file(READ "${PATH}" content)

    # These characters have a special meaning in CMake lists.
    string(REPLACE ";" " " content "${content}")
    string(REPLACE "[" " " content "${content}")
    string(REPLACE "]" " " content "${content}")

    # LISTS="...": resolved lazily by ffmpeg_get_list().
    string(REGEX MATCHALL "\n[A-Z][A-Z0-9_]*=\"[^\"]*\"" matches "${content}")
    foreach(match IN LISTS matches)
        string(REGEX MATCH "^\n([A-Z0-9_]+)=\"([^\"]*)\"$" _ "${match}")
        set_property(GLOBAL PROPERTY "FFMPEG_LIST_${CMAKE_MATCH_1}" "${CMAKE_MATCH_2}")
    endforeach()

    # feature_deps="..."
    set(kinds "deps_any|deps|conflict|select|suggest|if_any|if|extralibs")
    string(REGEX MATCHALL "\n[A-Za-z0-9_]+_(${kinds})=\"[^\"\n]*\"" matches "${content}")
    foreach(match IN LISTS matches)
        string(REGEX MATCH "^\n([A-Za-z0-9_]+)_(${kinds})=\"([^\"]*)\"$" _ "${match}")
        set(property "FFMPEG_${CMAKE_MATCH_2}_${CMAKE_MATCH_1}")
        string(REGEX MATCHALL "[!$]?[A-Za-z0-9_]+" entries "${CMAKE_MATCH_3}")
        set(value "")
        foreach(entry IN LISTS entries)
            if(entry MATCHES "^\\$([A-Z0-9_]+)$")
                ffmpeg_get_list(entry "${CMAKE_MATCH_1}")
            endif()
            list(APPEND value ${entry})
        endforeach()
        set_property(GLOBAL PROPERTY "${property}" "${value}")
    endforeach()

    # The dependencies between the x86 extensions are generated in a loop, that
    # chains the external and inline variants the same way as the extensions.
    ffmpeg_get_list(names ARCH_EXT_LIST_X86_SIMD)
    list(REMOVE_ITEM names mmx)
    foreach(name IN LISTS names)
        get_property(deps GLOBAL PROPERTY "FFMPEG_deps_${name}")
        foreach(kind IN ITEMS external inline)
            set_property(GLOBAL PROPERTY "FFMPEG_deps_${name}_${kind}" "${deps}_${kind}")
        endforeach()
        set_property(GLOBAL PROPERTY "FFMPEG_suggest_${name}" "${name}_external" "${name}_inline")
    endforeach()
endfunction()

# ffmpeg_get_list(<out> <LIST>)
# Expands a list from configure to a CMake list.
function(ffmpeg_get_list OUT NAME)
    get_property(known GLOBAL PROPERTY "FFMPEG_LIST_${NAME}" SET)
    if(NOT known)
        message(FATAL_ERROR "configure no longer contains the list ${NAME}.")
    endif()
    get_property(value GLOBAL PROPERTY "FFMPEG_LIST_${NAME}")

    set(result "")
    string(REGEX MATCHALL "\\$\\([^)]*\\)|[^ \t\r\n]+" items "${value}")
    foreach(item IN LISTS items)
        if(item MATCHES "^\\$\\(add_suffix +([a-z_]+) +\\$([A-Z0-9_]+)\\)$")
            set(suffix "${CMAKE_MATCH_1}")
            ffmpeg_get_list(nested "${CMAKE_MATCH_2}")
            list(TRANSFORM nested APPEND "${suffix}")
            list(APPEND result ${nested})
        elseif(item MATCHES "^\\$([A-Z0-9_]+)$")
            ffmpeg_get_list(nested "${CMAKE_MATCH_1}")
            list(APPEND result ${nested})
        elseif(item MATCHES "^[A-Za-z0-9_]+$")
            list(APPEND result "${item}")
        else()
            message(FATAL_ERROR "Unable to parse '${item}' in the list ${NAME} from configure.")
        endif()
    endforeach()
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()

function(ffmpeg_enable)
    foreach(name IN LISTS ARGN)
        set_property(GLOBAL PROPERTY "FFMPEG_STATE_${name}" "yes")
    endforeach()
endfunction()

function(ffmpeg_disable)
    foreach(name IN LISTS ARGN)
        set_property(GLOBAL PROPERTY "FFMPEG_STATE_${name}" "no")
    endforeach()
endfunction()

# Enables features unless there already is a decision on them.
function(ffmpeg_enable_weak)
    foreach(name IN LISTS ARGN)
        get_property(state GLOBAL PROPERTY "FFMPEG_STATE_${name}")
        if("${state}" STREQUAL "")
            set_property(GLOBAL PROPERTY "FFMPEG_STATE_${name}" "yes")
        endif()
    endforeach()
endfunction()

# ffmpeg_set(<name> <bool>)
function(ffmpeg_set NAME VALUE)
    if(VALUE)
        ffmpeg_enable("${NAME}")
    else()
        ffmpeg_disable("${NAME}")
    endif()
endfunction()

# ffmpeg_enabled(<out> <name>)
# "!name" is true if the feature is not enabled.
function(ffmpeg_enabled OUT NAME)
    string(REGEX REPLACE "^!" "" name "${NAME}")
    get_property(state GLOBAL PROPERTY "FFMPEG_STATE_${name}")
    set(result FALSE)
    if("${state}" STREQUAL "yes")
        set(result TRUE)
    endif()
    if(NOT "${name}" STREQUAL "${NAME}")
        if(result)
            set(result FALSE)
        else()
            set(result TRUE)
        endif()
    endif()
    set(${OUT} ${result} PARENT_SCOPE)
endfunction()

# ffmpeg_disabled(<out> <name>)
# Only true if the feature was explicitly disabled, not if it is undecided.
function(ffmpeg_disabled OUT NAME)
    get_property(state GLOBAL PROPERTY "FFMPEG_STATE_${NAME}")
    if("${state}" STREQUAL "no")
        set(${OUT} TRUE PARENT_SCOPE)
    else()
        set(${OUT} FALSE PARENT_SCOPE)
    endif()
endfunction()

# ffmpeg_requested(<out> <name>)
# True if the user asked for this feature with ENABLE_<NAME>.
function(ffmpeg_requested OUT NAME)
    get_property(requested GLOBAL PROPERTY "FFMPEG_REQUESTED_${NAME}")
    if(requested)
        set(${OUT} TRUE PARENT_SCOPE)
    else()
        set(${OUT} FALSE PARENT_SCOPE)
    endif()
endfunction()

# ffmpeg_apply_user_options(<name>...)
# Applies the ENABLE_<NAME> and DISABLE_<NAME> variables to the features.
function(ffmpeg_apply_user_options)
    set(known "")
    foreach(name IN LISTS ARGN)
        string(TOUPPER "${name}" upper)
        list(APPEND known "ENABLE_${upper}" "DISABLE_${upper}")

        set(enable "")
        if((DEFINED ENABLE_${upper}) AND (NOT "${ENABLE_${upper}}" STREQUAL ""))
            set(enable "${ENABLE_${upper}}")
        endif()
        if((DEFINED DISABLE_${upper}) AND (NOT "${DISABLE_${upper}}" STREQUAL ""))
            if(NOT "${enable}" STREQUAL "")
                if((enable AND DISABLE_${upper}) OR (NOT enable AND NOT DISABLE_${upper}))
                    message(FATAL_ERROR "ENABLE_${upper} and DISABLE_${upper} contradict each other.")
                endif()
            elseif(DISABLE_${upper})
                set(enable OFF)
            else()
                set(enable ON)
            endif()
        endif()

        if(NOT "${enable}" STREQUAL "")
            ffmpeg_set("${name}" "${enable}")
            if(enable)
                set_property(GLOBAL PROPERTY "FFMPEG_REQUESTED_${name}" TRUE)
                set_property(GLOBAL APPEND PROPERTY FFMPEG_CONFIGURATION "ENABLE_${upper}")
            else()
                set_property(GLOBAL APPEND PROPERTY FFMPEG_CONFIGURATION "DISABLE_${upper}")
            endif()
        endif()
    endforeach()

    # Typos would otherwise go unnoticed. Other projects may use the same
    # prefixes for their own variables, so this only applies to us.
    if(FFMPEG_IS_TOP_LEVEL)
        get_property(cached DIRECTORY PROPERTY CACHE_VARIABLES)
        list(FILTER cached INCLUDE REGEX "^(ENABLE|DISABLE)_")
        list(REMOVE_ITEM cached ${known})
        if(cached)
            list(JOIN cached ", " cached)
            message(FATAL_ERROR "Unknown options: ${cached}")
        endif()
    endif()
endfunction()

function(_ffmpeg_disable_with_reason NAME REASON)
    ffmpeg_disable("${NAME}")
    ffmpeg_requested(requested "${NAME}")
    if(requested)
        message(FATAL_ERROR "${NAME} was requested, but ${REASON}")
    endif()
endfunction()

function(_ffmpeg_enable_deep_weak)
    foreach(name IN LISTS ARGN)
        ffmpeg_disabled(disabled "${name}")
        if(disabled)
            continue()
        endif()
        foreach(kind IN ITEMS select suggest)
            get_property(nested GLOBAL PROPERTY "FFMPEG_${kind}_${name}")
            foreach(entry IN LISTS nested)
                # Entries that were visited before are already enabled.
                ffmpeg_enabled(enabled "${entry}")
                if(NOT enabled)
                    _ffmpeg_enable_deep_weak("${entry}")
                endif()
            endforeach()
        endforeach()
        ffmpeg_enable_weak("${name}")
    endforeach()
endfunction()

# ffmpeg_check_deps(<name>...)
# Resolves the dependencies between features, see check_deps() in configure.
function(ffmpeg_check_deps)
    foreach(name IN LISTS ARGN)
        get_property(progress GLOBAL PROPERTY "FFMPEG_CHECKING_${name}")
        if("${progress}" STREQUAL "done")
            continue()
        elseif("${progress}" STREQUAL "inprogress")
            message(FATAL_ERROR "Circular dependency for ${name}.")
        endif()

        set(all "")
        foreach(kind IN ITEMS deps deps_any conflict select suggest if if_any)
            get_property(dep_${kind} GLOBAL PROPERTY "FFMPEG_${kind}_${name}")
            list(APPEND all ${dep_${kind}})
        endforeach()

        if(NOT "${all}" STREQUAL "")
            set_property(GLOBAL PROPERTY "FFMPEG_CHECKING_${name}" "inprogress")
            ffmpeg_check_deps(${all})

            foreach(kind IN ITEMS if if_any deps deps_any conflict select)
                set(any_enabled FALSE)
                set(any_disabled FALSE)
                set(all_enabled TRUE)
                set(all_disabled TRUE)
                foreach(entry IN LISTS dep_${kind})
                    ffmpeg_enabled(enabled "${entry}")
                    ffmpeg_disabled(disabled "${entry}")
                    if(enabled)
                        set(any_enabled TRUE)
                    else()
                        set(all_enabled FALSE)
                    endif()
                    if(disabled)
                        set(any_disabled TRUE)
                    endif()
                    if(enabled)
                        set(all_disabled FALSE)
                    endif()
                endforeach()
                if("${dep_${kind}}" STREQUAL "")
                    continue()
                endif()
                list(JOIN dep_${kind} " " text)

                if((kind STREQUAL "if") AND all_enabled)
                    ffmpeg_enable_weak("${name}")
                elseif((kind STREQUAL "if_any") AND any_enabled)
                    ffmpeg_enable_weak("${name}")
                elseif((kind STREQUAL "deps") AND NOT all_enabled)
                    _ffmpeg_disable_with_reason("${name}" "not all dependencies are satisfied: ${text}")
                elseif((kind STREQUAL "deps_any") AND NOT any_enabled)
                    _ffmpeg_disable_with_reason("${name}" "not any dependency is satisfied: ${text}")
                elseif((kind STREQUAL "conflict") AND NOT all_disabled)
                    _ffmpeg_disable_with_reason("${name}" "some conflicting dependencies are enabled: ${text}")
                elseif((kind STREQUAL "select") AND any_disabled)
                    _ffmpeg_disable_with_reason("${name}" "some selected dependency is unsatisfied: ${text}")
                endif()
            endforeach()

            ffmpeg_enabled(enabled "${name}")
            if(enabled)
                _ffmpeg_enable_deep_weak(${dep_select} ${dep_suggest})
            endif()
        endif()

        set_property(GLOBAL PROPERTY "FFMPEG_CHECKING_${name}" "done")
    endforeach()
endfunction()

# ffmpeg_set_extralibs(<name> <library>...)
# Libraries that have to be linked by everything that depends on a feature.
function(ffmpeg_set_extralibs NAME)
    set_property(GLOBAL PROPERTY "FFMPEG_LINK_${NAME}" "${ARGN}")
endfunction()

# ffmpeg_get_extralibs(<out> <name>)
# Collects the libraries needed for a feature and its dependencies.
function(ffmpeg_get_extralibs OUT NAME)
    ffmpeg_get_list(libraries LIBRARY_LIST)
    set(result "")
    set(visited "")
    set(pending "${NAME}")
    while(pending)
        list(POP_FRONT pending name)
        if("${name}" IN_LIST visited)
            continue()
        endif()
        list(APPEND visited "${name}")

        get_property(link GLOBAL PROPERTY "FFMPEG_LINK_${name}")
        list(APPEND result ${link})

        foreach(kind IN ITEMS deps deps_any select suggest)
            get_property(entries GLOBAL PROPERTY "FFMPEG_${kind}_${name}")
            foreach(entry IN LISTS entries)
                ffmpeg_enabled(enabled "${entry}")
                if(enabled AND NOT ("${entry}" IN_LIST libraries))
                    list(APPEND pending "${entry}")
                endif()
            endforeach()
        endforeach()

        # name_extralibs="other_extralibs", these are independent of the state.
        get_property(entries GLOBAL PROPERTY "FFMPEG_extralibs_${name}")
        foreach(entry IN LISTS entries)
            if(entry MATCHES "^(.+)_extralibs$")
                list(APPEND pending "${CMAKE_MATCH_1}")
            endif()
        endforeach()
    endwhile()
    list(REMOVE_DUPLICATES result)
    set(${OUT} "${result}" PARENT_SCOPE)
endfunction()
