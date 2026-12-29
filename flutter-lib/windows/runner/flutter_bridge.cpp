#include "flutter_bridge.h"
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>
#include <chrono>
#include <climits>
#include <cmath>
#include <string>
#include <iostream>
#include <memory>
#include <filesystem> // For std::filesystem

#include "boot_trace.h"
#include "flutter_window.h"
#include "utils.h"
#include "resource.h"

// Or, use the address of an exported function
extern "C" __declspec(dllexport) void DummyExportedFunction()
{
    // This function exists solely to provide an address within the DLL.
}

static FlutterWindow* s_first_engine = nullptr;

// Whether some window has already been made responsible for ending the process (see SetOwnsAppExit).
static bool s_app_exit_owner_assigned = false;

// External app-bundle base directory set from Java (dev.equo.ewt.bundleDir). When non-empty
// it overrides the GetDllPath() "next to myself" lookup so the bridge can boot a bundle it
// does not sit beside. The DartProject is created with <base>\data, so this must be the dir
// that CONTAINS data\ (the Windows release dir). Empty selects the GetDllPath() lookup.
static std::wstring g_bundle_override;

// Converts a UTF-8 std::string to a UTF-16 std::wstring for the Win32 *W APIs.
static std::wstring Utf16FromUtf8(const std::string& utf8) {
    if (utf8.empty()) {
        return std::wstring();
    }
    int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), (int)utf8.size(), nullptr, 0);
    if (len <= 0) {
        return std::wstring();
    }
    std::wstring wstr(len, L'\0');
    ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), (int)utf8.size(), &wstr[0], len);
    return wstr;
}

std::wstring GetDllPath() {
    HMODULE hModule = NULL;

    void* address_in_dll = &DummyExportedFunction;

    if (GetModuleHandleExW( // Use the Wide version of the function
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        (LPCWSTR)address_in_dll, // Cast to LPCWSTR for wide char
        &hModule
    ))
    {
        // Use a wide character buffer and GetModuleFileNameW
        wchar_t path[MAX_PATH];
        DWORD result = GetModuleFileNameW(hModule, path, MAX_PATH);
        if (result != 0 && result < MAX_PATH)
        {
            std::filesystem::path dll_path(path);
            return dll_path.parent_path().wstring();
        }
        else
        {
            // Use std::wcerr for wide string error output
            std::wcerr << L"Error getting DLL path with GetModuleFileNameW: " << GetLastError() << std::endl;
        }
    }
    else
    {
        // Use std::wcerr for wide string error output
        std::wcerr << L"Error getting module handle with GetModuleHandleExW: " << GetLastError() << std::endl;
    }
    return L""; // Return an empty wide string on failure
}

// Bundle base for the DartProject: the external override when set, else the DLL's own dir.
// The caller appends "\\data" (flutter_assets + app.so + icudtl live under data\).
static std::wstring BundleBase() {
    return g_bundle_override.empty() ? GetDllPath() : g_bundle_override;
}

// The entrypoint argument that tells Dart no screen reader runs (getFollowPlatformSemantics), so it
// declines the engine's request for the semantics tree.
static constexpr char kA11yOffArg[] = "a11y=off";

// Impeller compiles its pipelines on every engine start, on the UI thread. Java turns it off when
// shells get windows of their own, each with its own engine; text is then measured off it too.
static flutter::DartProject EngineProject(bool impeller) {
    flutter::DartProject project(BundleBase() + L"\\data");
    // With two GPUs, Windows otherwise renders on the power-saving one.
    project.set_gpu_preference(flutter::GpuPreference::HighPerformancePreference);
    if (!impeller) {
        project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
    }
    return project;
}

// Stores the external bundle base so BundleBase() points the engine at it.
extern "C" JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetBundleDir(JNIEnv* env, jclass cls, jstring dir) {
    if (dir == nullptr) {
        g_bundle_override.clear();
        return;
    }
    const char* c = env->GetStringUTFChars(dir, nullptr);
    g_bundle_override = (c != nullptr) ? Utf16FromUtf8(std::string(c)) : std::wstring();
    if (c != nullptr) env->ReleaseStringUTFChars(dir, c);
}

// Whether the F4 of an Alt+F4 the system took is still down, so its release is not delivered either.
static bool s_system_close_key_down = false;

