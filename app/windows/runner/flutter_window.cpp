#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

COLORREF ToColorRef(const flutter::EncodableValue& color) {
  const auto argb = color.LongValue();
  return RGB(argb >> 16, argb >> 8, argb);
}

void SetTitleBar(HWND window, const flutter::EncodableMap& style) {
  const BOOL dark = std::get<bool>(style.at(flutter::EncodableValue("dark")));
  const COLORREF background =
      ToColorRef(style.at(flutter::EncodableValue("background")));
  const COLORREF foreground =
      ToColorRef(style.at(flutter::EncodableValue("foreground")));
  DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark,
                        sizeof(dark));
  DwmSetWindowAttribute(window, DWMWA_CAPTION_COLOR, &background,
                        sizeof(background));
  DwmSetWindowAttribute(window, DWMWA_TEXT_COLOR, &foreground,
                        sizeof(foreground));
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

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  flutter::MethodChannel<> channel(flutter_controller_->engine()->messenger(),
                                   "apollo/window",
                                   &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([window = GetHandle()](const auto& call,
                                                     auto result) {
    if (call.method_name() == "appVersion") {
      result->Success(flutter::EncodableValue(FLUTTER_VERSION));
      return;
    }
    if (call.method_name() != "setTitleBar") {
      result->NotImplemented();
      return;
    }
    SetTitleBar(window, std::get<flutter::EncodableMap>(*call.arguments()));
    result->Success();
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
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
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
