# LodOS'a Başlarken

> [English (GETTING_STARTED.md)](GETTING_STARTED.md) | [SSS](FAQ.tr.md) | [Sorun Giderme](TROUBLESHOOTING.tr.md) | [Cihazlar](DEVICES.md)

LodOS, Android'de root, Termux ya da VNC olmadan Debian 13 Linux masaüstü çalıştırır. Özgür yazılımdır ([GPL-3.0-or-later](../LICENSE)).

> Henüz yayımlanmış APK yok. Kendiniz derlemek için: [derleme rehberi](BUILDING.md).

## Gerekenler

- Android 10 veya üstü, 64 bit ARM.
- Mali (denenen: G720) ya da Adreno (denenen: 740). Bkz. [Cihazlar](DEVICES.md).
- Boş yer: Terminal için yaklaşık 1 GB, Lite ve Normal için 2,5 GB, Mega için 5 GB; oyunlar için daha fazlası.

## İlk açılış

1. LodOS'u kurup açın.
2. Görünümü seçin (karanlık, aydınlık ya da cihazla aynı).
3. Sürümü seçin: Terminal, Lite, Normal ya da Mega. Ekran her birinin ne indireceğini ve ne kadar yer isteyeceğini gösterir. Sonradan büyük sürüme geçebilirsiniz.
4. Sistem inerken, açılırken ve kurulurken bekleyin. Wi-Fi kullanın, uygulamayı açık tutun.

Android 12 ve üstü, arka planda çok süreç açan uygulamaları durdurabilir. LodOS'un gösterdiği ekranı izleyin: Geliştirici seçeneklerinde alt süreç kısıtlamasını kapatın, LodOS'u pil kısıtlamasının dışında tutun, Xiaomi telefonlarda otomatik başlatmaya izin verin.

## Masaüstü

- **Uygulamalar:** uygulama listesini açıp dokunun. Yenilerini uçbirimde `sudo apt install` ile (parola istemez) ya da **Yazılımlar** ile (Normal ve Mega) kurun.
- **Genel görünüm:** alt kenarın hemen içinden yukarı kaydırın ya da Android'in geri hareketini kullanın. Geri önce klavyeyi gizler.
- **Üst panel:** üst kenarın hemen içinden aşağı kaydırın.
- **Sağ tık:** uzun basın.
- **LodOS ayarları:** uygulama listesinde "LodOS Ayarları".
- **Dosyalar:** LodOS telefonunuzun dosyalarını göremez. *Paylaş → LodOS* ile dosya gönderin ya da Android'in Dosyalar uygulamasında *LodOS*'u açın.

## Steam ve Windows oyunları

Oyun Merkezi'ni açın, kendi Steam hesabınızla girin, bir oyun kurup başlatın. İlk Windows oyunu ayrı bir paket de ister; uygulama indirmeyi önerir. Her oyun çalışmaz; bkz. [OYUNLAR.md](OYUNLAR.md).

## Güvenmeden önce

Linux programları, mağaza uygulamaları dahil, birbirinden yalıtılmamıştır: her biri LodOS içindeki her şeyi okuyabilir. Yalnız güvendiğiniz yazılımı kurun.

## Hata bildirme

Uygulamadaki **Hata bildirimi**'ni kullanın ya da [CONTRIBUTING.md](../CONTRIBUTING.md)'deki gibi bir issue açın. Raporu göndermeden önce gözden geçirin.