// Alt+F4 is the system close: Win32 turns the press into SC_CLOSE and no control sees the key. The
// Flutter view would hand both the press and the release to the framework, so they never reach it.
static bool TakeSystemCloseKey(const MSG& msg) {
    if (msg.wParam != VK_F4) {
        return false;
    }
    if (msg.message == WM_SYSKEYDOWN && (HIWORD(msg.lParam) & KF_ALTDOWN)) {
        s_system_close_key_down = true;
        ::DefWindowProc(msg.hwnd, msg.message, msg.wParam, msg.lParam);
        return true;
    }
    if ((msg.message == WM_SYSKEYUP || msg.message == WM_KEYUP) && s_system_close_key_down) {
        s_system_close_key_down = false;
        return true;
    }
    return false;
}

int pumpMessages(int maxMessages) {
    ::MSG msg;
    int count = 0;
    for (int i = 0; i < maxMessages; i++) {
        if (::PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (TakeSystemCloseKey(msg)) {
                count++;
                continue;
            }
            ::TranslateMessage(&msg);
            ::DispatchMessage(&msg);
            count++;
        } else {
            break;
        }
    }
//    std::cout<<"Processed "<<count<<" messages"<<std::endl;
    return count;
}

void* initializeFlutterWindow(int port, void* parentWnd, int64_t widgetId, std::string widgetName, std::string theme, int backgroundColor, int parentBackgroundColor, bool impeller) {
    std::cout<<"InitializeFlutterWindow"<<std::endl;
  // Attach to console when present (e.g., 'flutter run') or create a new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  flutter::DartProject project = EngineProject(impeller);

  std::vector<std::string> arguments = {std::to_string(port), std::to_string(widgetId), widgetName, theme, std::to_string(backgroundColor), std::to_string(parentBackgroundColor)};
  project.set_dart_entrypoint_arguments(std::move(arguments));

  std::cout<<"InitializeFlutterWindow CreateWin"<<std::endl;

//   HWND parentWnd = CreateWindowW(kWindowClassName, L"mainWindow", WS_OVERLAPPEDWINDOW,
//       CW_USEDEFAULT, 0, CW_USEDEFAULT, 0, nullptr, nullptr, GetModuleHandle(nullptr), nullptr);

  FlutterWindow* window = new FlutterWindow(project);
  if (!s_first_engine) {
    s_first_engine = window;
  }

  if (!parentWnd)
  {
    std::cout<<"InitializeFlutterWindow - Headless mode (offscreen window)"<<__FILE__<<__LINE__<<std::endl;
    Win32Window::Point origin(10, 10);
    Win32Window::Size size(1280, 720);
    if (!window->Create(L"swtflutter", origin, size, 0, true)) {
      std::cout<<"InitializeFlutterWindow - Error1"<<__FILE__<<__LINE__<<std::endl;
      return 0;
    }
    window->SetQuitOnClose(true);
    pumpMessages(1);
    boot_trace::Recording() = false;
    return window;
  }

  RECT frame;
  GetClientRect((HWND)parentWnd, &frame);
  Win32Window::Point origin(0, 0);
  Win32Window::Size size(frame.right - frame.left, frame.bottom - frame.top);
  boot_trace::Recording() = false;
  if (!window->Create(L"swtflutter1", origin, size, (HWND)parentWnd), false) {
    return 0;
  }
//  window->SetQuitOnClose(true);

  return window;
}

