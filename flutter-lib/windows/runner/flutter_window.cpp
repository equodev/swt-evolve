#include "flutter_window.h"

#include <optional>
#include <string>
#include <variant>

#include "boot_trace.h"
#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

// Maps a CSD edge name (see CsdResizeEdges in csd_scaffold.dart) to the Win32 hit-test code
// that starts the matching OS resize drag. Returns 0 for an unknown edge.
WPARAM HitTestForEdge(const std::string& edge) {
  if (edge == "LEFT") return HTLEFT;
  if (edge == "RIGHT") return HTRIGHT;
  if (edge == "TOP") return HTTOP;
  if (edge == "BOTTOM") return HTBOTTOM;
  if (edge == "TOP_LEFT") return HTTOPLEFT;
  if (edge == "TOP_RIGHT") return HTTOPRIGHT;
  if (edge == "BOTTOM_LEFT") return HTBOTTOMLEFT;
  if (edge == "BOTTOM_RIGHT") return HTBOTTOMRIGHT;
  return 0;
}

// Reads the "edge" string out of a method call's argument map.
std::string EdgeArgument(const flutter::MethodCall<flutter::EncodableValue>& call) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!args) return std::string();
  auto it = args->find(flutter::EncodableValue("edge"));
  if (it == args->end()) return std::string();
  const auto* edge = std::get_if<std::string>(&it->second);
  return edge ? *edge : std::string();
}

}  // namespace

FlutterDesktopEngineRef FlutterWindow::one_engine_ = nullptr;
FlutterWindow* FlutterWindow::one_engine_window_ = nullptr;
std::map<int64_t, FlutterWindow*> FlutterWindow::views_;
std::set<FlutterWindow*> FlutterWindow::waiting_for_frame_;

namespace {

// An engine id is a pointer's worth: read whole.
std::optional<int64_t> Int64Argument(const flutter::MethodCall<flutter::EncodableValue>& call,
                                     const char* key) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!args) return std::nullopt;
  auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return std::nullopt;
  if (const auto* narrow = std::get_if<int32_t>(&it->second)) return *narrow;
  if (const auto* wide = std::get_if<int64_t>(&it->second)) return *wide;
  return std::nullopt;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  if (shares_engine_) {
    return CreateView(frame.right - frame.left, frame.bottom - frame.top);
  }

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = boot_trace::Step("FlutterViewController (engine start)", [&] {
    return std::make_unique<flutter::FlutterViewController>(
        frame.right - frame.left, frame.bottom - frame.top, project_);
  });
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  boot_trace::Step("RegisterPlugins", [&] { RegisterPlugins(flutter_controller_->engine()); });
  SetupWindowChannel(flutter_controller_->engine()->messenger(), "dev.equo.swt/window");
  if (starts_one_engine_ && one_engine_window_ == nullptr) {
    one_engine_window_ = this;
    SetupViewsChannel();
  }
  if (reports_assistive_technology_) {
    a11y_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        flutter_controller_->engine()->messenger(), "dev.equo.swt/accessibility",
        &flutter::StandardMethodCodec::GetInstance());
  }
  boot_trace::Step("SetChildContent",
                   [&] { SetChildContent(flutter_controller_->view()->GetNativeWindow()); });

  if (one_engine_window_ == this) {
    // The engine keeps one next-frame callback, which a shell view created before this window's
    // first frame takes over: both wait in the same set.
    waiting_for_frame_.insert(this);
    flutter_controller_->engine()->SetNextFrameCallback([]() { ShowWaitingViews(nullptr); });
  } else {
    flutter_controller_->engine()->SetNextFrameCallback([&]() {
      this->Show();
    });
  }

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  boot_trace::Step("ForceRedraw", [&] { flutter_controller_->ForceRedraw(); });

  return true;
}

bool FlutterWindow::CreateView(int width, int height) {
  if (one_engine_ == nullptr || one_engine_window_ == nullptr) {
    return false;
  }
  FlutterDesktopViewControllerProperties properties = {width, height};
  view_controller_ = FlutterDesktopEngineCreateViewController(one_engine_, &properties);
  if (view_controller_ == nullptr) {
    return false;
  }
  view_id_ = FlutterDesktopViewControllerGetViewId(view_controller_);
  SetupWindowChannel(one_engine_window_->flutter_controller_->engine()->messenger(),
                     "dev.equo.swt/window/" + std::to_string(view_id_));
  SetChildContent(FlutterDesktopViewGetHWND(FlutterDesktopViewControllerGetView(view_controller_)));
  views_[view_id_] = this;
  // Shown on its first frame, as the Display's window is.
  waiting_for_frame_.insert(this);
  FlutterDesktopEngineSetNextFrameCallback(one_engine_, &FlutterWindow::ShowWaitingViews, nullptr);
  FlutterDesktopViewControllerForceRedraw(view_controller_);
  if (one_engine_window_->views_channel_) {
    one_engine_window_->views_channel_->InvokeMethod(
        "opened", std::make_unique<flutter::EncodableValue>(ViewEntry()));
  }
  return true;
}

void FlutterWindow::ShowWaitingViews(void* /*user_data*/) {
  std::set<FlutterWindow*> waiting;
  waiting.swap(waiting_for_frame_);
  for (FlutterWindow* window : waiting) {
    window->Show();
  }
}

flutter::EncodableValue FlutterWindow::ViewEntry() const {
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("viewId"), flutter::EncodableValue(view_id_)},
      {flutter::EncodableValue("widgetName"), flutter::EncodableValue(widget_name_)},
      {flutter::EncodableValue("widgetId"), flutter::EncodableValue(widget_id_)},
      {flutter::EncodableValue("channel"),
       flutter::EncodableValue("dev.equo.swt/window/" + std::to_string(view_id_))},
  });
}

