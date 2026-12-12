#pragma once

#include <flutter/binary_messenger.h>
#include <windows.h>

void RegisterPlayerIme(flutter::BinaryMessenger* messenger, HWND view);
