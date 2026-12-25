# Denenen oyunlar

25 Aralık 2026'ya kadar. Yalnız geçerli ölçümler var; ölçülmeyene "ölçülmedi" yazıldı. Tek koşu kesin sonuç değildir.

- **Telefon:** POCO X7 Pro, Mali-G720 MC7, Arm'ın kendi sürücüsü.
- **Tablet:** Galaxy Tab S9 Ultra, Adreno 740. "Turnip" açık kaynak sürücü, "Qualcomm" cihazın kendi sürücüsü.
- DXVK, DirectX 11 ve altını Vulkan'a çevirir. "1.10.3" = `async-1.10.3`, "2.6.1" = `2.6.1-gplasync`.
- "Otomatik" bugün: telefonda 2.6.1; Adreno 6xx/7xx'te Turnip + 1.10.3 (DirectX 12'de 2.6.1).

## Basamaklar

"Açılıyor" yazılmaz, basamak yazılır.

| Basamak | Ne demek |
|---|---|
| **0 Başlamıyor** | Denendi, başlık ekranı gelmedi. |
| **1 Başlıyor** | Başlık ekranı geldi. |
| **2 Giriliyor** | Yeni oyun açıldı, karakter hareket etti. |
| **3 Oynanıyor** | 10 dakika oyun içi, ortalama 30 kare ve üstü, çökme yok. |
| **4 Tamam** | Kaydet, kapat, aç: kaldığı yerden sürüyor. |

- **Kanıtsız:** eski notlarda bir şey yazıyor ama görüntüsü yok; yeniden denenecek. **Denenmedi:** o cihazda hiç başlatılmadı.
- Her basamağın kanıtı o cihazda, oyunun içinden ekran görüntüsüdür. Görüntü yoksa basamak yükselmez.
- Girişteki yazı, video ve "tuşa bas" ekranları geçilir. Oyun orada kalırsa basamak 1'dir.
- Basamaklar sırayla çıkılır: hareket gösterilmeden ölçülen süre 3 sayılmaz.

## Oyunlar

Kanıt dosyaları geliştirme bilgisayarında `build/kanit/` içindedir, depoda yoktur.

