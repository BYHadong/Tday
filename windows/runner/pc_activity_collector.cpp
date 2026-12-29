#include "pc_activity_collector.h"

#include <audiopolicy.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <shellapi.h>
#include <shlobj.h>
#include <winevt.h>
#include <wrl/client.h>
#include <wtsapi32.h>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <cstdio>
#include <fstream>
#include <sstream>
#include <unordered_map>

#include "resource.h"

namespace {

using Microsoft::WRL::ComPtr;

constexpr UINT kTrayIconId = 1001;
constexpr UINT kMenuOpenId = 2001;
constexpr UINT kMenuToggleTrackingId = 2002;
constexpr UINT kMenuExitId = 2003;
constexpr uint64_t kAfkThresholdMs = 5ULL * 60ULL * 1000ULL;
constexpr int64_t kMinFlushMs = 5000;
constexpr int64_t kMinSnapshotMs = 20000;
constexpr int64_t kFileTimeEpochDiff100ns = 116444736000000000LL;
constexpr int64_t kWebKitEpochDiffUs = 11644473600000000LL;

constexpr const wchar_t kRunRegKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr const wchar_t kRunRegValueName[] = L"Tday";

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int size = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                 static_cast<int>(wide.size()), nullptr, 0,
                                 nullptr, nullptr);
  if (size <= 0) return std::string();
  std::string utf8(static_cast<size_t>(size), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                      static_cast<int>(wide.size()), &utf8[0], size, nullptr,
                      nullptr);
  return utf8;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int size = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                 static_cast<int>(utf8.size()), nullptr, 0);
  if (size <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), &wide[0], size);
  return wide;
}

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

int64_t NowUtcMs() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(system_clock::now().time_since_epoch())
      .count();
}

int64_t FileTimeToUnixMs(uint64_t ft100ns) {
  int64_t signed_ft = static_cast<int64_t>(ft100ns);
  if (signed_ft < kFileTimeEpochDiff100ns) return 0;
  return (signed_ft - kFileTimeEpochDiff100ns) / 10000LL;
}

