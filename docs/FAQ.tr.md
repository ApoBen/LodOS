# Sıkça Sorulan Sorular (SSS)

> [English FAQ (FAQ.md)](FAQ.md) | [Desteklenen Cihazlar (DEVICES.md)](DEVICES.md)

Aşağıdaki tüm yanıtlar LodOS kod tabanının mevcut durumuna ve bu depodaki doğrulanmış test kayıtlarına dayanmaktadır.

---

## Genel ve Erişilebilirlik

### LodOS için root erişimi gerekir mi?

Hayır. LodOS, baştan sona **root gerektirmeden** standart Android cihazlarda çalışacak şekilde tasarlanmıştır. Debian 13 (`trixie`) masaüstü `tawcroot` ile, paket kurulumları `proot` ile çalışır; görüntüyü kendi yerleşik Wayland sunucusu (`native/lodos-wl`) verir. GPU erişimi yetki yükseltmesi istemeyen aygıt düğümleriyle (PanVK-kbase için `/dev/mali0`, Turnip için `/dev/kgsl-3d0`) veya yedek olarak `vk-bridge` ile sağlanır.

### Termux, Termux:X11 veya VNC uygulaması kurmam gerekir mi?

Hayır. LodOS, ek bir yardımcı uygulamaya ihtiyaç duymayan **tek APK** çözümü olmayı hedefler. Kendi Wayland kompozitörünü (`lodos-wl`), `proot`, `lodos-init`, `lodos-audio` bileşenlerini ve yerleşik terminal ekranını (`TerminalActivity`; açık kaynaklı Termux terminal bileşeni doğrudan APK içine gömülüdür) birlikte paketler. Ayrı olarak Termux, Termux:X11 veya VNC istemcisi kurmanız gerekmez.

### LodOS Google Play Store, F-Droid veya GitHub Releases üzerinde yayımlandı mı?

Henüz değil. LodOS şu anda **ön-alfa (pre-alpha)** aşamasındadır ve son kullanıcılar için kurulabilir bir APK henüz hiçbir mağazada (Google Play, F-Droid veya GitHub Releases) yayımlanmadı. Depo, geliştirme sürecini açık yürütmek için paylaşılmaktadır; kaynak koddan debug APK derlemek için `docs/BUILDING.md` kılavuzuna bakabilirsiniz. Temel yığın kullanılabilir aşamaya ulaştığında F-Droid ve GitHub Releases dağıtımı yol haritasında yer almaktadır.

### LodOS hangi Linux dağıtımını ve masaüstü ortamını kullanıyor?