// Creates a visible top-level window hosting the whole Display (desktop-native, 100% Flutter).
FlutterWindow* createDisplayWindow(int port, HWND owner, int64_t displayId, std::string widgetName, std::string theme, int backgroundColor, int width, int height, bool csdEnabled, bool impeller) {
    std::cout << "FlutterNative.createDisplayWindow port:" << port << " id:" << displayId
              << " name:" << widgetName << " " << width << "x" << height
              << " impeller:" << (impeller ? "on" : "off") << std::endl;

    if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
        CreateAndAttachConsole();
    }
    // COM is required by the Flutter Windows embedder/plugins. Harmless if already initialized.
    boot_trace::Step("CoInitializeEx", [] { ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED); });

    flutter::DartProject project = boot_trace::Step("DartProject", [&] { return EngineProject(impeller); });

    // Same arg layout as the embedded path: [port, id, name, theme, bg, parentBg], then a11y=off when
    // no screen reader runs. Passing the real widget background (not 0) avoids the Flutter theme
    // rendering a pure-black Display background.
    std::string bg = std::to_string(backgroundColor);
    std::vector<std::string> arguments = {std::to_string(port), std::to_string(displayId), widgetName, theme, bg, bg};
    const bool assistive = boot_trace::Step("AssistiveTechnologyActive", [] { return AssistiveTechnologyActive(); });
    if (!assistive) arguments.push_back(kA11yOffArg);
    project.set_dart_entrypoint_arguments(std::move(arguments));

    FlutterWindow* window = new FlutterWindow(project);
    window->SetReportsAssistiveTechnology(!assistive);
    if (widgetName == "Display") {
        window->SetStartsOneEngine();
    } else if (widgetName == "Shell" && FlutterWindow::HasOneEngine()) {
        window->ShareEngine(widgetName, displayId);
    }
    if (!s_first_engine) {
        s_first_engine = window;
    }

    Win32Window::Point origin(10, 10);
    Win32Window::Size size(width, height);
    // Client-Side Decorations: when Flutter draws this window's title bar (csd_scaffold.dart),
    // the OS frame is dropped in WM_NCCALCSIZE. Only the top-level Display window is frameless --
    // embedded views have no chrome to begin with. With CSD off nothing would draw a replacement,
    // so the OS frame has to stay.
    window->SetFrameless(csdEnabled);
    window->SetOwner(owner);
    // parentWnd = nullptr, headless = false -> a visible top-level window (WS_OVERLAPPEDWINDOW), owned
    // by |owner| when there is one. The window shows itself once Flutter's first frame is ready
    // (FlutterWindow::OnCreate -> Show()).
    if (!window->Create(Utf16FromUtf8(widgetName), origin, size, nullptr, false)) {
        std::cout << "createDisplayWindow - failed to create window" << std::endl;
        boot_trace::Recording() = false;
        return nullptr;
    }
    boot_trace::Recording() = false;
    // Closing the window is a request, not a fact: WM_CLOSE is vetoed so SWT.Close can run while the
    // window is still up (see Win32Window::MessageHandler). Every top-level window wants that.
    window->SetQuitOnClose(true);
    // Ending the process when destroyed is a different thing, and belongs to exactly one window --
    // the first, which hosts the Display. A detached shell's window must not take the application
    // down with it; see Win32Window::SetOwnsAppExit.
    if (!s_app_exit_owner_assigned) {
        s_app_exit_owner_assigned = true;
        window->SetOwnsAppExit(true);
    }
    return window;
}

// A Flutter "surface": either an embedded view (isWindow=false) or a standalone top-level window.
// On Windows both are a FlutterWindow; the tag selects the right disposal behaviour.
struct Surface {
    FlutterWindow* window;
    bool isWindow;
};

// =================================================================================================
// JNI entry points (dev.equo.swt.FlutterNative). One set of functions for both surface kinds.
// =================================================================================================

JNIEXPORT jlong JNICALL Java_dev_equo_swt_FlutterNative_Initialize(JNIEnv* env, jclass cls, jint port, jlong parent, jlong widget_id, jstring widget_name, jstring theme, jint background_color, jint parent_background_color, jint width, jint height, jboolean csd_enabled, jboolean impeller_enabled) {
    const char* name_c = env->GetStringUTFChars(widget_name, nullptr);
    std::string nameStr(name_c);
    env->ReleaseStringUTFChars(widget_name, name_c);

    const char* theme_c = env->GetStringUTFChars(theme, nullptr);
    std::string themeStr(theme_c);
    env->ReleaseStringUTFChars(theme, theme_c);

    FlutterWindow* window;
    bool isWindow;
    if (width > 0 && height > 0) {
        // For a window, |parent| is the surface of the window that owns this one, or 0 for none.
        Surface* owner = reinterpret_cast<Surface*>(parent);
        HWND ownerWnd = (owner && owner->window) ? owner->window->GetHandle() : nullptr;
        window = createDisplayWindow(port, ownerWnd, widget_id, nameStr, themeStr, background_color, width, height, csd_enabled == JNI_TRUE, impeller_enabled == JNI_TRUE);
        isWindow = true;
    } else {
        window = reinterpret_cast<FlutterWindow*>(initializeFlutterWindow(port, (void*)parent, widget_id, nameStr, themeStr, background_color, parent_background_color, impeller_enabled == JNI_TRUE));
        isWindow = false;
    }
    if (!window) {
        return 0;
    }
    return (jlong) new Surface{window, isWindow};
}

