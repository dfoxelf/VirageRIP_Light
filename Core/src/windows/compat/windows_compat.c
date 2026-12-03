/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

#define TIRAGE_COMPAT_IMPLEMENTATION
#include "windows_compat.h"
#include "dirent.h"
#include <windows.h>
#include <wchar.h>
struct tirage_dir { HANDLE handle; WIN32_FIND_DATAW data; int first; struct dirent entry; };
char *tirage_strsep(char **cursor,const char *delimiters) {
 char *first=*cursor,*end;if(!first)return NULL;end=first+strcspn(first,delimiters);
 if(*end){*end=0;*cursor=end+1;}else *cursor=NULL;return first;
}
char *tirage_strcasestr(const char *text,const char *needle) {
 size_t n=strlen(needle);if(!n)return (char *)text;
 for(;*text;text++)if(!_strnicmp(text,needle,n))return (char *)text;return NULL;
}
char *tirage_mkdtemp(char *pattern) {
 static LONG serial;size_t n=strlen(pattern);if(n<6||strcmp(pattern+n-6,"XXXXXX")){errno=EINVAL;return NULL;}
 for(int i=0;i<128;i++) {
  unsigned value=(GetCurrentProcessId()*193u+(unsigned)InterlockedIncrement(&serial)*89u+(unsigned)GetTickCount())&0xffffffu;
  snprintf(pattern+n-6,7,"%06x",value);wchar_t *w=tirage_wide(pattern);
  BOOL ok=w&&CreateDirectoryW(w,NULL);free(w);if(ok)return pattern;
  if(GetLastError()!=ERROR_ALREADY_EXISTS)break;
 }
 errno=EEXIST;return NULL;
}
int tirage_setenv(const char *name,const char *value,int overwrite) {
 if(!overwrite && getenv(name))return 0;return _putenv_s(name,value);
}
#undef setenv
int setenv(const char *name,const char *value,int overwrite) {return tirage_setenv(name,value,overwrite);}
wchar_t *tirage_wide(const char *s) {
 int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s,-1,NULL,0);
 wchar_t *p=n?malloc((size_t)n*sizeof *p):NULL;
 if (p && !MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s,-1,p,n)) { free(p);p=NULL; }
 return p;
}
char *tirage_utf8(const wchar_t *s) {
 int n=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,s,-1,NULL,0,NULL,NULL);
 char *p=n?malloc(n):NULL;
 if (p && !WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,s,-1,p,n,NULL,NULL)) { free(p);p=NULL; }
 return p;
}
FILE *tirage_fopen(const char *path,const char *mode) {
 wchar_t *p=tirage_wide(path), *m=tirage_wide(mode); FILE *f=NULL;
 if (p && m) f=_wfopen(p,m); else errno=EINVAL;
 free(p);free(m);return f;
}
int tirage_stat(const char *path,struct stat *s) {
 struct _stat64 native;wchar_t *p=tirage_wide(path);int r=p?_wstat64(p,&native):-1;free(p);
 if(r)return r;
 if(native.st_size>INT32_MAX){errno=ERANGE;return -1;}
 memset(s,0,sizeof *s);
 s->st_dev=native.st_dev;s->st_ino=native.st_ino;s->st_mode=native.st_mode;
 s->st_nlink=native.st_nlink;s->st_uid=native.st_uid;s->st_gid=native.st_gid;
 s->st_rdev=native.st_rdev;s->st_size=(_off_t)native.st_size;
 s->st_atime=(time_t)native.st_atime;s->st_mtime=(time_t)native.st_mtime;s->st_ctime=(time_t)native.st_ctime;
 return 0;
}
int tirage_lstat(const char *path,struct stat *s) {
 wchar_t *p=tirage_wide(path); DWORD a=p?GetFileAttributesW(p):INVALID_FILE_ATTRIBUTES;free(p);
 if (a==INVALID_FILE_ATTRIBUTES || (a&FILE_ATTRIBUTE_REPARSE_POINT)) { errno=EINVAL;return -1; }
 return tirage_stat(path,s);
}
int tirage_access(const char *path,int mode) {
 wchar_t *p=tirage_wide(path);int r=p?_waccess(p,mode):-1;free(p);return r;
}
char *tirage_strndup(const char *s,size_t max) {
 size_t n=strnlen(s,max);char *p=malloc(n+1);if(p){memcpy(p,s,n);p[n]=0;}return p;
}
DIR *opendir(const char *path) {
 size_t n=strlen(path);char *pattern=malloc(n+3);DIR *d=calloc(1,sizeof *d);wchar_t *w;
 if (!pattern || !d) {free(pattern);free(d);return NULL;}
 memcpy(pattern,path,n);memcpy(pattern+n,"/*",3);w=tirage_wide(pattern);free(pattern);
 d->handle=w?FindFirstFileW(w,&d->data):INVALID_HANDLE_VALUE;free(w);
 if (d->handle==INVALID_HANDLE_VALUE) {free(d);return NULL;}d->first=1;return d;
}
struct dirent *readdir(DIR *d) {
 char *u;if (!d->first && !FindNextFileW(d->handle,&d->data)) return NULL;d->first=0;
 u=tirage_utf8(d->data.cFileName);if(!u)return NULL;
 if(strlen(u)>=sizeof d->entry.d_name){free(u);return NULL;}strcpy(d->entry.d_name,u);free(u);return &d->entry;
}
int closedir(DIR *d) { if(!d)return -1;FindClose(d->handle);free(d);return 0; }
int tirage_windows_datadir(char *out,size_t cap) {
 wchar_t exe[32768];DWORD n=GetModuleFileNameW(NULL,exe,32768);char *u,*slash;
 struct stat s;int ok=-1;
 if(!n || n>=32768)return -1;u=tirage_utf8(exe);if(!u)return -1;
 for(char *p=u;*p;p++)if(*p=='\\')*p='/';slash=strrchr(u,'/');if(slash)*slash=0;
 if (snprintf(out,cap,"%s/xml",u)>0 && !tirage_stat(out,&s) && S_ISDIR(s.st_mode)) ok=0;
 else if(snprintf(out,cap,"%s/../xml",u)>0 && !tirage_stat(out,&s) && S_ISDIR(s.st_mode))ok=0;
 free(u);return ok;
}