std::wstring UnixMsToIso8601Utc(int64_t utc_ms) {
  uint64_t ft100ns =
      static_cast<uint64_t>(utc_ms) * 10000ULL +
      static_cast<uint64_t>(kFileTimeEpochDiff100ns);
  FILETIME ft{};
  ft.dwLowDateTime = static_cast<DWORD>(ft100ns & 0xFFFFFFFFULL);
  ft.dwHighDateTime = static_cast<DWORD>((ft100ns >> 32) & 0xFFFFFFFFULL);
  SYSTEMTIME st{};
  FileTimeToSystemTime(&ft, &st);
  wchar_t buf[64]{};
  swprintf_s(buf, L"%04u-%02u-%02uT%02u:%02u:%02u.%03uZ", st.wYear, st.wMonth,
             st.wDay, st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
  return std::wstring(buf);
}

std::string JsonEscape(const std::string& input) {
  std::string out;
  out.reserve(input.size() + 8);
  for (unsigned char c : input) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (c < 0x20) {
          char hex[8]{};
          snprintf(hex, sizeof(hex), "\\u%04x", c);
          out += hex;
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  return out;
}

std::string FriendlyLabelForExe(const std::string& exe_name) {
  static const std::unordered_map<std::string, std::string> kKnownLabels = {
      {"code.exe", "Visual Studio Code"},
      {"cursor.exe", "Cursor"},
      {"devenv.exe", "Visual Studio"},
      {"idea64.exe", "IntelliJ IDEA"},
      {"chrome.exe", "Chrome"},
      {"msedge.exe", "Microsoft Edge"},
      {"whale.exe", "Naver Whale"},
      {"brave.exe", "Brave"},
      {"firefox.exe", "Firefox"},
      {"windowsterminal.exe", "Windows Terminal"},
      {"powershell.exe", "PowerShell"},
      {"pwsh.exe", "PowerShell"},
      {"cmd.exe", "Command Prompt"},
      {"league of legends.exe", "League of Legends"},
      {"leagueclientux.exe", "League of Legends"},
      {"valorant-win64-shipping.exe", "VALORANT"},
      {"kakaotalk.exe", "KakaoTalk"},
      {"discord.exe", "Discord"},
      {"slack.exe", "Slack"},
      {"notion.exe", "Notion"},
      {"obsidian.exe", "Obsidian"},
      {"spotify.exe", "Spotify"},
      {"explorer.exe", "File Explorer"},
      {"winword.exe", "Microsoft Word"},
      {"excel.exe", "Microsoft Excel"},
      {"powerpnt.exe", "Microsoft PowerPoint"},
      {"tday.exe", "Tday"},
  };
  const std::string lower = ToLowerAscii(exe_name);
  auto it = kKnownLabels.find(lower);
  if (it != kKnownLabels.end()) return it->second;
  size_t dot = exe_name.find_last_of('.');
  if (dot != std::string::npos && dot > 0) {
    return exe_name.substr(0, dot);
  }
  return exe_name;
}

std::string MapPowerEventLabel(const std::string& provider, uint32_t event_id) {
  const std::string lower = ToLowerAscii(provider);
  if (lower == "eventlog") {
    if (event_id == 6005) return "PC 켜짐";
    if (event_id == 6006) return "PC 종료";
  } else if (lower == "microsoft-windows-kernel-power") {
    if (event_id == 42) return "절전 모드";
    if (event_id == 107) return "절전 해제";
  } else if (lower == "microsoft-windows-power-troubleshooter") {
    if (event_id == 1) return "절전 해제";
  } else if (lower == "user32") {
    if (event_id == 1074) return "PC 재시작/종료";
  }
  return "";
}

// Simple JSON string field extractor for trusted self-written JSONL lines.
std::string ExtractJsonString(const std::string& line, const std::string& key) {
  const std::string needle = "\"" + key + "\":\"";
  size_t pos = line.find(needle);
  if (pos == std::string::npos) return "";
  pos += needle.size();
  std::string out;
  bool escaped = false;
  for (size_t i = pos; i < line.size(); ++i) {
    char c = line[i];
    if (escaped) {
      switch (c) {
        case '"':
          out.push_back('"');
          break;
        case '\\':
          out.push_back('\\');
          break;
        case 'n':
          out.push_back('\n');
          break;
        case 'r':
          out.push_back('\r');
          break;
        case 't':
          out.push_back('\t');
          break;
        default:
          out.push_back(c);
          break;
      }
      escaped = false;
    } else if (c == '\\') {
      escaped = true;
    } else if (c == '"') {
      break;
    } else {
      out.push_back(c);
    }
  }
  return out;
}

int64_t ExtractJsonInt64(const std::string& line, const std::string& key) {
  const std::string needle = "\"" + key + "\":";
  size_t pos = line.find(needle);
  if (pos == std::string::npos) return 0;
  pos += needle.size();
  size_t end = pos;
  if (end < line.size() && line[end] == '-') ++end;
  while (end < line.size() && std::isdigit(static_cast<unsigned char>(line[end]))) {
    ++end;
  }
  if (end == pos) return 0;
  return std::strtoll(line.substr(pos, end - pos).c_str(), nullptr, 10);
}

// Dynamic winsqlite3.dll function typedefs for read-only Chromium History access.
using Sqlite3Ptr = void*;
using Sqlite3StmtPtr = void*;
using FnSqliteOpenV2 = int (*)(const char* filename, Sqlite3Ptr* ppDb,
                               int flags, const char* zVfs);
using FnSqliteClose = int (*)(Sqlite3Ptr db);
using FnSqlitePrepareV2 = int (*)(Sqlite3Ptr db, const char* zSql, int nByte,
                                  Sqlite3StmtPtr* ppStmt, const char** pzTail);
using FnSqliteBindInt64 = int (*)(Sqlite3StmtPtr stmt, int idx, int64_t val);
using FnSqliteStep = int (*)(Sqlite3StmtPtr stmt);
using FnSqliteColumnInt64 = int64_t (*)(Sqlite3StmtPtr stmt, int col);
using FnSqliteColumnText = const unsigned char* (*)(Sqlite3StmtPtr stmt,
                                                    int col);
using FnSqliteFinalize = int (*)(Sqlite3StmtPtr stmt);

constexpr int kSqliteOk = 0;
constexpr int kSqliteRow = 100;
constexpr int kSqliteOpenReadOnly = 0x00000001;

}  // namespace

PcActivityCollector::PcActivityCollector() = default;

PcActivityCollector::~PcActivityCollector() {
  Detach();
}

void PcActivityCollector::Attach(
    HWND hwnd, flutter::MethodChannel<flutter::EncodableValue>* channel) {
  hwnd_ = hwnd;
  channel_ = channel;
  EnsureTrayIcon();
  WTSRegisterSessionNotification(hwnd_, NOTIFY_FOR_THIS_SESSION);
  SetTimer(hwnd_, kCollectorTimerId, 5000, nullptr);
  OnTimerTick();
}

void PcActivityCollector::Detach() {
  if (hwnd_) {
    KillTimer(hwnd_, kCollectorTimerId);
    WTSUnRegisterSessionNotification(hwnd_);
  }
  FlushActiveSession(true);
  RemoveTrayIcon();
  hwnd_ = nullptr;
  channel_ = nullptr;
}

bool PcActivityCollector::ShouldMinimizeToTrayOnClose() const {
  return minimize_to_tray_on_close_ && !force_quit_requested_;
}

void PcActivityCollector::EnsureTrayIcon() {
  if (!hwnd_ || tray_icon_added_) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(nid.szTip, L"Tday — 활동 기록 백그라운드 실행 중");
  tray_icon_added_ = Shell_NotifyIconW(NIM_ADD, &nid) != FALSE;
}

void PcActivityCollector::RemoveTrayIcon() {
  if (!hwnd_ || !tray_icon_added_) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_icon_added_ = false;
}

void PcActivityCollector::ShowWindowFromTray() {
  if (!hwnd_) return;
  ShowWindow(hwnd_, SW_RESTORE);
  ShowWindow(hwnd_, SW_SHOW);
  SetForegroundWindow(hwnd_);
}

void PcActivityCollector::ShowTrayContextMenu() {
  if (!hwnd_) return;
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kMenuOpenId, L"Tday 열기");
  AppendMenuW(menu, MF_STRING, kMenuToggleTrackingId,
              tracking_enabled_ ? L"활동 기록 일시정지" : L"기록 재개");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuExitId, L"완전 종료");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd_);
  UINT cmd = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_BOTTOMALIGN,
                            pt.x, pt.y, 0, hwnd_, nullptr);
  DestroyMenu(menu);

  if (cmd == kMenuOpenId) {
    ShowWindowFromTray();
  } else if (cmd == kMenuToggleTrackingId) {
    tracking_enabled_ = !tracking_enabled_;
    if (!tracking_enabled_) {
      FlushActiveSession(true);
    }
    if (channel_) {
      channel_->InvokeMethod(
          "onTrackingToggledFromTray",
          std::make_unique<flutter::EncodableValue>(tracking_enabled_));
    }
  } else if (cmd == kMenuExitId) {
    force_quit_requested_ = true;
    FlushActiveSession(true);
    RemoveTrayIcon();
    PostMessageW(hwnd_, WM_CLOSE, 0, 0);
  }
}

