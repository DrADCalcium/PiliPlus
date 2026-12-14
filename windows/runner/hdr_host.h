#pragma once
#include <flutter/method_channel.h>
#include <windows.h>

class HdrHost {
 public:
  void Register(flutter::BinaryMessenger* messenger, HWND owner);
  void OnMessage(UINT message, WPARAM wparam);
  void Close();

 private:
  void Sync();
  HWND owner_ = nullptr;
  HWND host_ = nullptr;
  RECT rect_{};
  RECT clip_{};
  bool visible_ = false;
  bool syncing_ = false;
  std::unique_ptr<flutter::MethodChannel<>> channel_;
};
