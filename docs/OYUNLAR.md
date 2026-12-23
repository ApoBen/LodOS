# Denenen oyunlar

23 Aralık 2026'ya kadar. Yalnız geçerli ölçümler var; ölçülmeyene "ölçülmedi" yazıldı. Tek koşu kesin sonuç değildir.

- **Telefon:** POCO X7 Pro, Mali-G720 MC7, Arm'ın kendi sürücüsü.
- **Tablet:** Galaxy Tab S9 Ultra, Adreno 740. "Turnip" açık kaynak sürücü, "Qualcomm" cihazın kendi sürücüsü.
- DXVK, DirectX 11 ve altını Vulkan'a çevirir. "1.10.3" = `async-1.10.3`, "2.6.1" = `2.6.1-gplasync`.
- "Otomatik" bugün: telefonda 2.6.1; Adreno 6xx/7xx'te Turnip + 1.10.3 (DirectX 12'de 2.6.1).

## Oyunlar

| Oyun | Cihaz | Sürücü | DXVK | Ayar | fps | Durum / sorun |
|---|---|---|---|---|---|---|
| Alien: Isolation | Tablet | Turnip | 1.10.3 | 720p, 60 sınırı, 30 dk | 60,0 (en kötü %5: 59,1-59,4) | **Oynanıyor.** Görüntü temiz, yavaşlama yok. Sahnede durarak ölçüldü. |
| Alien: Isolation | Tablet | Turnip | 1.10.3 | 720p, sınırsız, ~26 sn, 4 koşu | 158-163 | Kısa ölçüm. Masaüstünü kapatmak ~435 MB bellek kazandırdı, fps'i belirgin değiştirmedi. |
| Alien: Isolation | Tablet | Qualcomm | 1.10.3 | 720p | ölçülmedi | 3B sahnede karo biçiminde bozuk görüntü. Çare: Turnip. |
| Alien: Isolation | Tablet | Qualcomm | 2.6.1 | 720p | ölçülmedi | Bölüm yüklenirken takıldı (1 deneme). |
| Alien: Isolation | Telefon | Arm | 2.6.1 | 720p, 60 sınırı | 51,9 ve 48,5 (aynı sahne, 60'ar sn; ikincisi 2 °C daha sıcak) | **Açılıyor** (görüş alanı katmanıyla: 5/5 menü; katmansız 0/5, 46-50. sn'de çöküyor). Baktığım sahnelerde karo bozulması yok. **Risk:** katman yalnız ilk görüş alanını çizdirir; oyunun 2-6. alanlara çizdiği gölgeler eksik ya da yanlış olabilir. Tablet görüntüsüyle karşılaştırılmadı. |
| Alien: Isolation | Telefon | Arm | 2.6.1 | 600p + FSR, 60 sınırı, 60 sn | 51,9 (en kötü %5: 49,5) | Açılıyor, görüntü temiz. Tek koşu; 720p ile aynı hızda. |
| Alien: Isolation | Telefon | Arm | 2.6.1 | 540p | açılmıyor | 3/3 açılışta oyunun kendi içinde çöküyor. Oyunun kendi listesindeki en küçük boy 800x600. Çare: 600p. |
| Blasphemous | Telefon | Arm | ölçüm kaydında yok | - | geçerli ölçüm yok | 8 Aralık: açıldı, oyuna girildi; başlıktan sonra takılma ve soluk renk görüldü. Yeni sürümle denenmedi. |
| Don't Starve Together | Telefon | Arm | ölçüm kaydında yok | - | geçerli ölçüm yok | 8 Aralık: başlık ekranından sonra görüntü dondu. Yeni sürümle denenmedi. |
| Stardew Valley | Telefon | - | - | - | ölçülmedi | İndirildi. Oyun Merkezi "henüz çalışmıyor olabilir" uyarısı verdi; açıldığı görülmedi. Ona özel ayar eklendi, denenmedi. |

## Kıyas testi: Unigine Heaven 4.0

Oyun değil, ekran kartı testi. DirectX 11, yüksek kalite, DXVK 1.10.3, fps sınırı yok, mozaikleme (tessellation) belirtilmedikçe kapalı.

| Cihaz | Sürücü | Ayar | fps | Sorun |
|---|---|---|---|---|
| Tablet | Turnip | 720p, tam tur, 2 koşu | 68,4 / 68,1 | Yok |
| Tablet | Qualcomm | 720p, tam tur, 1 koşu | 58,3 | Yok |
| Telefon | Arm | 720p, 60 sn'lik ölçümün yükleme sonrası 45 sn'si | 26,2 | Ekran görüntülerinde görülmedi |
| Telefon | Arm | 640x360, aynı bölüm | 50,3 | Ayrıca bakılmadı |
| Telefon | Arm | 720p, kapı-tünel-kale, 50 sn | 28,7 | Eksik yüzey 0 / 1335 kare |
| Telefon | Arm | aynı bölüm, mozaikleme **açık** | 14,6 | 565 karenin 38'inde taş yüzeyler eksik; çaresi mozaiklemeyi kapatmak ([ayrıntı](BUG-mali-tessellation.md)) |

Tablet ve telefon satırları farklı uzunlukta bölümlerden; birbirine oranlamak yaklaşık sonuç verir.

**Alınmayanlar:** 23 Aralık gecesi `am` komutuyla başlatılan Heaven koşuları (telefonda ~15 fps, tablette 12-41 fps ve o geceki sürüm karşılaştırmaları). Kalite ve mozaikleme ayarı oyuna bozuk gitmişti. Bu yüzden 2.6.1 ile 1.10.3'ün doğru ayarla karşılaştırması telefonda hâlâ yapılmadı.

## Henüz denenmeyenler

- Telefonda 540p (Alien dışında bir oyunla) ve Alien'ın DXVK 1.10.3 ile, katman açıkken açılması.
- 120 fps sınırı.
- DirectX 12 oyunu. Tablette yalnız basit bir üçgen testi (iki sürücüde de açıldı) ve Microsoft'un üç örneği denendi: Turnip üçünden ikisini açtı, Qualcomm hiçbirini.

## Yeni satır eklerken

Cihaz, sürücü, DXVK, çözünürlük, fps sınırı, süre ve koşu sayısını yaz. Sürücü ve DXVK'yı logcat'teki `APPLY` ve `VULKAN_DRIVER` satırlarından al, tahmin etme. Testi Oyun Merkezi yolundan başlat, `am` ile değil.
