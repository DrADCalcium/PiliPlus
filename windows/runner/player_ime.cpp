#include "player_ime.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <imm.h>

#include <memory>
#include <optional>
#include <string>

namespace {
constexpr WPARAM kGetConversion = 0x0001;
constexpr WPARAM kSetConversion = 0x0002;
constexpr WPARAM kGetOpen = 0x0005;
constexpr WPARAM kSetOpen = 0x0006;

std::optional<DWORD> Control(HWND ime, WPARAM command, DWORD value = 0) {
  DWORD_PTR result = 0;
  if (!SendMessageTimeoutW(ime, WM_IME_CONTROL, command, value,
                           SMTO_ABORTIFHUNG, 100, &result)) {
    return std::nullopt;
  }
  return static_cast<DWORD>(result);
}

struct ImeState {
  HKL layout;
  bool open;
  DWORD conversion;

  bool chinese() const { return open && (conversion & IME_CMODE_NATIVE); }
};

std::optional<ImeState> ReadState(HWND ime, HKL layout) {
  const auto open = Control(ime, kGetOpen);
  const auto mode = Control(ime, kGetConversion);
  if (!open || *open > 1 || !mode || *mode == MAXDWORD) {
    return std::nullopt;
  }
  return ImeState{layout, *open != 0, *mode};
}

bool ApplyMode(HWND view, const std::string& method,
               std::optional<ImeState>& original) {
  GUITHREADINFO info = {};
  info.cbSize = sizeof(info);
  if (!GetGUIThreadInfo(0, &info) || info.hwndFocus != view ||
      GetForegroundWindow() != GetAncestor(view, GA_ROOT)) {
    return false;
  }
  const HKL layout = GetKeyboardLayout(GetWindowThreadProcessId(view, nullptr));
  if (original && original->layout != layout) {
    original.reset();
  }
  if (PRIMARYLANGID(LOWORD(reinterpret_cast<ULONG_PTR>(layout))) != LANG_CHINESE ||
      (method == "restore" && !original)) {
    return false;
  }
  const HWND ime = ImmGetDefaultIMEWnd(view);
  if (!ime) {
    return false;
  }
  auto current = ReadState(ime, layout);
  if (!current) {
    return false;
  }
  if (method == "restore") {
    const ImeState saved = *original;
    original.reset();
    if (saved.open && !current->open) {
      Control(ime, kSetOpen, true);
    }
    if (saved.conversion != current->conversion || saved.open != current->open) {
      Control(ime, kSetConversion, saved.conversion);
    }
    if (!saved.open && (current->open || saved.conversion != current->conversion)) {
      Control(ime, kSetOpen, false);
    }
    current = ReadState(ime, layout);
    return current && current->open == saved.open &&
           current->conversion == saved.conversion;
  }
  if (!original) {
    original = current;
  }
  const bool chinese = method == "chinese";
  if (current->chinese() == chinese) {
    return true;
  }
  if (current->open != chinese) {
    Control(ime, kSetOpen, chinese);
    current = ReadState(ime, layout);
    if (!current || current->chinese() == chinese) {
      return current.has_value();
    }
  }
  const DWORD mode = chinese ? current->conversion | IME_CMODE_NATIVE
                             : current->conversion & ~DWORD{IME_CMODE_NATIVE};
  Control(ime, kSetConversion, mode);
  current = ReadState(ime, layout);
  return current && current->chinese() == chinese;
}
}

void RegisterPlayerIme(flutter::BinaryMessenger* messenger, HWND view) {
  flutter::MethodChannel<> channel(messenger, "piliplus/player_ime",
                                   &flutter::StandardMethodCodec::GetInstance());
  auto original = std::make_shared<std::optional<ImeState>>();
  channel.SetMethodCallHandler(
      [view, original](const auto& call, auto result) {
        const auto& method = call.method_name();
        if (method != "english" && method != "chinese" && method != "restore") {
          result->NotImplemented();
          return;
        }
        result->Success(flutter::EncodableValue(ApplyMode(view, method, *original)));
      });
}
