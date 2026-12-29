#include "flutter_window.h"

#include <commdlg.h>
#include <flutter/standard_method_codec.h>
#include <wincrypt.h>

#include <fstream>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int size = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                 static_cast<int>(utf8.size()), nullptr, 0);
  std::wstring wide(size, 0);
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), &wide[0], size);
  return wide;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int size = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                 static_cast<int>(wide.size()), nullptr, 0,
                                 nullptr, nullptr);
  std::string utf8(size, 0);
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                      static_cast<int>(wide.size()), &utf8[0], size,
                      nullptr, nullptr);
  return utf8;
}

// Builds an OPENFILENAME filter for |extensions| (without dots): one entry
// listing them all, then "All Files". The result holds embedded nulls and
// ends with the double null the dialog expects.
std::wstring BuildFileFilter(const std::vector<std::wstring>& extensions) {
  std::wstring filter;
  if (!extensions.empty()) {
    std::wstring patterns;
    for (const auto& ext : extensions) {
      if (!patterns.empty()) patterns += L";";
      patterns += L"*." + ext;
    }
    filter += L"Supported files (" + patterns + L")";
    filter.push_back(L'\0');
    filter += patterns;
    filter.push_back(L'\0');
  }
  filter += L"All Files (*.*)";
  filter.push_back(L'\0');
  filter += L"*.*";
  filter.push_back(L'\0');
  return filter;
}