| Oyun | Telefon | Tablet | Telefon: kanıt ve eksik | Tablet: kanıt ve eksik |
|---|---|---|---|---|
| 60 Seconds! Reatomized | denenmedi | **3** | - | `60seconds-tablet-b2-a.jpg`, `-b.jpg`: karakter evin içinde yürüdü. `60seconds-tablet-b3-2dk.jpg`, `-b3-10dk.jpg`: 10 dakika oyun içi, ortalama 60,0. Kaydedip yeniden açma denenmedi. |
| Alien: Isolation | **1** | **3** | `alien-telefon-menu.png`, `alien-telefon-sahne.png`: yeni oyun açıldı, sahne geldi. Yürütme kanıtı yok. | `alien-tablet-b3-10dk.jpg`: 720p, 10 dakika, ortalama 59,8, yalnız ilk oda. Kaydedip yeniden açma denenmedi. |
| Blasphemous | **2** | **3** | `blasphemous-telefon-b2.jpg`, `-b2-2.jpg`: karakter yürüdü, renkler doğru; ~2 dakika, ortalama 45. 10 dakika denenmedi. | `blasphemous-tablet-b2-1.jpg`, `-b2-3.jpg`, `-b2-4.jpg`: karakter merdivenden aşağı yürüdü, 60 fps. Geliştirici oynadı ve bir boss kesti (görüntüsü yok, sözlü bildirim). Seste takılma var. |
| Don't Starve Together | kanıtsız | denenmedi | 8 Aralık notu: başlık ekranından sonra görüntü dondu. Görüntüsü yok, yeni sürümle denenmedi. | - |
| Assetto Corsa | denenmedi | **2** | - | Araba sürüldü; sürüşte gösterge çoğunlukla 60-79, bir an 42. 10 dakikalık deneme yok. Elle hazırlık gerekiyor: Steam başlatma seçeneği, wine-mono ve Steam penceresinin kapatılması. |
| Control | **1** | denenmedi | Menü geldi. DirectX 12 ile sahne 2-28 kare; DirectX 11 ile 6 denemede 6 kez çöktü. | - |
| Forza Horizon 4 | denenmedi | **0** | - | Başlık ekranı gelmedi. |
| Metro Exodus | denenmedi | **0** | - | `metro-tablet-b0.png`: "Application load error 3:0000065432". Oyunun Steam kilidi (SteamStub) başlatmıyor. Bırakıldı. |
| Oxygen Not Included | **2** | **4** | `oni-telefon-b2.jpg`, `-b2-2.jpg`: kopyalar yürüdü. 163 saniyede ortalama 13,2 kare: 3 için yetmiyor. | `oni-tablet-b2-1.jpg`, `-b2-2.jpg`: kopyalar yürüdü. `oni-tablet-b3-gun2.jpg`: 10 dakika, ortalama 48,3. `oni-tablet-b4-devam.jpg`: kapatıp açınca 2. günden sürdü. Mono kuralı¹ ile. |
| Portal | denenmedi | **3** | - | `portal-tablet-b2.jpg`: oda içinde yürüdü. `portal-tablet-b3-10dk.jpg`: 10 dakika, ortalama 59,5. Steam'in başlatma parametresi elle verildi; parametresiz açılmıyordu, düzeltmesi henüz yayında değil. Kaydedip yeniden açma denenmedi. |
| Portal 2 | denenmedi | **3** | - | `portal2-tablet-b2.jpg`: ilk odada yürüdü. `portal2-tablet-b3-10dk.jpg`: 10 dakika, ortalama 59,9, yalnız ilk oda. Geliştirici sonra yaklaşık 20 dakika oynadı (sözlü bildirim). Kaydedip yeniden açma denenmedi. |
| Stardew Valley | **4** | **4** | `stardew-telefon-b2-2.jpg`: karakter yürüdü; yeni oyun, kayıt ve kayıttan devam geçti. Kırmızı ile mavi yer değiştiriyor. | `stardew-tablet-b2-a.jpg`, `-b.jpg`: karakter yürüdü. `stardew-tablet-compat-1.jpg`, `-2.jpg`: kayıt 2. günden açıldı. `stardew-tablet-b4-gun3.jpg`: 10 dakika, ortalama 59,5, 3. güne kaydetti. Açılışta bir kez kırmızı ile mavi yer değiştirdi, 8 saniye sonra düzeldi (`stardew-tablet-renk-ters.jpg`); nedeni bilinmiyor. |

¹ Mono kullanan Unity oyunları FEX'in `COMPATIBILITY` ayarıyla açılır, yalnız Blasphemous `STABILITY` ile. Tablet dalı 1e640f54; ana dalda ve telefondaki pakette yok, telefonda denenmedi.

## Ölçümler ve bilinen sorunlar

