# Sıkça Sorulan Sorular (SSS)

> [English FAQ (FAQ.md)](FAQ.md) | [Desteklenen Cihazlar (DEVICES.md)](DEVICES.md)

Aşağıdaki tüm yanıtlar LodOS kod tabanının mevcut durumuna ve bu depodaki doğrulanmış test kayıtlarına dayanmaktadır.

---

## Genel ve Erişilebilirlik

### LodOS için root erişimi gerekir mi?

Hayır. LodOS, baştan sona **root gerektirmeden** standart Android cihazlarda çalışacak şekilde tasarlanmıştır. Debian 13 (`trixie`) Linux ortamı için `proot`, kendi yerleşik Wayland sunucusu (`native/lodos-wl`) ve yetki yükseltmesi istemeyen GPU aygıt düğümleri (PanVK-kbase için `/dev/mali0`, Turnip için `/dev/kgsl-3d0`) veya yedek olarak `vk-bridge` kullanır.

### Termux, Termux:X11 veya VNC uygulaması kurmam gerekir mi?

Hayır. LodOS, ek bir yardımcı uygulamaya ihtiyaç duymayan **tek APK** çözümü olmayı hedefler. Kendi Wayland kompozitörünü (`lodos-wl`), `proot`, `lodos-init`, `lodos-audio` bileşenlerini ve yerleşik terminal ekranını (`TerminalActivity`; açık kaynaklı Termux terminal bileşeni doğrudan APK içine gömülüdür) birlikte paketler. Ayrı olarak Termux, Termux:X11 veya VNC istemcisi kurmanız gerekmez.

### LodOS Google Play Store, F-Droid veya GitHub Releases üzerinde yayımlandı mı?

Henüz değil. LodOS şu anda **ön-alfa (pre-alpha)** aşamasındadır ve son kullanıcılar için kurulabilir bir APK henüz hiçbir mağazada (Google Play, F-Droid veya GitHub Releases) yayımlanmadı. Depo, geliştirme sürecini açık yürütmek için paylaşılmaktadır; kaynak koddan debug APK derlemek için `docs/BUILDING.md` kılavuzuna bakabilirsiniz. Temel yığın kullanılabilir aşamaya ulaştığında F-Droid ve GitHub Releases dağıtımı yol haritasında yer almaktadır.

### LodOS hangi Linux dağıtımını ve masaüstü ortamını kullanıyor?

LodOS, `proot` içinde `arm64` mimarili **Debian 13 (`trixie`)** çalıştırır.
- **Telefonlarda** (`smallestWidthDp < 600`) varsayılan masaüstü, `phoc` üzerinde çalışan dokunmatik odaklı GNOME tabanlı **Phosh** arayüzüdür.
- **Tabletlerde** (`smallestWidthDp >= 600`) `android/app/src/main/java/org/lodos/app/device/DeviceClass.kt` varsayılan olarak `gnome` profilini seçer; kullanıcılar `mobile` ve `gnome` arasında elle seçim yapabilir.
- Yalnızca komut satırı kullananlar için grafik masaüstünü açmadan doğrudan kabuk başlatan ayrı bir **Linux Terminal** ikonu (`TerminalActivity`) de bulunur.

### Android telefon olmadan Linux bilgisayarda LodOS'u deneyebilir miyim?

Evet. `scripts/pc-guest.sh` ve `scripts/pc-desktop.sh` betikleriyle sıradan bir Linux bilgisayarda root gerektirmeyen x86_64 Debian 13 misafiri kurup Phosh'u başsız (headless) `lodos-wl` üzerinde çalıştırabilirsiniz (ayrıntılar: `docs/research/S2-pc-desktop.md`). Ayrıca telefon, GPU veya ağ gerektirmeyen saf PC öz-test paketi (`bash scripts/selftest.sh`, belge: `docs/SELFTEST.md`) de mevcuttur.

---

## Cihazlar, Gereksinimler ve Performans

### LodOS benim telefonumda veya tabletimde çalışır mı?

Doğrulanmış donanım tablosu ve GPU ailesi durumu için `docs/DEVICES.md` dosyasına bakın. Bu depoda şimdiye kadar donanım üzerinde test edilen cihazlar şunlardır:
- **POCO X7 Pro** (Dimensity 8400, Mali-G720 MC7) — **kısmi (partial)** (PanVK-kbase + Zink + Phosh ayağa kaldırıldı).
- **Samsung Galaxy Tab S9 Ultra** (Snapdragon 8 Gen 2, Adreno 740) — **kısmi (partial)** (Turnip + Zink + Phoc/Phosh GPU ile çalıştırıldı).
- **Adreno 6xx/7xx** ve **Mali Valhall/5. nesil CSF** cihazlar ana hedeflerdir; **Mali Bifrost** test edilmemiştir; **PowerVR** ve **Samsung Xclipse (RDNA)** GPU'ları şu an desteklenmemektedir (`Gpu.OTHER` / yalnızca CPU yedek yolu).

