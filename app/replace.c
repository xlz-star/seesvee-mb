#include <stdint.h>
#ifdef _WIN32
#include <windows.h>
static wchar_t *wide(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    if (!n) return NULL;
    wchar_t *p = (wchar_t *)LocalAlloc(LMEM_FIXED, n * sizeof(wchar_t));
    if (p) MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, p, n);
    return p;
}
int32_t seesvee_replace(const char *from, const char *to) {
    wchar_t *a = wide(from), *b = wide(to);
    int32_t result = a && b && MoveFileExW(a, b, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) ? 0 : (int32_t)GetLastError();
    LocalFree(a);
    LocalFree(b);
    return result;
}
#else
#include <errno.h>
#include <stdio.h>
#include <sys/stat.h>
int32_t seesvee_replace(const char *from, const char *to) {
    struct stat dest;
    if (lstat(to, &dest) == 0) {
        if (!S_ISREG(dest.st_mode)) return EINVAL;
        if (chmod(from, dest.st_mode & 0777) != 0) return errno;
    } else if (errno != ENOENT) return errno;
    return rename(from, to) == 0 ? 0 : errno;
}
#endif
