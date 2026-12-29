#ifndef RUNNER_PC_ACTIVITY_COLLECTOR_H_
#define RUNNER_PC_ACTIVITY_COLLECTOR_H_

#include <windows.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <cstdint>
#include <string>
#include <vector>

// Hybrid Windows telemetry collector:
// 1. Retroactive System Event Log queries for boot/shutdown/sleep/wake events.
// 2. Low-overhead 5s foreground window, session lock, AFK idle, and Core Audio
//    playback tracker flushed as JSONL into %APPDATA%\Tday\pc_telemetry_queue.jsonl.
// 3. Lightweight Win32 system tray icon (Shell_NotifyIconW), close-to-tray,
//    and user-scoped HKCU Run startup entry (no admin rights required).
// 4. Read-only dynamic winsqlite3.dll helper for opt-in Chromium title backfill.
class PcActivityCollector {
 public:
  static constexpr UINT kTrayCallbackMessage = WM_APP + 42;
  static constexpr UINT_PTR kCollectorTimerId = 4201;

  PcActivityCollector();
  ~PcActivityCollector();

  void Attach(HWND hwnd,
              flutter::MethodChannel<flutter::EncodableValue>* channel);
  void Detach();

  // Returns true if WM_CLOSE should hide the window to the system tray instead
  // of terminating the process.
  bool ShouldMinimizeToTrayOnClose() const;

  // Handles custom tray, timer, session change, and power broadcast messages.
  // Returns true when handled.
  bool HandleWindowMessage(HWND hwnd, UINT message, WPARAM wparam,
                           LPARAM lparam);

  // Handles calls on MethodChannel "com.byhadong.tday/pc_collector".
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

 private:
  struct ActiveSession {
    bool valid = false;
    std::string kind;
    std::string app_id;
    std::string app_label;
    std::string detail_title;
    int64_t started_utc_ms = 0;
    int64_t ended_utc_ms = 0;
  };

  void EnsureTrayIcon();
  void RemoveTrayIcon();
  void ShowWindowFromTray();
  void ShowTrayContextMenu();

  void OnTimerTick();
  void RecordPowerPointEvent(const std::string& detail_title,
                             int64_t timestamp_utc_ms);
  void FlushActiveSession(bool reset_after_flush);
  void SnapshotActiveSessionIfLongEnough();
  void AppendSessionToQueueFile(const ActiveSession& session);
  std::wstring QueueFilePath() const;
  bool IsExcludedExecutable(const std::string& exe_name) const;
  bool IsAnyAudioPlaying() const;

  flutter::EncodableList QueryPowerEvents(int64_t start_utc_ms,
                                          int64_t end_utc_ms) const;
  flutter::EncodableList DrainActivitySessions();
  flutter::EncodableList QueryTempChromiumHistory(const std::string& db_path,
                                                  int64_t start_utc_ms,
                                                  int64_t end_utc_ms) const;
  bool SetLaunchAtStartup(bool enabled) const;
  bool IsLaunchAtStartupEnabled() const;

  HWND hwnd_ = nullptr;
  flutter::MethodChannel<flutter::EncodableValue>* channel_ = nullptr;
  bool tray_icon_added_ = false;
  bool tracking_enabled_ = true;
  bool minimize_to_tray_on_close_ = true;
  bool force_quit_requested_ = false;
  bool is_session_locked_ = false;
  std::vector<std::string> excluded_executables_;
  ActiveSession current_session_;
};

#endif  // RUNNER_PC_ACTIVITY_COLLECTOR_H_
