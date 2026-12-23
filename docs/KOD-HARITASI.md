# LodOS kod haritası

Kodu okuyup öğrenmek için. 23 Aralık 2026'daki koda göre yazıldı (244780f6). Ayrıntı isteyen: [ARCHITECTURE.md](ARCHITECTURE.md) (İngilizce, bazı yerleri eski).

Kısaltmalar:
- `app/` = `android/app/src/main/java/org/lodos/app/`
- `files/` = uygulamanın telefondaki özel klasörü. Linux'un tamamı `files/rootfs/` içinde durur; Linux'taki `/tmp`, orada `files/rootfs/tmp` olur.

## Büyük resim

LodOS üç parçadır:
1. **Android uygulaması** (Kotlin): ekranlar, ayarlar, oturumu başlatıp durdurma.
2. **Linux masaüstü** (Debian): ayrı süreçlerde çalışır. Root gerekmez; `tawcroot` ya da `proot` programı, Linux'a kendi klasörünü "/" gibi gösterir.
3. **Oyun tarafı** (Wine): Windows oyunları Linux masaüstünün içinde değil, doğrudan uygulamanın içinde çalışır.

Parçalar birbirleriyle soket dosyaları üzerinden konuşur. `files/run`, Linux'ta `/run/lodos` olarak görünür.

## Uygulama açılınca sırayla ne oluyor

| # | Ne oluyor | Nerede |
|---|---|---|
| 1 | Android uygulamayı başlatır. Kayıtlı Steam girişi varsa Steam servisi açılır, pano ve mikrofon takibi kurulur. | `app/LodosApp.kt` |
| 2 | Hangi ekranın açılacağı seçilir: Linux kuruluysa masaüstü; değilse önce tanıtım, sonra kurulum. | `app/MainActivity.kt`, `app/LaunchRouter.kt` |
| 3 | (İlk sefer) Linux dosyaları indirilir ve açılır. | `app/setup/SetupActivity.kt`, `RootfsInstaller.kt`, `HttpRootfsRepo.kt` |
| 4 | Masaüstü ekranı açılır, "hazırlanıyor" örtüsü görünür. Çizim alanı oluşunca oturum servisini çağırır (`surfaceCreated`), ekran sunucusunu başlatır (`surfaceChanged`). | `app/DisplayActivity.kt`, sunucu: `native/lodos-wl/` (Rust) |
| 5 | Servis pakette gelen ekran sürücülerini yerine koyar ve adımları sırayla yürütür (`runDesktop`). | `app/session/GuestSessionService.kt`, adım listesi: `DesktopLaunchPlan.kt` |
| 6 | Ekran soketi 10 saniye beklenir. Gelince ses, oyun başlatma, sudo ve flatpak köprüleri açılır (`startBridges`). | aynı servis |
| 7 | (İlk sefer) Masaüstü paketleri kurulur. Uygulama güncellendiyse yalnız başlatıcı ve servis dosyaları yenilenir. | `app/session/DesktopProvisioner.kt` |
| 8 | Her açılışta ekran ölçüsü, duvar kâğıdı, Oyun Merkezi ve masaüstü betiği yeniden yazılır (`configureUnlockedPhosh`). | aynı servis |
| 9 | Linux süreci başlar. Komut satırını `GuestLaunch` kurar; `SessionController` izler, çökerse en çok 3 kez yeniden dener. | `app/guest/GuestLaunch.kt`, `app/session/SessionController.kt` |
| 10 | Linux'ta ilk program `lodos-init`'tir. Sırayla dbus, elogind, **phoc** (pencereleri çizen) ve **phosh** (masaüstü kabuğu) başlar. | `native/lodos-init/`, servis dosyalarını yazan: `DesktopProvisioner.kt` |
| 11 | Masaüstü betiği temayı, klavyeyi, sesi ve mağazayı hazırlar. İlk görüntü gelince örtü kalkar. | `mobileShellScript` (oturum servisinde), `scripts/guest/lodos-session-services` |

**Görüntünün yolu:** Linux uygulaması → phoc → `lodos-wl` → Android ekranı.
**Dokunuşun yolu:** `DisplayActivity.onTouchEvent` → `lodos-wl` → phoc → uygulama.
**Sesin yolu:** Linux uygulaması → PulseAudio → `files/run/pulse/sink.fifo` → `app/session/AudioBridge.kt`.

## "Oyna"ya basınca ne oluyor

