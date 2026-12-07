/*
 * The "secure" C runtime functions (the *_s() family) that libcurl calls.
 *
 * Windows XP's msvcrt.dll has none of them, and a program that imports one
 * does not load there at all. libcurl is linked statically, and refers to
 * them as DLL imports, i.e. through the import pointers that are defined
 * here. With those found in this file first, the linker never looks them up
 * in msvcrt.dll.
 *
 * Only what libcurl uses is here, with the semantics it relies on: errors are
 * returned, the invalid parameter handler is never called.
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <_mingw.h>

#ifndef _TRUNCATE
#define _TRUNCATE ((size_t)-1)
#endif
#ifndef STRUNCATE
#define STRUNCATE 80
#endif

static errno_t __cdecl legacy_wcsncpy_s(wchar_t *dst, size_t size,
					const wchar_t *src, size_t count)
{
	size_t len = 0;
	errno_t ret = 0;

	if (!dst || !size)
		return EINVAL;
	if (!src) {
		dst[0] = L'\0';
		return EINVAL;
	}
	while (len < count && src[len])
		len++;
	if (len >= size) {
		if (count != _TRUNCATE) {
			dst[0] = L'\0';
			return ERANGE;
		}
		len = size - 1;
		ret = STRUNCATE;
	}
	memcpy(dst, src, len * sizeof(wchar_t));
	dst[len] = L'\0';
	return ret;
}

static errno_t __cdecl legacy_wcscpy_s(wchar_t *dst, size_t size,
				       const wchar_t *src)
{
	errno_t ret = legacy_wcsncpy_s(dst, size, src, _TRUNCATE);

	/* Unlike wcsncpy_s(..., _TRUNCATE), this one never truncates. */
	if (ret == STRUNCATE) {
		dst[0] = L'\0';
		ret = ERANGE;
	}
	return ret;
}

/*
 * Both conversions report the number of characters converted *including*
 * the terminating NUL, and with no destination that is the size needed.
 */
static errno_t __cdecl legacy_mbstowcs_s(size_t *converted, wchar_t *dst,
					 size_t size, const char *src,
					 size_t count)
{
	size_t len;
	errno_t ret = 0;

	if (converted)
		*converted = 0;
	if (!src || (!dst && size) || (dst && !size))
		return EINVAL;
	len = mbstowcs(NULL, src, 0);
	if (len == (size_t)-1) {
		if (dst)
			dst[0] = L'\0';
		return EILSEQ;
	}
	if (!dst) {
		if (converted)
			*converted = len + 1;
		return 0;
	}
	if (count != _TRUNCATE && len > count)
		len = count;
	if (len >= size) {
		if (count != _TRUNCATE) {
			dst[0] = L'\0';
			return ERANGE;
		}
		len = size - 1;
		ret = STRUNCATE;
	}
	len = mbstowcs(dst, src, len);
	if (len == (size_t)-1) {
		dst[0] = L'\0';
		return EILSEQ;
	}
	dst[len] = L'\0';
	if (converted)
		*converted = len + 1;
	return ret;
}

static errno_t __cdecl legacy_wcstombs_s(size_t *converted, char *dst,
					 size_t size, const wchar_t *src,
					 size_t count)
{
	size_t len;
	errno_t ret = 0;

	if (converted)
		*converted = 0;
	if (!src || (!dst && size) || (dst && !size))
		return EINVAL;
	len = wcstombs(NULL, src, 0);
	if (len == (size_t)-1) {
		if (dst)
			dst[0] = '\0';
		return EILSEQ;
	}
	if (!dst) {
		if (converted)
			*converted = len + 1;
		return 0;
	}
	if (count != _TRUNCATE && len > count)
		len = count;
	if (len >= size) {
		if (count != _TRUNCATE) {
			dst[0] = '\0';
			return ERANGE;
		}
		len = size - 1;
		ret = STRUNCATE;
	}
	/*
	 * wcstombs() stops before a multi-byte character that does not fit,
	 * so the result can be shorter than len, never longer.
	 */
	len = wcstombs(dst, src, len);
	if (len == (size_t)-1) {
		dst[0] = '\0';
		return EILSEQ;
	}
	dst[len] = '\0';
	if (converted)
		*converted = len + 1;
	return ret;
}

static errno_t __cdecl legacy_freopen_s(FILE **file, const char *name,
					const char *mode, FILE *stream)
{
	if (!file)
		return EINVAL;
	*file = NULL;
	if (!mode || !stream)
		return EINVAL;
	errno = 0;
	*file = freopen(name, mode, stream);
	if (!*file)
		return errno ? errno : EINVAL;
	return 0;
}

/*
 * The import pointers. A reference to a dllimport function, which is how the
 * headers declare these, is a reference to such a pointer.
 */
errno_t (__cdecl *__MINGW_IMP_SYMBOL(wcsncpy_s))(wchar_t *, size_t,
	const wchar_t *, size_t) = legacy_wcsncpy_s;
errno_t (__cdecl *__MINGW_IMP_SYMBOL(wcscpy_s))(wchar_t *, size_t,
	const wchar_t *) = legacy_wcscpy_s;
errno_t (__cdecl *__MINGW_IMP_SYMBOL(mbstowcs_s))(size_t *, wchar_t *, size_t,
	const char *, size_t) = legacy_mbstowcs_s;
errno_t (__cdecl *__MINGW_IMP_SYMBOL(wcstombs_s))(size_t *, char *, size_t,
	const wchar_t *, size_t) = legacy_wcstombs_s;
errno_t (__cdecl *__MINGW_IMP_SYMBOL(freopen_s))(FILE **, const char *,
	const char *, FILE *) = legacy_freopen_s;