bool PcActivityCollector::HandleWindowMessage(HWND /*hwnd*/, UINT message,
                                              WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_TIMER:
      if (wparam == kCollectorTimerId) {
        OnTimerTick();
        return true;
      }
      return false;

    case kTrayCallbackMessage:
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        ShowWindowFromTray();
        return true;
      }
      if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayContextMenu();
        return true;
      }
      return false;

    case WM_WTSSESSION_CHANGE:
      if (wparam == WTS_SESSION_LOCK) {
        is_session_locked_ = true;
        FlushActiveSession(true);
        RecordPowerPointEvent("화면 잠금", NowUtcMs());
        return true;
      }
      if (wparam == WTS_SESSION_UNLOCK) {
        is_session_locked_ = false;
        FlushActiveSession(true);
        RecordPowerPointEvent("화면 잠금 해제", NowUtcMs());
        return true;
      }
      return false;

    case WM_POWERBROADCAST:
      if (wparam == PBT_APMSUSPEND) {
        FlushActiveSession(true);
        RecordPowerPointEvent("절전 모드", NowUtcMs());
        return true;
      }
      if (wparam == PBT_APMRESUMEAUTOMATIC || wparam == PBT_APMRESUMESUSPEND) {
        FlushActiveSession(true);
        RecordPowerPointEvent("절전 해제", NowUtcMs());
        return true;
      }
      return false;

    default:
      return false;
  }
}

