#include "discord_presence.h"

#include <chrono>
#include <cstdint>
#include <cstring>

namespace {

// Discord слушает несколько каналов: если запущено несколько клиентов
// (stable / PTB / Canary), свободный оказывается среди первых десяти.
constexpr int kMaxPipeIndex = 10;

bool WriteAll(HANDLE pipe, const char* data, size_t length) {
  size_t offset = 0;
  while (offset < length) {
    DWORD chunk = static_cast<DWORD>(length - offset);
    DWORD written = 0;
    if (!::WriteFile(pipe, data + offset, chunk, &written, nullptr) ||
        written == 0) {
      return false;
    }
    offset += written;
  }
  return true;
}

std::wstring PipeName(int index) {
  return L"\\\\?\\pipe\\discord-ipc-" + std::to_wstring(index);
}

}  // namespace

DiscordPresence::DiscordPresence() : pid_(::GetCurrentProcessId()) {
  worker_ = std::thread([this]() { Run(); });
}

DiscordPresence::~DiscordPresence() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stop_ = true;
  }
  cv_.notify_all();
  if (worker_.joinable()) worker_.join();
  Disconnect();
}

void DiscordPresence::Configure(bool enabled, const std::string& app_id) {
  // Application ID — это snowflake из цифр. Всё остальное (пробелы,
  // случайно вставленный текст) отбрасываем, чтобы не слать мусор.
  std::string clean;
  clean.reserve(app_id.size());
  for (char c : app_id) {
    if (c >= '0' && c <= '9') clean.push_back(c);
  }
  {
    std::lock_guard<std::mutex> lock(mutex_);
    enabled_ = enabled && !clean.empty();
    app_id_ = clean;
    pending_ = true;
    changed_ = true;
  }
  cv_.notify_all();
}

void DiscordPresence::Update(const std::string& activity_json) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    activity_ = activity_json;
    pending_ = true;
    changed_ = true;
  }
  cv_.notify_all();
}

void DiscordPresence::Clear() { Update(std::string()); }

void DiscordPresence::Run() {
  std::string connected_app;
  auto next_ping = std::chrono::steady_clock::now();

  while (true) {
    bool enabled = false;
    std::string app_id;
    std::string snapshot;
    bool send = false;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      if (stop_) return;
      enabled = enabled_;
      app_id = app_id_;
      if (pending_) {
        snapshot = activity_;
        send = true;
      }
      changed_ = false;
    }

    if (!enabled || app_id.empty()) {
      if (pipe_ != INVALID_HANDLE_VALUE) Disconnect();
      connected_app.clear();
      std::unique_lock<std::mutex> lock(mutex_);
      cv_.wait_for(lock, std::chrono::seconds(30),
                   [this]() { return stop_ || changed_; });
      continue;
    }

    if (pipe_ == INVALID_HANDLE_VALUE || connected_app != app_id) {
      if (pipe_ != INVALID_HANDLE_VALUE) Disconnect();
      if (!Connect(app_id)) {
        std::unique_lock<std::mutex> lock(mutex_);
        cv_.wait_for(lock, std::chrono::seconds(8),
                     [this]() { return stop_ || changed_; });
        continue;
      }
      connected_app = app_id;
      {
        std::lock_guard<std::mutex> lock(mutex_);
        pending_ = true;
        snapshot = activity_;
      }
      send = true;
      next_ping = std::chrono::steady_clock::now() + std::chrono::seconds(30);
    }

    if (send) {
      const bool ok = SendActivity(snapshot);
      if (!ok) {
        Disconnect();
        connected_app.clear();
        std::unique_lock<std::mutex> lock(mutex_);
        cv_.wait_for(lock, std::chrono::seconds(5),
                     [this]() { return stop_ || changed_; });
        continue;
      }
      {
        std::lock_guard<std::mutex> lock(mutex_);
        // Пока шла отправка, могла прийти более свежая активность —
        // в этом случае оставляем её в очереди.
        if (activity_ == snapshot) pending_ = false;
      }
      continue;
    }

    {
      std::unique_lock<std::mutex> lock(mutex_);
      const bool awakened =
          cv_.wait_until(lock, next_ping, [this]() { return stop_ || changed_; });
      if (awakened) {
        if (stop_) return;
        continue;
      }
    }

    // Keepalive: если Discord перезапустился, запись в мёртвый канал
    // завершится ошибкой и мы переподключимся к новому процессу.
    if (!WriteFrame(3, std::string())) {
      Disconnect();
      connected_app.clear();
      continue;
    }
    next_ping = std::chrono::steady_clock::now() + std::chrono::seconds(30);
  }
}

bool DiscordPresence::Connect(const std::string& app_id) {
  for (int i = 0; i < kMaxPipeIndex; ++i) {
    const std::wstring name = PipeName(i);
    HANDLE pipe = ::CreateFileW(name.c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                                nullptr, OPEN_EXISTING, 0, nullptr);
    if (pipe == INVALID_HANDLE_VALUE) continue;

    pipe_ = pipe;

    // Рукопожатие: версия протокола и Application ID.
    std::string handshake = "{\"v\":1,\"client_id\":\"" + app_id + "\"}";
    if (!WriteFrame(0, handshake)) {
      Disconnect();
      continue;
    }
    return true;
  }
  return false;
}

void DiscordPresence::Disconnect() {
  if (pipe_ != INVALID_HANDLE_VALUE) {
    ::CloseHandle(pipe_);
    pipe_ = INVALID_HANDLE_VALUE;
  }
}

bool DiscordPresence::SendActivity(const std::string& activity_json) {
  if (pipe_ == INVALID_HANDLE_VALUE) return false;
  const std::string activity =
      activity_json.empty() ? std::string("null") : activity_json;
  const std::string nonce = std::to_string(++nonce_);
  const std::string payload =
      "{\"cmd\":\"SET_ACTIVITY\",\"args\":{\"pid\":" +
      std::to_string(pid_) + ",\"activity\":" + activity +
      "},\"nonce\":\"" + nonce + "\"}";
  return WriteFrame(1, payload);
}

bool DiscordPresence::WriteFrame(uint32_t opcode, const std::string& payload) {
  if (pipe_ == INVALID_HANDLE_VALUE) return false;
  unsigned char header[8];
  const uint32_t length = static_cast<uint32_t>(payload.size());
  // Протокол — little-endian на всех поддерживаемых платформах.
  std::memcpy(header, &opcode, sizeof(opcode));
  std::memcpy(header + sizeof(opcode), &length, sizeof(length));
  if (!WriteAll(pipe_, reinterpret_cast<const char*>(header), sizeof(header))) {
    return false;
  }
  if (length == 0) return true;
  return WriteAll(pipe_, payload.data(), payload.size());
}
