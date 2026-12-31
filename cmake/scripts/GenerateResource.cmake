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

# Turns a file into C code, the same way as the rules for %.html.c and %.css.c in
# ffbuild/common.mak, but without a program that has to be built for the host.
#
# cmake -DINPUT=<file> -DOUTPUT=<file> -P GenerateResource.cmake

get_filename_component(name "${INPUT}" NAME)
string(REPLACE "." "_" name "${name}")

if(INPUT MATCHES "\\.css$")
    # Remove comments and whitespace.
    file(READ "${INPUT}" text)
    string(REGEX REPLACE "/\\*[^\n]*\\*/" "" text "${text}")
    string(REGEX REPLACE "[\r\n ]+" " " text "${text}")
    string(REGEX REPLACE "^ | $" "" text "${text}")
    file(WRITE "${OUTPUT}.min" "${text}")
    set(INPUT "${OUTPUT}.min")
endif()

file(READ "${INPUT}" data HEX)
string(LENGTH "${data}" length)
math(EXPR length "${length} / 2")
string(REGEX REPLACE "(..)" "0x\\1, " data "${data}")
file(WRITE "${OUTPUT}" "const unsigned char ff_${name}_data[] = { ${data}0x00 };
const unsigned int ff_${name}_len = ${length};
")