void FlutterWindow::ReleaseView() {
  if (view_controller_ == nullptr) {
    return;
  }
  waiting_for_frame_.erase(this);
  views_.erase(view_id_);
  // Out of the app before the view leaves the engine.
  if (one_engine_window_ != nullptr && one_engine_window_->views_channel_) {
    one_engine_window_->views_channel_->InvokeMethod(
        "closed", std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
                      {flutter::EncodableValue("viewId"), flutter::EncodableValue(view_id_)}}));
  }
  if (window_channel_) {
    window_channel_->SetMethodCallHandler(nullptr);
    window_channel_.reset();
  }
  // Destroying the view sends this window WM_PARENTNOTIFY; it must not reach a controller being
  // destroyed.
  FlutterDesktopViewControllerRef controller = view_controller_;
  view_controller_ = nullptr;
  FlutterDesktopViewControllerDestroy(controller);
}

void FlutterWindow::SetupViewsChannel() {
  views_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "dev.equo.swt/views",
      &flutter::StandardMethodCodec::GetInstance());
  views_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "multiView") {
          result->NotImplemented();
          return;
        }
        // Dart names its engine, and every window from here is a view of it. Answered with this
        // window's view, the engine's implicit one.
        auto engine_id = Int64Argument(call, "engineId");
        FlutterDesktopEngineRef engine = engine_id ? FlutterDesktopEngineForId(*engine_id) : nullptr;
        if (engine == nullptr) {
          result->Success();
          return;
        }
        one_engine_ = engine;
        flutter::EncodableList windows;
        for (const auto& [id, window] : views_) {
          windows.push_back(window->ViewEntry());
        }
        result->Success(flutter::EncodableValue(flutter::EncodableMap{
            {flutter::EncodableValue("primary"),
             flutter::EncodableValue(static_cast<int64_t>(flutter_controller_->view_id()))},
            {flutter::EncodableValue("windows"), flutter::EncodableValue(windows)},
        }));
      });
}

void FlutterWindow::SetupWindowChannel(flutter::BinaryMessenger* messenger, const std::string& name) {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, name, &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "bootTrace") {
          result->Success(flutter::EncodableValue(boot_trace::Steps()));
          return;
        }
        HWND hwnd = GetHandle();
        if (!hwnd) {
          result->Success();
          return;
        }
        // Posted, not called: ShowWindow runs the resize synchronously, re-entering the window
        // procedure while this method-call handler is still on the engine's stack. The child
        // Flutter view then misses the new size and the window paints its old frame over an
        // unpainted rest. WM_SYSCOMMAND off the pump does the same work at a safe point -- the
        // same reason "close" below is posted rather than run inline.
        if (method == "minimize") {
          ::PostMessage(hwnd, WM_SYSCOMMAND, SC_MINIMIZE, 0);
        } else if (method == "maximize") {
          ::PostMessage(hwnd, WM_SYSCOMMAND, SC_MAXIMIZE, 0);
        } else if (method == "restore") {
          ::PostMessage(hwnd, WM_SYSCOMMAND, SC_RESTORE, 0);
        } else if (method == "close") {
          // Runs the normal WM_CLOSE teardown, so the pump reports -1 and the SWT side shuts
          // down exactly as it does for an OS-driven close.
          ::PostMessage(hwnd, WM_CLOSE, 0, 0);
        } else if (method == "beginMove") {
          // Hands the in-flight mouse-down to the OS move loop, as dragging the system title bar
          // would. It blocks until the drag ends -- native SWT blocks in the same loop.
          ::ReleaseCapture();
          ::SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else if (method == "beginResize") {
          WPARAM hit_test = HitTestForEdge(EdgeArgument(call));
          if (hit_test != 0) {
            ::ReleaseCapture();
            ::SendMessage(hwnd, WM_NCLBUTTONDOWN, hit_test, 0);
          }
        } else {
          result->NotImplemented();
          return;
        }
        result->Success();
      });
}

void FlutterWindow::OnDestroy() {
  if (shares_engine_) {
    ReleaseView();
    Win32Window::OnDestroy();
    return;
  }
  if (one_engine_window_ == this) {
    waiting_for_frame_.erase(this);
    // Every other window is a view of this window's engine, so their views go before it.
    std::map<int64_t, FlutterWindow*> views;
    views.swap(views_);
    for (const auto& [id, window] : views) {
      window->ReleaseView();
    }
    if (views_channel_) {
      views_channel_->SetMethodCallHandler(nullptr);
      views_channel_.reset();
    }
    one_engine_ = nullptr;
    one_engine_window_ = nullptr;
  }
  if (window_channel_) {
    window_channel_->SetMethodCallHandler(nullptr);
    window_channel_.reset();
  }
  a11y_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_.reset();
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  } else if (view_controller_) {
    LRESULT result;
    if (FlutterDesktopViewControllerHandleTopLevelWindowProc(view_controller_, hwnd, message,
                                                             wparam, lparam, &result)) {
      return result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_SETTINGCHANGE:
      if (wparam == SPI_SETSCREENREADER && a11y_channel_) {
        a11y_channel_->InvokeMethod(
            "assistiveTechnology",
            std::make_unique<flutter::EncodableValue>(AssistiveTechnologyActive()));
      }
      break;
    case WM_ACTIVATE:
      // The CSD title-bar glyphs lighten when the window is inactive, mirroring the system one.
      if (window_channel_) {
        window_channel_->InvokeMethod(
            "active", std::make_unique<flutter::EncodableValue>(
                          wparam != WA_INACTIVE));
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