void PcActivityCollector::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());

  if (call.method_name() == "configure") {
    if (args) {
      auto t_it = args->find(flutter::EncodableValue("trackingEnabled"));
      if (t_it != args->end()) {
        if (const auto* b = std::get_if<bool>(&t_it->second)) {
          tracking_enabled_ = *b;
          if (!tracking_enabled_) FlushActiveSession(true);
        }
      }
      auto m_it = args->find(flutter::EncodableValue("minimizeToTrayOnClose"));
      if (m_it != args->end()) {
        if (const auto* b = std::get_if<bool>(&m_it->second)) {
          minimize_to_tray_on_close_ = *b;
        }
      }
      auto ex_it = args->find(flutter::EncodableValue("excludedExecutables"));
      if (ex_it != args->end()) {
        if (const auto* list =
                std::get_if<flutter::EncodableList>(&ex_it->second)) {
          excluded_executables_.clear();
          for (const auto& item : *list) {
            if (const auto* s = std::get_if<std::string>(&item)) {
              if (!s->empty()) {
                excluded_executables_.push_back(ToLowerAscii(*s));
              }
            }
          }
        }
      }
    }
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (call.method_name() == "queryPowerEvents") {
    int64_t now = NowUtcMs();
    int64_t start_ms = now - 48LL * 60LL * 60LL * 1000LL;
    int64_t end_ms = now;
    if (args) {
      auto s_it = args->find(flutter::EncodableValue("startUtcMs"));
      if (s_it != args->end()) {
        if (const auto* v = std::get_if<int64_t>(&s_it->second)) {
          start_ms = *v;
        } else if (const auto* v32 = std::get_if<int32_t>(&s_it->second)) {
          start_ms = *v32;
        }
      }
      auto e_it = args->find(flutter::EncodableValue("endUtcMs"));
      if (e_it != args->end()) {
        if (const auto* v = std::get_if<int64_t>(&e_it->second)) {
          end_ms = *v;
        } else if (const auto* v32 = std::get_if<int32_t>(&e_it->second)) {
          end_ms = *v32;
        }
      }
    }
    result->Success(flutter::EncodableValue(QueryPowerEvents(start_ms, end_ms)));
    return;
  }

  if (call.method_name() == "drainPcActivitySessions") {
    result->Success(flutter::EncodableValue(DrainActivitySessions()));
    return;
  }

  if (call.method_name() == "setLaunchAtStartup") {
    bool enabled = false;
    if (args) {
      auto it = args->find(flutter::EncodableValue("enabled"));
      if (it != args->end()) {
        if (const auto* b = std::get_if<bool>(&it->second)) enabled = *b;
      }
    }
    result->Success(flutter::EncodableValue(SetLaunchAtStartup(enabled)));
    return;
  }

  if (call.method_name() == "isLaunchAtStartupEnabled") {
    result->Success(flutter::EncodableValue(IsLaunchAtStartupEnabled()));
    return;
  }

  if (call.method_name() == "queryTempChromiumHistory") {
    std::string db_path;
    int64_t start_ms = 0;
    int64_t end_ms = NowUtcMs();
    if (args) {
      auto p_it = args->find(flutter::EncodableValue("tempDbPath"));
      if (p_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&p_it->second)) {
          db_path = *s;
        }
      }
      auto s_it = args->find(flutter::EncodableValue("startUtcMs"));
      if (s_it != args->end()) {
        if (const auto* v = std::get_if<int64_t>(&s_it->second)) {
          start_ms = *v;
        } else if (const auto* v32 = std::get_if<int32_t>(&s_it->second)) {
          start_ms = *v32;
        }
      }
      auto e_it = args->find(flutter::EncodableValue("endUtcMs"));
      if (e_it != args->end()) {
        if (const auto* v = std::get_if<int64_t>(&e_it->second)) {
          end_ms = *v;
        } else if (const auto* v32 = std::get_if<int32_t>(&e_it->second)) {
          end_ms = *v32;
        }
      }
    }
    result->Success(flutter::EncodableValue(
        QueryTempChromiumHistory(db_path, start_ms, end_ms)));
    return;
  }

  result->NotImplemented();
}