LodOS, `arm64` mimarili **Debian 13 (`trixie`)** sistemini rootsuz olarak `tawcroot` ile çalıştırır (Ayarlar'dan `proot` yedeği seçilebilir).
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

POCO X7 Pro'da evet: kompozitör doğrudan Android donanım tamponlarına (`AHardwareBuffer`) çizer ve `lodos-wl` bunları kopyalamadan gösterir. Yamalı wlroots yoksa veya ayar kapalıysa ek CPU kopyası yapan paylaşımlı belleğe (`wl_shm`) düşer. Başka cihazlarda doğrulanmadı.

### Wayland uygulamalarının yanında X11 Linux uygulamaları da çalışır mı?

Evet, **Xwayland** aracılığıyla. İç içe `phoc` üzerinde `xwayland=true` ile X11 uygulaması (`xterm`) çalıştırılması PC masaüstü test paketinde doğrulanmıştır (`docs/research/S2-pc-desktop.md`, `docs/screens/T065-xterm.png`). Dokunmatik ölçekleme ve performans açısından yerel Wayland uygulamaları yine de tercih edilir.

### LodOS içinde `systemd`, Docker, Flatpak veya `binfmt_misc` çalışır mı?

Kısmen. Android'in korumalı alanı uygulamalara gerçek Linux ad alanları veya çekirdek ayrıcalıkları vermez, bu yüzden:
- **`systemd`:** Gerçek PID 1 olarak çalışamaz. LodOS bunun yerine standart `.service` dosyalarını okuyup `dbus`, `phoc` ve `phosh` servislerini başlatan hafif **`lodos-init`** (`native/lodos-init`) aracını kullanır.
- **Flatpak:** Uygulamalar, LodOS'un bubblewrap yerine koyduğu parça ile kurulur ve açılır; ancak **sandbox içinde değildir**: bir Flatpak uygulaması Linux tarafının okuyabildiği her şeyi okuyabilir. Her uygulama çalışmaz.
- **Docker / Podman:** Çalışmaz; çekirdek ad alanları ve overlayfs gerektirir.
- **`binfmt_misc`:** Rootsuz kullanılamaz; bu nedenle üst düzey x86_64 komutları açıkça `box64 <ikili>` şeklinde çağrılmalıdır (alt x86_64 `execve` çağrıları Box64 tarafından otomatik yakalanır; bkz. `docs/research/S4-box64.md`).

---

## Ses, Giriş ve Depolama

### Linux masaüstünde ses çalışıyor mu?

Evet, ama yeni. Linux'un sesi uygulamaya gelir, orada **AAudio** ile çalınır. Bir Linux programı kayıt yapana kadar mikrofona dokunulmaz; o an Android izin sorar. Hayır derseniz o program sessizlik duyar, geri kalan her şey çalışır.

### Dokunmatik giriş, ekran klavyesi ve Türkçe klavye düzeni nasıl çalışıyor?

- **Dokunmatik:** `DisplayActivity` ve `TouchMapper.kt`, çoklu dokunmatik olaylarını doğrudan `lodos-wl` Wayland `wl_touch` koltuğuna iletir; böylece Phosh kaydırma hareketleri doğal olarak çalışır.
- **Ekran klavyesi:** LodOS kendi Linux klavyesini kullanır (`squeekboard`, İngilizce ve Türkçe düzen). Android klavyesiyle yazma henüz desteklenmiyor.

### Android ile Linux arasında dosya nasıl taşırım?

LodOS'un depolama izni yoktur, telefonunuzdaki dosyaları göremez. İstediğinizi siz verirsiniz:

- **Android → Linux:** herhangi bir uygulamada *Paylaş → LodOS* seçin; dosyalar `İndirilenler` klasörüne gelir.
- **İki yönlü:** Android'in Dosyalar uygulamasında *LodOS* ayrı bir yer olarak görünür ve Linux ev klasörünüzü gösterir; oraya dosya ya da klasör kopyalayabilirsiniz. Gizli dosyalar gösterilmez.

### Tam masaüstünü açmadan yalnızca Linux terminali kullanabilir miyim?

Evet. `android/app/src/main/AndroidManifest.xml` ayrı bir **Linux Terminal** başlatıcı aktivitesi (`TerminalActivity`) tanımlar; böylece `phoc` veya Phosh başlatmadan Debian komut satırı araçlarını, `apt` paket yöneticisini ve betiklerinizi çalıştırabilirsiniz.

---

## Gizlilik, Güvenlik ve Lisans

### Verilerim ne kadar güvende? LodOS hangi izinleri istiyor?

- **Verileriniz nerede:** Linux sisteminiz Android'in özel uygulama depolamasında tutulur (`android:allowBackup="false"`). LodOS'ta analiz veya telemetri yoktur, LodOS hesabı da yoktur.
- **Steam girişi isteğe bağlıdır:** kullanırsanız giriş bilgileriniz Steam'e gider, oturum anahtarı uygulamanın özel depolamasında tutulur.
- **Sizi korumayan şeyler:** Linux içinde `sudo` şifre istemez ve Flatpak uygulamaları sandbox içinde değildir. Tek gerçek sınır Android'in uygulama yalıtımıdır: çalıştırdığınız her Linux programı LodOS içindeki her şeyi (Steam anahtarı dahil) okuyup değiştirebilir. Telefonunuzdaki fotoğraf ve dosyalara ulaşamaz. Yalnızca güvendiğiniz yazılımları kurun.
- **APK'daki bütün izinler (kütüphanelerden gelenler dahil):**
  - `INTERNET` — Linux sistemini ve oyunları indirir, Linux programlarına internet verir.
  - `ACCESS_NETWORK_STATE` — Steam ve Wine kodu bağlanmadan önce ağ olup olmadığına bakar.
  - `FOREGROUND_SERVICE` — başka uygulama öndeyken masaüstünü ve indirmeleri ayakta tutar.
  - `POST_NOTIFICATIONS` — oturumu, indirme yüzdesini ve Android masaüstünü kapatmadan önceki uyarıyı gösterir; isteğe bağlı.
  - `RECORD_AUDIO` — yalnızca bir Linux programı ilk kez kayıt yapınca sorulur; isteğe bağlı.
  - `org.lodos.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` — Google'ın androidx kütüphanesi ekler; LodOS'un kendisine aittir, hiçbir şeye erişim vermez, eski Android'lerde başka uygulamaların iç mesaj göndermesini engeller.
  - Depolama ve pil izni yoktur.
- **Hata raporu anonimleştirme:** Uygulamadan hata raporu zip'i dışa aktardığınızda `android/app/src/main/java/org/lodos/app/bugreport/Redactor.kt` e-posta adreslerini, `/sdcard` yollarını, cihaz seri numaralarını ve yerel olmayan IPv4 adreslerini otomatik olarak maskeler.

### LodOS neden eski bir Android sürümünü hedefliyor (`targetSdk 28`)?

Android 10'dan beri, daha yeni bir sürümü hedefleyen uygulama kendi veri klasöründeki programları çalıştıramaz. Linux sisteminin tamamı oradadır: kabuk, `apt` ile kurulan her şey, Flatpak uygulamaları ve Wine. `targetSdk 28` ile Android eski kuralı uygular. Bu bilinen bir ödündür; Winlator da aynısını yapar.

Size bedeli: LodOS Play Store'da yayınlanamaz, Android ya da Play Protect uygulamanın eski bir sürüm için yapıldığı uyarısını gösterebilir, gelecekteki bir Android bu tür uygulamaları kurmayabilir. Android'in uygulama yalıtımı kalkmaz. Hedefin yükseltilmesi ayrı bir iş olarak planlandı.

### LodOS hangi lisansı kullanıyor ve APK'da hangi GPU sürücüleri var?

LodOS, **`GPL-3.0-or-later`** (`LICENSE`) lisanslı özgür ve açık kaynaklı bir yazılımdır; paketlenen tüm üçüncü taraf bileşenlerin GPL-3.0 ile uyumlu olması zorunludur (`THIRD_PARTY.md`, `tools/license-audit.py` ile denetlenir).

APK'dan önce derlenmişlerse Turnip (Adreno) ve PanVK-kbase (Mali) APK'ya girer (`docs/BUILDING.md`); onlarsız derleme de çalışır ama Mali GPU hızlandırması olmaz. Paketlenen PanVK, `panvk-kbase` yamalarından gelir (`patches/panvk-kbase/README.md`). Ayrı JimVulkan ağacı **dağıtılmaz**, çünkü bir dosyasının telif sahibi belirsizdir (`docs/research/kbase-license.md`).

---

## Cihaz Bildirimi ve Katkı

### Telefonum veya tabletim için test sonuçlarını nasıl bildirebilirim?

`CONTRIBUTING.md` içindeki **Device Test Report** şablonunu kullanarak depoda bir Issue açabilirsiniz. Cihaz modelinizi, SoC ve GPU bilgisini, Android sürümünü ve API düzeyini, 4 KB / 16 KB sayfa boyutunu, git commit SHA değerini (varsa `-Plodos.panvkDir=...` gibi derleme bayraklarını), çalıştırdığınız testi, PASS/FAIL sonucunu ve kişisel verilerden arındırılmış günlükleri ekleyin. Kişisel cihaz seri numaralarını veya sansürlenmemiş dosya yollarını kesinlikle paylaşmayın.

### LodOS'a nasıl katkıda bulunabilirim?

Kod yazım kuralları, üçüncü taraf yama politikası ve SPDX lisans başlıkları için `CONTRIBUTING.md` dosyasını okuyun. Pull request açmadan önce saf PC öz-testlerini (`bash scripts/selftest.sh`) ve lisans denetimini (`python3 -I tools/license-audit.py .`), ayrıca Rust veya JDK araçları kuruluysa `bash scripts/ci-native.sh` ile `cd android && ./gradlew testDebugUnitTest` komutlarını çalıştırın.
