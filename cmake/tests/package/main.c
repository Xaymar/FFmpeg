/*
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with FFmpeg; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include <stdio.h>
#include <string.h>

#include <libavcodec/avcodec.h>
#include <libavdevice/avdevice.h>
#include <libavfilter/avfilter.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>

#ifdef _WIN32
#include <windows.h>
#include <dbghelp.h>

/* Looks for a function in the PDB file, the same way as a debugger. */
static int check_symbols(const char *library, const char *function, const char *file)
{
    char buffer[sizeof(SYMBOL_INFO) + 256] = { 0 };
    SYMBOL_INFO *symbol = (SYMBOL_INFO *)buffer;
    IMAGEHLP_LINE64 line = { sizeof(line) };
    IMAGEHLP_MODULE64 module = { sizeof(module) };
    HANDLE process = GetCurrentProcess();
    HMODULE handle = GetModuleHandleA(library);
    DWORD64 address = (DWORD64)(uintptr_t)GetProcAddress(handle, function);
    DWORD displacement;
    char path[MAX_PATH], *name;

    /* Search only next to the library. */
    if (!GetModuleFileNameA(handle, path, sizeof(path)) || !(name = strrchr(path, '\\')))
        return 1;
    *name = 0;
    SymSetOptions(SYMOPT_LOAD_LINES | SYMOPT_FAIL_CRITICAL_ERRORS);
    if (!SymInitialize(process, path, TRUE)) {
        printf("SymInitialize failed: %lu\n", GetLastError());
        return 1;
    }
    symbol->SizeOfStruct = sizeof(*symbol);
    symbol->MaxNameLen   = 255;
    if (!SymGetModuleInfo64(process, address, &module) || module.SymType != SymPdb) {
        printf("No PDB file was found for %s (type %d).\n", library, module.SymType);
        return 1;
    }
    if (!SymFromAddr(process, address, NULL, symbol) || strcmp(symbol->Name, function)) {
        printf("%s was not found in the PDB file.\n", function);
        return 1;
    }
    if (!SymGetLineFromAddr64(process, address, &displacement, &line) || !strstr(line.FileName, file)) {
        printf("%s has no line number.\n", function);
        return 1;
    }
    printf("%s is at %s:%lu\n", symbol->Name, line.FileName, line.LineNumber);
    return 0;
}
#endif

int main(void)
{
    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
    AVCodecContext *context;
    int ret;

    printf("FFmpeg %s, %s\n", av_version_info(), avutil_license());
    printf("avutil %u, swresample %u, swscale %u, avcodec %u, avformat %u, avfilter %u, avdevice %u\n",
           avutil_version() >> 16, swresample_version() >> 16, swscale_version() >> 16,
           avcodec_version() >> 16, avformat_version() >> 16, avfilter_version() >> 16,
           avdevice_version() >> 16);

    if (!codec || !(context = avcodec_alloc_context3(codec)))
        return 1;
    ret = avcodec_open2(context, codec, NULL);
    avcodec_free_context(&context);
    if (ret < 0) {
        printf("avcodec_open2 failed: %d\n", ret);
        return 1;
    }

#ifdef _WIN32
    char library[32];
    snprintf(library, sizeof(library), "avcodec-%d.dll", LIBAVCODEC_VERSION_MAJOR);
    return check_symbols(library, "avcodec_open2", "avcodec.c");
#else
    return 0;
#endif
}