void PcActivityCollector::OnTimerTick() {
  if (!tracking_enabled_) return;
  const int64_t now = NowUtcMs();

  std::string kind = "windowFocus";
  std::string app_id;
  std::string app_label;
  std::string detail_title;

  if (is_session_locked_) {
    kind = "afkIdle";
    app_id = "windows.afk";
    app_label = "자리 비움";
    detail_title = "화면 잠금";
  } else {
    LASTINPUTINFO lii{};
    lii.cbSize = sizeof(lii);
    uint64_t idle_ms = 0;
    if (GetLastInputInfo(&lii)) {
      const uint32_t now_tick = static_cast<uint32_t>(GetTickCount());
      idle_ms = static_cast<uint64_t>(now_tick - lii.dwTime);
    }
    if (idle_ms >= kAfkThresholdMs && !IsAnyAudioPlaying()) {
      kind = "afkIdle";
      app_id = "windows.afk";
      app_label = "자리 비움";
      detail_title = "자리 비움";
    } else {
      HWND fg = GetForegroundWindow();
      if (!fg) return;

      DWORD pid = 0;
      GetWindowThreadProcessId(fg, &pid);
      if (pid == 0) return;

      HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
      if (!proc) return;
      wchar_t image_path[MAX_PATH * 2]{};
      DWORD path_len = static_cast<DWORD>(std::size(image_path));
      BOOL got_name =
          QueryFullProcessImageNameW(proc, 0, image_path, &path_len);
      CloseHandle(proc);
      if (!got_name || path_len == 0) return;

      std::wstring full_w(image_path, path_len);
      size_t slash = full_w.find_last_of(L"\\/");
      std::wstring exe_w =
          (slash == std::wstring::npos) ? full_w : full_w.substr(slash + 1);
      app_id = WideToUtf8(exe_w);
      if (IsExcludedExecutable(app_id)) return;

      app_label = FriendlyLabelForExe(app_id);

      wchar_t title_buf[512]{};
      int title_len =
          GetWindowTextW(fg, title_buf, static_cast<int>(std::size(title_buf)));
      if (title_len > 0) {
        detail_title = WideToUtf8(std::wstring(title_buf, title_len));
      }
    }
  }

  if (current_session_.valid && current_session_.kind == kind &&
      ToLowerAscii(current_session_.app_id) == ToLowerAscii(app_id)) {
    current_session_.ended_utc_ms = now;
    if (!detail_title.empty()) {
      current_session_.detail_title = detail_title;
    }
    return;
  }

  FlushActiveSession(true);
  current_session_.valid = true;
  current_session_.kind = kind;
  current_session_.app_id = app_id;
  current_session_.app_label = app_label;
  current_session_.detail_title = detail_title;
  current_session_.started_utc_ms = now;
  current_session_.ended_utc_ms = now;
}

void PcActivityCollector::RecordPowerPointEvent(const std::string& detail_title,
                                                int64_t timestamp_utc_ms) {
  ActiveSession ev{};
  ev.valid = true;
  ev.kind = "powerState";
  ev.app_id = "windows.system.power";
  ev.app_label = "Windows 시스템";
  ev.detail_title = detail_title;
  ev.started_utc_ms = timestamp_utc_ms;
  ev.ended_utc_ms = timestamp_utc_ms;
  AppendSessionToQueueFile(ev);
}

void PcActivityCollector::FlushActiveSession(bool reset_after_flush) {
  if (!current_session_.valid) return;
  if (current_session_.ended_utc_ms - current_session_.started_utc_ms >=
      kMinFlushMs) {
    AppendSessionToQueueFile(current_session_);
  }
  if (reset_after_flush) {
    current_session_ = ActiveSession{};
  }
}

void PcActivityCollector::SnapshotActiveSessionIfLongEnough() {
  if (!current_session_.valid) return;
  const int64_t now = NowUtcMs();
  if (now - current_session_.started_utc_ms < kMinSnapshotMs) return;
  ActiveSession snap = current_session_;
  snap.ended_utc_ms = now;
  AppendSessionToQueueFile(snap);
  current_session_.started_utc_ms = now;
  current_session_.ended_utc_ms = now;
}

std::wstring PcActivityCollector::QueueFilePath() const {
  PWSTR appdata = nullptr;
  std::wstring dir;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                     &appdata)) &&
      appdata) {
    dir = std::wstring(appdata) + L"\\Tday";
    CoTaskMemFree(appdata);
  } else {
    dir = L".\\Tday";
  }
  CreateDirectoryW(dir.c_str(), nullptr);
  return dir + L"\\pc_telemetry_queue.jsonl";
}

void PcActivityCollector::AppendSessionToQueueFile(
    const ActiveSession& session) {
  const std::wstring path = QueueFilePath();
  std::ofstream ofs(path, std::ios::binary | std::ios::app);
  if (!ofs) return;
  ofs << "{\"devicePlatform\":\"windows\""
      << ",\"kind\":\"" << JsonEscape(session.kind) << "\""
      << ",\"appId\":\"" << JsonEscape(session.app_id) << "\""
      << ",\"appLabel\":\"" << JsonEscape(session.app_label) << "\""
      << ",\"detailTitle\":\"" << JsonEscape(session.detail_title) << "\""
      << ",\"startedAtUtcMs\":" << session.started_utc_ms
      << ",\"endedAtUtcMs\":" << session.ended_utc_ms << "}\n";
  ofs.flush();
}

