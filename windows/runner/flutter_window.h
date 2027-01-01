#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <mutex>
#include <queue>

#include "pc_activity_collector.h"
#include "win32_window.h"
#include "windows_ocr_engine.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool start_minimized = false);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;
  bool start_minimized_ = false;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      storage_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      pc_collector_channel_;
  struct PendingOcrResult {
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> callback;
    WindowsOcrOutput output;
  };

  void DrainPendingOcrResults();

  std::unique_ptr<PcActivityCollector> pc_collector_;
  std::mutex ocr_mutex_;
  std::queue<PendingOcrResult> ocr_results_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