### Hangi Android sürümü ve işlemci mimarisi gerekiyor?

- **Android 10 ve üzeri** (`android/app/build.gradle.kts` içinde `minSdk = 29`, `targetSdk = 28`).
- **Yalnızca 64-bit ARM (`arm64-v8a`).** 32-bit ARM (`armeabi-v7a`) telefonlar ve Android x86/x86_64 cihazlar desteklenmez.
- Yerel Android ikili dosyaları 16 KB ELF sayfa hizalama bayraklarıyla derlenir; ancak şu ana kadar test edilen Android cihazların ikisi de 4 KB sayfa boyutlu çekirdek kullanmaktadır ve 16 KB cihazlar henüz donanımda doğrulanmamıştır.

### Ne kadar RAM ve depolama alanına ihtiyacım var?

- **RAM:** 4–6 GB RAM'li cihazlar otomatik **Hafif Mod (Lite mode)** ile çalışır (`android/app/src/main/java/org/lodos/app/lite/LiteMode.kt` içinde `<= 6144 MB` değeri `Tier.LOW` seçer: animasyonlar kapalı, 30 fps sınırı, `0.75` kompozitör ölçeği, minimal rootfs). Günlük masaüstü kullanımı için **8 GB** (`Tier.MID`, 60 fps), ağır uygulamalar ve x86_64 öykünme deneyleri için **12 GB+** (`Tier.HIGH`, 120 fps) önerilir.
- **Depolama:** Ölçülen sıkıştırılmış arm64 rootfs arşivleri hafif sürümde ~76,5 MB, tam sürümde ~138,7 MB boyutundadır (`docs/research/P1-rootfs-release.md`). `android/app/src/main/java/org/lodos/app/setup/RootfsSpace.kt` kurulum öncesinde arşiv boyutunun 4 katı boş alan kontrolü yapar. Phosh ve Linux uygulamalarıyla birlikte **en az 2–4 GB** boş dahili depolama (PC oyunları için daha fazla) ayırmanız önerilir.

### LodOS pil ömrünü nasıl etkiler ve Android Linux oturumumu neden kapatabilir?

Bir Linux masaüstü ve GPU kompozitörü çalıştırmak normal Android uygulamalarından daha fazla pil tüketir; bununla birlikte LodOS boştayken gereksiz uyanmaları azaltmaya çalışır (örneğin PulseAudio `module-suspend-on-idle` ses yokken akışı durdurur, `LiteMode` düşük donanımda FPS sınırlar ve `ThermalFpsGovernor.kt` / `FpsAutoController.kt` ısıl FPS kontrolü sağlar).