bool PcActivityCollector::IsExcludedExecutable(
    const std::string& exe_name) const {
  static const char* kBuiltInExclusions[] = {
      "lockapp.exe",
      "searchhost.exe",
      "shellexperiencehost.exe",
      "startmenuexperiencehost.exe",
      "applicationframehost.exe",
      "textinputhost.exe",
      "dwm.exe",
  };
  const std::string lower = ToLowerAscii(exe_name);
  for (const char* built_in : kBuiltInExclusions) {
    if (lower == built_in) return true;
  }
  for (const auto& custom : excluded_executables_) {
    if (lower == custom) return true;
  }
  return false;
}

bool PcActivityCollector::IsAnyAudioPlaying() const {
  ComPtr<IMMDeviceEnumerator> enumerator;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                              CLSCTX_ALL, IID_PPV_ARGS(&enumerator)))) {
    return false;
  }
  ComPtr<IMMDevice> device;
  if (FAILED(enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia,
                                                 &device))) {
    return false;
  }
  ComPtr<IAudioSessionManager2> mgr;
  if (FAILED(device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL,
                              nullptr,
                              reinterpret_cast<void**>(mgr.GetAddressOf())))) {
    return false;
  }
  ComPtr<IAudioSessionEnumerator> sessions;
  if (FAILED(mgr->GetSessionEnumerator(&sessions))) return false;
  int count = 0;
  if (FAILED(sessions->GetCount(&count))) return false;
  for (int i = 0; i < count; ++i) {
    ComPtr<IAudioSessionControl> ctrl;
    if (FAILED(sessions->GetSession(i, &ctrl)) || !ctrl) continue;
    AudioSessionState state = AudioSessionStateInactive;
    if (SUCCEEDED(ctrl->GetState(&state)) &&
        state == AudioSessionStateActive) {
      return true;
    }
  }
  return false;
}

flutter::EncodableList PcActivityCollector::QueryPowerEvents(
    int64_t start_utc_ms, int64_t end_utc_ms) const {
  flutter::EncodableList results;
  if (end_utc_ms <= start_utc_ms) return results;

  const std::wstring start_iso = UnixMsToIso8601Utc(start_utc_ms);
  const std::wstring end_iso = UnixMsToIso8601Utc(end_utc_ms);
  std::wostringstream query;
  query << L"*[System[TimeCreated[@SystemTime>='" << start_iso
        << L"' and @SystemTime<'" << end_iso
        << L"'] and ((Provider[@Name='EventLog'] and (EventID=6005 or EventID=6006))"
        << L" or (Provider[@Name='Microsoft-Windows-Kernel-Power'] and (EventID=42 or EventID=107))"
        << L" or (Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1)"
        << L" or (Provider[@Name='User32'] and EventID=1074))]]";

  EVT_HANDLE query_handle =
      EvtQuery(nullptr, L"System", query.str().c_str(),
               EvtQueryChannelPath | EvtQueryForwardDirection);
  if (!query_handle) return results;

  EVT_HANDLE context =
      EvtCreateRenderContext(0, nullptr, EvtRenderContextSystem);
  if (!context) {
    EvtClose(query_handle);
    return results;
  }

  constexpr DWORD kBatchSize = 16;
  EVT_HANDLE events[kBatchSize]{};
  DWORD returned = 0;

  while (EvtNext(query_handle, kBatchSize, events, 5000, 0, &returned)) {
    for (DWORD i = 0; i < returned; ++i) {
      DWORD buf_used = 0;
      DWORD prop_count = 0;
      EvtRender(context, events[i], EvtRenderEventValues, 0, nullptr,
                &buf_used, &prop_count);
      if (GetLastError() == ERROR_INSUFFICIENT_BUFFER && buf_used > 0) {
        std::vector<BYTE> buffer(buf_used);
        if (EvtRender(context, events[i], EvtRenderEventValues, buf_used,
                      buffer.data(), &buf_used, &prop_count)) {
          auto* vals = reinterpret_cast<PEVT_VARIANT>(buffer.data());
          std::string provider;
          uint32_t event_id = 0;
          int64_t ts_ms = 0;
          if (prop_count > EvtSystemProviderName &&
              vals[EvtSystemProviderName].Type == EvtVarTypeString &&
              vals[EvtSystemProviderName].StringVal) {
            provider = WideToUtf8(vals[EvtSystemProviderName].StringVal);
          }
          if (prop_count > EvtSystemEventID &&
              vals[EvtSystemEventID].Type == EvtVarTypeUInt16) {
            event_id = vals[EvtSystemEventID].UInt16Val;
          }
          if (prop_count > EvtSystemTimeCreated &&
              vals[EvtSystemTimeCreated].Type == EvtVarTypeFileTime) {
            ts_ms = FileTimeToUnixMs(vals[EvtSystemTimeCreated].FileTimeVal);
          }
          const std::string label = MapPowerEventLabel(provider, event_id);
          if (!label.empty() && ts_ms > 0) {
            flutter::EncodableMap map;
            map[flutter::EncodableValue("devicePlatform")] =
                flutter::EncodableValue("windows");
            map[flutter::EncodableValue("kind")] =
                flutter::EncodableValue("powerState");
            map[flutter::EncodableValue("appId")] =
                flutter::EncodableValue("windows.system.power");
            map[flutter::EncodableValue("appLabel")] =
                flutter::EncodableValue("Windows 시스템");
            map[flutter::EncodableValue("detailTitle")] =
                flutter::EncodableValue(label);
            map[flutter::EncodableValue("provider")] =
                flutter::EncodableValue(provider);
            map[flutter::EncodableValue("eventId")] =
                flutter::EncodableValue(static_cast<int32_t>(event_id));
            map[flutter::EncodableValue("startedAtUtcMs")] =
                flutter::EncodableValue(ts_ms);
            map[flutter::EncodableValue("endedAtUtcMs")] =
                flutter::EncodableValue(ts_ms);
            results.push_back(flutter::EncodableValue(map));
          }
        }
      }
      EvtClose(events[i]);
    }
    if (results.size() >= 200) break;
  }

  EvtClose(context);
  EvtClose(query_handle);
  return results;
}

