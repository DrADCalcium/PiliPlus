#ifndef RUNNER_HDR_DISPLAY_H_
#define RUNNER_HDR_DISPLAY_H_

#include <flutter/encodable_value.h>
#include <windows.h>

// Queries advanced-color information for the display that hosts |hwnd|.
//
// The returned map is keyed by strings:
//   "hdrActive"     bool    Present only when the active output color space is
//                           known. True only for PQ (SMPTE ST 2084) with
//                           BT.2020 primaries; false for other known spaces.
//   "bitsPerColor"  int32   Bits per color channel, when DXGI reports it.
//   "colorSpace"    string  DXGI color space name, or "UNKNOWN".
//   "maxLuminance"  double  Peak luminance in nits, when DXGI reports it.
//   "monitor"       string  GDI display device name without its path prefix
//                           (for example "DISPLAY1"), or "UNKNOWN".
//
// The result intentionally contains no adapter LUIDs, EDID serial numbers,
// hardware IDs, or window handles.
flutter::EncodableMap QueryHdrDisplay(HWND hwnd);

#endif  // RUNNER_HDR_DISPLAY_H_