JNIEXPORT jlong JNICALL Java_dev_equo_swt_FlutterNative_GetView(JNIEnv* env, jclass cls, jlong context) {
    Surface* s = reinterpret_cast<Surface*>(context);
    return (jlong)((s && s->window) ? s->window->GetHandle() : nullptr);
}

JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_Dispose(JNIEnv* env, jclass cls, jlong context) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s) return;
    FlutterWindow* window = s->window;
    if (window) {
        if (!s->isWindow && window == s_first_engine) {
            // NOTE(elias): never destroy the first embedded engine — destroying it while another
            // engine is alive causes PostMessage failures and a CFG crash. Hide + reparent instead.
            window->Leak();
        } else {
            if (window == s_first_engine) {
                s_first_engine = nullptr;
            }
            window->Destroy();
        }
    }
    delete s;
}

JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_SetBounds(JNIEnv* env, jclass cls, jlong context, jint x, jint y, jint width, jint height, jint vx, jint vy, jint vwidth, jint vheight) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window) return;
    // For a window surface Java passes the window rect as both rects, so Win32Window::Move moves the
    // window and lets WM_SIZE resize the Flutter child. For an embedded surface the two rects differ.
    s->window->Move(Win32Window::Point(x, y), Win32Window::Size(width, height),
                    Win32Window::Point(vx, vy), Win32Window::Size(vwidth, vheight));
}

// Pumps up to maxMessages from the thread queue (headless measurement path).
JNIEXPORT jint JNICALL Java_dev_equo_swt_FlutterNative_PumpMessages(JNIEnv* env, jclass cls, jint maxMessages) {
    return pumpMessages(maxMessages);
}

// Pump takes no new message after this long: about one frame at 60 Hz.
static constexpr std::chrono::milliseconds kPumpBudget(16);

// Pumps a window surface's event loop. Returns -2 once per user close gesture (the window is still
// up — WM_CLOSE was vetoed, see Win32Window::MessageHandler) and -1 once the window is really gone
// (WM_QUIT seen). Both are FlutterNative's pump contract; -2 is PUMP_CLOSE_REQUESTED there.
JNIEXPORT jint JNICALL Java_dev_equo_swt_FlutterNative_Pump(JNIEnv* env, jclass cls, jlong context) {
    MSG msg;
    int count = 0;
    Surface* s = reinterpret_cast<Surface*>(context);
    const bool owns_exit = s && s->window && s->window->OwnsAppExit();
    // Bounded in time: a message can queue another (a frame drawn here can make the next one ready),
    // and then the queue never reads empty and the application's readAndDispatch loop never gets control
    // back. What is left waits for the next call; an idle WaitEvents returns at once for it. Posted
    // messages come before input, so input waits while frames keep queuing each other.
    const auto deadline = std::chrono::steady_clock::now() + kPumpBudget;
    while (::PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
        if (msg.message == WM_QUIT) {
            // The queue is the thread's, so this message reaches whichever window pumps next rather
            // than the one it is about. Only the window that owns the application's exit may take it
            // as its own death; anyone else puts it back, or the owner never sees it and the process
            // stays up with no window.
            if (owns_exit) {
                return -1;
            }
            ::PostQuitMessage(0);
            break;
        }
        if (TakeSystemCloseKey(msg)) {
            count++;
            continue;
        }
        ::TranslateMessage(&msg);
        ::DispatchMessage(&msg);
        count++;
        if (std::chrono::steady_clock::now() >= deadline) {
            break;
        }
    }
    if (s && s->window && s->window->TakeCloseRequest()) {
        return -2;
    }
    return count;
}

// The thread parked in WaitEvents, so Wake knows where to post. Written before each wait and read
// from another thread; a stale or zero value costs a failed post, never a wrong wake-up.
static volatile DWORD g_wait_thread_id = 0;

