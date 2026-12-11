#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <cstdint>
#include <map>
#include <memory>
#include <set>
#include <string>

#include "win32_window.h"

// Flutter exports these two from flutter_windows.dll but declares them in flutter_windows_internal.h,
// which its SDK does not ship. Declared here as that header declares them.
extern "C" {
typedef struct {
  int width;
  int height;
} FlutterDesktopViewControllerProperties;

// The engine whose id Dart reads as `PlatformDispatcher.instance.engineId`. Platform thread only.
FLUTTER_EXPORT FlutterDesktopEngineRef FlutterDesktopEngineForId(int64_t engine_id);

// A view of |engine|, which it does not take ownership of.
FLUTTER_EXPORT FlutterDesktopViewControllerRef FlutterDesktopEngineCreateViewController(
    FlutterDesktopEngineRef engine, const FlutterDesktopViewControllerProperties* properties);
}

// A window that does nothing but host a Flutter view.
//
// The client is one engine, and every window a view of it: the Display's window starts the engine
// (|SetStartsOneEngine|), and a shell's window of its own is a view of that engine (|ShareEngine|)
// once Dart has named it. Several engines in one process share one ANGLE display, and one engine
// making its context current clears another's state mid-draw.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Whether there is an engine a window can be a view of.
  static bool HasOneEngine() { return one_engine_ != nullptr; }

  // This window is the Display's: its engine is the one every other window becomes a view of. Set
  // before Create.
  void SetStartsOneEngine() { starts_one_engine_ = true; }

  // This window is a view of the one engine, drawing |widget_name|/|widget_id|. Set before Create.
  void ShareEngine(const std::string& widget_name, int64_t widget_id) {
    shares_engine_ = true;
    widget_name_ = widget_name;
    widget_id_ = widget_id;
  }

  // Whether Dart started without the semantics tree (a11y=off) and so has to hear when a screen
  // reader starts or stops. Set before Create.
  void SetReportsAssistiveTechnology(bool reports) { reports_assistive_technology_ = reports; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Registers the Client-Side-Decorations window channel (dev.equo.swt/window) that the
  // Flutter-drawn title bar drives -- its minimize/maximize/close buttons and its drag and
  // resize handles. The desktop counterpart of the browser's injected `window.equo.*`.
  void SetupWindowChannel(flutter::BinaryMessenger* messenger, const std::string& name);

  // The views channel (dev.equo.swt/views) on the Display window's engine: `multiView` from Dart,
  // `opened` and `closed` to it.
  void SetupViewsChannel();

  // What a shell's window, as a view, needs from OnCreate.
  bool CreateView(int width, int height);

  // Takes this window's view off the one engine, which keeps running.
  void ReleaseView();

  // The views' map entry for Dart.
  flutter::EncodableValue ViewEntry() const;

  // The engine drew a frame: every view waiting for its first one is shown. One callback serves
  // them all, since the engine keeps one.
  static void ShowWaitingViews(void* user_data);

  static FlutterDesktopEngineRef one_engine_;
  static FlutterWindow* one_engine_window_;
  static std::map<int64_t, FlutterWindow*> views_;
  static std::set<FlutterWindow*> waiting_for_frame_;

  bool starts_one_engine_ = false;
  bool shares_engine_ = false;
  std::string widget_name_;
  int64_t widget_id_ = 0;
  int64_t view_id_ = -1;

  // This window's view of the one engine, in place of an engine of its own.
  FlutterDesktopViewControllerRef view_controller_ = nullptr;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> views_channel_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // The CSD window channel; null for embedded/headless surfaces that have no window chrome.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;

  bool reports_assistive_technology_ = false;

  // Reports to Dart a screen reader that starts or stops after the engine started
  // (dev.equo.swt/accessibility, `assistiveTechnology`); null unless reports_assistive_technology_.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> a11y_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