// The extension of |name| without the dot, or "" when it has none.
std::wstring ExtensionOf(const std::wstring& name) {
  size_t dot = name.find_last_of(L'.');
  size_t slash = name.find_last_of(L"\\/");
  if (dot == std::wstring::npos ||
      (slash != std::wstring::npos && dot < slash) || dot + 1 == name.size()) {
    return std::wstring();
  }
  return name.substr(dot + 1);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_minimized)
    : project_(project), start_minimized_(start_minimized) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  storage_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.byhadong.tday/storage",
          &flutter::StandardMethodCodec::GetInstance());
  storage_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());

        if (call.method_name() == "dpapiProtect") {
          if (!args) {
            result->Error("INVALID_ARGS", "Missing arguments");
            return;
          }
          auto it = args->find(flutter::EncodableValue("bytes"));
          if (it == args->end()) {
            result->Error("INVALID_ARGS", "Missing bytes");
            return;
          }
          const auto* raw = std::get_if<std::vector<uint8_t>>(&it->second);
          if (!raw) {
            result->Error("INVALID_ARGS", "Invalid bytes type");
            return;
          }
          DATA_BLOB input_blob;
          input_blob.pbData = const_cast<BYTE*>(raw->data());
          input_blob.cbData = static_cast<DWORD>(raw->size());
          DATA_BLOB output_blob;
          if (!CryptProtectData(&input_blob, L"TdayVaultKey", nullptr, nullptr,
                                nullptr, CRYPTPROTECT_UI_FORBIDDEN,
                                &output_blob)) {
            result->Error("DPAPI_ERROR", "CryptProtectData failed");
            return;
          }
          std::vector<uint8_t> protected_bytes(
              output_blob.pbData, output_blob.pbData + output_blob.cbData);
          LocalFree(output_blob.pbData);
          result->Success(flutter::EncodableValue(protected_bytes));
          return;
        }

        if (call.method_name() == "dpapiUnprotect") {
          if (!args) {
            result->Error("INVALID_ARGS", "Missing arguments");
            return;
          }
          auto it = args->find(flutter::EncodableValue("bytes"));
          if (it == args->end()) {
            result->Error("INVALID_ARGS", "Missing bytes");
            return;
          }
          const auto* raw = std::get_if<std::vector<uint8_t>>(&it->second);
          if (!raw) {
            result->Error("INVALID_ARGS", "Invalid bytes type");
            return;
          }
          DATA_BLOB input_blob;
          input_blob.pbData = const_cast<BYTE*>(raw->data());
          input_blob.cbData = static_cast<DWORD>(raw->size());
          DATA_BLOB output_blob;
          if (!CryptUnprotectData(&input_blob, nullptr, nullptr, nullptr,
                                  nullptr, CRYPTPROTECT_UI_FORBIDDEN,
                                  &output_blob)) {
            result->Error("DPAPI_ERROR", "CryptUnprotectData failed");
            return;
          }
          std::vector<uint8_t> plain_bytes(
              output_blob.pbData, output_blob.pbData + output_blob.cbData);
          LocalFree(output_blob.pbData);
          result->Success(flutter::EncodableValue(plain_bytes));
          return;
        }

        if (call.method_name() == "pickFile") {
          wchar_t file_buf[MAX_PATH] = {0};
          OPENFILENAMEW ofn = {};
          ofn.lStructSize = sizeof(ofn);
          ofn.hwndOwner = GetHandle();
          std::vector<std::wstring> extensions;
          if (args) {
            auto ext_it = args->find(flutter::EncodableValue("allowedExtensions"));
            if (ext_it != args->end()) {
              if (const auto* list =
                      std::get_if<flutter::EncodableList>(&ext_it->second)) {
                for (const auto& item : *list) {
                  if (const auto* ext = std::get_if<std::string>(&item)) {
                    extensions.push_back(Utf8ToWide(*ext));
                  }
                }
              }
            }
          }
          const std::wstring filter = BuildFileFilter(extensions);
          ofn.lpstrFilter = filter.c_str();
          ofn.lpstrFile = file_buf;
          ofn.nMaxFile = MAX_PATH;
          ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
          if (!GetOpenFileNameW(&ofn)) {
            result->Success(flutter::EncodableValue());
            return;
          }
          std::wstring path_w(file_buf);
          std::ifstream ifs(path_w, std::ios::binary | std::ios::ate);
          if (!ifs) {
            result->Error("IO_ERROR", "Failed to open selected file");
            return;
          }
          std::streamsize size = ifs.tellg();
          ifs.seekg(0, std::ios::beg);
          std::vector<uint8_t> bytes(static_cast<size_t>(size));
          if (size > 0 && !ifs.read(reinterpret_cast<char*>(bytes.data()), size)) {
            result->Error("IO_ERROR", "Failed to read selected file");
            return;
          }
          size_t slash = path_w.find_last_of(L"\\/");
          std::wstring name_w =
              (slash == std::wstring::npos) ? path_w : path_w.substr(slash + 1);
          flutter::EncodableMap map;
          map[flutter::EncodableValue("name")] =
              flutter::EncodableValue(WideToUtf8(name_w));
          map[flutter::EncodableValue("bytes")] =
              flutter::EncodableValue(bytes);
          map[flutter::EncodableValue("path")] =
              flutter::EncodableValue(WideToUtf8(path_w));
          result->Success(flutter::EncodableValue(map));
          return;
        }

        if (call.method_name() == "saveFile") {
          if (!args) {
            result->Error("INVALID_ARGS", "Missing arguments");
            return;
          }
          auto name_it = args->find(flutter::EncodableValue("suggestedName"));
          auto bytes_it = args->find(flutter::EncodableValue("bytes"));
          if (bytes_it == args->end()) {
            result->Error("INVALID_ARGS", "Missing bytes");
            return;
          }
          const auto* raw =
              std::get_if<std::vector<uint8_t>>(&bytes_it->second);
          if (!raw) {
            result->Error("INVALID_ARGS", "Invalid bytes type");
            return;
          }
          wchar_t file_buf[MAX_PATH] = {0};
          std::wstring extension;
          if (name_it != args->end()) {
            if (const auto* s = std::get_if<std::string>(&name_it->second)) {
              std::wstring suggested_w = Utf8ToWide(*s);
              wcsncpy_s(file_buf, suggested_w.c_str(), MAX_PATH - 1);
              extension = ExtensionOf(suggested_w);
            }
          }
          std::vector<std::wstring> extensions;
          if (!extension.empty()) extensions.push_back(extension);
          const std::wstring filter = BuildFileFilter(extensions);
          OPENFILENAMEW ofn = {};
          ofn.lStructSize = sizeof(ofn);
          ofn.hwndOwner = GetHandle();
          ofn.lpstrFilter = filter.c_str();
          // Appends the extension if the user types a name without one.
          ofn.lpstrDefExt = extension.empty() ? nullptr : extension.c_str();
          ofn.lpstrFile = file_buf;
          ofn.nMaxFile = MAX_PATH;
          ofn.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
          if (!GetSaveFileNameW(&ofn)) {
            result->Success(flutter::EncodableValue());
            return;
          }
          std::wstring path_w(file_buf);
          std::ofstream ofs(path_w, std::ios::binary | std::ios::trunc);
          if (!ofs) {
            result->Error("IO_ERROR", "Failed to write file");
            return;
          }
          if (!raw->empty()) {
            ofs.write(reinterpret_cast<const char*>(raw->data()),
                      static_cast<std::streamsize>(raw->size()));
          }
          ofs.flush();
          result->Success(flutter::EncodableValue(WideToUtf8(path_w)));
          return;
        }

        result->NotImplemented();
      });
  pc_collector_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.byhadong.tday/pc_collector",
          &flutter::StandardMethodCodec::GetInstance());
  pc_collector_ = std::make_unique<PcActivityCollector>();
  pc_collector_->Attach(GetHandle(), pc_collector_channel_.get());
  pc_collector_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (!pc_collector_) {
          result->NotImplemented();
          return;
        }
        pc_collector_->HandleMethodCall(call, std::move(result));
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!start_minimized_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (pc_collector_) {
    pc_collector_->Detach();
    pc_collector_ = nullptr;
  }
  pc_collector_channel_ = nullptr;
  storage_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE && pc_collector_ &&
      pc_collector_->ShouldMinimizeToTrayOnClose()) {
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }

  if (pc_collector_ &&
      pc_collector_->HandleWindowMessage(hwnd, message, wparam, lparam)) {
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
