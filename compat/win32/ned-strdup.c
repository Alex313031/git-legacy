/*
 * strdup() for everything that is linked statically, when nedmalloc replaces
 * the allocator.
 *
 * nedmalloc takes over by defining malloc(), free() and friends itself, and
 * that reaches the static libraries too: libcurl and OpenSSL allocate and
 * free with nedmalloc without knowing it. The C runtime's own _strdup() does
 * not: it allocates on msvcrt.dll's heap, and the libraries then hand that
 * memory to nedmalloc's free(), which crashes. Git avoids this in its own
 * code with OVERRIDE_STRDUP, a macro the libraries never see.
 *
 * So the functions are defined here, under the names and the import pointers
 * the libraries refer to, which keeps the linker from taking msvcrt.dll's.
 */
#include <stddef.h>
#include <_mingw.h>

/*
 * Declared by hand: <string.h> and <wchar.h> declare the functions defined
 * below as imports from a DLL, which they must not be here.
 */
void *__cdecl malloc(size_t size);
void *__cdecl memcpy(void *dst, const void *src, size_t size);
size_t __cdecl strlen(const char *s);
size_t __cdecl wcslen(const wchar_t *s);

char *__cdecl _strdup(const char *s)
{
	size_t len;
	char *copy;

	if (!s)
		return NULL;
	len = strlen(s) + 1;
	copy = malloc(len);
	if (copy)
		memcpy(copy, s, len);
	return copy;
}

char *__cdecl strdup(const char *s)
{
	return _strdup(s);
}

wchar_t *__cdecl _wcsdup(const wchar_t *s)
{
	size_t size;
	wchar_t *copy;

	if (!s)
		return NULL;
	size = (wcslen(s) + 1) * sizeof(wchar_t);
	copy = malloc(size);
	if (copy)
		memcpy(copy, s, size);
	return copy;
}

wchar_t *__cdecl wcsdup(const wchar_t *s)
{
	return _wcsdup(s);
}

char *(__cdecl *__MINGW_IMP_SYMBOL(_strdup))(const char *) = _strdup;
char *(__cdecl *__MINGW_IMP_SYMBOL(strdup))(const char *) = strdup;
wchar_t *(__cdecl *__MINGW_IMP_SYMBOL(_wcsdup))(const wchar_t *) = _wcsdup;
wchar_t *(__cdecl *__MINGW_IMP_SYMBOL(wcsdup))(const wchar_t *) = wcsdup;