flutter::EncodableList PcActivityCollector::DrainActivitySessions() {
  SnapshotActiveSessionIfLongEnough();
  flutter::EncodableList results;
  const std::wstring path = QueueFilePath();
  std::ifstream ifs(path, std::ios::binary);
  if (!ifs) return results;

  std::string line;
  while (std::getline(ifs, line)) {
    if (line.empty()) continue;
    const std::string app_id = ExtractJsonString(line, "appId");
    if (app_id.empty()) continue;
    flutter::EncodableMap map;
    map[flutter::EncodableValue("devicePlatform")] =
        flutter::EncodableValue("windows");
    map[flutter::EncodableValue("kind")] =
        flutter::EncodableValue(ExtractJsonString(line, "kind"));
    map[flutter::EncodableValue("appId")] = flutter::EncodableValue(app_id);
    map[flutter::EncodableValue("appLabel")] =
        flutter::EncodableValue(ExtractJsonString(line, "appLabel"));
    map[flutter::EncodableValue("detailTitle")] =
        flutter::EncodableValue(ExtractJsonString(line, "detailTitle"));
    map[flutter::EncodableValue("startedAtUtcMs")] =
        flutter::EncodableValue(ExtractJsonInt64(line, "startedAtUtcMs"));
    map[flutter::EncodableValue("endedAtUtcMs")] =
        flutter::EncodableValue(ExtractJsonInt64(line, "endedAtUtcMs"));
    results.push_back(flutter::EncodableValue(map));
  }
  ifs.close();

  std::ofstream trunc(path, std::ios::binary | std::ios::trunc);
  return results;
}

