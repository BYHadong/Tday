#ifndef RUNNER_WINDOWS_OCR_ENGINE_H_
#define RUNNER_WINDOWS_OCR_ENGINE_H_

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

struct WindowsOcrWord {
  std::string text;
  double left = 0.0;
  double top = 0.0;
  double width = 0.0;
  double height = 0.0;
};

struct WindowsOcrLine {
  std::string text;
  double left = 0.0;
  double top = 0.0;
  double width = 0.0;
  double height = 0.0;
  std::vector<WindowsOcrWord> words;
};

struct WindowsOcrOutput {
  bool ok = false;
  std::string error_code;
  std::string error_message;
  int image_width = 0;
  int image_height = 0;
  std::vector<WindowsOcrLine> lines;
};

// Runs on-device Windows.Media.Ocr (Korean preferred) on encoded image bytes.
// Safe to call from a worker thread; never throws C++ exceptions.
WindowsOcrOutput RecognizeImageBytesWinRt(const uint8_t* data,
                                          size_t size) noexcept;

// Decodes raw CSV/TSV/HTML/XML text bytes (UTF-8/UTF-16 BOM, strict UTF-8,
// falling back to Windows code page 949 / CP949 for Korean card exports).
std::string DecodeTextBytesWin32(const uint8_t* data, size_t size) noexcept;

#endif  // RUNNER_WINDOWS_OCR_ENGINE_H_