1. Oyun Merkezi (Linux'ta, Python) isteği hazırlar ve `/run/lodos/game-launch.sock` soketine yollar: `guest/gamecenter/lodos_gamecenter/` (`app.py` ekran, `bridge.py` istek, `schema.py` ayarlar).
2. Uygulama isteği karşılar, oyun yolunun izinli bir klasörde olduğuna bakar: `app/launcher/GameLaunchSocketServer.kt`, `GameLaunchBridge.kt`.
3. "Oyunda masaüstünü kapat" açıksa ve tanınmayan program yoksa masaüstü kapanır (varsayılan kapalı): `app/session/DesktopPause.kt`.
4. Oyunun kayıtlı ayarları eklenir. Çözünürlük, FPS sınırı, DXVK ve sürücü seçimi buradadır: `app/game/GameScreenSettings.kt`, `GameProfile.kt`.
5. Oyun ekranı açılır. Oyun dosyaları (Wine vb.) yoksa önce indirme ekranı gelir: `app/GameActivity.kt`, `app/setup/GameFilesActivity.kt`.
6. DXVK (DirectX'i Vulkan'a çeviren) dosyaları oyunun Windows klasörüne konur (`applyLaunchSettings`), Adreno'da gerekiyorsa Turnip sürücüsü seçilir (`applyVulkanDriver`), sonra Wine başlar.
7. Görüntüyü `android/winlator/` çizer. Bu klasör çoğunlukla GameNative/Winlator'dan alınmış hazır koddur; ekranda büyütme (FSR) de oradadır.

## Hangi iş hangi dosyada

| İş | Dosya |
|---|---|
| Ayarlar ekranı / ayarların saklanması | `app/settings/SettingsActivity.kt` / `LodosSettings.kt` |
| Oyun başına ayar ekranı | `app/launcher/GameSettingsActivity.kt` |
| Ekrandaki oyun tuşları | `app/widget/InputControlsView.java`, `app/inputcontrols/` |
| Oyun içindeki "Steam" paneli | `app/steam/GameSteamOverlay.kt` |
| Steam girişi, kütüphane, indirme | `app/steam/SteamLoginActivity.kt`, `app/launcher/SteamBridge.kt`, `android/winlator/src/main/java/app/gamenative/service/SteamService.kt` |
| Bazı oyunlara özel düzeltme | `app/game/GameFixes.kt` |
| Masaüstünün ekran sürücüsü seçimi | `app/device/GuestGpuEnv.kt` (Mali: PanVK, Adreno: Turnip) |
| Android'in 32 süreç sınırı uyarısı | `app/onboarding/ProcessLimit.kt` |
| Uygulama mağazası kurulumu | `scripts/guest/lodos-store-install`, `app/session/SessionServices.kt` |
| Ana ekran kısayolları | `app/launcher/LinuxAppShortcuts.kt`, `AppShortcutActivity.kt` |
| Ekran yazıları (İngilizce / Türkçe) | `android/app/src/main/res/values/` / `values-tr/` |
| Başka projelere yaptığımız yamalar | `patches/` (her klasörde README) |
| Testler | `android/app/src/test/`, `guest/gamecenter/test_*.py`, hepsi: `scripts/selftest.sh` |

## Bir şey bozulunca nereye bakılır

En kolayı: menüdeki ya da kurulum ekranındaki sorun bildirme düğmesi. Kayıtları tek zip'te toplar (`app/bugreport/BugReportCollector.kt`).

| Belirti | Önce bak | Sonra |
|---|---|---|
| Masaüstü hiç gelmiyor, hata yazıyor | `files/logs/guest-*.log` (son 5 açılış), logcat `LodOS.Session` | `SessionController.kt`, `runDesktop` |
| İlk kurulum yarıda kalıyor | `files/logs/desktop-provision.log` | `DesktopProvisioner.kt` |
| Siyah ekran | `files/rootfs/tmp/lodos-desk/init.log` (phoc/phosh sürekli yeniden mi başlıyor), logcat `LODOS_DISPLAY` | `DisplayActivity.kt`, `native/lodos-wl/` |
| Dokunma ya da döndürme yanlış | logcat `LODOS_DISPLAY` (`surfaceChanged`, `orientation`) | `onTouchEvent`, `patches/wlroots/` 0006 ve 0009 |
| Bir Linux uygulaması açılmıyor | `files/rootfs/tmp/lodos-app.log` (kısayolla açılışta) | `scripts/guest/lodos-app` |
| Masaüstünde ses yok | `files/rootfs/tmp/lodos-session-services.log` | `scripts/guest/audio-start.sh`, `AudioBridge.kt` |
| Programlar kendiliğinden kapanıyor | logcat `CHILD_PROCESSES=` (32'ye yaklaşıyor mu) | `ProcessLimit.kt` |
| "Oyna" hata veriyor | logcat `LodOS.GameBridge` (`rejected request`) | `GameLaunchBridge.kt`, `bridge.py` |
| Oyun siyah ya da hemen kapanıyor | logcat `T410-Hades` (adı eski, bütün oyunlar): `APPLY`, `VULKAN_DRIVER`, `GUEST_EXIT`, `WINE:` | `GameActivity.kt` |
| Oyun yavaş | aynı etikette `FPS_SAMPLE`; ölçülmüş oyunlar [OYUNLAR.md](OYUNLAR.md) | `GameScreenSettings.kt` |
| Steam girişi ya da oyun hazırlığı | logcat `LodosSteam` | `SteamService.kt`, `prepareSteam` |

DXVK kendi kaydını varsayılan olarak yazmaz (`DXVK_LOG_LEVEL=none`, `GameActivity.kt`); oyun siyah kalırsa önce onu açmak gerekir.

## Okumaya nereden başlanır

`LaunchRouter.kt` (çok kısa) → `DesktopLaunchPlan.kt` (açılışın adımları) → `SessionController.kt` (başlat/durdur/yeniden dene) → `GuestSessionService.kt` içinde `runDesktop` → `DisplayActivity.kt` → `GameActivity.kt`. İlk üçü Android bilgisi istemez; son üçü çok uzundur, baştan sona değil yukarıdaki adlarla arayarak oku.
