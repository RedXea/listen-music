#ifndef RUNNER_DISCORD_PRESENCE_H_
#define RUNNER_DISCORD_PRESENCE_H_

#include <windows.h>

#include <condition_variable>
#include <mutex>
#include <string>
#include <thread>

// Минимальный клиент Discord Rich Presence.
//
// Discord RPC не требует SDK и DLL: достаточно именованного канала
// `\\.\pipe\discord-ipc-N` и простого бинарного протокола (opcode + длина).
// Поэтому интеграция живёт прямо в runner'е и ничего не добавляет к сборке.
//
// Обмен идёт в отдельном потоке: если Discord не запущен или закрылся,
// приложение об этом не знает и спокойно продолжает играть музыку.
class DiscordPresence {
 public:
  DiscordPresence();
  ~DiscordPresence();

  DiscordPresence(const DiscordPresence&) = delete;
  DiscordPresence& operator=(const DiscordPresence&) = delete;

  // Включает присутствие с указанным Application ID из Discord Developer
  // Portal. Пустой ID или enabled=false просто отключают интеграцию.
  void Configure(bool enabled, const std::string& app_id);

  // Текущая активность в виде готового JSON-объекта. Пустая строка
  // означает «убрать активность».
  void Update(const std::string& activity_json);

  void Clear();

 private:
  void Run();
  bool Connect(const std::string& app_id);
  void Disconnect();
  bool SendActivity(const std::string& activity_json);
  bool WriteFrame(uint32_t opcode, const std::string& payload);

  std::thread worker_;
  std::mutex mutex_;
  std::condition_variable cv_;
  bool stop_ = false;

  bool enabled_ = false;
  std::string app_id_;
  std::string activity_;
  bool pending_ = false;
  // Дёргается при любом изменении настроек или активности: будит поток,
  // даже если отправлять пока нечего.
  bool changed_ = false;

  HANDLE pipe_ = INVALID_HANDLE_VALUE;
  uint32_t pid_ = 0;
  unsigned long long nonce_ = 0;
};

#endif  // RUNNER_DISCORD_PRESENCE_H_
