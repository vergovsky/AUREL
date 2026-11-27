# AUREL v0.2 — Windows-first workflow, iPhone + iPad

## Что добавлено
- Настоящий 10-полосный EQ на AVAudioUnitEQ, включённый в AVAudioEngine.
- EQ-профили Neutral, Warm, Bass и Vocal.
- iPhone/iPad target family (1,2).
- Адаптивная ширина интерфейса для iPad.
- XcodeGen project.yml для генерации Xcode-проекта на macOS.
- GitHub Actions workflow для автоматической сборки iOS Simulator на macOS runner.

## Работа с Windows 11
1. Установи VS Code и Git.
2. Создай приватный GitHub-репозиторий `AUREL`.
3. Распакуй архив и загрузи всё содержимое в репозиторий.
4. В GitHub открой Actions и запусти `AUREL iOS Build` через Run workflow.
5. Если workflow завершится успешно, следующий шаг — добавить upload artifact и TestFlight signing.

## Ограничения
- Сборка в GitHub Actions сейчас предназначена для iOS Simulator и не создаёт подписанный IPA.
- Для установки на реальные iPhone/iPad потребуется Apple Developer signing и provisioning profile; TestFlight обычно требует Apple Developer Program.
- AVAudioEngine + AVAudioUnitEQ теперь применяет 10 полос EQ к воспроизведению.
- Декодирование FLAC/DSD пока не добавлено. AVAudioFile поддерживает только системно декодируемые форматы на конкретной версии iOS.
- Текущий прототип не является bit-perfect плеером.
- Seek, точный таймер позиции, gapless, crossfade, interruptions и смена аудиомаршрута требуют отдельного тестирования и доработки.
- В текущем этапе нет гарантии, что каждый исходник соберётся без правок на всех версиях Xcode. CI предназначен в том числе для обнаружения compile errors.

## Следующий этап
1. Исправить ошибки сборки, выявленные CI.
2. Добавить FLAC decoder после выбора лицензии и проверки совместимости.
3. Реализовать надёжный playback clock, seek, route changes и interruption recovery.
4. Добавить сохранение импортированных security-scoped bookmarks.
5. Подключить реальный аудиосигнал к visualizer.
6. Добавить тесты на iPhone и iPad.
