[English](README.md) | [Türkçe](README.tr.md)

<p align="center"><img src="branding/lodos-mark.svg" width="120" alt="LodOS logo"></p>

<h1 align="center">LodOS</h1>

<p align="center">
  <a href="docs/screens/tablet-home.png"><img src="docs/screens/tablet-home.png" width="49%" alt="Ana ekran"></a>
  <a href="docs/screens/tablet-about-details.png"><img src="docs/screens/tablet-about-details.png" width="49%" alt="Sistem ayrıntıları"></a>
  <a href="docs/screens/tablet-fastfetch.png"><img src="docs/screens/tablet-fastfetch.png" width="49%" alt="Terminalde fastfetch"></a>
  <a href="docs/screens/tablet-about.png"><img src="docs/screens/tablet-about.png" width="49%" alt="Ayarlar, Hakkında"></a>
  <br><sub>Galaxy Tab S9 Ultra üzerinde LodOS</sub>
</p>

<p align="center">
  Android için root gerektirmeyen, tek APK ile çalışan tam Linux masaüstü.<br>
  Debian 13 &middot; Wayland &middot; Phosh dokunmatik arayüz &middot; Mali GPU için Vulkan köprüsü &middot; Box64 / Wine
</p>

<p align="center">
  <img alt="Durum" src="https://img.shields.io/badge/durum-geli%C5%9Ftirme%20a%C5%9Famas%C4%B1nda-orange?style=flat-square">
  <img alt="Lisans" src="https://img.shields.io/badge/lisans-GPL--3.0--or--later-blue?style=flat-square">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Android%2010%2B%20arm64-3DDC84?style=flat-square&logo=android&logoColor=white">
  <img alt="Debian" src="https://img.shields.io/badge/misafir-Debian%2013%20trixie-A81D33?style=flat-square&logo=debian&logoColor=white">
  <img alt="Wayland" src="https://img.shields.io/badge/g%C3%B6r%C3%BCnt%C3%BC-Wayland-FFBC00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="Vulkan" src="https://img.shields.io/badge/GPU-Vulkan-AC162C?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="Rust" src="https://img.shields.io/badge/yap%C4%B1-Rust%20%2B%20Kotlin-000000?style=flat-square&logo=rust&logoColor=white">
</p>

> **Henüz indirilemiyor:** ilk APK (0.1.0-pre-alpha) yayımlanmadı. İsterseniz [kendiniz derleyebilirsiniz](docs/BUILDING.md). · [Taslak sürüm notları](docs/release-notes/0.1.0-pre-alpha.md)
>
> **Pre-alpha uyarısı:** çökmeler ve pürüzler olabilir; Flatpak uygulamaları sandbox içinde değildir; VAC/anti-cheat oyunları desteklenmez. Önce verilerinizi yedekleyin.

