package com.equo.chromium.swt;

import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.ParameterizedType;
import java.lang.reflect.Proxy;
import java.lang.reflect.Type;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CompletableFuture;

import org.eclipse.swt.SWT;
import org.eclipse.swt.SWTException;
import org.eclipse.swt.widgets.DartWidget;
import org.eclipse.swt.widgets.Display;

import dev.equo.swt.BrowserScripting;

/**
 * What {@link Browser#getWebBrowser()} returns when Equo Chromium is installed beside Evolve: an
 * Equo Chromium {@code ChromiumBrowser} that drives this Browser. Apps written against Equo
 * Chromium cast {@code getWebBrowser()} to it without a null check, and there is no CEF browser
 * behind an Evolve one to hand them.
 *
 * <p>It is a dynamic proxy rather than a class implementing the interface, so it works with
 * whichever Equo Chromium version the app ships: a method this one does not map answers with its
 * return type's empty value. Console listeners are accepted and never called.
 *
 * <p>Equo Chromium takes calls from any thread, a Browser only from its UI thread: calls from
 * another thread run there, posted when they return nothing and waited for otherwise. Once the
 * Browser or its Display is disposed, every call answers the empty value.
 */
final class ChromiumBrowserAdapter implements InvocationHandler {

    private static final String API = "com.equo.chromium.ChromiumBrowser";

    private final Browser browser;
    private final Display display;

    private ChromiumBrowserAdapter(Browser browser) {
        this.browser = browser;
        this.display = browser.getDisplay();
    }

    /** The adapter for {@code browser}, or null when Equo Chromium is not on the classpath. */
    static Object create(Browser browser) {
        Class<?> api;
        try {
            api = Class.forName(API, false, ChromiumBrowserAdapter.class.getClassLoader());
        } catch (ClassNotFoundException | LinkageError e) {
            return null;
        }
        return Proxy.newProxyInstance(api.getClassLoader(), new Class<?>[]{api}, new ChromiumBrowserAdapter(browser));
    }

    @Override
    public Object invoke(Object proxy, Method method, Object[] args) {
        Object arg = args != null && args.length > 0 ? args[0] : null;
        switch (method.getName()) {
            case "equals":
                return proxy == arg;
            case "hashCode":
                return System.identityHashCode(proxy);
            case "toString":
                return "ChromiumBrowser on " + browser;
            case "isClosed":
                return browser.isDisposed();
            case "isCreated":
                return CompletableFuture.completedFuture(!browser.isDisposed());
            case "getUIComponent":
                return browser;
            default:
                return onUiThread(method, arg);
        }
    }

    private Object onUiThread(Method method, Object arg) {
        try {
            if (display.isDisposed()) return emptyValue(method);
            if (display.getThread() == Thread.currentThread()) return call(method, arg);
            if (method.getReturnType() == void.class) {
                display.asyncExec(() -> call(method, arg));
                return null;
            }
            Object[] result = {emptyValue(method)};
            display.syncExec(() -> result[0] = call(method, arg));
            return result[0];
        } catch (SWTException e) {
            if (e.code != SWT.ERROR_DEVICE_DISPOSED) throw e;
            return emptyValue(method);
        }
    }

    private Object call(Method method, Object arg) {
        if (browser.isDisposed()) return emptyValue(method);
        switch (method.getName()) {
            case "setUrl":
                return browser.setUrl((String) arg);
            case "setText":
                return browser.setText((String) arg);
            case "getUrl":
                return browser.getUrl();
            case "executeJavaScript":
            case "executeJavacript": // Equo Chromium's API also has this misspelled name.
                // Asynchronous in Equo Chromium: no result to wait for.
                BrowserScripting.executeAsync((DartWidget) browser.getImpl(), (String) arg);
                return null;
            case "reload":
                browser.refresh();
                return null;
            case "stop":
                browser.stop();
                return null;
            case "goBack":
                browser.back();
                return null;
            case "goForward":
                browser.forward();
                return null;
            case "canGoBack":
                return browser.isBackEnabled();
            case "canGoForward":
                return browser.isForwardEnabled();
            default:
                return emptyValue(method);
        }
    }

    private static Object emptyValue(Method method) {
        Class<?> type = method.getReturnType();
        if (type == boolean.class) return Boolean.FALSE;
        if (type == double.class) return 0d;
        if (type == float.class) return 0f;
        if (type == long.class) return 0L;
        if (type == int.class) return 0;
        if (type == short.class) return (short) 0;
        if (type == byte.class) return (byte) 0;
        if (type == char.class) return '\0';
        if (type == List.class) return Collections.emptyList();
        if (type == CompletableFuture.class) {
            Type generic = method.getGenericReturnType();
            boolean ofBoolean = generic instanceof ParameterizedType
                    && ((ParameterizedType) generic).getActualTypeArguments()[0] == Boolean.class;
            return CompletableFuture.completedFuture(ofBoolean ? Boolean.FALSE : null);
        }
        return null;
    }
}