// Blocks until a message/input is available or up to |millis| ms, WITHOUT removing it (the idle sleep).
JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_WaitEvents(JNIEnv* env, jclass cls, jlong context, jint millis) {
    DWORD timeout = millis < 0 ? 0 : (DWORD)millis;
    g_wait_thread_id = ::GetCurrentThreadId();
    ::MsgWaitForMultipleObjectsEx(0, nullptr, timeout, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
}

// Ends a WaitEvents in progress from another thread — the SWT wake permit is a Java semaphore the
// Win32 wait cannot observe. A posted thread message satisfies QS_POSTMESSAGE, which QS_ALLINPUT
// covers, which is how native SWT's Display#wake does it.
JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_Wake(JNIEnv* env, jclass cls, jlong context) {
    DWORD target = g_wait_thread_id;
    if (target != 0) ::PostThreadMessage(target, WM_NULL, 0, 0);
}

JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_SetTitle(JNIEnv* env, jclass cls, jlong context, jstring title) {
    Surface* s = reinterpret_cast<Surface*>(context);
    const char* t = env->GetStringUTFChars(title, nullptr);
    std::string ts(t);
    env->ReleaseStringUTFChars(title, t);
    if (s && s->window) {
        HWND hwnd = s->window->GetHandle();
        if (hwnd) ::SetWindowTextW(hwnd, Utf16FromUtf8(ts).c_str());
    }
}

// The window's CONTENT origin in screen coordinates, packed (x << 32) | (y & 0xFFFFFFFF), or
// LLONG_MIN when there is no window. In logical pixels, the units SetBounds takes, so a position
// read back can be set again unchanged.
JNIEXPORT jlong JNICALL Java_dev_equo_swt_FlutterNative_GetOrigin(JNIEnv* env, jclass cls, jlong context) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window) return LLONG_MIN;
    HWND hwnd = s->window->GetHandle();
    if (!hwnd) return LLONG_MIN;
    POINT origin = {0, 0};
    if (!::ClientToScreen(hwnd, &origin)) return LLONG_MIN;
    const double scale = s->window->scale_factor();
    const LONG x = static_cast<LONG>(std::lround(origin.x / scale));
    const LONG y = static_cast<LONG>(std::lround(origin.y / scale));
    return (static_cast<jlong>(x) << 32)
            | (static_cast<jlong>(static_cast<uint32_t>(y)));
}

// The top of the work area of the monitor nearest a window rect, in the logical pixels SetBounds
// takes, or INT_MIN when there is no window. The monitor is the one Win32Window::Move measures a
// caption against, so a strip placed from Java and a caption placed here stop at the same edge.
JNIEXPORT jint JNICALL Java_dev_equo_swt_FlutterNative_GetWorkAreaTop(JNIEnv* env, jclass cls, jlong context, jint x, jint y, jint width, jint height) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window) return INT_MIN;
    const double scale = s->window->scale_factor();
    RECT rect = {static_cast<LONG>(x * scale), static_cast<LONG>(y * scale),
                 static_cast<LONG>((x + width) * scale), static_cast<LONG>((y + height) * scale)};
    MONITORINFO monitor = {sizeof(monitor)};
    if (!::GetMonitorInfo(::MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST), &monitor)) return INT_MIN;
    return static_cast<jint>(std::lround(monitor.rcWork.top / scale));
}

// The monitors and the zoom of every window are the Linux runner's only; here they answer
// FlutterNative's "unknown" and do nothing.
JNIEXPORT jintArray JNICALL Java_dev_equo_swt_FlutterNative_GetMonitors(JNIEnv* env, jclass cls) {
    return nullptr;
}

JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_SetWindowSystemZoom(JNIEnv* env, jclass cls, jint zoom) {}

// The scale the runner gives a window on this monitor (Win32Window::Create, WM_DPICHANGED).
static double MonitorScale(HMONITOR monitor) {
    return FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
}

// Where the OS pointer is, packed as GetOrigin packs a point, or LLONG_MIN. In the logical pixels
// of the monitor under it, the units a window on that monitor is placed and read back in.
JNIEXPORT jlong JNICALL Java_dev_equo_swt_FlutterNative_GetCursorLocation(JNIEnv* env, jclass cls) {
    POINT pointer;
    if (!::GetCursorPos(&pointer)) return LLONG_MIN;
    const double scale = MonitorScale(::MonitorFromPoint(pointer, MONITOR_DEFAULTTONEAREST));
    const LONG x = static_cast<LONG>(std::lround(pointer.x / scale));
    const LONG y = static_cast<LONG>(std::lround(pointer.y / scale));
    return (static_cast<jlong>(x) << 32)
            | (static_cast<jlong>(static_cast<uint32_t>(y)));
}

