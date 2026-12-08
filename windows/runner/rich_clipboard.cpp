#include "rich_clipboard.h"

#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <cstdio>
#include <cstring>
#include <optional>
#include <string>
#include <variant>

namespace {

std::string BodyFragment(const std::string& html) {
  const auto start = html.find("<body>");
  const auto end = html.rfind("</body>");
  if (start == std::string::npos || end == std::string::npos || end < start + 6) {
    return html;
  }
  return html.substr(start + 6, end - start - 6);
}

std::string HtmlClipboardValue(const std::string& html) {
  const std::string fragment = BodyFragment(html);
  const std::string before = "<html><body><!--StartFragment-->";
  const std::string after = "<!--EndFragment--></body></html>";
  std::string header = "Version:0.9\r\nStartHTML:0000000000\r\nEndHTML:0000000000\r\n"
                       "StartFragment:0000000000\r\nEndFragment:0000000000\r\n";
  const size_t start_html = header.size();
  const size_t start_fragment = start_html + before.size();
  const size_t end_fragment = start_fragment + fragment.size();
  const size_t end_html = end_fragment + after.size();
  auto write_offset = [&](const char* key, size_t offset) {
    char digits[11];
    std::snprintf(digits, sizeof(digits), "%010zu", offset);
    header.replace(header.find(key) + std::strlen(key), 10, digits);
  };
  write_offset("StartHTML:", start_html);
  write_offset("EndHTML:", end_html);
  write_offset("StartFragment:", start_fragment);
  write_offset("EndFragment:", end_fragment);
  return header + before + fragment + after;
}

std::optional<size_t> Offset(const std::string& html, const char* key) {
  const auto start = html.find(key);
  if (start == std::string::npos) return std::nullopt;
  const auto digits = start + std::strlen(key);
  if (digits + 10 > html.size()) return std::nullopt;
  try {
    return static_cast<size_t>(std::stoull(html.substr(digits, 10)));
  } catch (...) {
    return std::nullopt;
  }
}

std::optional<std::string> ReadHtml(HWND window) {
  const UINT format = RegisterClipboardFormatW(L"HTML Format");
  if (!format || !OpenClipboard(window)) return std::nullopt;
  const HANDLE handle = GetClipboardData(format);
  std::optional<std::string> fragment;
  if (handle) {
    const auto* bytes = static_cast<const char*>(GlobalLock(handle));
    if (bytes) {
      const std::string html(bytes, GlobalSize(handle));
      const auto start = Offset(html, "StartFragment:");
      const auto end = Offset(html, "EndFragment:");
      if (start && end && *start <= *end && *end <= html.size()) {
        fragment = html.substr(*start, *end - *start);
      }
      GlobalUnlock(handle);
    }
  }
  CloseClipboard();
  return fragment;
}

bool WriteClipboard(HWND window, const std::string& text, const std::string& html) {
  const UINT format = RegisterClipboardFormatW(L"HTML Format");
  const int count = text.empty() ? 0 : MultiByteToWideChar(CP_UTF8,
      MB_ERR_INVALID_CHARS, text.data(), static_cast<int>(text.size()), nullptr, 0);
  if (!format || (!text.empty() && count <= 0)) return false;
  std::wstring wide(count, L'\0');
  if (count && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
      static_cast<int>(text.size()), wide.data(), count)) return false;
  const std::string rich = HtmlClipboardValue(html);
  HGLOBAL plain_data = GlobalAlloc(GMEM_MOVEABLE, (wide.size() + 1) * sizeof(wchar_t));
  HGLOBAL rich_data = GlobalAlloc(GMEM_MOVEABLE, rich.size() + 1);
  if (!plain_data || !rich_data) {
    if (plain_data) GlobalFree(plain_data);
    if (rich_data) GlobalFree(rich_data);
    return false;
  }
  void* plain = GlobalLock(plain_data);
  void* formatted = GlobalLock(rich_data);
  if (!plain || !formatted) {
    if (plain) GlobalUnlock(plain_data);
    if (formatted) GlobalUnlock(rich_data);
    GlobalFree(plain_data);
    GlobalFree(rich_data);
    return false;
  }
  std::memcpy(plain, wide.c_str(), (wide.size() + 1) * sizeof(wchar_t));
  std::memcpy(formatted, rich.c_str(), rich.size() + 1);
  GlobalUnlock(plain_data);
  GlobalUnlock(rich_data);
  if (!OpenClipboard(window)) {
    GlobalFree(plain_data);
    GlobalFree(rich_data);
    return false;
  }
  bool success = EmptyClipboard() != 0;
  if (success && SetClipboardData(CF_UNICODETEXT, plain_data)) {
    plain_data = nullptr;
  } else {
    success = false;
  }
  if (success && SetClipboardData(format, rich_data)) {
    rich_data = nullptr;
  } else {
    success = false;
  }
  CloseClipboard();
  if (plain_data) GlobalFree(plain_data);
  if (rich_data) GlobalFree(rich_data);
  return success;
}

}  // namespace

RichClipboard::RichClipboard(flutter::BinaryMessenger* messenger, HWND window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "studybible/rich_clipboard",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([window](
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    if (call.method_name() == "readHtml") {
      const auto html = ReadHtml(window);
      if (html) result->Success(flutter::EncodableValue(*html));
      else result->Success(flutter::EncodableValue());
      return;
    }
    if (call.method_name() != "write") {
      result->NotImplemented();
      return;
    }
    const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!arguments) {
      result->Error("invalid_arguments", "Missing clipboard content");
      return;
    }
    const auto text = arguments->find(flutter::EncodableValue("text"));
    const auto html = arguments->find(flutter::EncodableValue("html"));
    const auto* plain = text == arguments->end() ? nullptr
        : std::get_if<std::string>(&text->second);
    const auto* rich = html == arguments->end() ? nullptr
        : std::get_if<std::string>(&html->second);
    if (!plain || !rich) {
      result->Error("invalid_arguments", "Missing clipboard text or HTML");
    } else if (!WriteClipboard(window, *plain, *rich)) {
      result->Error("clipboard_failed", "Could not copy formatted content");
    } else {
      result->Success(flutter::EncodableValue());
    }
  });
}
