#ifndef FLUTTER_BRIDGE_H_
#define FLUTTER_BRIDGE_H_

#include <jni.h>

#ifdef FLUTTER_LIBRARY_EXPORTS
#define FLUTTER_LIBRARY_API __attribute__((visibility("default")))
#else
#define FLUTTER_LIBRARY_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

// JNI entry points (dev.equo.swt.FlutterNative). One set of functions for both surface kinds —
// an embedded view inside a native SWT parent, or a standalone top-level Display window.
JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_Initialize(JNIEnv *env, jclass cls, jint port, jlong parent,
                                           jlong widget_id, jstring widget_name, jstring theme,
                                           jint background_color, jint parent_background_color,
                                           jint width, jint height, jboolean csd_enabled,
                                           jboolean impeller_enabled);

JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_GetView(JNIEnv *env, jclass cls, jlong context);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_Dispose(JNIEnv *env, jclass cls, jlong context);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetBounds(JNIEnv *env, jclass cls, jlong context, jint x, jint y,
                                          jint width, jint height, jint vx, jint vy, jint vwidth,
                                          jint vheight);

JNIEXPORT jint JNICALL
Java_dev_equo_swt_FlutterNative_PumpMessages(JNIEnv *env, jclass cls, jint maxMessages);

JNIEXPORT jint JNICALL
Java_dev_equo_swt_FlutterNative_Pump(JNIEnv *env, jclass cls, jlong context);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_WaitEvents(JNIEnv *env, jclass cls, jlong context, jint millis);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_Wake(JNIEnv *env, jclass cls, jlong context);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetTitle(JNIEnv *env, jclass cls, jlong context, jstring title);

// Declared here, like every other entry point: JNIEXPORT only exports the symbol, and it is this
// block's `extern "C"` that keeps the name undecorated. A definition the header does not reach
// still compiles and still exports -- under its C++-mangled name, which the JVM never looks up.
JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_GetOrigin(JNIEnv *env, jclass cls, jlong context);

JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_FlutterNative_IsActive(JNIEnv *env, jclass cls, jlong context);

JNIEXPORT jint JNICALL
Java_dev_equo_swt_FlutterNative_GetWorkAreaTop(JNIEnv *env, jclass cls, jlong context, jint x, jint y,
                                               jint width, jint height);

JNIEXPORT jintArray JNICALL
Java_dev_equo_swt_FlutterNative_GetMonitors(JNIEnv *env, jclass cls);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetWindowSystemZoom(JNIEnv *env, jclass cls, jint zoom);

JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_GetCursorLocation(JNIEnv *env, jclass cls);

JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_FlutterNative_SetCursorLocation(JNIEnv *env, jclass cls, jint x, jint y);

JNIEXPORT jobjectArray JNICALL
Java_dev_equo_swt_FlutterNative_TakeOpenedDocuments(JNIEnv *env, jclass cls);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetVisible(JNIEnv *env, jclass cls, jlong context, jboolean visible);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetOwner(JNIEnv *env, jclass cls, jlong context, jlong owner);

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetState(JNIEnv *env, jclass cls, jlong context, jint state);

// dev.equo.swt.GLNative, in gl_context.cc.
JNIEXPORT jlong JNICALL
Java_dev_equo_swt_GLNative_Create(JNIEnv *env, jclass cls, jintArray glData, jlong share, jint width,
                                  jint height);

JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_GLNative_SetSize(JNIEnv *env, jclass cls, jlong handle, jint width, jint height);

JNIEXPORT void JNICALL
Java_dev_equo_swt_GLNative_MakeCurrent(JNIEnv *env, jclass cls, jlong handle);

JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_GLNative_IsCurrent(JNIEnv *env, jclass cls, jlong handle);

JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_GLNative_Swap(JNIEnv *env, jclass cls, jlong handle, jintArray pixels, jint width,
                                jint height);

JNIEXPORT void JNICALL
Java_dev_equo_swt_GLNative_Destroy(JNIEnv *env, jclass cls, jlong handle);

#ifdef __cplusplus
}
#endif

#endif // FLUTTER_BRIDGE_H_
