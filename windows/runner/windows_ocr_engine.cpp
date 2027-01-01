#include "windows_ocr_engine.h"

#include <windows.h>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <string>
#include <vector>

namespace {

using winrt::Windows::Globalization::Language;
using winrt::Windows::Graphics::Imaging::BitmapAlphaMode;
using winrt::Windows::Graphics::Imaging::BitmapBounds;
using winrt::Windows::Graphics::Imaging::BitmapDecoder;
using winrt::Windows::Graphics::Imaging::BitmapInterpolationMode;
using winrt::Windows::Graphics::Imaging::BitmapPixelFormat;
using winrt::Windows::Graphics::Imaging::BitmapTransform;
using winrt::Windows::Graphics::Imaging::ColorManagementMode;
using winrt::Windows::Graphics::Imaging::ExifOrientationMode;
using winrt::Windows::Media::Ocr::OcrEngine;
using winrt::Windows::Storage::Streams::DataWriter;
using winrt::Windows::Storage::Streams::InMemoryRandomAccessStream;

constexpr uint32_t kMaxTargetWidth = 2600;
constexpr uint32_t kUpscaleThresholdWidth = 1000;
constexpr uint32_t kTileHeight = 3200;
constexpr uint32_t kTileOverlap = 160;

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int needed = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                   static_cast<int>(wide.size()), nullptr, 0,
                                   nullptr, nullptr);
  if (needed <= 0) return std::string();
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

std::string WideToUtf8HString(const winrt::hstring& hs) {
  return WideToUtf8(std::wstring(hs.c_str(), hs.size()));
}

OcrEngine CreatePreferredEngine() {
  try {
    Language ko(L"ko");
    if (OcrEngine::IsLanguageSupported(ko)) {
      if (auto engine = OcrEngine::TryCreateFromLanguage(ko)) {
        return engine;
      }
    }
  } catch (...) {
    // Fall through to user profile language.
  }
  return OcrEngine::TryCreateFromUserProfileLanguages();
}

std::string DecodeWithCodePage(const uint8_t* data, size_t size, UINT cp,
                               DWORD flags) {
  if (!data || size == 0) return std::string();
  int wide_len = MultiByteToWideChar(
      cp, flags, reinterpret_cast<const char*>(data), static_cast<int>(size),
      nullptr, 0);
  if (wide_len <= 0) return std::string();
  std::wstring wide(static_cast<size_t>(wide_len), L'\0');
  int converted = MultiByteToWideChar(
      cp, flags, reinterpret_cast<const char*>(data), static_cast<int>(size),
      wide.data(), wide_len);
  if (converted <= 0) return std::string();
  return WideToUtf8(wide);
}

}  // namespace