// Moves the OS pointer to a point in GetCursorLocation's units: onto the first monitor that holds
// the point at its own scale, else at the primary monitor's scale.
JNIEXPORT jboolean JNICALL Java_dev_equo_swt_FlutterNative_SetCursorLocation(JNIEnv* env, jclass cls, jint x, jint y) {
    struct Target {
        jint x, y;
        POINT physical;
        bool found;
    } target = {x, y, {0, 0}, false};
    ::EnumDisplayMonitors(nullptr, nullptr, [](HMONITOR monitor, HDC, LPRECT bounds, LPARAM data) -> BOOL {
        Target* t = reinterpret_cast<Target*>(data);
        const double scale = MonitorScale(monitor);
        const POINT physical = {static_cast<LONG>(std::lround(t->x * scale)),
                                static_cast<LONG>(std::lround(t->y * scale))};
        if (!::PtInRect(bounds, physical)) return TRUE;
        t->physical = physical;
        t->found = true;
        return FALSE;
    }, reinterpret_cast<LPARAM>(&target));
    if (!target.found) {
        const double scale = MonitorScale(::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY));
        target.physical = {static_cast<LONG>(std::lround(x * scale)), static_cast<LONG>(std::lround(y * scale))};
    }
    return ::SetCursorPos(target.physical.x, target.physical.y) ? JNI_TRUE : JNI_FALSE;
}

// Files to open reach a Windows application on its command line, not as events: there are none here.
JNIEXPORT jobjectArray JNICALL Java_dev_equo_swt_FlutterNative_TakeOpenedDocuments(JNIEnv* env, jclass cls) {
    return nullptr;
}

// Whether this window is the one the OS gives keyboard input to. The foreground window is the
// right test rather than GetActiveWindow, which is per-thread and answers for a thread whose
// windows are all in the background.
JNIEXPORT jboolean JNICALL Java_dev_equo_swt_FlutterNative_IsActive(JNIEnv* env, jclass cls, jlong context) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window) return JNI_FALSE;
    HWND hwnd = s->window->GetHandle();
    if (!hwnd) return JNI_FALSE;
    HWND fg = ::GetForegroundWindow();
    return (fg == hwnd || ::IsChild(hwnd, fg)) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_SetVisible(JNIEnv* env, jclass cls, jlong context, jboolean visible) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window) return;
    // Remembered, so the show that follows Flutter's first frame leaves a hidden window hidden.
    s->window->SetHiddenByRequest(!visible);
    HWND hwnd = s->window->GetHandle();
    if (!hwnd) return;
    // Hide, never destroy: a shell is hidden and re-shown freely during a layout, and rebuilding
    // the window each time would cost a new engine and lose the window's position.
    ::ShowWindow(hwnd, visible ? SW_SHOW : SW_HIDE);
}

// |owner| is the surface of the window that now owns this one, or 0 for none.
JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_SetOwner(JNIEnv* env, jclass cls, jlong context, jlong owner) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window || !s->isWindow) return;
    Surface* o = reinterpret_cast<Surface*>(owner);
    s->window->SetOwner((o && o->window) ? o->window->GetHandle() : nullptr);
}

// state: 0 = restore/normal, 1 = maximized, 2 = minimized, 3 = full screen.
JNIEXPORT void JNICALL Java_dev_equo_swt_FlutterNative_SetState(JNIEnv* env, jclass cls, jlong context, jint state) {
    Surface* s = reinterpret_cast<Surface*>(context);
    if (!s || !s->window) return;
    HWND hwnd = s->window->GetHandle();
    if (!hwnd) return;
    switch (state) {
        case 1:
            s->window->SetFullScreen(false);
            ::ShowWindow(hwnd, SW_MAXIMIZE);
            break;
        case 2: ::ShowWindow(hwnd, SW_MINIMIZE); break;
        case 3:
            // A minimized full-screen window comes back full screen.
            if (s->window->IsFullScreen() && ::IsIconic(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
            else s->window->SetFullScreen(true);
            break;
        default:
            if (s->window->IsFullScreen()) s->window->SetFullScreen(false);
            else ::ShowWindow(hwnd, SW_RESTORE);
            break;
    }
}
