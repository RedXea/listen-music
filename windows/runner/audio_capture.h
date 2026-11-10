#ifndef RUNNER_AUDIO_CAPTURE_H_
#define RUNNER_AUDIO_CAPTURE_H_

// Иначе windows.h подменяет std::min/std::max макросами.
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <audioclient.h>
#include <mmdeviceapi.h>

#include <string>
#include <vector>

// Один кадр «спектра» системного звука: полосы 0…1 и сила удара 0…1.
struct AudioFrame {
  double bass = 0;
  double mid = 0;
  double high = 0;
  double level = 0;
  double beat = 0;
};

// Снимает звук, который сейчас играет на устройстве вывода (WASAPI loopback),
// и повторяет ту же логику полос и ударов, что и Android-визуализатор.
//
// На Windows у Flutter нет доступа к семплам плеера, поэтому единственный
// честный источник ритма — системный микс. Захват идёт без блокировки UI:
// буфер опрашивается таймером окна.
//
// Слушаем сразу все активные устройства вывода: виртуальные микшеры
// (SteelSeries Sonar, Voicemeeter и т.п.) уводят звук приложения на свой
// endpoint, и захват только «устройства по умолчанию» видел бы тишину.
class AudioCapture {
 public:
  AudioCapture() = default;
  ~AudioCapture();

  AudioCapture(const AudioCapture&) = delete;
  AudioCapture& operator=(const AudioCapture&) = delete;

  // Открывает все доступные loopback-потоки. Повторный вызов — no-op.
  bool Start();

  // Останавливает захват и освобождает COM-объекты.
  void Stop();

  bool running() const { return !endpoints_.empty(); }

  // Читает всё, что накопилось в буферах, и отдаёт один кадр.
  // false — новых данных не было (значит, и кадр не нужен).
  bool Poll(AudioFrame* frame);

  const std::string& error() const { return error_; }

 private:
  struct Endpoint {
    IMMDevice* device = nullptr;
    IAudioClient* client = nullptr;
    IAudioCaptureClient* capture = nullptr;
    WAVEFORMATEX* format = nullptr;
    bool float32 = true;
    UINT32 channels = 2;
    UINT32 mix_channels = 2;
    UINT32 sample_bytes = 4;

    // Однополюсные фильтры, продолжают состояние между пакетами.
    double lp_bass = 0;
    double lp_mid = 0;
    double lp_floor = 0;
    double a_bass = 0;
    double a_mid = 0;
    double a_floor = 0;
  };

  bool OpenEndpoint(IMMDevice* device);
  void CloseEndpoint(Endpoint* endpoint);
  void Release();
  double ReadSample(const Endpoint& endpoint, const BYTE* data, UINT32 frame,
                    UINT32 channel) const;

  IMMDeviceEnumerator* enumerator_ = nullptr;
  std::vector<Endpoint> endpoints_;

  // Автоматическая громкость: пик каждой полосы медленно затухает, а
  // выход нормируется на него. Иначе при тихой системе (или тихом треке)
  // полосы остаются около нуля и пульса не видно.
  double peak_bass_ = 0;
  double peak_mid_ = 0;
  double peak_high_ = 0;
  double peak_level_ = 0;

  // Детектор ударов: быстрая и медленная огибающая баса.
  double fast_bass_ = 0;
  double slow_bass_ = 0;
  double prev_level_ = 0;
  ULONGLONG last_frame_ms_ = 0;
  ULONGLONG last_beat_ms_ = 0;

  std::string error_;
};

#endif  // RUNNER_AUDIO_CAPTURE_H_