flutter::EncodableList PcActivityCollector::QueryTempChromiumHistory(
    const std::string& db_path, int64_t start_utc_ms, int64_t end_utc_ms) const {
  flutter::EncodableList results;
  if (db_path.empty() || end_utc_ms <= start_utc_ms) return results;

  HMODULE mod = LoadLibraryW(L"winsqlite3.dll");
  if (!mod) return results;

  auto open_v2 = reinterpret_cast<FnSqliteOpenV2>(
      GetProcAddress(mod, "sqlite3_open_v2"));
  auto close_db =
      reinterpret_cast<FnSqliteClose>(GetProcAddress(mod, "sqlite3_close"));
  auto prepare_v2 = reinterpret_cast<FnSqlitePrepareV2>(
      GetProcAddress(mod, "sqlite3_prepare_v2"));
  auto bind_int64 = reinterpret_cast<FnSqliteBindInt64>(
      GetProcAddress(mod, "sqlite3_bind_int64"));
  auto step =
      reinterpret_cast<FnSqliteStep>(GetProcAddress(mod, "sqlite3_step"));
  auto col_int64 = reinterpret_cast<FnSqliteColumnInt64>(
      GetProcAddress(mod, "sqlite3_column_int64"));
  auto col_text = reinterpret_cast<FnSqliteColumnText>(
      GetProcAddress(mod, "sqlite3_column_text"));
  auto finalize = reinterpret_cast<FnSqliteFinalize>(
      GetProcAddress(mod, "sqlite3_finalize"));

  if (!open_v2 || !close_db || !prepare_v2 || !bind_int64 || !step ||
      !col_int64 || !col_text || !finalize) {
    FreeLibrary(mod);
    return results;
  }

  Sqlite3Ptr db = nullptr;
  if (open_v2(db_path.c_str(), &db, kSqliteOpenReadOnly, nullptr) != kSqliteOk ||
      !db) {
    if (db) close_db(db);
    FreeLibrary(mod);
    return results;
  }

  // Chromium timestamps are microseconds since 1601-01-01 UTC.
  // Never select or return the `url` column — titles only.
  const int64_t start_webkit = start_utc_ms * 1000LL + kWebKitEpochDiffUs;
  const int64_t end_webkit = end_utc_ms * 1000LL + kWebKitEpochDiffUs;
  const char* sql =
      "SELECT v.visit_time, u.title FROM visits v "
      "JOIN urls u ON v.url = u.id "
      "WHERE v.visit_time >= ? AND v.visit_time < ? AND u.title != '' "
      "ORDER BY v.visit_time ASC LIMIT 400";

  Sqlite3StmtPtr stmt = nullptr;
  if (prepare_v2(db, sql, -1, &stmt, nullptr) == kSqliteOk && stmt) {
    bind_int64(stmt, 1, start_webkit);
    bind_int64(stmt, 2, end_webkit);
    while (step(stmt) == kSqliteRow) {
      int64_t webkit_us = col_int64(stmt, 0);
      const unsigned char* title_ptr = col_text(stmt, 1);
      if (!title_ptr || webkit_us <= kWebKitEpochDiffUs) continue;
      int64_t unix_ms = (webkit_us - kWebKitEpochDiffUs) / 1000LL;
      std::string title(reinterpret_cast<const char*>(title_ptr));
      if (title.empty()) continue;
      flutter::EncodableMap map;
      map[flutter::EncodableValue("visitTimeUtcMs")] =
          flutter::EncodableValue(unix_ms);
      map[flutter::EncodableValue("title")] = flutter::EncodableValue(title);
      results.push_back(flutter::EncodableValue(map));
    }
    finalize(stmt);
  }

  close_db(db);
  FreeLibrary(mod);
  return results;
}

bool PcActivityCollector::SetLaunchAtStartup(bool enabled) const {
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kRunRegKey, 0, nullptr, 0,
                      KEY_SET_VALUE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return false;
  }
  bool ok = false;
  if (enabled) {
    wchar_t exe_path[MAX_PATH * 2]{};
    DWORD len = GetModuleFileNameW(nullptr, exe_path,
                                   static_cast<DWORD>(std::size(exe_path)));
    if (len > 0) {
      std::wstring cmd = L"\"" + std::wstring(exe_path, len) + L"\" --minimized";
      const DWORD bytes =
          static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t));
      ok = RegSetValueExW(key, kRunRegValueName, 0, REG_SZ,
                          reinterpret_cast<const BYTE*>(cmd.c_str()),
                          bytes) == ERROR_SUCCESS;
    }
  } else {
    LONG status = RegDeleteValueW(key, kRunRegValueName);
    ok = (status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND);
  }
  RegCloseKey(key);
  return ok;
}

bool PcActivityCollector::IsLaunchAtStartupEnabled() const {
  DWORD type = 0;
  DWORD size = 0;
  LONG status = RegGetValueW(HKEY_CURRENT_USER, kRunRegKey, kRunRegValueName,
                             RRF_RT_REG_SZ, &type, nullptr, &size);
  return status == ERROR_SUCCESS && size > 0;
}