| Oyun | Cihaz | Sürücü | DXVK | Ayar | fps | Not |
|---|---|---|---|---|---|---|
| 60 Seconds! Reatomized | Tablet | Turnip | otomatik | 1080p, 60 sınırı, ~15 sn | 59-60 | Evde yürürken. |
| 60 Seconds! Reatomized | Tablet | Turnip | 1.10.3 | 1080p, 10 dk, 1 koşu | 60,0 (en az 56,3) | Mono kuralı¹ ile. |
| Alien: Isolation | Tablet | Turnip | 1.10.3 | 720p, 60 sınırı, 30 dk | 60,0 (en kötü %5: 59,1-59,4) | Görüntü temiz, yavaşlama yok. Sahnede durarak ölçüldü. |
| Alien: Isolation | Tablet | Turnip | 1.10.3 | 720p, sınırsız, ~26 sn, 4 koşu | 158-163 | Kısa ölçüm. Masaüstünü kapatmak ~435 MB bellek kazandırdı, fps'i belirgin değiştirmedi. |
| Alien: Isolation | Tablet | Qualcomm | 1.10.3 | 720p | ölçülmedi | 3B sahnede karo biçiminde bozuk görüntü. Çare: Turnip. |
| Alien: Isolation | Tablet | Qualcomm | 2.6.1 | 720p | ölçülmedi | Bölüm yüklenirken takıldı (1 deneme). |
| Alien: Isolation | Telefon | Arm | 2.6.1 | 720p, 60 sınırı, durağan sahne, 60 sn, 3 koşu | 51,9 / 48,5 / 51,5 | 48,5'lik koşuda pil 2 °C daha sıcaktı. Görüş alanı katmanıyla 5/5 menü; katmansız 0/5, 46-50. sn'de çöküyor. Bakılan sahnelerde karo bozulması yok. **Risk:** katman yalnız ilk görüş alanını çizdirir; oyunun 2-6. alanlara çizdiği gölgeler eksik ya da yanlış olabilir. Tablet görüntüsüyle karşılaştırılmadı. |
| Alien: Isolation | Telefon | Arm | 2.6.1 | 600p + FSR, 60 sınırı, aynı sahne, 60 sn, 2 koşu | 51,9 / 51,8 (en kötü %5: 49,5) | Görüntü temiz. 720p ile aynı hızda. |
| Alien: Isolation | Telefon | Arm | 2.6.1 | 540p | - | 3/3 açılışta oyunun kendi içinde çöküyor. Oyunun listesindeki en küçük boy 800x600. Çare: 600p. |
| Blasphemous | Tablet | Turnip | otomatik | 1080p, 60 sınırı | 60 (siyah ekranda) | Oyun hızı değildir. |
| Oxygen Not Included | Tablet | Turnip | otomatik | 1080p, 60 sınırı, eski kural (`STABILITY`) | 2-16 | Menü 244-280 sn, "Cihaz için hazırla" ile 58 sn. Aynı kayıt 13 dakikada açılmadı. |
| Oxygen Not Included | Tablet | Turnip | 1.10.3 | 1080p, Mono kuralı¹, 10 dk, 1 koşu | 48,3 (en az 41,8) | Menü 39 sn, kayıt 21 sn. |
| Portal | Tablet | Turnip | not edilmedi | 1080p, 10 dk, 1 koşu | 59,5 (en az 37) | |
| Portal 2 | Tablet | Turnip | not edilmedi | 10 dk, 1 koşu | 59,9 (en az 57) | Yalnız ilk oda. |
| Stardew Valley | Tablet | Turnip | 1.10.3 | 1080p, 10 dk, 1 koşu | 59,5 | |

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

- Telefonda 540p (Alien dışında bir oyunla) ve Alien'ın DXVK 1.10.3 ile, görüş alanı katmanı açıkken başlatılması.
- 120 fps sınırı.
- DirectX 12 oyunu. Tablette yalnız basit bir üçgen testi (iki sürücüde de açıldı) ve Microsoft'un üç örneği denendi: Turnip üçünden ikisini açtı, Qualcomm hiçbirini.

## Yeni satır eklerken

Basamağı yaz, oyun içi görüntüyü `build/kanit/<oyun>-<cihaz>-b<basamak>.jpg` olarak sakla; hareket için arka arkaya iki görüntü al. Teste başlamadan kayıtları yedekle, yalnız boş kayıt yuvası kullan, var olan kaydın üstüne yazma.

Cihaz, sürücü, DXVK, çözünürlük, fps sınırı, süre ve koşu sayısını yaz. Sürücü ve DXVK'yı logcat'teki `APPLY` ve `VULKAN_DRIVER` satırlarından al, tahmin etme. Testi Oyun Merkezi yolundan başlat, `am` ile değil.