Belgeler: [Başlarken (TR)](docs/GETTING_STARTED.tr.md) · [Desteklenen Cihazlar](docs/DEVICES.md) · [SSS (TR)](docs/FAQ.tr.md) · [FAQ (EN)](docs/FAQ.md) · [Sorun Giderme (TR)](docs/TROUBLESHOOTING.tr.md) · [Troubleshooting (EN)](docs/TROUBLESHOOTING.md) · [Değişiklik Günlüğü](CHANGELOG.md) · [Sürüm Kontrol Listesi](docs/RELEASE.md) · [Mimari](docs/ARCHITECTURE.md) · [Derleme](docs/BUILDING.md) · [Web sitesi](https://apoben.github.io/LodOS/)

---

## Ne yapar

LodOS, telefonunuza veya tabletinize ek bir uygulama (Termux, Termux:X11, VNC vb.) kurmadan ve root gerektirmeden gerçek bir Debian sistemi getirmeyi hedefler.

| | Özellik | Durum |
|---|---|---|
| <img src="https://cdn.simpleicons.org/debian/A81D33" width="18"> | Debian 13 | Rootsuz çalışıyor; hızlı tawcroot arka ucu varsayılan; dosya yöneticisi POCO X7 Pro'da yaklaşık 1,2 saniyede açılıyor |
| <img src="https://cdn.simpleicons.org/wayland/FFBC00" width="18"> | `lodos-wl` Wayland sunucusu | Android'de GPU'dan kopyasız sunum (AHardwareBuffer), kompozitör testimizde ~110 FPS; GTK uygulamalarının içinde kaydırma daha yavaş: 46-52 FPS |
| <img src="https://cdn.simpleicons.org/gnome/4A86CF" width="18"> | Phosh | Telefonda masaüstü çalışıyor; çökerse kendini yeniden başlatıyor |
| <img src="https://cdn.simpleicons.org/vulkan/AC162C" width="18"> | Mali GPU: Mesa PanVK doğrudan `/dev/mali0` üzerinde (Mali-G720), üstünde Zink | GPU hızlandırmalı masaüstü; masaüstü GPU'da uygulamalardan öncelikli, ağır yükte Android arayüzü akıcı kalıyor |
| <img src="https://cdn.simpleicons.org/linux/FCC624" width="18"> | Adreno tabletlerde Turnip | Hedefleniyor |
| <img src="https://cdn.simpleicons.org/linux/FCC624" width="18"> | Box64 / FEX ile x86_64 Linux uygulamaları | Geliştiriliyor |
| <img src="https://cdn.simpleicons.org/wine/800000" width="18"> | Wine + FEX + DXVK ile Windows oyunları | Telefonda çalışıyor; LodOS Game Center'dan sanal gamepad ile açılıyor |
| <img src="https://cdn.simpleicons.org/steam/171a21" width="18"> | Steam | Kendi hesabınla giriş, sahip olduğun oyunları indirme, Game Center'dan oynama ve oyun içi Steam arayüzü var. Birçok oyun henüz çalışmıyor, bkz. [compat.md](docs/compat.md) |
| <img src="https://cdn.simpleicons.org/globe/171a21" width="18"> | Web sitesi | Tamamlandı: yeni sayfa, Vanilla OS stili bölümler, genel gereksinimler, Steam özeti, TR/EN ikili dil içerik | 
| <img src="https://cdn.simpleicons.org/debian/A81D33" width="18"> | Linux uygulamaları | Debian arm64 paketleri `sudo apt` ile kuruluyor (şifresiz; asıl sınır Android'in uygulama yalıtımı) |
| <img src="https://cdn.simpleicons.org/speedtest/141526" width="18"> | `lodos-fg` (FSR 1 ve kare üretimi) | Erken aşamada |

## Bilinen eksikler

- Bazı Windows oyunlarının ara videoları oynamayabilir: gereken video çözücüler lisans nedeniyle pakete konmadı.

## Neden targetSdk 28?

Bilerek. Android 10'dan beri, daha yeni sürümü hedefleyen uygulamalar kendi veri klasöründeki programları çalıştıramaz. Linux sisteminin tamamı, `apt` ve Wine ise orada durur. Bedeli: LodOS Play Store'da yer alamaz ve Android, uygulamanın eski bir sürüm için yapıldığını söyleyebilir. [Ayrıntı](docs/FAQ.tr.md#lodos-neden-eski-bir-android-sürümünü-hedefliyor-targetsdk-28).

## Mimari

Ayrıntılı teknik mimari belgesi: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```
Android uygulaması (Kotlin)
 ├─ DisplayActivity ── lodos-wl (Rust Wayland sunucusu) ── ekran / dokunmatik
 ├─ GuestSessionService ── tawcroot ── Debian 13
 │                                    ├─ lodos-init (PID 1) ── dbus, elogind
 │                                    ├─ phoc (wlroots) ── phosh, uygulamalar
 │                                    └─ libvulkan_lodos.so (Vulkan ICD)
 └─ vk-bridge sunucusu ── Android Vulkan sürücüsü (Mali)
```

| Klasör | İçerik |
|---|---|
| `android/` | APK: kurulum sihirbazı, oturum servisi, ekran, log toplayıcı, hafif mod |
| `native/lodos-wl` | Wayland sunucusu (Smithay) |
| `native/vk-bridge` | Vulkan API köprüsü (misafir ICD + Android tarafı sunucu) |
| `native/lodos-init` | Misafir içinde PID 1 olarak çalışan küçük init |
| `native/lodos-rootfs`, `lodos-audio`, `elogind-shim`, `unix2abstract` | Rootfs kurulumu, ses, oturum ve soket yardımcıları |
| `scripts/` | Derleme, PC ve telefon test betikleri |
| `docs/research/` | Ölçümler ve teknik notlar |
| `patches/` | Kullandığımız açık kaynak projelere yaptığımız değişiklikler |
| `orch/` | Görev kuyruğu ve otomatik geliştirme döngüsü |

## Gereksinimler

- Linux bilgisayar (geliştirme için)
- Android SDK + NDK r30, CMake, JDK 17
- Rust (stable) ve `cargo-ndk`
- Test için: USB hata ayıklaması açık arm64 Android cihaz (Android 10+)

## Derleme

Ayrıntılı derleme kılavuzu: [docs/BUILDING.md](docs/BUILDING.md).

Ortamı yükleyin:

```bash
source orch/env.sh
```

Yerel ayar dosyası oluşturun. Bu dosya git'e eklenmez:

```bash
mkdir -p orch/local && echo 'export ANDROID_SERIAL=<cihaz-seri-no>' > orch/local/env
```

`proot` ve Rust bileşenlerini Android için derleyin:

```bash
scripts/build-proot.sh
```

```bash
scripts/build-rs.sh native/lodos-wl --features headless
```

Yerel kütüphaneleri APK'ya yerleştirin ve APK'yı derleyin:

```bash
scripts/stage-jnilibs.sh
```

```bash
cd android && ./gradlew assembleDebug
```

## Testler

- PC öz-test paketi (cihaz, GPU veya ağ gerektirmez): `bash scripts/selftest.sh` ([docs/SELFTEST.md](docs/SELFTEST.md)).
- Host native testleri: `bash scripts/ci-native.sh` (`cargo` gerekir; GPU/ekran/adb/gradle gerektirmez; çıktı `CRATE <ad> PASS|FAIL` satırları).
- JVM birim testleri: `cd android && ./gradlew testDebugUnitTest`. CI: `.github/workflows/ci.yml`.

## Telefon olmadan PC'de deneme

PC'de root gerektirmeyen bir Debian misafiri kurun:

```bash
scripts/pc-guest.sh setup
```

Phosh'u PC'de, `lodos-wl` üzerinde başlatın. Ekran görüntüsü `docs/screens/` altına düşer:

```bash
scripts/pc-desktop.sh phosh
```

## Telefonda deneme (adb)

Debian rootfs'i telefona aktarın:

```bash
scripts/phone-rootfs.sh
```

Telefondaki Debian içinde komut çalıştırın:

```bash
scripts/phone-run.sh 'cat /etc/debian_version'
```

Phosh'u telefonda başlatın:

```bash
scripts/phone-desktop.sh
```

## Yol haritası

1. Telefonda ilk kullanılabilir sürüm: kurulum, Phosh, dokunmatik, ses, terminal
2. GPU hızlandırma (Zink), Box64 / Wine, uygulama başlatıcı
3. Oyun modu ve `lodos-fg`: FSR 1/2/3 ölçekleme ve kare üretimi katmanı
4. Adreno tabletler (Turnip), daha geniş cihaz desteği, F-Droid / GitHub sürümleri

## Katkı

Katkı rehberi için [CONTRIBUTING.md](CONTRIBUTING.md) dosyasına bakın. Hata bildirimi ve önerilerinizi Issues bölümüne yazabilirsiniz. Kullandığımız açık kaynak projelerde bulduğumuz düzeltmeler `patches/` altında belgelenir ve uygun olanlar ilgili projeye geri gönderilir (`UPSTREAM.md`).

## Lisans

LodOS, [GPL-3.0-or-later](LICENSE) lisansıyla dağıtılır. Kullanılan üçüncü taraf bileşenler ve lisansları [THIRD_PARTY.md](THIRD_PARTY.md) dosyasında listelenmiştir.
