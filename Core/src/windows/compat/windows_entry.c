/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

#include "windows_compat.h"
#include <windows.h>
int tirage_main(int,char **);
int wmain(int argc,wchar_t **argv) {
 char **utf8=calloc((size_t)argc+1,sizeof *utf8);int code;
 if(!utf8)return 1;
 SetConsoleOutputCP(CP_UTF8);
 _setmode(_fileno(stdout),_O_BINARY);
 for(int i=0;i<argc;i++)if(!(utf8[i]=tirage_utf8(argv[i]))){for(int j=0;j<i;j++)free(utf8[j]);free(utf8);return 1;}
 code=tirage_main(argc,utf8);
 for(int i=0;i<argc;i++)free(utf8[i]);free(utf8);return code;
}
