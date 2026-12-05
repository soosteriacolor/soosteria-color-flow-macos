# SOOSTERIA Color Flow 1.0 — Сборка установщика для macOS

Автор проекта и арт-дирекшн: **Николай Безгин** · **SOOSTERIA** (`https://www.soosteria.pro`)

Нативное приложение для **macOS 12+ (Universal: Apple Silicon M1–M4 и Intel)** на базе **Swift + AppKit + WKWebView** с полным функционалом версии v2.6:
- живые WebGL-обои строго позади ярлыков рабочего стола (`kCGDesktopWindowLevel + 1`), без перекрытия Dock и Menu Bar;
- компактное плавающее окно настроек (374 pt) с нативным перетаскиванием, загрузкой своего логотипа (PNG/SVG/JPG), переключателем тени под логотипом и экспортом в PNG;
- значок в верхней строке меню (Menu Bar) с быстрым подменю всех 8 авторских пресетов, паузой и автозапуском (`LaunchAgent`);
- плавный 60 Гц трекинг курсора без запроса прав «Универсальный доступ» и автопауза при полноэкранных приложениях или сне экрана.

---

## Способ 1: Сборка через GitHub Actions (если у вас Windows и нет Mac)

1. Загрузите папку `macos/` и файл `.github/workflows/build-macos.yml` в ваш репозиторий `soosteriacolor/soosteria-color-flow`.
2. На GitHub откройте вкладку **Actions** → выберите **Build macOS Installer (DMG)** → нажмите **Run workflow**.
3. Через ~1–2 минуты откройте завершённый запуск и в блоке **Artifacts** скачайте готовый **`SOOSTERIA_Color_Flow_1.0_macOS.dmg`**.
4. Прикрепите скачанный `.dmg` к вашему релизу в разделе **Releases** рядом с `.exe` для Windows.

---

## Способ 2: Локальная сборка на Mac

1. Убедитесь, что установлены Xcode Command Line Tools (`xcode-select --install`).
2. Откройте Терминал в папке `macos` и выполните:
   ```bash
   chmod +x build_macos.sh
   ./build_macos.sh
   ```
3. Готовый установщик появится по пути:
   `macos/dist/SOOSTERIA_Color_Flow_1.0_macOS.dmg`
