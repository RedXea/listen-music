#include "audio_capture.h"

#include <ksmedia.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kNoiseFloor = 0.00012;

double Curve(double x, double k) { return 1.0 - std::exp(-k * x); }

bool IsFloatFormat(const WAVEFORMATEX* format) {
  if (format == nullptr) return false;
  if (format->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) return true;
  if (format->wFormatTag == WAVE_FORMAT_EXTENSIBLE) {
    const auto* ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(format);
    return IsEqualGUID(ext->SubFormat, KSDATAFORMAT_SUBTYPE_IEEE_FLOAT) != 0;
  }
  return false;
}

}  // namespace

AudioCapture::~AudioCapture() { Stop(); }

bool AudioCapture::Start() {
  if (!endpoints_.empty()) return true;
  error_.clear();

  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&enumerator_));
  if (FAILED(hr) || enumerator_ == nullptr) {
    error_ = "enumerator";
    return false;
  }

  IMMDeviceCollection* collection = nullptr;
  hr = enumerator_->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE,
                                       &collection);
  if (FAILED(hr) || collection == nullptr) {
    error_ = "endpoints";
    Release();
    return false;
  }

  UINT count = 0;
  collection->GetCount(&count);
  for (UINT i = 0; i < count; ++i) {
    IMMDevice* device = nullptr;
    if (FAILED(collection->Item(i, &device)) || device == nullptr) continue;
    if (!OpenEndpoint(device)) device->Release();
  }
  collection->Release();

  if (endpoints_.empty()) {
    error_ = "no_loopback";
    Release();
    return false;
  }

  last_frame_ms_ = 0;
  last_beat_ms_ = 0;
  fast_bass_ = slow_bass_ = prev_level_ = 0;
  peak_bass_ = peak_mid_ = peak_high_ = peak_level_ = 0;
  return true;
}

bool AudioCapture::OpenEndpoint(IMMDevice* device) {
  Endpoint endpoint;
  endpoint.device = device;

  HRESULT hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                reinterpret_cast<void**>(&endpoint.client));
  if (FAILED(hr) || endpoint.client == nullptr) return false;

  hr = endpoint.client->GetMixFormat(&endpoint.format);
  if (FAILED(hr) || endpoint.format == nullptr) return false;

  endpoint.float32 = IsFloatFormat(endpoint.format);
  endpoint.channels =
      endpoint.format->nChannels > 0 ? endpoint.format->nChannels : 1;
  // Микс обычно многоканальный (5.1/7.1), но музыка живёт во фронтальных
  // каналах. Усреднение по всем каналам размывало бы уровень в разы.
  endpoint.mix_channels = std::min<UINT32>(endpoint.channels, 2);
  const UINT32 rate =
      endpoint.format->nSamplesPerSec > 0 ? endpoint.format->nSamplesPerSec
                                          : 44100;
  endpoint.sample_bytes =
      endpoint.format->nBlockAlign > 0
          ? endpoint.format->nBlockAlign / endpoint.channels
          : (endpoint.float32 ? 4 : 2);
  endpoint.a_bass = 1.0 - std::exp(-2.0 * kPi * 200.0 / rate);
  endpoint.a_mid = 1.0 - std::exp(-2.0 * kPi * 1500.0 / rate);
  endpoint.a_floor = 1.0 - std::exp(-2.0 * kPi * 30.0 / rate);

  // 200 мс буфера достаточно: опрашиваем его заметно чаще, а большой буфер
  // спасает от потери данных, если UI-поток на мгновение задумается.
  hr = endpoint.client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                                   AUDCLNT_STREAMFLAGS_LOOPBACK, 2000000, 0,
                                   endpoint.format, nullptr);
  if (FAILED(hr)) return false;

  hr = endpoint.client->GetService(__uuidof(IAudioCaptureClient),
                                   reinterpret_cast<void**>(&endpoint.capture));
  if (FAILED(hr) || endpoint.capture == nullptr) return false;

  hr = endpoint.client->Start();
  if (FAILED(hr)) return false;

  endpoints_.push_back(endpoint);
  return true;
}

void AudioCapture::Stop() {
  Release();
  fast_bass_ = slow_bass_ = prev_level_ = 0;
  peak_bass_ = peak_mid_ = peak_high_ = peak_level_ = 0;
  last_frame_ms_ = 0;
  last_beat_ms_ = 0;
}

void AudioCapture::CloseEndpoint(Endpoint* endpoint) {
  if (endpoint->client != nullptr) endpoint->client->Stop();
  if (endpoint->capture != nullptr) {
    endpoint->capture->Release();
    endpoint->capture = nullptr;
  }
  if (endpoint->client != nullptr) {
    endpoint->client->Release();
    endpoint->client = nullptr;
  }
  if (endpoint->format != nullptr) {
    CoTaskMemFree(endpoint->format);
    endpoint->format = nullptr;
  }
  if (endpoint->device != nullptr) {
    endpoint->device->Release();
    endpoint->device = nullptr;
  }
}

void AudioCapture::Release() {
  for (auto& endpoint : endpoints_) {
    CloseEndpoint(&endpoint);
  }
  endpoints_.clear();
  if (enumerator_ != nullptr) {
    enumerator_->Release();
    enumerator_ = nullptr;
  }
}

double AudioCapture::ReadSample(const Endpoint& endpoint, const BYTE* data,
                                UINT32 frame, UINT32 channel) const {
  const BYTE* p = data + (static_cast<size_t>(frame) * endpoint.channels +
                          channel) *
                             endpoint.sample_bytes;
  if (endpoint.float32 && endpoint.sample_bytes >= 4) {
    float v = 0;
    std::memcpy(&v, p, sizeof(v));
    return v;
  }
  if (endpoint.sample_bytes == 2) {
    int16_t v = 0;
    std::memcpy(&v, p, sizeof(v));
    return v / 32768.0;
  }
  if (endpoint.sample_bytes >= 4) {
    int32_t v = 0;
    std::memcpy(&v, p, sizeof(v));
    return v / 2147483648.0;
  }
  return 0;
}