WindowsOcrOutput RecognizeImageBytesWinRt(const uint8_t* data,
                                          size_t size) noexcept {
  WindowsOcrOutput output;
  if (!data || size == 0) {
    output.error_code = "EMPTY_IMAGE";
    output.error_message = "이미지 데이터가 비어 있습니다.";
    return output;
  }

  try {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
    } catch (const winrt::hresult_error& e) {
      if (e.code() != RPC_E_CHANGED_MODE) {
        throw;
      }
    }

    OcrEngine engine = CreatePreferredEngine();
    if (!engine) {
      output.error_code = "OCR_UNAVAILABLE";
      output.error_message =
          "Windows OCR 언어 팩을 찾을 수 없습니다. 설정 → 시간 및 언어에서 한국어 OCR 기능을 설치해 주세요.";
      return output;
    }

    InMemoryRandomAccessStream stream;
    DataWriter writer(stream.GetOutputStreamAt(0));
    std::vector<uint8_t> buffer(data, data + size);
    writer.WriteBytes(buffer);
    writer.StoreAsync().get();
    writer.FlushAsync().get();
    writer.DetachStream();
    stream.Seek(0);

    BitmapDecoder decoder = BitmapDecoder::CreateAsync(stream).get();
    uint32_t orig_w = decoder.OrientedPixelWidth();
    uint32_t orig_h = decoder.OrientedPixelHeight();
    if (orig_w == 0 || orig_h == 0) {
      output.error_code = "INVALID_IMAGE";
      output.error_message = "이미지 크기를 읽을 수 없습니다.";
      return output;
    }

    uint32_t scaled_w = orig_w;
    uint32_t scaled_h = orig_h;
    if (orig_w < kUpscaleThresholdWidth) {
      double factor = (std::min)(2.0,
                                 static_cast<double>(kMaxTargetWidth) /
                                     static_cast<double>(orig_w));
      scaled_w = static_cast<uint32_t>(std::lround(orig_w * factor));
      scaled_h = static_cast<uint32_t>(std::lround(orig_h * factor));
    } else if (orig_w > kMaxTargetWidth) {
      double factor =
          static_cast<double>(kMaxTargetWidth) / static_cast<double>(orig_w);
      scaled_w = kMaxTargetWidth;
      scaled_h = (std::max)(
          1u, static_cast<uint32_t>(std::lround(orig_h * factor)));
    }

    output.image_width = static_cast<int>(scaled_w);
    output.image_height = static_cast<int>(scaled_h);

    uint32_t step = (kTileHeight > kTileOverlap)
                        ? (kTileHeight - kTileOverlap)
                        : kTileHeight;
    uint32_t prev_tile_bottom = 0;

    for (uint32_t tile_y = 0; tile_y < scaled_h; tile_y += step) {
      uint32_t actual_h = (std::min)(kTileHeight, scaled_h - tile_y);
      if (actual_h == 0) break;

      BitmapTransform transform;
      transform.ScaledWidth(scaled_w);
      transform.ScaledHeight(scaled_h);
      transform.InterpolationMode(BitmapInterpolationMode::Cubic);
      BitmapBounds bounds{0, tile_y, scaled_w, actual_h};
      transform.Bounds(bounds);

      auto bitmap =
          decoder
              .GetSoftwareBitmapAsync(
                  BitmapPixelFormat::Bgra8, BitmapAlphaMode::Premultiplied,
                  transform, ExifOrientationMode::RespectExifOrientation,
                  ColorManagementMode::DoNotColorManage)
              .get();

      auto ocr_result = engine.RecognizeAsync(bitmap).get();
      uint32_t tile_bottom = tile_y + actual_h;
      bool is_last_tile = (tile_bottom >= scaled_h);

      for (auto const& line : ocr_result.Lines()) {
        double min_x = (std::numeric_limits<double>::max)();
        double min_y = (std::numeric_limits<double>::max)();
        double max_r = 0.0;
        double max_b = 0.0;

        WindowsOcrLine out_line;
        out_line.text = WideToUtf8HString(line.Text());

        for (auto const& word : line.Words()) {
          auto rect = word.BoundingRect();
          double w_left = static_cast<double>(rect.X);
          double w_top = static_cast<double>(rect.Y) + static_cast<double>(tile_y);
          double w_width = static_cast<double>(rect.Width);
          double w_height = static_cast<double>(rect.Height);

          WindowsOcrWord out_word;
          out_word.text = WideToUtf8HString(word.Text());
          out_word.left = w_left;
          out_word.top = w_top;
          out_word.width = w_width;
          out_word.height = w_height;
          out_line.words.push_back(std::move(out_word));

          min_x = (std::min)(min_x, w_left);
          min_y = (std::min)(min_y, w_top);
          max_r = (std::max)(max_r, w_left + w_width);
          max_b = (std::max)(max_b, w_top + w_height);
        }

        if (out_line.words.empty()) continue;

        out_line.left = min_x;
        out_line.top = min_y;
        out_line.width = max_r - min_x;
        out_line.height = max_b - min_y;

        double center_y = min_y + out_line.height * 0.5;
        if (tile_y > 0 && center_y < static_cast<double>(tile_y) +
                                         static_cast<double>(kTileOverlap) * 0.5) {
          continue;
        }
        if (!is_last_tile &&
            max_b >= static_cast<double>(tile_bottom) - 4.0) {
          continue;
        }
        if (tile_y > 0 && prev_tile_bottom > 0 &&
            min_y < static_cast<double>(prev_tile_bottom) &&
            center_y < static_cast<double>(prev_tile_bottom) -
                           static_cast<double>(kTileOverlap) * 0.5) {
          continue;
        }

        output.lines.push_back(std::move(out_line));
      }

      prev_tile_bottom = tile_bottom;
      if (is_last_tile) break;
    }

    output.ok = true;
    return output;
  } catch (const winrt::hresult_error& e) {
    output.ok = false;
    output.error_code = "WINRT_OCR_ERROR";
    output.error_message = WideToUtf8HString(e.message());
    return output;
  } catch (const std::exception& e) {
    output.ok = false;
    output.error_code = "OCR_ERROR";
    output.error_message = e.what();
    return output;
  } catch (...) {
    output.ok = false;
    output.error_code = "OCR_ERROR";
    output.error_message = "이미지 OCR 처리 중 알 수 없는 오류가 발생했습니다.";
    return output;
  }
}

std::string DecodeTextBytesWin32(const uint8_t* data, size_t size) noexcept {
  if (!data || size == 0) return std::string();
  try {
    // UTF-8 BOM
    if (size >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
      return std::string(reinterpret_cast<const char*>(data + 3), size - 3);
    }
    // UTF-16LE BOM
    if (size >= 2 && data[0] == 0xFF && data[1] == 0xFE) {
      size_t wchar_count = (size - 2) / 2;
      if (wchar_count == 0) return std::string();
      std::wstring wide(wchar_count, L'\0');
      memcpy(wide.data(), data + 2, wchar_count * 2);
      return WideToUtf8(wide);
    }
    // UTF-16BE BOM
    if (size >= 2 && data[0] == 0xFE && data[1] == 0xFF) {
      size_t wchar_count = (size - 2) / 2;
      if (wchar_count == 0) return std::string();
      std::wstring wide(wchar_count, L'\0');
      for (size_t i = 0; i < wchar_count; ++i) {
        wide[i] = static_cast<wchar_t>((data[2 + i * 2] << 8) |
                                       data[2 + i * 2 + 1]);
      }
      return WideToUtf8(wide);
    }
    // Strict UTF-8 check
    std::string strict_utf8 =
        DecodeWithCodePage(data, size, CP_UTF8, MB_ERR_INVALID_CHARS);
    if (!strict_utf8.empty()) {
      return strict_utf8;
    }
    // Fallback to Windows Korean CP949 / Unified Hangul Code
    std::string cp949 = DecodeWithCodePage(data, size, 949, 0);
    if (!cp949.empty()) {
      return cp949;
    }
    return std::string(reinterpret_cast<const char*>(data), size);
  } catch (...) {
    return std::string();
  }
}
