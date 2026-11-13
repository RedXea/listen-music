#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_sink.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "audio_capture.h"
#include "discord_presence.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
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

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Системный визуализатор: WASAPI loopback + расчёт полос и ударов.
  std::unique_ptr<AudioCapture> audio_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      audio_methods_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> audio_events_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> audio_sink_;

  // Discord Rich Presence: статус «слушает …» в профиле Discord.
  std::unique_ptr<DiscordPresence> discord_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      discord_methods_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