bool AudioCapture::Poll(AudioFrame* frame) {
  if (endpoints_.empty() || frame == nullptr) return false;

  // Устройства дублируют друг друга (виртуальный микшер + физический
  // выход), поэтому для каждой полосы берём максимум, а не сумму.
  double r_bass = 0;
  double r_mid = 0;
  double r_high = 0;
  double r_level = 0;
  bool saw_data = false;

  for (auto& endpoint : endpoints_) {
    if (endpoint.capture == nullptr) continue;

    double bass_sum = 0;
    double mid_sum = 0;
    double high_sum = 0;
    double level_sum = 0;
    UINT64 frames_total = 0;

    UINT32 packet = 0;
    while (SUCCEEDED(endpoint.capture->GetNextPacketSize(&packet)) &&
           packet > 0) {
      BYTE* data = nullptr;
      UINT32 frames = 0;
      DWORD flags = 0;
      if (FAILED(endpoint.capture->GetBuffer(&data, &frames, &flags, nullptr,
                                             nullptr))) {
        break;
      }
      const bool silent = (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0;
      for (UINT32 i = 0; i < frames; ++i) {
        double x = 0;
        if (!silent && data != nullptr) {
          for (UINT32 ch = 0; ch < endpoint.mix_channels; ++ch) {
            x += ReadSample(endpoint, data, i, ch);
          }
          x /= static_cast<double>(endpoint.mix_channels);
        }
        endpoint.lp_bass += (x - endpoint.lp_bass) * endpoint.a_bass;
        endpoint.lp_mid += (x - endpoint.lp_mid) * endpoint.a_mid;
        endpoint.lp_floor += (x - endpoint.lp_floor) * endpoint.a_floor;
        const double bass = endpoint.lp_bass - endpoint.lp_floor;
        const double mid = endpoint.lp_mid - endpoint.lp_bass;
        const double high = x - endpoint.lp_mid;
        bass_sum += bass * bass;
        mid_sum += mid * mid;
        high_sum += high * high;
        level_sum += x * x;
      }
      frames_total += frames;
      endpoint.capture->ReleaseBuffer(frames);
    }

    if (frames_total == 0) continue;
    saw_data = true;
    const double n = static_cast<double>(frames_total);
    r_bass = std::max(r_bass, std::sqrt(bass_sum / n));
    r_mid = std::max(r_mid, std::sqrt(mid_sum / n));
    r_high = std::max(r_high, std::sqrt(high_sum / n));
    r_level = std::max(r_level, std::sqrt(level_sum / n));
  }

  if (!saw_data) return false;

  const ULONGLONG now = GetTickCount64();
  const double dt =
      last_frame_ms_ == 0
          ? 0.05
          : std::clamp((now - last_frame_ms_) / 1000.0, 0.01, 0.30);
  last_frame_ms_ = now;

  // Пики затухают за несколько секунд. Тихая система (громкость 10–20 %,
  // виртуальные микшеры) даёт сырые значения порядка 0.001–0.01, и без
  // нормировки все полосы выглядели бы как «ноль».
  const double peak_decay = std::exp(-dt / 4.0);
  peak_bass_ = std::max(r_bass, peak_bass_ * peak_decay);
  peak_mid_ = std::max(r_mid, peak_mid_ * peak_decay);
  peak_high_ = std::max(r_high, peak_high_ * peak_decay);
  peak_level_ = std::max(r_level, peak_level_ * peak_decay);

  const auto norm = [](double value, double peak) {
    if (peak <= kNoiseFloor * 2) return 0.0;
    return std::clamp((value - kNoiseFloor) / (peak - kNoiseFloor), 0.0, 1.0);
  };
  const double n_bass = norm(r_bass, peak_bass_);
  const double n_mid = norm(r_mid, peak_mid_);
  const double n_high = norm(r_high, peak_high_);
  const double n_level = norm(r_level, peak_level_);

  frame->bass = Curve(n_bass, 2.4);
  frame->mid = Curve(n_mid, 2.0);
  frame->high = Curve(n_high, 1.8);
  frame->level = Curve(n_level, 1.6);

  // Та же схема, что и в Android-визуализаторе: удар — это резкий подъём
  // баса над медленной средней, а не громкость сама по себе. Считаем по
  // нормированному басу, поэтому пороги не зависят от громкости системы.
  fast_bass_ += (n_bass - fast_bass_) * (1.0 - std::exp(-dt / 0.06));
  slow_bass_ += (n_bass - slow_bass_) * (1.0 - std::exp(-dt / 0.60));
  const double rise = fast_bass_ - slow_bass_;

  double beat = 0;
  const double threshold = std::max(0.05, slow_bass_ * 0.22);
  if (now - last_beat_ms_ > 170 && n_bass > slow_bass_ * 1.05 + 0.02 &&
      rise > threshold) {
    const double span = std::max(0.10, slow_bass_ * 0.80);
    beat = std::clamp(0.30 + 0.70 * (rise - threshold) / span, 0.0, 1.0);
    last_beat_ms_ = now;
  }
  if (beat == 0.0 && now - last_beat_ms_ > 380 &&
      n_level > prev_level_ * 1.45 + 0.03 && n_level > 0.08) {
    beat = std::clamp(0.35 + 2.5 * (n_level - prev_level_), 0.0, 0.70);
    last_beat_ms_ = now;
  }
  prev_level_ = n_level;
  frame->beat = beat;
  return true;
}
