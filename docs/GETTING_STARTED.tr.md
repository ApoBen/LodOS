# LodOS'a Başlarken

> [English (GETTING_STARTED.md)](GETTING_STARTED.md) | [SSS (FAQ.tr.md)](FAQ.tr.md) | [Sorun Giderme (TR)](TROUBLESHOOTING.tr.md) | [Desteklenen Cihazlar](DEVICES.md)

LodOS, root gerektirmeden telefonunuza tam bir Debian 13 Linux masaüstü getirir. Termux, VNC veya ek yardımcı uygulama gerekmez: tek APK her şeyi çalıştırır — Linux oturumu, görüntü sunucusu ve dokunmatik kontroller. Özgür ve açık kaynaklı bir yazılımdır ([GPL-3.0-or-later](../LICENSE)).

> **Geliştirme durumu:** Henüz kurulabilir bir APK yayımlanmadı. Bu rehber, geliştirilen uygulamanın mevcut durumunu anlatır; ayrıntılar değişebilir. Kendiniz derlemek isterseniz [derleme kılavuzuna](BUILDING.md) bakın.

## Gereksinimler

- Android 10 veya üzeri, 64-bit ARM (`arm64-v8a`) cihaz.
- GPU: Mali (PanVK sürücüleri) veya Adreno (Turnip). Doğrulanan cihazlar için [Desteklenen Cihazlar](DEVICES.md) sayfasına bakın.
- 4–6 GB RAM otomatik Hafif Mod ile çalışır; 8 GB önerilir; 12 GB+ ağır kullanım için.
- Linux için 2–4 GB boş depolama; oyunlar için daha fazlası.

## İlk açılış

1. LodOS uygulamasını kurun ve açın. Kurulum sihirbazı üç adımlıdır: Karşılama, Linux Rootfs, Hazır.
2. Rootfs adımında **Install Rootfs** düğmesine basın. LodOS Debian 13 sistemini indirir, doğrular ve uygulamanın özel deposuna açar. Kurulum adaları sırayla gösterilir: indirme, açma, hazırlık, masaüstü paketleri, ilk açılış.
3. Bitince **Start LodOS** düğmesine basın. Masaüstü birkaç saniye içinde açılır.

İlk açılışta LodOS ayrıca kısa bir arka plan güvenilirlik kontrolü sunar. Android (ve Xiaomi/POCO/Redmi telefonlardaki pil kısıtlayıcıları) arka plandaki Linux işlemlerini kapatabilir. Ekranlar; Geliştirici Seçenekleri'nde alt işlem kısıtlamalarını kapatmanızı, LodOS'u pil optimizasyonu dışına almanızı ve Xiaomi ROM'larda otomatik başlatmayı açmanızı adım adım gösterir. Atlarsanız oturum Android tarafından kapatılabilir.

## Masaüstü temelleri

Masaüstü, dokunmatik odaklı Phosh arayüzüdür. Kaydırma hareketleri doğal olarak çalışır:

- **Uygulama açma:** alt çubuktaki uygulama ızgarasını açın ve bir uygulamaya dokunun. Linux uygulamaları `sudo apt` ile kurulur (şifre gerekmez).
- **Uygulama değiştirme / genel görünüm:** ekranın alt kenarından hemen içeri doğru yukarı kaydırın. Genel görünüm açılır; uygulamalar arasında geçiş yapabilir veya bir pencereyi yukarı kaydırarak kapatabilirsiniz. Android'in geri tuşu/hareketi de aynı işi görür (asla LodOS uygulamasından çıkmaz); ekran klavyesi açıkken geri önce klavyeyi gizler.
- **Üst panel:** ekranın üst kenarından hemen içeri doğru aşağı kaydırın.
- **Basılı tutma:** Files gibi uygulamalarda basılı tutma bağlam menüsünü (sağ tık) açar.
- **Klavye:** metin alanlarında ekran klavyesi (squeekboard) açılır; İngilizce ve Türkçe düzenleri vardır. Fiziksel USB/Bluetooth klavye de çalışır.
- **Dosyalar:** Android paylaşımlı depolamanız Linux içinde kullanılabilir, ama yalnızca depolama izni verirseniz; vermezseniz Linux tamamen yalıtılmış kalır.

## Game Center

Game Center, Linux uygulama ızgarasındaki kendi oyun kitaplığımızdır. Windows oyunları Wine ve CPU öykünmesiyle çalışır; oyun başına kendi ayarlarınızla başlatılır.

- **Oyun ekleme:** oyun dosyalarınızı/başlatıcılarınızı Game Center'dan ekleyin. Steam kurulumu oyunlar, giriş yaptığınızda otomatik görünür.
- **Steam:** kendi Steam hesabınızla giriş yapın (kimlik bilgilerinizi kendiniz yazarsınız; düz metin saklanmaz veya günlüğe yazılmaz). Sahip olduğunuz oyunları görün, ilerleme çubuklarıyla indirin ve Game Center'dan başlatın.
- **Ekran üstü gamepad:** dokunmatik oyun için oyunun üstüne sanal bir gamepad binder; eşleştirilmiş Bluetooth/USB kontrolcüler de çalışır. Dokunmatik kontroller oyun bazlıdır.
- **Oyun başına ayarlar:** çözünürlük, FPS sınırı, DXVK/Proton sürümleri vb. ayarlar oyun bazında düzenlenebilir.
- **Performans katmanı:** ekranın üzerine FPS/performance HUD (kare hızı, kare süresi, CPU/GPU yükü, sıcaklıklar) açılabilir.

## Hata bildirimi

- Uygulama içindeki **Bug report** düğmesini kullanın. Dışa aktarılan rapor otomatik olarak anonimleştirilir: e-posta adresleri, kişisel yollar, cihaz seri numaraları ve yerel IP adresleri temizlenir.
- Ya da [CONTRIBUTING.md](../CONTRIBUTING.md) şablonlarını izleyerek depoda bir Issue açın. Cihaz modelinizi, GPU'nuzu, Android sürümünüzü ve anonimleştirilmiş günlükleri ekleyin. Kişisel seri numaralarını veya sansürlenmemiş dosya yollarını kesinlikle paylaşmayın.