**Android 12 ve üzeri (API 31+)** sürümlerde Android'in **hayalet işlem öldürücüsü (phantom process killer)** çok sayıda alt işlem açan uygulamaları (Linux oturumu gibi) arka planda sonlandırabilir. Üretici pil kısıtlayıcıları (özellikle Xiaomi, POCO ve Redmi cihazlarda) da `GuestSessionService` servisini kapatabilir. LodOS kurulum rehberi (`android/app/src/main/java/org/lodos/app/onboarding/OnboardingChecks.kt`) şu adımlarda size yol gösterir:
1. **Geliştirici Seçenekleri** üzerinden alt işlem kısıtlamalarını kapatmak (Android 14+ sürümlerde doğrudan anahtar vardır; Android 12–13'te ADB komutu gerekebilir).
2. LodOS uygulamasını **Pil Optimizasyonu** dışında bırakmak.
3. Xiaomi ailesi ROM'larda arka plan / otomatik başlatma izinlerini vermek.

---

## Grafik, Oyun ve Uygulamalar

### LodOS ile PC ve Windows oyunları (Steam, Wine, Box64, DXVK) oynanabilir mi?

**Kısmen: Windows oyunları çalışır, uyumluluk oyuna göre değişir.** Güncel durum:
- **Windows oyunları:** Vendor edilmiş GameNative/Winlator yolu (`android/winlator/`) üzerinden Wine + FEX / Box64 + DXVK ile çalışır; LodOS Game Center'dan sanal gamepad ile başlatılır.
- **Steam:** Giriş, kütüphane ve oyun indirme çalışır. Oyun bazlı sonuçlar için `docs/compat.md`.
- **Box64 ile Linux x86_64 ikili dosyaları:** POCO X7 Pro üzerinde doğrulandı (`docs/research/S4-box64.md`, ARM64 dynarec'li Debian `box64` 0.3.4). Stardew Valley gibi tam Linux x86_64 oyunlarının `proot` + Box64 + Zink altında çalıştırılması araştırıldı (`docs/research/stardew-box64.md`) ancak uçtan uca henüz doğrulanmadı.
- **PanVK (Mali-G720) sürücüsü üzerinde DXVK ve vkd3d-proton:** `docs/research/panvk-dxvk-gap.md` analizi, Mali-G720'deki PanVK sürücüsünün DXVK 2.7.1 için gereken 6 zorunlu özellikten (`robustBufferAccess2`, `robustImageAccess2`, `nullDescriptor`, `geometryShader`, `shaderClipDistance` ve `depthBiasClamp`) hâlâ yoksun olduğunu; ayrıca satıcı ICD'sinde BC1–BC7 doku desteğinin bulunmadığını (`docs/research/mali-g720-vk.md`) gösterir. Adreno/Turnip daha geniş Vulkan özellik kapsamına sahiptir ancak Tab S9 Ultra üzerinde oyun testi henüz yapılmamıştır.

**Henüz güvenilir biçimde değil — oyun desteği geliştirme aşamasındadır.** Depodaki ölçümlere göre güncel durum şöyledir:
- **Box64 ile Linux x86_64 ikili dosyaları:** POCO X7 Pro üzerinde doğrulandı (`docs/research/S4-box64.md`, ARM64 dynarec'li Debian `box64` 0.3.4). Stardew Valley gibi tam Linux x86_64 oyunlarının `proot` + Box64 + Zink altında çalıştırılması araştırıldı (`docs/research/stardew-box64.md`) ancak uçtan uca henüz doğrulanmadı.
- **Windows oyunları (Wine / FEX ARM64EC / Box64):** `docs/research/S4-wine.md` belgesinde incelendi (planlanan birincil yol: glibc ARM64EC Wine + FEX; yedek yol: x86_64 Wine WoW64 + Box64). Uygulama içinde oyun profilleri ve `lodos-fg` ölçekleme / kare üretimi ön ayarları mevcuttur (`docs/research/P3-lodos-fg-framegen.md`), ancak oynanabilir Windows oyun deneyimi henüz tamamlanmamıştır.
- **Mali-G720 üzerinde DXVK ve vkd3d-proton:** `docs/research/panvk-dxvk-gap.md` analizi, Mali-G720'deki PanVK sürücüsünün DXVK 2.7.1 için gereken 6 zorunlu özellikten (`robustBufferAccess2`, `robustImageAccess2`, `nullDescriptor`, `geometryShader`, `shaderClipDistance` ve `depthBiasClamp`) hâlâ yoksun olduğunu; ayrıca satıcı ICD'sinde BC1–BC7 doku desteğinin bulunmadığını (`docs/research/mali-g720-vk.md`) gösterir. Adreno/Turnip daha geniş Vulkan özellik kapsamına sahiptir ancak Tab S9 Ultra üzerinde oyun testi henüz yapılmamıştır.

### LodOS neden yalnızca Android'in yerleşik GPU sürücüsü yerine PanVK-kbase ve Turnip kullanıyor?

Android'in üretici Vulkan sürücüleri **Bionic** (Android C kütüphanesi) için derlenmiştir; Debian 13 misafiri ise **glibc** kullanır — bir Bionic `.so` kütüphanesi doğrudan bir glibc sürecine `dlopen` ile yüklenemez. Bu yüzden LodOS iki yaklaşım kullanır:
1. **Doğrudan glibc Mesa sürücüleri (birincil):** Adreno'da **Turnip** (`/dev/kgsl-3d0`) ve Mali'de **PanVK-kbase** (`/dev/mali0`) doğrudan glibc içinde çalışır ve araya IPC köprüsü sokmadan **Zink** (Vulkan üzerinden OpenGL/GLES) besler (`docs/research/panvk-kbase.md`, `docs/research/turnip-tablet.md`).
2. **`vk-bridge` (yedek):** Doğrudan Mesa sürücüsü bulunamadığında misafir Vulkan çağrılarını Android tarafındaki sürücüye ileten istemci-sunucu Vulkan köprüsüdür (`native/vk-bridge`).

### Sıfır kopyalı (zero-copy) GPU görüntü aktarımı çalışıyor mu?

Kısmen. Temel yapı taşları gerçek donanımda doğrulandı (`AHardwareBuffer` dışa/içe aktarımı ve GLES doku çizimi hem POCO X7 Pro hem de Galaxy Tab S9 Ultra üzerinde geçti: `docs/research/ahb-dmabuf.md`, `docs/research/zero-copy-display.md`) ve misafir WSI dışa aktarım tasarımı `docs/design/wsi-ahb-export.md` belgesinde tamamlandı. Bu bağlantının uygulamaya entegrasyonu tamamlanana kadar masaüstü sunumu ek CPU kopyalaması yapan paylaşımlı bellek (`wl_shm`) yolundan ilerler.

### Wayland uygulamalarının yanında X11 Linux uygulamaları da çalışır mı?

Evet, **Xwayland** aracılığıyla. İç içe `phoc` üzerinde `xwayland=true` ile X11 uygulaması (`xterm`) çalıştırılması PC masaüstü test paketinde doğrulanmıştır (`docs/research/S2-pc-desktop.md`, `docs/screens/T065-xterm.png`). Dokunmatik ölçekleme ve performans açısından yerel Wayland uygulamaları yine de tercih edilir.

### LodOS içinde `systemd`, Docker, Flatpak veya `binfmt_misc` çalışır mı?

Hayır; Android'in root gerektirmeyen korumalı alanı nedeniyle (`proot` gerçek Linux ad alanları veya çekirdek ayrıcalıkları olmadan çalışır):
- **`systemd`:** Cgroup ve ad alanı yetkileri olmadan gerçek PID 1 olarak çalışamaz. LodOS bunun yerine standart `.service` birim dosyalarını okuyarak `dbus`, `elogind`, `phoc` ve `phosh` servislerini temiz biçimde başlatan hafif **`lodos-init`** (`native/lodos-init`) aracını kullanır.
- **Docker / Podman / Flatpak:** Rootsuz Android uygulamalarına kapalı olan çekirdek ad alanları, overlayfs veya bubblewrap ayrıcalıkları gerektirir. Bunun yerine standart Debian `apt` paketleri kullanılır.
- **`binfmt_misc`:** Rootsuz kullanılamaz; bu nedenle üst düzey x86_64 komutları açıkça `box64 <ikili>` şeklinde çağrılmalıdır (alt x86_64 `execve` çağrıları Box64 tarafından otomatik yakalanır; bkz. `docs/research/S4-box64.md`).

---

## Ses, Giriş ve Depolama

### Linux masaüstünde ses çalışıyor mu?

Ses hattı uygulanmış ve PC üzerinde doğrulanmıştır (`docs/research/S5-audio.md`): misafir PulseAudio (`module-pipe-sink`, 48 kHz stereo S16LE), `lodos-audio-relay` üzerinden Android tarafındaki `native/lodos-audio` servisine akış gönderir ve ses Android **AAudio** (`LowLatency` kipi) ile çalınır. Telefonda uçtan uca çalma ve kulaklık / Bluetooth geçiş iyileştirmeleri henüz doğrulama aşamasındadır; mikrofon girişi (`RECORD_AUDIO` + `module-pipe-source`) sonraki sürümlere planlanmıştır.

### Dokunmatik giriş, ekran klavyesi ve Türkçe klavye düzeni nasıl çalışıyor?

- **Dokunmatik:** `DisplayActivity` ve `TouchMapper.kt`, çoklu dokunmatik olaylarını doğrudan `lodos-wl` Wayland `wl_touch` koltuğuna iletir; böylece Phosh kaydırma hareketleri doğal olarak çalışır.
- **Ekran klavyesi:** LodOS hem misafir tarafında **`squeekboard`** Wayland ekran klavyesini (İngilizce US ve Türkçe `tr` düzenleriyle PC'de doğrulandı: `docs/research/keyboard.md`, `docs/screens/T147-osk-tr.png`) hem de Android IME köprüsünü (`lodos-ime`, `android/app/src/main/java/org/lodos/app/input/ImeSocketServer.kt`) destekler. Telefonda uçtan uca ekran klavyesi doğrulaması sürmektedir.

### Linux içinden Android dosyalarıma (`/sdcard`) erişebilir miyim?

Evet, isteğe bağlı olarak. `android/app/src/main/java/org/lodos/app/storage/StorageAccess.kt` mantığına göre paylaşımlı depolama erişimi **kullanıcı onayına bağlıdır**: Android 11+ üzerinde tüm dosya erişimi (`MANAGE_EXTERNAL_STORAGE`) veya Android 10'da depolama izni verirseniz LodOS Android depolamasını Linux misafirine bağlar. İzin vermezseniz Linux ortamı yalnızca uygulamanın özel veri klasöründe yalıtılmış kalır.

### Tam masaüstünü açmadan yalnızca Linux terminali kullanabilir miyim?

Evet. `android/app/src/main/AndroidManifest.xml` ayrı bir **Linux Terminal** başlatıcı aktivitesi (`TerminalActivity`) tanımlar; böylece `phoc` veya Phosh başlatmadan Debian komut satırı araçlarını, `apt` paket yöneticisini ve betiklerinizi çalıştırabilirsiniz.

---

## Gizlilik, Güvenlik ve Lisans

### Verilerim ne kadar güvende? LodOS hangi izinleri istiyor?

- **Yerel ve çevrimdışı tasarım:** Linux rootfs veriniz Android'in özel uygulama depolamasında tutulur (`android/app/src/main/AndroidManifest.xml` içinde `android:allowBackup="false"`). LodOS hiçbir analiz, telemetri veya hesap girişi içermez.
- **`android/app/src/main/AndroidManifest.xml` içinde tanımlı izinler:**
  - `INTERNET` — SHA-256 ile doğrulanan Debian rootfs arşivini indirmek ve Linux uygulamalarının internete çıkmasını sağlamak için.
  - `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_SPECIAL_USE`, `POST_NOTIFICATIONS` — başka Android uygulamalarına geçtiğinizde Linux oturumunu ayakta tutmak için.
  - `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` — Android'in oturumu kapatmasını önlemek için isteğe bağlı pil istisnası.
  - `MANAGE_EXTERNAL_STORAGE` (API 29'da `READ_EXTERNAL_STORAGE` ve `WRITE_EXTERNAL_STORAGE`) — **isteğe bağlı**, yalnızca misafirde `/sdcard` erişimini açarsanız kullanılır.
- **Hata raporu anonimleştirme:** Uygulamadan hata raporu zip'i dışa aktardığınızda `android/app/src/main/java/org/lodos/app/bugreport/Redactor.kt` e-posta adreslerini, `/sdcard` yollarını, cihaz seri numaralarını ve yerel olmayan IPv4 adreslerini otomatik olarak maskeler.

### LodOS hangi lisansı kullanıyor ve PanVK neden henüz varsayılan APK'ya gömülmüyor?

LodOS, **`GPL-3.0-or-later`** (`LICENSE`) lisanslı özgür ve açık kaynaklı bir yazılımdır; paketlenen tüm üçüncü taraf bileşenlerin GPL-3.0 ile uyumlu olması zorunludur (`THIRD_PARTY.md`, `tools/license-audit.py` ile denetlenir).

PanVK-kbase derlemeleri şimdilik Gradle aşamasında **isteğe bağlı** (`android/app/build.gradle.kts` içinde `-Plodos.panvkDir=...`) tutulmaktadır; bunun nedeni JimVulkan `mali-panvk` çatalındaki kbase çekirdek arka uç dosyasının üstbilgisindeki telif adı uyuşmazlığı (`XclipseTools` ile `LICENSE` içindeki `JimVulkan`) ve gözlemlenen ABI kökeni için herkese açık sürüm APK'sında dağıtmadan önce yazar onayının beklenmesidir (`docs/research/kbase-license.md`).

---

## Cihaz Bildirimi ve Katkı

### Telefonum veya tabletim için test sonuçlarını nasıl bildirebilirim?

`CONTRIBUTING.md` içindeki **Device Test Report** şablonunu kullanarak depoda bir Issue açabilirsiniz. Cihaz modelinizi, SoC ve GPU bilgisini, Android sürümünü ve API düzeyini, 4 KB / 16 KB sayfa boyutunu, git commit SHA değerini (varsa `-Plodos.panvkDir=...` gibi derleme bayraklarını), çalıştırdığınız testi, PASS/FAIL sonucunu ve kişisel verilerden arındırılmış günlükleri ekleyin. Kişisel cihaz seri numaralarını veya sansürlenmemiş dosya yollarını kesinlikle paylaşmayın.

### LodOS'a nasıl katkıda bulunabilirim?

Kod yazım kuralları, üçüncü taraf yama politikası ve SPDX lisans başlıkları için `CONTRIBUTING.md` dosyasını okuyun. Pull request açmadan önce saf PC öz-testlerini (`bash scripts/selftest.sh`) ve lisans denetimini (`python3 -I tools/license-audit.py .`), ayrıca Rust veya JDK araçları kuruluysa `bash scripts/ci-native.sh` ile `cd android && ./gradlew testDebugUnitTest` komutlarını çalıştırın.
