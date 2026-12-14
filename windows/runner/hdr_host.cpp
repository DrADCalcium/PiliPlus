// Adapted from media_kit_hdr c85adf46, windows/src/host_window.cpp.
// See media_kit_hdr.LICENSE. Only the Flutter video rectangle is exposed.
#include "hdr_host.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <algorithm>

#include "hdr_display.h"

namespace {
using Value = flutter::EncodableValue;
using List = flutter::EncodableList;

LRESULT CALLBACK HostProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (msg == WM_NCHITTEST) return HTTRANSPARENT;
  if (msg == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
  return DefWindowProc(hwnd, msg, wp, lp);
}

bool Transparent(HWND hwnd, bool enable) {
  DWM_BLURBEHIND blur{};
  blur.dwFlags = DWM_BB_ENABLE;
  blur.fEnable = enable;
  if (enable) {
    blur.hRgnBlur = CreateRectRgn(0, 0, -1, -1);
    if (!blur.hRgnBlur) return false;
    blur.dwFlags |= DWM_BB_BLURREGION;
  }
  const HRESULT result = DwmEnableBlurBehindWindow(hwnd, &blur);
  if (blur.hRgnBlur) DeleteObject(blur.hRgnBlur);
  return SUCCEEDED(result);
}
}  // namespace

void HdrHost::Register(flutter::BinaryMessenger* messenger, HWND owner) {
  owner_ = owner;
  channel_ = std::make_unique<flutter::MethodChannel<>>(
      messenger, "piliplus/windows_hdr", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "display") {
      // A window can straddle two monitors. Match the video swapchain.
      const HWND output = host_ && IsWindowVisible(host_) ? host_ : owner_;
      result->Success(Value(QueryHdrDisplay(output)));
      return;
    }
    if (method == "create") {
      // gpu-next also needs the host on SDR outputs for tone mapping.
      if (host_) {
        result->Error("unavailable");
        return;
      }
      WNDCLASS wc{};
      wc.lpfnWndProc = HostProc;
      wc.hInstance = GetModuleHandle(nullptr);
      wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
      wc.lpszClassName = L"PiliPlusHdrHost";
      RegisterClass(&wc);
      RECT frame{};
      GetWindowRect(owner_, &frame);
      host_ = CreateWindowEx(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, wc.lpszClassName,
                             L"", WS_POPUP, frame.left, frame.top,
                             frame.right - frame.left, frame.bottom - frame.top,
                             nullptr, nullptr, wc.hInstance, nullptr);
      if (!host_ || !Transparent(owner_, true)) {
        Close();
        result->Error("surfaceRejected");
        return;
      }
      result->Success(Value(reinterpret_cast<int64_t>(host_)));
      return;
    }
    const auto* args = call.arguments() ? std::get_if<List>(call.arguments()) : nullptr;
    if (!args || args->empty() || !host_ ||
        (*args)[0].LongValue() != reinterpret_cast<int64_t>(host_)) {
      result->Success();
      return;
    }
    if (method == "release") {
      Close();
    } else if (method == "rect" && (args->size() == 5 || args->size() == 9)) {
      rect_ = {std::get<int32_t>((*args)[1]), std::get<int32_t>((*args)[2]),
               std::get<int32_t>((*args)[3]), std::get<int32_t>((*args)[4])};
      clip_ = rect_;
      if (args->size() == 9) {
        const RECT clip{std::get<int32_t>((*args)[5]), std::get<int32_t>((*args)[6]),
                        std::get<int32_t>((*args)[7]), std::get<int32_t>((*args)[8])};
        IntersectRect(&clip_, &rect_, &clip);
      }
      visible_ = !IsRectEmpty(&clip_);
      const auto previous = MonitorFromWindow(host_, MONITOR_DEFAULTTONEAREST);
      Sync();
      if (visible_ && previous != MonitorFromWindow(host_, MONITOR_DEFAULTTONEAREST)) {
        channel_->InvokeMethod("displayChanged", nullptr);
      }
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
}

void HdrHost::Sync() {
  if (!host_ || syncing_) return;
  syncing_ = true;
  RECT bounds{}, clipped{};
  GetClientRect(owner_, &bounds);
  if (!visible_ || !IsWindowVisible(owner_) || IsIconic(owner_) ||
      !IntersectRect(&clipped, &clip_, &bounds)) {
    ShowWindow(host_, SW_HIDE);
  } else {
    POINT origin{rect_.left, rect_.top};
    ClientToScreen(owner_, &origin);
    if (!(GetWindowLongPtr(owner_, GWL_EXSTYLE) & WS_EX_TOPMOST) &&
        (GetWindowLongPtr(host_, GWL_EXSTYLE) & WS_EX_TOPMOST)) {
      SetWindowPos(host_, HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
    OffsetRect(&clipped, -rect_.left, -rect_.top);
    HRGN region = CreateRectRgnIndirect(&clipped);
    if (region && !SetWindowRgn(host_, region, FALSE)) DeleteObject(region);
    SetWindowPos(host_, owner_, origin.x, origin.y, rect_.right - rect_.left,
                 rect_.bottom - rect_.top, SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW);
  }
  syncing_ = false;
}

void HdrHost::OnMessage(UINT message, WPARAM wparam) {
  if (!host_) return;
  switch (message) {
    case WM_SHOWWINDOW:
      if (!wparam) ShowWindow(host_, SW_HIDE);
      break;
    case WM_WINDOWPOSCHANGED:
    case WM_SIZE:
    case WM_DPICHANGED:
    case WM_DISPLAYCHANGE:
    case WM_SETTINGCHANGE:
    case WM_POWERBROADCAST:
      Sync();
      if (message != WM_SIZE && channel_) {
        channel_->InvokeMethod("displayChanged", nullptr);
      }
      break;
  }
}

void HdrHost::Close() {
  if (!host_) return;
  visible_ = false;
  DestroyWindow(host_);
  host_ = nullptr;
  Transparent(owner_, false);
}
