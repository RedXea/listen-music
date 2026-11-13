#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <flutter/event_stream_handler_functions.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Таймер, который забирает накопленный звук из loopback-буфера.
// 33 мс — это ~30 кадров в секунду: совпадает с частотой обновления фона
// и не грузит UI-поток лишними событиями.
constexpr UINT_PTR kAudioTimerId = 0xA11D;
constexpr UINT kAudioTimerMs = 33;

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // Каналы совпадают с Android-визуализатором, поэтому Dart-код один и тот
  // же: на Windows в него приходит звук системного микса.
  auto* messenger = flutter_controller_->engine()->messenger();
  audio_ = std::make_unique<AudioCapture>();

  audio_methods_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "listen/visualizer",
          &flutter::StandardMethodCodec::GetInstance());
  audio_methods_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "start") {
          const bool ok = audio_ != nullptr && audio_->Start();
          if (ok) {
            ::SetTimer(GetHandle(), kAudioTimerId, kAudioTimerMs, nullptr);
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "stop") {
          if (audio_ != nullptr) audio_->Stop();
          ::KillTimer(GetHandle(), kAudioTimerId);
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  audio_events_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, "listen/visualizer/events",
          &flutter::StandardMethodCodec::GetInstance());
  audio_events_->SetStreamHandler(
      std::make_unique<
          flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue* arguments,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     events)
              -> std::unique_ptr<
                  flutter::StreamHandlerError<flutter::EncodableValue>> {
            audio_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue* arguments)
              -> std::unique_ptr<
                  flutter::StreamHandlerError<flutter::EncodableValue>> {
            audio_sink_ = nullptr;
            return nullptr;
          }));

  // Discord Rich Presence. Клиент живёт в отдельном потоке, поэтому даже
  // если Discord не запущен, вызовы из Dart не блокируют интерфейс.
  discord_ = std::make_unique<DiscordPresence>();
  discord_methods_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "listen/discord",
          &flutter::StandardMethodCodec::GetInstance());
  discord_methods_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        std::string app_id;
        std::string activity;
        if (const auto* args =
                std::get_if<flutter::EncodableMap>(call.arguments())) {
          const auto get = [args](const char* key) -> std::string {
            const auto it = args->find(flutter::EncodableValue(key));
            if (it == args->end()) return std::string();
            if (const auto* value = std::get_if<std::string>(&it->second)) {
              return *value;
            }
            return std::string();
          };
          app_id = get("appId");
          activity = get("activity");
        }

        if (method == "enable") {
          discord_->Configure(true, app_id);
          result->Success();
          return;
        }
        if (method == "disable") {
          discord_->Configure(false, std::string());
          result->Success();
          return;
        }
        if (method == "update") {
          discord_->Update(activity);
          result->Success();
          return;
        }
        if (method == "clear") {
          discord_->Clear();
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  ::KillTimer(GetHandle(), kAudioTimerId);
  discord_methods_.reset();
  discord_.reset();
  if (audio_ != nullptr) {
    audio_->Stop();
    audio_.reset();
  }
  audio_sink_ = nullptr;

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == WM_TIMER && wparam == kAudioTimerId) {
    if (audio_ != nullptr && audio_sink_ != nullptr) {
      AudioFrame frame;
      if (audio_->Poll(&frame)) {
        flutter::EncodableMap levels;
        levels[flutter::EncodableValue("bass")] =
            flutter::EncodableValue(frame.bass);
        levels[flutter::EncodableValue("mid")] =
            flutter::EncodableValue(frame.mid);
        levels[flutter::EncodableValue("high")] =
            flutter::EncodableValue(frame.high);
        levels[flutter::EncodableValue("level")] =
            flutter::EncodableValue(frame.level);
        levels[flutter::EncodableValue("beat")] =
            flutter::EncodableValue(frame.beat);
        audio_sink_->Success(flutter::EncodableValue(levels));
      }
    }
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
