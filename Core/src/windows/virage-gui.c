/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <wchar.h>
#include <wctype.h>
#include <stdlib.h>

#define PATH_CAP 32768

static int show_error(const wchar_t *message, DWORD code)
{
    wchar_t detail[1024] = L"", text[1600];
    if (code) FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                            NULL, code, 0, detail, 1024, NULL);
    _snwprintf_s(text, 1600, _TRUNCATE, L"%ls\n%ls", message, detail);
    MessageBoxW(NULL, text, L"VirageRIP Light", MB_OK | MB_ICONERROR);
    return 1;
}

/* Windows argv quoting, including paths ending in a backslash. No shell. */
static wchar_t *quote_argument(wchar_t *out, const wchar_t *value)
{
    size_t slashes = 0;
    *out++ = L'"';
    for (; *value; ++value) {
        if (*value == L'\\') { ++slashes; continue; }
        size_t count = *value == L'"' ? slashes * 2 + 1 : slashes;
        while (count--) *out++ = L'\\';
        *out++ = *value;
        slashes = 0;
    }
    slashes *= 2;
    while (slashes--) *out++ = L'\\';
    *out++ = L'"';
    *out = 0;
    return out;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR tail, int show)
{
    wchar_t directory[PATH_CAP], script[PATH_CAP], powershell[MAX_PATH + 80];
    DWORD length = GetModuleFileNameW(NULL, directory, PATH_CAP);
    (void)instance; (void)previous; (void)show;
    if (!length || length >= PATH_CAP - 1)
        return show_error(L"Cannot locate the VirageRIP Light installation directory.", GetLastError());
    wchar_t *slash = wcsrchr(directory, L'\\');
    if (!slash) return show_error(L"Invalid VirageRIP Light installation path.", 0);
    if (slash == directory + 2 && directory[1] == L':') slash[1] = 0;
    else *slash = 0;
    if (_snwprintf_s(script, PATH_CAP, _TRUNCATE, L"%ls\\Gui\\Start-VirageRIP.ps1", directory) < 0)
        return show_error(L"The GUI script path is too long.", 0);
    DWORD attributes = GetFileAttributesW(script);
    if (attributes == INVALID_FILE_ATTRIBUTES || (attributes & FILE_ATTRIBUTE_DIRECTORY))
        return show_error(L"Gui\\Start-VirageRIP.ps1 was not found. Keep VirageRIP.exe beside the Gui folder.", 0);
    length = GetSystemDirectoryW(powershell, MAX_PATH);
    if (!length || length >= MAX_PATH)
        return show_error(L"Cannot locate Windows PowerShell.", GetLastError());
    wcscat_s(powershell, MAX_PATH + 80, L"\\WindowsPowerShell\\v1.0\\powershell.exe");

    while (iswspace(*tail)) ++tail;
    int wait = !wcsncmp(tail, L"--wait", 6) && (!tail[6] || iswspace(tail[6]));
    if (wait) { tail += 6; while (iswspace(*tail)) ++tail; }
    size_t capacity = 2 * (wcslen(powershell) + wcslen(script) + wcslen(directory)) + wcslen(tail) + 256;
    wchar_t *command = calloc(capacity, sizeof(*command));
    if (!command) return show_error(L"Cannot allocate the GUI command line.", 0);
    wchar_t *out = quote_argument(command, powershell);
    const wchar_t *options = L" -NoLogo -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File ";
    wcscpy_s(out, capacity - (out - command), options); out += wcslen(options);
    out = quote_argument(out, script);
    const wchar_t *runtime = L" -RuntimeDirectory ";
    wcscpy_s(out, capacity - (out - command), runtime); out += wcslen(runtime);
    out = quote_argument(out, directory);
    *out++ = L' '; wcscpy_s(out, capacity - (out - command), tail);
    if (wcslen(command) > 32766) {
        free(command); return show_error(L"The GUI command line is too long.", 0);
    }
    STARTUPINFOW startup = { sizeof(startup) };
    PROCESS_INFORMATION process = { 0 };
    BOOL started = CreateProcessW(powershell, command, NULL, NULL, FALSE, CREATE_NO_WINDOW,
                                 NULL, directory, &startup, &process);
    DWORD error = GetLastError();
    free(command);
    if (!started) return show_error(L"Cannot start Windows PowerShell for the VirageRIP Light GUI.", error);
    CloseHandle(process.hThread);
    DWORD exit_code = 0;
    if (wait && (WaitForSingleObject(process.hProcess, INFINITE) != WAIT_OBJECT_0 ||
                 !GetExitCodeProcess(process.hProcess, &exit_code))) {
        error = GetLastError(); CloseHandle(process.hProcess);
        return show_error(L"Cannot read the GUI exit status.", error);
    }
    CloseHandle(process.hProcess);
    return (int)exit_code;
}
