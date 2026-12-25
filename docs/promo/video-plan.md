# LodOS tanıtım videosu: plan (11 Aralık 2026)

Bu dosyayı düzenle, değişiklikleri commit olarak gönder; çekimi buna göre yaparım.

## Genel
- Telefon yatay, LodOS masaüstü tam ekran. 1920x1080, 60-75 sn.
- İki sürüm: Türkçe yazılı (TR) ve İngilizce yazılı (EN). Site, Türkçe ziyaretçiye TR'yi, diğerlerine EN'yi gösterir.
- Yazılar sitenin yazı tipi ve renkleriyle; abartısız. Vurgu rengi: LodOS turkuazı #2EC4B6.
- Sahneler arası aynı yumuşak "esinti" geçişi (hafif bulanıklık + kayma).
- Kayıt yalnızca korumalı betikle (bildirim çıkarsa o an kesilir). Rahatsız Etmeyin açık.
- Site görselleri videodan kesilir (her sahneden en iyi kare).

## Sahneler
| # | Süre | Ne görünüyor | Yazı (TR / EN) | Durum |
|---|---|---|---|---|
| 1 | ~10 sn | Terminal açılır (yavaşsa hızlandırılır), `fastfetch` insan hızında yazılır; turkuaz yedigen + L logosu, Sistem/Çekirdek (Android)/Pencere Y./İşlemci/GPU/RAM; 3 sn kalır | (yok) | Hazır |
| 2 | ~8 sn | Yaratıcılık uygulaması: Blender (EEVEE, GPU adı görünür), betikle sahne döner | Yaratıcılık / Creativity | Blender çalışmıyor (OpenGL 4.3). Yerine Krita önerisi, denenmedi |
| 3 | ~6 sn | Bazaar açılır, sayfa betikle kaydırılır, bir uygulamanın sayfası açılır | En sevdiğiniz uygulamaları kullanın / Use your favorite apps | Hazır (simge düzeldi) |
| 4 | ~8 sn | KiCad, LodOS logolu kendi kartımız; betikle yakınlaştırma/kaydırma (ve varsa 3B görünüm dönüşü) | Üretkenlik / Productivity | Kart hazırlanıyor (T674) |
| 5 | - | (çıkarıldı: bulanık hesap görüntüsü profesyonel değil) Steam bilgisi oyun sahnesinin yazısına girer | | |
| 6 | ~12 sn | Bir oyun açılır, kısa oynanış (tam kayıt yüklü) | Steam oyunlarınızı her yerde oynayın / Play your Steam games anywhere | Kayıt yüklendi; renk tersse kurguda düzeltilir |
| 7 | ~6 sn | "Cebinizdeki bilgisayar" / "The computer in your pocket", sonra kapanış kartı: LodOS, "GitHub'da incele" / "View on GitHub", apoben.github.io/LodOS | | Kurguda |

## Hareket ve ses
- Hiçbir sahne sabit fotoğraf değil: her uygulamada betikle hareket (kaydırma, yakınlaştırma, dönen sahne), çalıştığı görülsün.
- Bulanıklaştırma, sansür kutusu yok. Gösterilemeyecek şey çekilmez.
- Müzik ve geçiş sesleri kodla üretilir (telif yok): sakin ama ilerleyen bir altyapı, sahne geçişlerinde yumuşak "whoosh", kapanışta toparlanan bir akor. Kesimler müziğin vuruşlarına oturur.

## Bilinen engeller
- Yatay modda dokunmatik dikey koordinatta kalıyor (dokunulan yer kayıyor). Oyun ve elle kullanım gerektiren sahneler için düzeltilmeli.
- Blender için OpenGL 4.3 gerekiyor; Zink+PanVK daha düşük sürüm bildiriyor.
