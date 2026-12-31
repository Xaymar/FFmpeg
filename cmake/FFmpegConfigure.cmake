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

# Detects everything about the system and toolchain that configure would.
#
# The order and the names of the checks follow configure, so that changes to it
# are easy to carry over. Checks for platforms that are not supported by the
# CMake build are left out.

include_guard(GLOBAL)

include(FFmpegState)
include(FFmpegChecks)
include(FFmpegDependencies)

# Flags for all of FFmpeg, set up by ffmpeg_configure().
set(FFMPEG_INCLUDE_DIRECTORIES "")
set(FFMPEG_C_FLAGS "")
set(FFMPEG_WARNING_FLAGS "")

macro(_ffmpeg_configure_platform)
    # Architecture
    set(_ffmpeg_processor "${CMAKE_SYSTEM_PROCESSOR}")
    if(APPLE AND CMAKE_OSX_ARCHITECTURES)
        list(LENGTH CMAKE_OSX_ARCHITECTURES _ffmpeg_count)
        if(_ffmpeg_count GREATER 1)
            message(FATAL_ERROR "Universal binaries are not supported, build each architecture on its own.")
        endif()
        set(_ffmpeg_processor "${CMAKE_OSX_ARCHITECTURES}")
    elseif(CMAKE_C_COMPILER_ARCHITECTURE_ID)
        # Only available for compilers that target the MSVC ABI. Reports the
        # actual target, unlike CMAKE_SYSTEM_PROCESSOR which is the host.
        set(_ffmpeg_processor "${CMAKE_C_COMPILER_ARCHITECTURE_ID}")
    endif()
    string(TOLOWER "${_ffmpeg_processor}" _ffmpeg_processor)
    if(NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
        message(FATAL_ERROR "Only 64-bit targets are supported.")
    elseif(_ffmpeg_processor MATCHES "^(x86_64|amd64|x64)$")
        set(FFMPEG_ARCH "x86")
        ffmpeg_enable(x86 x86_64)
    elseif(_ffmpeg_processor MATCHES "^(aarch64|arm64)$")
        set(FFMPEG_ARCH "aarch64")
        ffmpeg_enable(aarch64)
    else()
        message(FATAL_ERROR "Unsupported architecture '${_ffmpeg_processor}', only x86-64 and arm64 are supported.")
    endif()

    # System
    set(FFMPEG_EXTERN_PREFIX "")
    if(WIN32)
        ffmpeg_enable(dos_paths)
        if(MINGW)
            set(FFMPEG_TARGET_OS "mingw32")
        else()
            set(FFMPEG_TARGET_OS "win32")
        endif()
        list(APPEND FFMPEG_DEFINITIONS WIN32_LEAN_AND_MEAN)
    elseif(APPLE)
        set(FFMPEG_TARGET_OS "darwin")
        set(FFMPEG_EXTERN_PREFIX "_")
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        set(FFMPEG_TARGET_OS "linux")
        ffmpeg_enable(section_data_rel_ro)
        if(FFMPEG_ARCH STREQUAL "aarch64")
            ffmpeg_enable_weak(linux_perf)
        endif()
    else()
        message(FATAL_ERROR "Unsupported system '${CMAKE_SYSTEM_NAME}'.")
    endif()

    # Compiler
    if(CMAKE_C_COMPILER_ID STREQUAL "GNU")
        ffmpeg_enable(gcc)
    elseif(CMAKE_C_COMPILER_ID MATCHES "Clang")
        ffmpeg_enable(clang)
    elseif(CMAKE_C_COMPILER_ID STREQUAL "MSVC")
        ffmpeg_enable(msvc)
    else()
        message(FATAL_ERROR "Unsupported compiler '${CMAKE_C_COMPILER_ID}'.")
    endif()
endmacro()

# Everything that is enabled by default, unless the user decided otherwise.
function(_ffmpeg_configure_defaults)
    ffmpeg_enable_weak(asm autodetect inline_asm x86asm symver)
    ffmpeg_enable(optimizations)

    ffmpeg_get_list(names ARCH_EXT_LIST)
    ffmpeg_enable_weak(${names})

    ffmpeg_get_list(names LIBRARY_LIST)
    ffmpeg_enable_weak(${names})

    # Other projects only need the libraries. The ones that were asked for are
    # enabled already.
    if(FFMPEG_IS_TOP_LEVEL)
        ffmpeg_get_list(names PROGRAM_LIST)
        ffmpeg_enable_weak(${names})
    endif()
    ffmpeg_requested(ffplay ffplay)
    if(ffplay)
        ffmpeg_enable_weak(sdl2)
    endif()

    ffmpeg_enable_weak(
        iamf
        large_tests
        runtime_cpudetect
        safe_bitstream_reader
        swscale_alpha
        unstable
        valgrind_backtrace
        faan faandct faanidct
    )

    # Selected by several filters in configure. This is part of the public API
    # of libavutil, so do not make it depend on which filters are enabled.
    ffmpeg_enable_weak(pixelutils)

    # The usual CMake option acts as the default for our own.
    if(BUILD_SHARED_LIBS)
        ffmpeg_enable_weak(shared)
        ffmpeg_requested(static static)
        if(NOT static)
            ffmpeg_disable(static)
        endif()
    else()
        ffmpeg_enable_weak(static)
    endif()

    # Static libraries follow the usual CMake variable.
    ffmpeg_enabled(shared shared)
    if(shared OR CMAKE_POSITION_INDEPENDENT_CODE)
        ffmpeg_enable_weak(pic)
    endif()

    # Libraries that are part of the system. The checks for these decide if they are actually available.
    ffmpeg_enabled(autodetect autodetect)
    if(autodetect)
        if(WIN32)
            ffmpeg_enable_weak(d3d11va d3d12va dxva2 mediafoundation schannel)
        elseif(APPLE)
            ffmpeg_enable_weak(appkit audiotoolbox avfoundation coreimage securetransport videotoolbox)
        endif()
    endif()
endfunction()

function(_ffmpeg_unsupported)
    foreach(name IN LISTS ARGN)
        ffmpeg_requested(requested "${name}")
        if(requested)
            message(FATAL_ERROR "${name} was requested, but is not supported by the CMake build yet.")
        endif()
        ffmpeg_disable("${name}")
    endforeach()
endfunction()

# Components are the codecs, parsers and so on of the libraries. All of them are
# enabled unless DISABLE_EVERYTHING or DISABLE_<GROUP> is set, such as
# DISABLE_DECODERS. ENABLE_<NAME>_<TYPE>, such as ENABLE_H264_DECODER, enables
# a single one.
function(_ffmpeg_configure_components)
    ffmpeg_disabled(nothing everything)
    set_property(GLOBAL PROPERTY FFMPEG_STATE_everything "")

    ffmpeg_get_list(groups COMPONENT_LIST)
    foreach(group IN LISTS groups)
        ffmpeg_disabled(disabled ${group})
        ffmpeg_enabled(enabled ${group})
        # The state of the group itself is derived from its components.
        set_property(GLOBAL PROPERTY "FFMPEG_STATE_${group}" "")

        string(TOUPPER "${group}" upper)
        string(REGEX REPLACE "S$" "_LIST" upper "${upper}")
        ffmpeg_get_list(components ${upper})
        # See "_if_any" in configure.
        set_property(GLOBAL PROPERTY "FFMPEG_if_any_${group}" "${components}")
        if(NOT (disabled OR (nothing AND NOT enabled)))
            ffmpeg_enable_weak(${components})
        endif()
    endforeach()
    ffmpeg_enable_weak(frame_thread_encoder)
endfunction()

# Components of libraries that are not being built are disabled, see
# disable_components() in configure.
function(_ffmpeg_configure_library_components)
    ffmpeg_get_list(libraries LIBRARY_LIST)
    ffmpeg_check_deps(${libraries})
    foreach(library IN LISTS libraries)
        ffmpeg_enabled(enabled ${library})
        string(TOUPPER "${library}_COMPONENTS" list)
        get_property(known GLOBAL PROPERTY "FFMPEG_LIST_${list}" SET)
        if(enabled OR NOT known)
            continue()
        endif()
        ffmpeg_get_list(groups ${list})
        foreach(group IN LISTS groups)
            string(TOUPPER "${group}" upper)
            string(REGEX REPLACE "S$" "_LIST" upper "${upper}")
            ffmpeg_get_list(components ${upper})
            foreach(component IN LISTS components)
                _ffmpeg_disable_with_reason(${component} "lib${library} is not being built.")
            endforeach()
        endforeach()
    endforeach()
endfunction()

macro(_ffmpeg_configure_libc)
    list(APPEND FFMPEG_DEFINITIONS _ISOC11_SOURCE _FILE_OFFSET_BITS=64 _LARGEFILE_SOURCE)

    if(MINGW)
        ffmpeg_test_condition(_ffmpeg_result crtdefs.h "defined(_UCRT)")
        if(NOT _ffmpeg_result)
            ffmpeg_enable(libc_msvcrt)
            list(APPEND FFMPEG_DEFINITIONS __USE_MINGW_ANSI_STDIO=1)
        endif()
        list(APPEND FFMPEG_DEFINITIONS _POSIX_C_SOURCE=200112 _XOPEN_SOURCE=600)
        list(APPEND FFMPEG_C_FLAGS -U__STRICT_ANSI__)
    elseif(WIN32)
        list(APPEND FFMPEG_DEFINITIONS _USE_MATH_DEFINES _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS)
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        # glibc and musl both hide functions such as localtime_r otherwise.
        list(APPEND FFMPEG_DEFINITIONS _POSIX_C_SOURCE=200112 _XOPEN_SOURCE=600)
    endif()

    if(WIN32)
        ffmpeg_test_condition(_ffmpeg_result windows.h "!defined(_WIN32_WINNT) || _WIN32_WINNT < 0x0601")
        if(_ffmpeg_result)
            list(APPEND FFMPEG_DEFINITIONS _WIN32_WINNT=0x0601)
        endif()
    endif()
endmacro()

function(_ffmpeg_configure_x86)
    ffmpeg_check_builtin(rdtsc intrin.h "__rdtsc()")
    ffmpeg_check_builtin(mm_empty mmintrin.h "_mm_empty()")

    ffmpeg_check_inline_asm(ebx_available "\"\"::\"b\"(0)")
    ffmpeg_check_inline_asm(x86_6regs "\"\" :: \"r\"(0), \"r\"(1), \"r\"(2), \"r\"(3), \"g\"(4) : \"%eax\", \"%edx\"")
    ffmpeg_check_inline_asm(x86_7regs "\"\" :: \"r\"(0), \"r\"(1), \"r\"(2), \"r\"(3), \"g\"(4), \"r\"(5) : \"%eax\", \"%edx\"")
    ffmpeg_check_inline_asm(xmm_clobbers "\"\":::\"%xmm0\"")
    ffmpeg_check_inline_asm(inline_asm_direct_symbol_refs "\"movl ${FFMPEG_EXTERN_PREFIX}test(%rip), %eax\"")

    foreach(entry IN ITEMS "ssse3|pabsw %xmm0, %xmm0" "mmxext|pmaxub %mm0, %mm1")
        string(REPLACE "|" ";" entry "${entry}")
        list(GET entry 0 name)
        list(GET entry 1 code)
        ffmpeg_enabled(enabled ${name})
        if(enabled)
            ffmpeg_check_inline_asm(${name}_inline "\"${code}\"")
        endif()
    endforeach()

    ffmpeg_enabled(x86asm x86asm)
    if(x86asm)
        # Unlike [5] as used by configure, this has no warning in nasm 3.
        ffmpeg_check_x86asm(x86asm "movbe ecx, [eax]")
        ffmpeg_enabled(x86asm x86asm)
        if(NOT x86asm)
            message(FATAL_ERROR "nasm '${CMAKE_ASM_NASM_COMPILER}' is too old or not working. Update it, or use DISABLE_X86ASM for a build without hand-optimized assembly.")
        endif()
        foreach(entry IN ITEMS
            "avx512|vmovdqa32 [eax]{k1}{z}, zmm0"
            "avx512icl|vpdpwssds zmm31{k1}{z}, zmm29, zmm28"
            "avx2|vextracti128 xmm0, ymm0, 0"
            "avxvnni|{vex} vpdpwssd ymm0, ymm1, ymm2"
            "xop|vpmacsdd xmm0, xmm1, xmm2, xmm3"
            "fma4|vfmaddps ymm0, ymm1, ymm2, ymm3"
            "avx|vpermilpd ymm0, ymm1, 0x72"
        )
            string(FIND "${entry}" "|" position)
            string(SUBSTRING "${entry}" 0 ${position} name)
            math(EXPR position "${position} + 1")
            string(SUBSTRING "${entry}" ${position} -1 code)
            ffmpeg_enabled(enabled ${name})
            if(enabled)
                ffmpeg_check_x86asm(${name}_external "${code}")
            endif()
        endforeach()
    endif()

    ffmpeg_check_cc(intrinsics_sse2 emmintrin.h "__m128i test = _mm_setzero_si128()")

    ffmpeg_enabled(avx avx_external)
    if(avx)
        ffmpeg_test_condition(result stddef.h "defined(__AVX__) && __AVX__")
        if(result)
            ffmpeg_enable(x86_sse2avx)
        endif()
    endif()
endfunction()

# See check_archext_name_insn() in configure.
function(_ffmpeg_check_archext NAME ARCHEXT INSTRUCTION)
    ffmpeg_enabled(enabled ${NAME})
    if(NOT enabled)
        return()
    endif()

    string(REPLACE "-" "_" directive "as_archext_${ARCHEXT}_directive")
    ffmpeg_check_inline_asm(${NAME}_inline "\"${INSTRUCTION} \\n\\t ${ARGN}\"")

    set(arch "")
    ffmpeg_enabled(enabled as_arch_directive)
    if(enabled)
        set(arch ".arch ${FFMPEG_AS_ARCH_LEVEL}")
    endif()

    set(extension ".arch_extension ${ARCHEXT}")
    ffmpeg_test_as(result "${arch}\n${extension}")
    if(result)
        ffmpeg_enable(${directive})
    else()
        set(extension "")
    endif()
    ffmpeg_check_as(${NAME} "${arch}\n${extension}\n${INSTRUCTION}\n${ARGN}")
endfunction()

function(_ffmpeg_configure_aarch64)
    ffmpeg_test_as(result ".macro m n, y:vararg=0\n\\n: .int \\y\n.endm\nm x")
    if(NOT result)
        message(FATAL_ERROR "'${CMAKE_ASM_COMPILER}' does not support GNU assembler syntax. Set CMAKE_ASM_COMPILER to a compiler that does, such as clang, or use DISABLE_ASM for a build without hand-optimized assembly.")
    endif()
    ffmpeg_check_as(as_func ".func test\n.endfunc")

    set(level "armv8-a")
    ffmpeg_check_as(as_arch_directive ".arch ${level}")
    ffmpeg_enabled(enabled as_arch_directive)
    if(enabled)
        foreach(entry IN ITEMS armv8.2-a armv8.4-a armv8.6-a)
            ffmpeg_test_as(result ".arch ${entry}")
            if(result)
                set(level "${entry}")
            endif()
        endforeach()
        ffmpeg_test_as(result ".arch ${level}+fp")
        if(result)
            string(APPEND level "+fp")
        endif()
    endif()
    set(FFMPEG_AS_ARCH_LEVEL "${level}")
    set(FFMPEG_AS_ARCH_LEVEL "${level}" PARENT_SCOPE)

    foreach(entry IN ITEMS "armv8|prfm   pldl1strm, [x0]" "neon|ext   v0.8B, v0.8B, v1.8B, #1")
        string(FIND "${entry}" "|" position)
        string(SUBSTRING "${entry}" 0 ${position} name)
        math(EXPR position "${position} + 1")
        string(SUBSTRING "${entry}" ${position} -1 code)
        ffmpeg_enabled(enabled ${name})
        if(enabled)
            ffmpeg_check_inline_asm(${name}_inline "\"${code}\"")
            ffmpeg_check_as(${name}_external "${code}")
            ffmpeg_enabled(inline ${name}_inline)
            ffmpeg_enabled(external ${name}_external)
            if(NOT (inline OR external))
                ffmpeg_disable(${name})
            endif()
        endif()
    endforeach()

    _ffmpeg_check_archext(arm_aes aes "aese  v0.16b, v1.16b")
    _ffmpeg_check_archext(arm_crc crc "crc32x w0, w0, x0")
    _ffmpeg_check_archext(pmull aes "pmull v0.1q, v0.1d, v0.1d")
    _ffmpeg_check_archext(eor3 sha3 "eor3 v0.16b, v1.16b, v2.16b, v3.16b")
    _ffmpeg_check_archext(dotprod dotprod "udot v0.4s, v0.16b, v0.16b")
    _ffmpeg_check_archext(i8mm i8mm "usdot v0.4s, v0.16b, v0.16b")
    _ffmpeg_check_archext(sve sve "whilelt p0.s, x0, x1")
    _ffmpeg_check_archext(sve2 sve2 "sqrdmulh z0.s, z0.s, z0.s")
    _ffmpeg_check_archext(sme sme "smstart" "cntb x0")
    _ffmpeg_check_archext(sme_i16i64 sme-i16i64 "smstart" "smopa za0.d, p0/m, p0/m, z0.h, z1.h")
    _ffmpeg_check_archext(sme2 sme2 "smstart" "sdot za.s[w10, 0], {z0.b-z3.b}, {z4.b-z7.b}")
endfunction()

# Checks if a socket can listen on the loopback interface, for the tests.
function(_ffmpeg_configure_loopback)
    ffmpeg_enabled(windows winsock2_h)
    if(windows)
        set(includes "#include <winsock2.h>")
        set(setup "WSADATA wsa;\n    if (WSAStartup(MAKEWORD(1, 1), &wsa))\n        return 1;")
    else()
        set(includes "#include <sys/types.h>\n#include <sys/socket.h>\n#include <netinet/in.h>")
        set(setup "")
    endif()
    ffmpeg_check_run(loopback "${includes}
int main(void)
{
    struct sockaddr_in a = { 0 };
    ${setup}
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int s = (int)socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0)
        return 1;
    if (bind(s, (const struct sockaddr *)&a, sizeof(a)) < 0 || listen(s, 1) < 0)
        return 1;
    return 0;
}" ${ARGN})
endfunction()

function(_ffmpeg_configure_network)
    ffmpeg_disabled(disabled network)
    if(disabled)
        return()
    endif()

    if(NOT WIN32)
        ffmpeg_check_func(getaddrinfo inet_aton)
        ffmpeg_check_type(netdb.h "struct addrinfo")
        ffmpeg_check_type(netinet/in.h "struct group_source_req" DEFINITIONS _BSD_SOURCE)
        ffmpeg_check_type(netinet/in.h "struct ip_mreq_source" DEFINITIONS _BSD_SOURCE)
        ffmpeg_check_type(netinet/in.h "struct ipv6_mreq" DEFINITIONS _DARWIN_C_SOURCE)
        ffmpeg_check_type(poll.h "struct pollfd")
        ffmpeg_check_type(netinet/sctp.h "struct sctp_event_subscribe")
        ffmpeg_check_struct(sys/socket.h "struct msghdr" msg_flags)
        ffmpeg_check_struct("sys/types.h;sys/socket.h" "struct sockaddr" sa_len)
        ffmpeg_check_type(netinet/in.h "struct sockaddr_in6")
        ffmpeg_check_type("sys/types.h;sys/socket.h" "struct sockaddr_storage")
        ffmpeg_check_type("sys/types.h;sys/socket.h" socklen_t)
        ffmpeg_check_headers(arpa/inet.h)
        ffmpeg_enabled(result arpa_inet_h)
        if(NOT result)
            _ffmpeg_disable_with_reason(network "the headers for it were not found.")
            return()
        endif()
        ffmpeg_check_func(closesocket)
        _ffmpeg_configure_loopback()
        return()
    endif()

    ffmpeg_check_headers(winsock2.h)
    ffmpeg_check_func_headers(winsock2.h closesocket LIBRARIES ws2_32)
    ffmpeg_enabled(result closesocket)
    if(NOT result)
        ffmpeg_disable(winsock2_h)
        _ffmpeg_disable_with_reason(network "winsock2 was not found.")
        return()
    endif()
    ffmpeg_set_extralibs(network ws2_32)
    ffmpeg_check_func_headers(ws2tcpip.h getaddrinfo LIBRARIES ws2_32)
    foreach(type IN ITEMS
        socklen_t "struct addrinfo" "struct group_source_req"
        "struct ip_mreq_source" "struct ipv6_mreq" "struct sockaddr_in6"
        "struct sockaddr_storage"
    )
        ffmpeg_check_type(ws2tcpip.h "${type}")
    endforeach()
    ffmpeg_check_type(winsock2.h "struct pollfd")
    ffmpeg_check_struct(winsock2.h "struct sockaddr" sa_len)
    _ffmpeg_configure_loopback(LIBRARIES ws2_32)
endfunction()

# TLS with what the system provides.
function(_ffmpeg_configure_tls)
    ffmpeg_enabled(securetransport securetransport)
    if(securetransport)
        set(frameworks "-framework CoreFoundation" "-framework Security")
        ffmpeg_check_func(SecIdentityCreate LIBRARIES ${frameworks})
        ffmpeg_enabled(result SecIdentityCreate)
        if(result)
            ffmpeg_check_lib(securetransport "Security/SecureTransport.h;Security/Security.h" SSLCreateContext ${frameworks})
            ffmpeg_check_func(SecItemImport LIBRARIES ${frameworks})
        else()
            _ffmpeg_disable_with_reason(securetransport "it was not found.")
        endif()
    endif()

    ffmpeg_enabled(schannel schannel)
    if(schannel)
        ffmpeg_check_func_headers("windows.h;security.h" InitializeSecurityContext DEFINITIONS SECURITY_WIN32 LIBRARIES secur32)
        ffmpeg_check_func_headers("windows.h;ncrypt.h" NCryptOpenStorageProvider DEFINITIONS SECURITY_WIN32 LIBRARIES ncrypt)
        ffmpeg_check_func_headers("windows.h;wincrypt.h" CertCreateSelfSignCertificate DEFINITIONS SECURITY_WIN32 LIBRARIES crypt32)
        ffmpeg_test_condition(result winerror.h "defined(SEC_I_CONTEXT_EXPIRED)")
        foreach(name IN ITEMS InitializeSecurityContext NCryptOpenStorageProvider CertCreateSelfSignCertificate)
            ffmpeg_enabled(enabled ${name})
            if(NOT enabled)
                set(result FALSE)
            endif()
        endforeach()
        if(result)
            ffmpeg_set_extralibs(schannel secur32 ncrypt crypt32)
            ffmpeg_test_code(dtls COMPILE "windows.h;security.h;schnlsp.h" "int i = SECPKG_ATTR_DTLS_MTU" DEFINITIONS SECURITY_WIN32)
            if(NOT dtls)
                _ffmpeg_disable_with_reason(dtls_protocol "schannel is too old for it.")
            endif()
            ffmpeg_check_type("windows.h;security.h;schnlsp.h" SecPkgContext_KeyingMaterialInfo DEFINITIONS SECURITY_WIN32)
        else()
            _ffmpeg_disable_with_reason(schannel "it was not found.")
        endif()
    endif()
endfunction()

function(_ffmpeg_configure_functions)
    ffmpeg_check_builtin(atomics_win32 intrin.h "long v = 0; _InterlockedOr(&v, 0)")
    ffmpeg_check_builtin(gmtime_r time.h "time_t *time; struct tm *tm; gmtime_r(time, tm)")
    ffmpeg_check_builtin(localtime_r time.h "time_t *time; struct tm *tm; localtime_r(time, tm)")

    set(code "volatile __int128 i128var = 1; i128var /= 100;")
    ffmpeg_check_builtin(int128 "" "${code}")
    ffmpeg_enabled(int128 int128)
    if((NOT int128) AND WIN32 AND (CMAKE_C_COMPILER_ID STREQUAL "Clang"))
        # Clang targeting MSVC compiles __int128, but does not link the
        # compiler-rt builtins providing the 128-bit division helpers.
        execute_process(
            COMMAND "${CMAKE_C_COMPILER}" /clang:-print-libgcc-file-name /clang:--rtlib=compiler-rt
            OUTPUT_VARIABLE library OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET
        )
        file(TO_CMAKE_PATH "${library}" library)
        if((library MATCHES "\\.lib$") AND (EXISTS "${library}"))
            ffmpeg_check_builtin(int128 "" "${code}" LIBRARIES "${library}")
            ffmpeg_set_extralibs(int128 "${library}")
        endif()
    endif()

    ffmpeg_check_cc(const_nan math.h "struct { double d; } static const bar[] = { { NAN } }")

    ffmpeg_check_builtin(float16 "" "_Float16 f16var")
    ffmpeg_enabled(float16 float16)
    if(float16)
        if(FFMPEG_ARCH STREQUAL "aarch64")
            ffmpeg_enable(fast_float16)
        else()
            ffmpeg_test_condition(result stddef.h "defined(__F16C__)")
            if(result)
                ffmpeg_enable(fast_float16)
            endif()
        endif()
    endif()

    ffmpeg_check_func(access)
    ffmpeg_check_func_headers(stdlib.h getenv)

    if(WIN32)
        ffmpeg_check_func_headers(malloc.h _aligned_malloc)
        ffmpeg_enabled(result _aligned_malloc)
        ffmpeg_set(aligned_malloc "${result}")
        ffmpeg_check_func_headers(conio.h kbhit)
        ffmpeg_check_func_headers(io.h setmode)
        ffmpeg_check_func_headers(io.h _open_osfhandle)
        ffmpeg_enabled(result _open_osfhandle)
        ffmpeg_set(open_osfhandle "${result}")
        foreach(name IN ITEMS
            GetModuleHandle GetProcessAffinityMask GetProcessTimes GetStdHandle
            GetSystemTimeAsFileTime LoadLibrary MapViewOfFile PeekNamedPipe
            SetConsoleTextAttribute SetConsoleCtrlHandler SetDllDirectory Sleep
        )
            ffmpeg_check_func_headers(windows.h ${name})
        endforeach()
        ffmpeg_check_headers(direct.h dxgidebug.h dxva.h dxva2api.h io.h windows.h)
    endif()

    # llvm-mingw provides some of these too.
    if(NOT (WIN32 AND NOT MINGW))
        ffmpeg_check_func(
            memalign posix_memalign fcntl getopt getrusage gettimeofday isatty
            mkstemp mmap mprotect sched_getaffinity setrlimit strerror_r sysconf
            sysctl tempnam usleep
        )
        ffmpeg_check_lib(clock_gettime time.h clock_gettime)
        ffmpeg_check_func_headers(time.h nanosleep)
        ffmpeg_check_func_headers(stdlib.h arc4random_buf)
        ffmpeg_check_func_headers(stdlib.h realpath)
        ffmpeg_check_func_headers(setjmp.h siglongjmp)
        ffmpeg_check_func_headers(signal.h sigaction)
        ffmpeg_check_func_headers(glob.h glob)
        ffmpeg_check_func_headers(sys/ioctl.h ioctl)
        ffmpeg_check_func_headers(sys/stat.h lstat)
        ffmpeg_check_headers(
            poll.h sys/param.h sys/resource.h sys/select.h sys/time.h sys/un.h
            termios.h
        )
        ffmpeg_check_struct("sys/stat.h" "struct stat" st_mtim.tv_nsec DEFINITIONS _BSD_SOURCE)
        ffmpeg_check_struct("sys/time.h;sys/resource.h" "struct rusage" ru_maxrss)
    else()
        ffmpeg_check_func(getopt isatty tempnam)
    endif()
    ffmpeg_check_headers(dirent.h malloc.h net/udplite.h unistd.h)

    if(APPLE)
        ffmpeg_check_func_headers(mach/mach_time.h mach_absolute_time)
        ffmpeg_check_func_headers(sys/sysctl.h sysctlbyname)
        ffmpeg_check_headers(dispatch/dispatch.h)
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        ffmpeg_check_func_headers(sys/eventfd.h eventfd)
        ffmpeg_check_func_headers(sys/prctl.h prctl)
        ffmpeg_check_func_headers(sys/auxv.h getauxval)
        ffmpeg_check_headers(asm/types.h linux/fb.h linux/perf_event.h linux/videodev2.h)
    endif()
    ffmpeg_check_headers(valgrind/memcheck.h valgrind/valgrind.h)

    ffmpeg_check_builtin(stdatomic stdatomic.h "atomic_int foo, bar = -1; atomic_store(&foo, 0); foo += bar")
    ffmpeg_check_builtin(stdbit "stdbit.h;assert.h" "static_assert(__STDC_VERSION_STDBIT_H__ >= 202311L, \"Compiler lacks stdbit.h\")")

    # Part of the C library, except for macOS. Does not exist on Windows.
    ffmpeg_disabled(disabled iconv)
    if(NOT disabled)
        ffmpeg_requested(requested iconv)
        ffmpeg_enabled(autodetect autodetect)
        ffmpeg_check_func_headers(iconv.h iconv)
        ffmpeg_enabled(enabled iconv)
        if(APPLE AND (NOT enabled) AND (autodetect OR requested))
            ffmpeg_check_lib(iconv iconv.h iconv iconv)
            ffmpeg_enabled(enabled iconv)
        endif()
        if(requested AND NOT enabled)
            message(FATAL_ERROR "iconv was requested, but was not found.")
        endif()
        # libavformat uses it as well, but configure only knows of libavcodec.
        set_property(GLOBAL APPEND PROPERTY FFMPEG_extralibs_avformat iconv_extralibs)
    endif()

    if(NOT (WIN32 OR APPLE))
        ffmpeg_check_lib(libdl dlfcn.h dlopen ${CMAKE_DL_LIBS})
        ffmpeg_check_lib(libm math.h sin m)
    elseif(NOT WIN32)
        ffmpeg_check_lib(libdl dlfcn.h dlopen)
        ffmpeg_check_lib(libm math.h sin)
    endif()
endfunction()

function(_ffmpeg_configure_windows)
    ffmpeg_check_lib(advapi32 windows.h RegCloseKey advapi32)
    ffmpeg_check_lib(bcrypt "windows.h;bcrypt.h" BCryptGenRandom bcrypt)
    ffmpeg_check_lib(ole32 "windows.h;objbase.h" CoTaskMemFree ole32)
    ffmpeg_check_lib(shell32 "windows.h;shellapi.h" CommandLineToArgvW shell32)
    ffmpeg_check_lib(psapi "windows.h;psapi.h" GetProcessMemoryInfo psapi)
    ffmpeg_check_lib(user32 "windows.h;winuser.h" GetShellWindow user32)
    ffmpeg_check_func_headers(windows.h VirtualAlloc)

    ffmpeg_check_type("windows.h;dxgi1_2.h" DXGI_OUTDUPL_FRAME_INFO)
    ffmpeg_check_type("windows.h;dxgi1_2.h" IDXGIOutput1)
    ffmpeg_check_type("windows.h;dxgi1_5.h" IDXGIOutput5)
    ffmpeg_check_type("windows.h;d3d11.h" ID3D11VideoDecoder)
    ffmpeg_check_type("windows.h;d3d11.h" ID3D11VideoContext)
    ffmpeg_check_type("windows.h;d3d12.h" ID3D12Device)
    ffmpeg_check_type("windows.h;d3d12video.h" ID3D12VideoDecoder)
    ffmpeg_check_type("windows.h;d3d12video.h" ID3D12VideoEncoder)
    ffmpeg_check_type("windows.h;d3d12video.h" ID3D12VideoEncodeCommandList)
    ffmpeg_check_type(windows.h DPI_AWARENESS_CONTEXT DEFINITIONS _WIN32_WINNT=0x0A00)
    ffmpeg_check_type("d3d9.h;dxva2api.h" DXVA2_ConfigPictureDecode DEFINITIONS _WIN32_WINNT=0x0602)

    foreach(type IN ITEMS DXVA_PicParams_AV1 DXVA_PicParams_HEVC DXVA_PicParams_VP9)
        ffmpeg_check_type("windows.h;dxva.h" ${type} DEFINITIONS WINAPI_FAMILY=WINAPI_FAMILY_DESKTOP_APP _CRT_BUILD_DESKTOP_APP=0)
    endforeach()
    ffmpeg_check_type("windows.h;d3d12video.h" ID3D12VideoProcessor)
    ffmpeg_check_type("windows.h;d3d12video.h" ID3D12VideoMotionEstimator)
    ffmpeg_test_code(feature COMPILE "windows.h;d3d12video.h" "D3D12_FEATURE_VIDEO feature = D3D12_FEATURE_VIDEO_ENCODER_CODEC")
    ffmpeg_test_code(requirements COMPILE "windows.h;d3d12video.h" "D3D12_FEATURE_DATA_VIDEO_ENCODER_RESOURCE_REQUIREMENTS req")
    if(feature AND requirements)
        ffmpeg_enable(d3d12_encoder_feature)
    else()
        ffmpeg_disable(d3d12_encoder_feature)
    endif()
    ffmpeg_check_cc(d3d12va_av1_headers "windows.h;d3d12video.h" "D3D12_VIDEO_ENCODER_CODEC c = D3D12_VIDEO_ENCODER_CODEC_AV1; (void)c")
    ffmpeg_check_cc(d3d12_intra_refresh "windows.h;d3d12video.h" "D3D12_FEATURE_DATA_VIDEO_ENCODER_INTRA_REFRESH_MODE check = { 0 }")
    ffmpeg_check_cc(d3d12va_me_precision_eighth_pixel "windows.h;d3d12video.h" "D3D12_VIDEO_ENCODER_MOTION_ESTIMATION_PRECISION_MODE m = D3D12_VIDEO_ENCODER_MOTION_ESTIMATION_PRECISION_MODE_EIGHTH_PIXEL; (void)m")
    ffmpeg_check_cc(d3d12_motion_estimator "windows.h;d3d12video.h" "D3D12_FEATURE_DATA_VIDEO_MOTION_ESTIMATOR check = { 0 }")
    ffmpeg_check_cc(d3d12_video_process_reference_info "windows.h;d3d12video.h" "D3D12_FEATURE_DATA_VIDEO_PROCESS_REFERENCE_INFO check = { 0 }")

    ffmpeg_enabled(mediafoundation mediafoundation)
    if(mediafoundation)
        ffmpeg_check_headers(mftransform.h)
        ffmpeg_check_func_headers(mfapi.h MFCreateAlignedMemoryBuffer LIBRARIES mfplat)
        ffmpeg_set_extralibs(mediafoundation mfuuid ole32 strmiids)
    endif()

    # The resource compiler is always part of the toolchain.
    ffmpeg_enable(gnu_windres)
endfunction()

function(_ffmpeg_configure_apple)
    ffmpeg_check_framework(CoreFoundation)
    ffmpeg_check_framework(CoreMedia)
    ffmpeg_check_framework(CoreVideo)
    foreach(name IN ITEMS AppKit CoreImage)
        string(TOLOWER "${name}" lower)
        ffmpeg_enabled(enabled ${lower})
        if(enabled)
            ffmpeg_check_framework(${name})
        endif()
    endforeach()
    ffmpeg_enabled(audiotoolbox audiotoolbox)
    if(audiotoolbox)
        ffmpeg_check_framework(AudioToolbox)
        ffmpeg_check_type(AudioToolbox/AudioToolbox.h AudioObjectPropertyAddress)
    endif()
    ffmpeg_enabled(enabled videotoolbox)
    if(NOT enabled)
        return()
    endif()
    ffmpeg_check_framework(VideoToolbox)
    ffmpeg_check_lib(coreservices CoreServices/CoreServices.h UTGetOSTypeFromString "-framework CoreServices")
    ffmpeg_check_func_headers(VideoToolbox/VTCompressionSession.h VTCompressionSessionPrepareToEncodeFrames LIBRARIES "-framework VideoToolbox")
    foreach(name IN ITEMS VTDecompressionSessionDecodeFrame VTPixelTransferSessionCreate VTPixelRotationSessionCreate)
        ffmpeg_check_func_headers(VideoToolbox/VideoToolbox.h ${name} LIBRARIES "-framework VideoToolbox")
    endforeach()

    # The names of these are derived from the constants.
    foreach(name IN ITEMS
        kCMVideoCodecType_HEVC
        kCMVideoCodecType_HEVCWithAlpha
        kCMVideoCodecType_VP9
        kCMVideoCodecType_AV1
    )
        ffmpeg_check_func_headers(CoreMedia/CMFormatDescription.h ${name} LIBRARIES "-framework CoreMedia")
    endforeach()
    foreach(name IN ITEMS
        kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange
        kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange
        kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange
        kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange
        kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange
        kCVPixelFormatType_444YpCbCr16BiPlanarVideoRange
    )
        ffmpeg_check_func_headers(CoreVideo/CVPixelBuffer.h ${name} LIBRARIES "-framework CoreVideo")
    endforeach()
    foreach(name IN ITEMS
        kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ
        kCVImageBufferTransferFunction_ITU_R_2100_HLG
        kCVImageBufferTransferFunction_Linear
        kCVImageBufferYCbCrMatrix_ITU_R_2020
        kCVImageBufferColorPrimaries_ITU_R_2020
        kCVImageBufferTransferFunction_ITU_R_2020
        kCVImageBufferTransferFunction_SMPTE_ST_428_1
    )
        ffmpeg_check_func_headers(CoreVideo/CVImageBuffer.h ${name} LIBRARIES "-framework CoreVideo")
    endforeach()
    ffmpeg_check_func_headers(VideoToolbox/VTCompressionProperties.h kVTQPModulationLevel_Default LIBRARIES "-framework CoreVideo")
endfunction()

# Everything that is only needed by libavdevice.
function(_ffmpeg_configure_devices)
    if(WIN32)
        ffmpeg_check_lib(vfw32 "windows.h;vfw.h" capCreateCaptureWindow vfw32)
        ffmpeg_check_condition(vfwcap_defines "windows.h;vfw.h" "WM_CAP_DRIVER_CONNECT > WM_USER")
        ffmpeg_check_type(dshow.h IBaseFilter)
        ffmpeg_check_func_headers(windows.h CreateDIBSection LIBRARIES gdi32)
    elseif(APPLE)
        ffmpeg_check_framework(CoreAudio)
        ffmpeg_enabled(avfoundation avfoundation)
        if(avfoundation)
            ffmpeg_check_framework(AVFoundation)
            ffmpeg_check_lib(coregraphics CoreGraphics/CoreGraphics.h CGGetActiveDisplayList "-framework CoreGraphics")
            ffmpeg_enabled(result coregraphics)
            if(NOT result)
                ffmpeg_check_lib(applicationservices ApplicationServices/ApplicationServices.h CGGetActiveDisplayList "-framework ApplicationServices")
            endif()
            ffmpeg_check_lib(iokit IOKit/IOKitLib.h IOServiceGetMatchingServices "-framework IOKit")
            ffmpeg_try(result COMPILE "#include <AVFoundation/AVFoundation.h>\nAVCaptureSession *v;" EXT m)
            _ffmpeg_report(AVCaptureSession "${result}")
            ffmpeg_set(AVCaptureSession "${result}")
        endif()
    else()
        ffmpeg_test_code(result COMPILE linux/videodev2.h "struct v4l2_frmsizeenum vfse; vfse.discrete.width = 0")
        ffmpeg_set(struct_v4l2_frmivalenum_discrete "${result}")
        ffmpeg_check_struct(sys/soundcard.h audio_buf_info bytes)
        ffmpeg_enabled(result audio_buf_info_bytes)
        ffmpeg_set(sys_soundcard_h "${result}")
    endif()
    # The type of the second parameter differs, POSIX has an int.
    if(NOT WIN32)
        ffmpeg_test_code(result COMPILE sys/ioctl.h "int ioctl(int, int, ...)")
        ffmpeg_set(ioctl_posix "${result}")
    endif()
endfunction()

function(_ffmpeg_configure_threads)
    ffmpeg_disabled(w32threads w32threads)
    if(WIN32 AND NOT w32threads)
        ffmpeg_check_func_headers("windows.h;process.h" _beginthreadex)
        ffmpeg_check_type(windows.h CONDITION_VARIABLE)
        ffmpeg_check_type(windows.h INIT_ONCE)
        ffmpeg_enabled(thread _beginthreadex)
        ffmpeg_enabled(condition CONDITION_VARIABLE)
        ffmpeg_enabled(once INIT_ONCE)
        if(thread AND condition AND once)
            ffmpeg_enable(w32threads)
        else()
            ffmpeg_disable(w32threads)
        endif()
    else()
        ffmpeg_disable(w32threads)
    endif()

    ffmpeg_enabled(w32threads w32threads)
    ffmpeg_disabled(pthreads pthreads)
    if(w32threads OR pthreads)
        ffmpeg_disable(pthreads)
        return()
    endif()

    set(THREADS_PREFER_PTHREAD_FLAG ON)
    find_package(Threads)
    if(CMAKE_USE_PTHREADS_INIT)
        ffmpeg_enable(pthreads)
        ffmpeg_set_extralibs(pthreads Threads::Threads)
        ffmpeg_check_builtin(sem_timedwait semaphore.h "sem_t *s; sem_init(s,0,0); sem_timedwait(s,0); sem_destroy(s)" LIBRARIES Threads::Threads)
        ffmpeg_check_lib(pthread_set_name_np pthread.h pthread_set_name_np Threads::Threads)
        ffmpeg_check_lib(pthread_setname_np pthread.h pthread_setname_np Threads::Threads)
        _ffmpeg_test_func_headers(result pthread.h pthread_setaffinity_np LIBRARIES Threads::Threads DEFINITIONS _GNU_SOURCE)
        ffmpeg_set(pthread_setaffinity_np "${result}")
    endif()
endfunction()

function(_ffmpeg_configure_symver)
    ffmpeg_enabled(symver symver)
    if((NOT symver) OR WIN32 OR APPLE)
        ffmpeg_disable(symver)
        return()
    endif()
    ffmpeg_try(result COMPILE "void ff_foo(void) __asm__ (\"av_foo@VERSION\");\nvoid ff_foo(void) { __asm__(\"\"); }")
    ffmpeg_set(symver_asm_label "${result}")
    ffmpeg_try(result COMPILE "__asm__(\".symver ff_foo,av_foo@VERSION\");\nvoid ff_foo(void) {}")
    ffmpeg_set(symver_gnu_asm "${result}")
endfunction()

macro(_ffmpeg_configure_flags)
    # Many compilers build position independent executables by default, which
    # needs the assembly to be position independent as well.
    ffmpeg_test_condition(_ffmpeg_result stdlib.h "defined(__PIC__) || defined(__pic__) || defined(PIC)")
    if(_ffmpeg_result)
        ffmpeg_enable_weak(pic)
    endif()
    ffmpeg_enabled(_ffmpeg_pic pic)
    if(_ffmpeg_pic)
        list(APPEND FFMPEG_DEFINITIONS PIC)
    endif()

    if(MSVC)
        # The clang-cl driver passes these on to clang only when prefixed.
        if(CMAKE_C_COMPILER_ID MATCHES "Clang")
            list(APPEND FFMPEG_C_FLAGS /clang:-fno-math-errno /clang:-fno-signed-zeros)
        else()
            ffmpeg_check_cflags(FFMPEG_C_FLAGS /utf-8)
            ffmpeg_test_condition(_ffmpeg_result windows.h "_MSC_FULL_VER >= 193030705")
            if(_ffmpeg_result)
                list(APPEND FFMPEG_C_FLAGS /options:strict)
            endif()
        endif()
        ffmpeg_enable(pragma_deprecated)
    else()
        ffmpeg_check_cflags(FFMPEG_C_FLAGS -fomit-frame-pointer -fno-math-errno -fno-signed-zeros)
        if(APPLE)
            ffmpeg_check_cflags(FFMPEG_C_FLAGS -Werror=partial-availability -fno-common)
        endif()
        if(CMAKE_C_COMPILER_ID MATCHES "Clang")
            ffmpeg_check_cflags(FFMPEG_C_FLAGS -mstack-alignment=16)
        elseif(CMAKE_C_COMPILER_VERSION VERSION_LESS 13)
            # Historically has been buggy.
            ffmpeg_check_cflags(FFMPEG_C_FLAGS -fno-tree-vectorize)
        endif()

        ffmpeg_check_cflags(FFMPEG_C_FLAGS
            -Werror=implicit-function-declaration
            -Werror=missing-prototypes
            -Werror=return-type
        )
        ffmpeg_check_cflags(FFMPEG_WARNING_FLAGS
            -Wall
            -Wdisabled-optimization
            -Wpointer-arith
            -Wredundant-decls
            -Wwrite-strings
            -Wtype-limits
            -Wundef
            -Wempty-body
            -Wmissing-prototypes
            -Wstrict-prototypes
            -Wno-parentheses
            -Wno-switch
            -Wno-format-zero-length
            -Wno-pointer-sign
            -Wno-unused-const-variable
            -Wno-bool-operation
            -Wno-char-subscripts
            -Wno-implicit-const-int-float-conversion
            -Wno-microsoft-enum-forward-reference
        )
        if(CMAKE_C_COMPILER_ID STREQUAL "GNU")
            ffmpeg_check_cflags(FFMPEG_WARNING_FLAGS -Wno-maybe-uninitialized)
        endif()
    endif()

    # Replacements for headers that the toolchain does not have.
    ffmpeg_enabled(_ffmpeg_result stdatomic)
    if(NOT _ffmpeg_result)
        list(APPEND FFMPEG_INCLUDE_DIRECTORIES "${FFMPEG_SOURCE_DIR}/compat/atomics")
        ffmpeg_enabled(_ffmpeg_result atomics_win32)
        if(NOT _ffmpeg_result)
            message(FATAL_ERROR "The compiler does not support atomics.")
        endif()
        list(APPEND FFMPEG_INCLUDE_DIRECTORIES "${FFMPEG_SOURCE_DIR}/compat/atomics/win32")
    endif()
    ffmpeg_enabled(_ffmpeg_result stdbit)
    if(NOT _ffmpeg_result)
        list(APPEND FFMPEG_INCLUDE_DIRECTORIES "${FFMPEG_SOURCE_DIR}/compat/stdbit")
    endif()
    if(APPLE)
        ffmpeg_enabled(_ffmpeg_result dispatch_dispatch_h)
        if(_ffmpeg_result)
            list(APPEND FFMPEG_INCLUDE_DIRECTORIES "${FFMPEG_SOURCE_DIR}/compat/dispatch_semaphore")
        endif()
    endif()
endmacro()

# Checks that were skipped have to count as failed. The dependencies of other
# features would enable them otherwise.
function(_ffmpeg_configure_skipped)
    set(names "")
    foreach(list IN ITEMS
        BUILTIN_LIST HEADERS_LIST INTRINSICS_LIST SYSTEM_FEATURES SYSTEM_FUNCS
        SYSTEM_LIBRARIES TOOLCHAIN_FEATURES TYPES_LIST
    )
        ffmpeg_get_list(entries ${list})
        list(APPEND names ${entries})
    endforeach()
    # Derived from other features instead of being checked.
    list(REMOVE_ITEM names threads)

    # Libraries refer to system libraries that are not part of any list.
    ffmpeg_get_list(options CONFIG_LIST)
    ffmpeg_get_list(libraries LIBRARY_LIST)
    foreach(library IN LISTS libraries)
        get_property(entries GLOBAL PROPERTY "FFMPEG_suggest_${library}")
        list(REMOVE_ITEM entries ${options})
        list(APPEND names ${entries})
    endforeach()

    foreach(name IN LISTS names)
        ffmpeg_enabled(enabled "${name}")
        if(NOT enabled)
            ffmpeg_disable("${name}")
        endif()
    endforeach()
endfunction()

# Sets up the state of all features. Has to be a macro as this sets variables
# and enables languages for the calling directory.
macro(ffmpeg_configure)
    ffmpeg_load_configure("${FFMPEG_SOURCE_DIR}/configure")
    _ffmpeg_configure_platform()

    ffmpeg_get_list(_ffmpeg_options ARCH_EXT_LIST)
    ffmpeg_get_list(_ffmpeg_have HAVE_LIST_CMDLINE)
    ffmpeg_get_list(_ffmpeg_threads THREADS_LIST)
    ffmpeg_get_list(_ffmpeg_components ALL_COMPONENTS)
    ffmpeg_get_list(_ffmpeg_groups COMPONENT_LIST)
    set(_ffmpeg_config "")
    foreach(_ffmpeg_name IN ITEMS
        EXTERNAL_LIBRARY_LIST EXTERNAL_AUTODETECT_LIBRARY_LIST
        HWACCEL_LIBRARY_LIST HWACCEL_AUTODETECT_LIBRARY_LIST
        FEATURE_LIST LICENSE_LIST LIBRARY_LIST PROGRAM_LIST SUBSYSTEM_LIST
    )
        ffmpeg_get_list(_ffmpeg_names ${_ffmpeg_name})
        list(APPEND _ffmpeg_config ${_ffmpeg_names})
    endforeach()
    ffmpeg_apply_user_options(${_ffmpeg_options} ${_ffmpeg_have} ${_ffmpeg_threads} ${_ffmpeg_config} ${_ffmpeg_components} ${_ffmpeg_groups} everything asm autodetect pic)
    _ffmpeg_configure_defaults()
    _ffmpeg_configure_components()

    ffmpeg_enabled(_ffmpeg_asm asm)
    if(NOT _ffmpeg_asm)
        ffmpeg_get_list(_ffmpeg_names ARCH_EXT_LIST)
        ffmpeg_disable(${_ffmpeg_names} x86asm inline_asm)
    endif()

    if(APPLE)
        enable_language(OBJC)
    endif()

    # Assembler
    if(FFMPEG_ARCH STREQUAL "x86")
        ffmpeg_enabled(_ffmpeg_x86asm x86asm)
        ffmpeg_enabled(_ffmpeg_mmx mmx)
        if(_ffmpeg_x86asm AND _ffmpeg_mmx)
            find_program(CMAKE_ASM_NASM_COMPILER NAMES nasm HINTS ENV NASM_DIR PATHS "$ENV{ProgramFiles}/NASM" "$ENV{LOCALAPPDATA}/bin/NASM")
            if(NOT CMAKE_ASM_NASM_COMPILER)
                message(FATAL_ERROR "nasm was not found. Install it or set CMAKE_ASM_NASM_COMPILER to its path, or use DISABLE_X86ASM for a build without hand-optimized assembly.")
            endif()
            enable_language(ASM_NASM)
        else()
            ffmpeg_disable(x86asm)
        endif()
    else()
        ffmpeg_disable(x86asm)
        if(_ffmpeg_asm)
            if(CMAKE_C_COMPILER_ID STREQUAL "MSVC" AND NOT CMAKE_ASM_COMPILER)
                # The assembler from MSVC uses a different syntax.
                find_program(CMAKE_ASM_COMPILER NAMES clang-cl)
                if(NOT CMAKE_ASM_COMPILER)
                    message(FATAL_ERROR "The assembler from MSVC does not support GNU assembler syntax. Install clang-cl, or use DISABLE_ASM for a build without hand-optimized assembly.")
                endif()
            endif()
            if(CMAKE_C_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC" AND NOT CMAKE_ASM_COMPILER_TARGET)
                # clang-cl builds for the host by default. try_compile() ignores
                # CMAKE_ASM_COMPILER_TARGET, so this has to be a flag.
                if(CMAKE_C_COMPILER_TARGET)
                    string(APPEND CMAKE_ASM_FLAGS " --target=${CMAKE_C_COMPILER_TARGET}")
                else()
                    string(APPEND CMAKE_ASM_FLAGS " --target=arm64-pc-windows-msvc")
                endif()
            endif()
            if(CMAKE_C_COMPILER_ID STREQUAL "MSVC")
                # CMake would set up clang-cl for MinGW otherwise, which breaks
                # linking for all other languages as well.
                set(_ffmpeg_simulate_id "${CMAKE_C_SIMULATE_ID}")
                set(CMAKE_C_SIMULATE_ID "MSVC")
                enable_language(ASM)
                set(CMAKE_C_SIMULATE_ID "${_ffmpeg_simulate_id}")
            else()
                enable_language(ASM)
            endif()
        endif()
    endif()

    _ffmpeg_configure_libc()

    ffmpeg_enabled(_ffmpeg_inline inline_asm)
    if(_ffmpeg_inline)
        ffmpeg_check_inline_asm(inline_asm "\"\" ::")
    endif()
    ffmpeg_check_inline_asm(inline_asm_nonlocal_labels "\"Label:\\n\"")
    ffmpeg_check_cc(pragma_deprecated "" "_Pragma(\"GCC diagnostic push\") _Pragma(\"GCC diagnostic ignored \\\"-Wdeprecated-declarations\\\"\")")

    if(FFMPEG_ARCH STREQUAL "x86")
        _ffmpeg_configure_x86()
    elseif(_ffmpeg_asm)
        _ffmpeg_configure_aarch64()
    endif()
    ffmpeg_check_cc(intrinsics_neon arm_neon.h "int16x8_t test = vdupq_n_s16(0)")

    _ffmpeg_configure_network()
    _ffmpeg_configure_functions()
    _ffmpeg_configure_tls()
    if(WIN32)
        _ffmpeg_configure_windows()
    elseif(APPLE)
        _ffmpeg_configure_apple()
    endif()
    _ffmpeg_configure_devices()
    _ffmpeg_configure_threads()
    _ffmpeg_configure_symver()
    if(CMAKE_INTERPROCEDURAL_OPTIMIZATION)
        ffmpeg_disable(inline_asm_direct_symbol_refs)
        if(WIN32)
            # See https://github.com/llvm/llvm-project/issues/76046.
            ffmpeg_disable(inline_asm_nonlocal_labels)
        endif()
    endif()
    _ffmpeg_configure_flags()
    ffmpeg_configure_dependencies()
    # These need build steps that do not exist yet.
    _ffmpeg_unsupported(hardcoded_tables spirv_compiler)
    # Not implemented in GenerateResource.cmake yet.
    _ffmpeg_unsupported(resource_compression)
    _ffmpeg_configure_skipped()

    if(NOT _ffmpeg_asm)
        # Also leaves out the architecture specific C code, as in configure.
        set(FFMPEG_ARCH "c")
        ffmpeg_get_list(_ffmpeg_names ARCH_LIST)
        ffmpeg_disable(${_ffmpeg_names})
    endif()

    ffmpeg_get_list(_ffmpeg_config CONFIG_LIST)
    ffmpeg_get_list(_ffmpeg_extra CONFIG_EXTRA)
    ffmpeg_get_list(_ffmpeg_have HAVE_LIST)
    _ffmpeg_configure_library_components()
    ffmpeg_get_list(_ffmpeg_components ALL_COMPONENTS)
    ffmpeg_check_deps(${_ffmpeg_config} ${_ffmpeg_extra} ${_ffmpeg_have} ${_ffmpeg_components})
    ffmpeg_resolve_library_deps()
endmacro()
