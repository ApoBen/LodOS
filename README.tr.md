[English](README.md) | [Türkçe](README.tr.md)

<p align="center"><img src="branding/lodos-mark.svg" width="96" alt=""></p>

<h1 align="center">LodOS</h1>

<p align="center"><b>Cebindeki Linux bilgisayar.</b><br>Tek Android uygulaması, root yok: gerçek bir Debian masaüstü ve PC oyunların.</p>

<p align="center">
  <img alt="Durum: ön-alfa" src="https://img.shields.io/badge/durum-%C3%B6n--alfa-orange?style=flat-square">
  <img alt="Lisans: GPL-3.0-or-later" src="https://img.shields.io/badge/lisans-GPL--3.0--or--later-blue?style=flat-square">
  <img alt="Android 10 ve üstü, arm64" src="https://img.shields.io/badge/Android-10%2B%20arm64-3DDC84?style=flat-square">
</p>

<p align="center"><a href="https://apoben.github.io/LodOS/"><img src="docs/media/oyunlar-tr.gif" width="640" alt="Assetto Corsa, Alien: Isolation, Portal 2 ve Blasphemous, Galaxy Tab S9 Ultra'da LodOS içinde çalışıyor"></a></p>

<p align="center"><a href="https://apoben.github.io/LodOS/"><b>Filmleri sitede izle</b></a></p>

> [!IMPORTANT]
> **Henüz indirme yok.** İlk APK, 0.1.0-pre-alpha, hazırlanıyor. Haberin olsun istersen depoyu yıldızla ya da takibe al; beklemek istemezsen [kaynaktan derle](docs/BUILDING.md).
>
> Bu bir ön-alfa: çökebilir, önce verilerini yedekle. Flatpak uygulamaları LodOS'ta **yalıtılmaz**. VAC ve benzeri hile koruması olan oyunlar desteklenmez.

## Neler var?

**PC oyunların.** Kaset hepsini tek rafta toplar. Steam'e gir, sahip olduğun oyunları indir; dokunmatik kontrollerle, gamepad'le ya da klavye ve fareyle oyna. Birçok oyun henüz çalışmıyor.

**Gerçek bir Linux masaüstü.** Dokunmaya uygun masaüstüyle Debian 13, ses, terminal, `apt` ve uygulama mağazası. Programlar bilgisayardakinin aynısı, mobil sürümü değil.

**Tek uygulama.** Root yok, Termux yok, VNC yok. Linux, ekran ve ses LodOS'un içinde gelir.

<p align="center"><img src="docs/media/masaustu.gif" width="640" alt="Krita'da çizilen penguen FreeCAD'deki jet motoruna, oradan KiCad'deki devre kartına uçuyor"></p>

## Cihazımda çalışır mı?

Android 10 ya da üstü ve 64 bit ARM işlemci gerekir. 8 GB RAM ve 8 GB boş alan önerilir, üstüne de oyunların için yer ister. Oyunlar iki cihazda denendi. Samsung Xclipse ve PowerVR ekran kartlarında şimdilik oyun bekleme.

| Oyun | Galaxy Tab S9 Ultra<br>Adreno 740 | POCO X7 Pro<br>Mali-G720 |
|---|---|---|
| Stardew Valley | Tamam | Tamam, kırmızı ile mavi yer değiştiriyor |
| Oxygen Not Included | Tamam | Giriliyor, yaklaşık 13 kare |
| Blasphemous | Oynanıyor | Giriliyor |
| Alien: Isolation | Oynanıyor | Başlıyor |
| Portal 2 | Oynanıyor | denenmedi |
| Portal | Oynanıyor, başlatma ayarı elle yazıldı | denenmedi |
| 60 Seconds! Reatomized | Oynanıyor | denenmedi |
| Assetto Corsa | Giriliyor, elle hazırlık gerekiyor | denenmedi |
| Control | denenmedi | Başlıyor |
| Metro Exodus, Forza Horizon 4 | Başlamıyor | denenmedi |

<sub>**Tamam:** kaydediyor, kapatıp açınca sürüyor. **Oynanıyor:** en az 10 dakika, ortalama 30 kare ve üstü, çökmeden. **Giriliyor:** yeni oyun açılıyor, yürünüyor. **Başlıyor:** yalnız başlık ekranı.</sub>

Ölçümler: [denenen oyunlar](docs/OYUNLAR.md) · Kendi cihazın: [cihaz listesi ve bildirme](docs/DEVICES.md) (İngilizce)

**Bilinen eksikler:** bazı oyun içi videolar oynamaz, çözücüleri lisans nedeniyle pakette yok. Blender ve Audacity henüz çalışmıyor.

## Nasıl çalışıyor?

Android uygulaması Kotlin'le, Wayland sunucusu ve sistem yardımcıları Rust'la yazıldı. Debian, root istemeyen `tawcroot` yükleyicisiyle çalışır. Masaüstü ve oyunlar cihazın kendi ekran kartında çizilir: Adreno'da Turnip, Mali'de PanVK ya da Arm'ın sürücüsü. PC oyunları Wine, FEX ve DXVK ile açılır. Ayrıntısı [mimari belgesinde](docs/ARCHITECTURE.md).

| Klasör | İçinde ne var |
|---|---|
| `android/` | Uygulama: kurulum, oturum, ekran, Kaset |
| `native/` | Wayland sunucusu (`lodos-wl`), init, ses ve diğer yardımcılar |
| `scripts/` | Derleme, PC'de masaüstü ve cihaz denemeleri |
| `patches/` | Başka projelere yaptığımız düzeltmeler ([durumu](UPSTREAM.md)) |

Masaüstünü Android cihaz olmadan, Linux bilgisayarında deneyebilirsin:

```sh
scripts/pc-guest.sh setup
scripts/pc-desktop.sh phosh
```

## Katkıda bulun

Bizde olmayan bir cihazdan gelen rapor, kod kadar değerli. [CONTRIBUTING.md](CONTRIBUTING.md) ve [derleme rehberi](docs/BUILDING.md) ile başla.

LodOS'u bir kişi, yapay zekâ araçlarının yardımıyla geliştiriyor. Hiçbir adım gerçek cihazda denenmeden bitmiş sayılmaz.

## Lisans

[GPL-3.0-or-later](LICENSE). LodOS; Debian, Phosh, Mesa, Wine, FEX, DXVK, GameNative, Winlator ve başkalarının üstünde duruyor. Hepsi [THIRD_PARTY.md](THIRD_PARTY.md) içinde.

[Başlarken](docs/GETTING_STARTED.tr.md) · [SSS](docs/FAQ.tr.md) · [Sorun giderme](docs/TROUBLESHOOTING.tr.md) · [Değişiklikler](CHANGELOG.md) · [Taslak sürüm notları](docs/release-notes/0.1.0-pre-alpha.md)
