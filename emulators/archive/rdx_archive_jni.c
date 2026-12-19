/* JNI bindings of librdxarchive for io.github.nelloascioneweb.retrodex.engine.NativeArchive. */
#include <jni.h>
#include <stdint.h>
#include <string.h>
#include "rdx_archive.h"

#define FN(name) Java_io_github_nelloascioneweb_retrodex_engine_NativeArchive_##name

JNIEXPORT jlong JNICALL FN(open)(JNIEnv *env, jclass cls, jint fd)
{
	return (jlong)(intptr_t)rdx_open_fd(fd);
}

/*
 * Next entry: its name as UTF-8 bytes (null at the end), and in info[]
 * size, isDirectory, encrypted. Throws IOException on a read error.
 */
JNIEXPORT jbyteArray JNICALL FN(next)(JNIEnv *env, jclass cls, jlong handle, jlongArray info)
{
	struct rdx_archive *r = (struct rdx_archive *)(intptr_t)handle;
	const char *name;
	int64_t size;
	int dir, enc;
	int rc = rdx_next(r, &name, &size, &dir, &enc);
	if (rc < 0) {
		(*env)->ThrowNew(env, (*env)->FindClass(env, "java/io/IOException"), rdx_error(r));
		return NULL;
	}
	if (rc == 0)
		return NULL;
	jlong v[3] = { size, dir, enc };
	(*env)->SetLongArrayRegion(env, info, 0, 3, v);
	jsize n = (jsize)strlen(name);
	jbyteArray out = (*env)->NewByteArray(env, n);
	(*env)->SetByteArrayRegion(env, out, 0, n, (const jbyte *)name);
	return out;
}

JNIEXPORT jint JNICALL FN(read)(JNIEnv *env, jclass cls, jlong handle, jbyteArray buf, jint off, jint len)
{
	struct rdx_archive *r = (struct rdx_archive *)(intptr_t)handle;
	jbyte *p = (*env)->GetPrimitiveArrayCritical(env, buf, NULL);
	int64_t n = rdx_read(r, p + off, (size_t)len);
	(*env)->ReleasePrimitiveArrayCritical(env, buf, p, 0);
	if (n < 0) {
		(*env)->ThrowNew(env, (*env)->FindClass(env, "java/io/IOException"), rdx_error(r));
		return -1;
	}
	return (jint)n;
}

JNIEXPORT jlong JNICALL FN(position)(JNIEnv *env, jclass cls, jlong handle)
{
	return rdx_position((struct rdx_archive *)(intptr_t)handle);
}

JNIEXPORT void JNICALL FN(close)(JNIEnv *env, jclass cls, jlong handle)
{
	rdx_close((struct rdx_archive *)(intptr_t)handle);
}
