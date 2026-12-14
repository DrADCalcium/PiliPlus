#include "hdr_display.h"

#include <dxgi1_6.h>
#include <wrl/client.h>

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <utility>

#include "utils.h"

// CreateDXGIFactory1 lives in dxgi.lib. Keeping the dependency next to the
// implementation means the runner only has to add this source file.
#ifdef _MSC_VER
#pragma comment(lib, "dxgi.lib")
#endif

namespace {

using Microsoft::WRL::ComPtr;

constexpr char kUnknown[] = "UNKNOWN";

// Indexed by DXGI_COLOR_SPACE_TYPE; keep in the order declared by
// dxgicommon.h. Values added by newer SDKs may be absent from an older
// DXGI_COLOR_SPACE_TYPE, but their stable numeric values still resolve here.
constexpr const char* kColorSpaceNames[] = {
    "RGB_FULL_G22_NONE_P709",
    "RGB_FULL_G10_NONE_P709",
    "RGB_STUDIO_G22_NONE_P709",
    "RGB_STUDIO_G22_NONE_P2020",
    "RESERVED",
    "YCBCR_FULL_G22_NONE_P709_X601",
    "YCBCR_STUDIO_G22_LEFT_P601",
    "YCBCR_FULL_G22_LEFT_P601",
    "YCBCR_STUDIO_G22_LEFT_P709",
    "YCBCR_FULL_G22_LEFT_P709",
    "YCBCR_STUDIO_G22_LEFT_P2020",
    "YCBCR_FULL_G22_LEFT_P2020",
    "RGB_FULL_G2084_NONE_P2020",
    "YCBCR_STUDIO_G2084_LEFT_P2020",
    "RGB_STUDIO_G2084_NONE_P2020",
    "YCBCR_STUDIO_G22_TOPLEFT_P2020",
    "YCBCR_STUDIO_G2084_TOPLEFT_P2020",
    "RGB_FULL_G22_NONE_P2020",
    "YCBCR_STUDIO_GHLG_TOPLEFT_P2020",
    "YCBCR_FULL_GHLG_TOPLEFT_P2020",
    "RGB_STUDIO_G24_NONE_P709",
    "RGB_STUDIO_G24_NONE_P2020",
    "YCBCR_STUDIO_G24_LEFT_P709",
    "YCBCR_STUDIO_G24_LEFT_P2020",
    "YCBCR_STUDIO_G24_TOPLEFT_P2020",
};

constexpr std::size_t kColorSpaceNameCount =
    sizeof(kColorSpaceNames) / sizeof(kColorSpaceNames[0]);

const char* ColorSpaceName(DXGI_COLOR_SPACE_TYPE color_space) {
  if (color_space == DXGI_COLOR_SPACE_CUSTOM) {
    return "CUSTOM";
  }
  const std::size_t index = static_cast<std::size_t>(color_space);
  if (index < kColorSpaceNameCount) {
    return kColorSpaceNames[index];
  }
  return kUnknown;
}

bool IsPqBt2020(DXGI_COLOR_SPACE_TYPE color_space) {
  switch (color_space) {
    case DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020:
    case DXGI_COLOR_SPACE_RGB_STUDIO_G2084_NONE_P2020:
    case DXGI_COLOR_SPACE_YCBCR_STUDIO_G2084_LEFT_P2020:
    case DXGI_COLOR_SPACE_YCBCR_STUDIO_G2084_TOPLEFT_P2020:
      return true;
    default:
      return false;
  }
}

// True/false only when the color space is understood well enough to classify
// it. RESERVED, CUSTOM, and unknown values leave HDR state undetermined.
std::optional<bool> TryHdrActive(DXGI_COLOR_SPACE_TYPE color_space) {
  if (IsPqBt2020(color_space)) {
    return true;
  }
  const std::size_t index = static_cast<std::size_t>(color_space);
  if (index < kColorSpaceNameCount &&
      color_space != DXGI_COLOR_SPACE_RESERVED) {
    return false;
  }
  return std::nullopt;
}

// Returns the GDI device name without the "\\.\" namespace prefix. The raw
// name is a local display ordinal, not a hardware or EDID identifier.
std::string MonitorLabel(const WCHAR* device_name) {
  std::string name = Utf8FromUtf16(device_name);
  if (name.empty()) {
    return kUnknown;
  }
  const std::size_t separator = name.find_last_of("\\/");
  if (separator != std::string::npos) {
    name.erase(0, separator + 1);
  }
  if (name.empty()) {
    return kUnknown;
  }
  return name;
}

void Set(flutter::EncodableMap& map, const char* key,
         flutter::EncodableValue value) {
  map[flutter::EncodableValue(key)] = std::move(value);
}

}  // namespace

flutter::EncodableMap QueryHdrDisplay(HWND hwnd) {
  flutter::EncodableMap result;
  Set(result, "colorSpace", flutter::EncodableValue(kUnknown));
  Set(result, "monitor", flutter::EncodableValue(kUnknown));

  if (hwnd == nullptr) {
    return result;
  }

  const HMONITOR monitor =
      ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  if (monitor == nullptr) {
    return result;
  }

  // DXGI does not require COM apartment initialization on the calling thread,
  // so leave the caller's apartment untouched.
  ComPtr<IDXGIFactory1> factory;
  if (FAILED(::CreateDXGIFactory1(IID_PPV_ARGS(factory.GetAddressOf())))) {
    return result;
  }

  for (UINT adapter_index = 0;; ++adapter_index) {
    ComPtr<IDXGIAdapter1> adapter;
    const HRESULT adapter_result =
        factory->EnumAdapters1(adapter_index, adapter.GetAddressOf());
    if (adapter_result == DXGI_ERROR_NOT_FOUND) {
      break;
    }
    if (FAILED(adapter_result)) {
      break;
    }

    for (UINT output_index = 0;; ++output_index) {
      ComPtr<IDXGIOutput> output;
      const HRESULT output_result =
          adapter->EnumOutputs(output_index, output.GetAddressOf());
      if (output_result == DXGI_ERROR_NOT_FOUND) {
        break;
      }
      if (FAILED(output_result)) {
        break;
      }

      DXGI_OUTPUT_DESC desc = {};
      if (FAILED(output->GetDesc(&desc)) || desc.Monitor != monitor) {
        continue;
      }

      Set(result, "monitor",
          flutter::EncodableValue(MonitorLabel(desc.DeviceName)));

      // IDXGIOutput6 and GetDesc1 require Windows 10 1703 or newer. If the
      // interface or the query is unavailable, monitor identity is still
      // useful and the advanced-color fields stay absent (unknown).
      ComPtr<IDXGIOutput6> output6;
      if (FAILED(output.As(&output6))) {
        return result;
      }

      DXGI_OUTPUT_DESC1 desc1 = {};
      if (FAILED(output6->GetDesc1(&desc1))) {
        return result;
      }

      const std::optional<bool> hdr_active = TryHdrActive(desc1.ColorSpace);
      if (hdr_active.has_value()) {
        Set(result, "hdrActive",
            flutter::EncodableValue(hdr_active.value()));
      }
      Set(result, "colorSpace",
          flutter::EncodableValue(ColorSpaceName(desc1.ColorSpace)));
      Set(result, "bitsPerColor",
          flutter::EncodableValue(
              static_cast<int32_t>(desc1.BitsPerColor)));
      Set(result, "maxLuminance",
          flutter::EncodableValue(static_cast<double>(desc1.MaxLuminance)));
      return result;
    }
  }

  return result;
}
