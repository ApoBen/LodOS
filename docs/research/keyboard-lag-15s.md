# 15 saniyelik harf gecikmesi (açık, sebep bulunmadı)

Son güncelleme: 2026-12-22 akşamı. Durum: **ÇÖZÜLMEDİ**. Kodda bu konuda hiçbir şey değiştirilmedi.
Kanıt klasörü (git dışında, başka uygulamaların logları da içinde, paylaşma): `build/lag/ilk-olay-20261222-2056/`

## İlk olay
Telefon, kurulu sürüm `c060eca7`. Metin düzenleyici (Flatpak, org.gnome.TextEditor) simgesinden açıldı, ekrandaki Linux klavyesinden adb dokunuşlarıyla "merhaba flatpak" yazıldı. Bazaar ve terminal de açıktı. İlk ekran görüntüsünde yalnız "me" vardı, sonrakinde yazının tamamı: harf kaybı yok, gecikme var.

| Saat | Olay | Kaynak |
|---|---|---|
| 20:56:27.388-.493 | `ahb_zc: acquire_fence poll timed out (50ms); presenting without SF fence` (3 kez) | logcat |
| 20:56:31.986 / 32.385 / 32.794 | m, e, r dokunuşu `lodos-wl`'ye geldi | logcat |
| 20:56:32.001 / 32.399 / 32.806 | klavye aynı tuşları gördü (12-15 ms sonra) | init.log |
| 20:56:33.001 | `LODOS_WL_STATS dmabuf=2003` | logcat |
| 20:56:33.190 | h dokunuşu `lodos-wl`'ye geldi, klavyeden kayıt yok | logcat, init.log |
| 20:56:34.484 | `present_total=2003`: 33.001'den beri yeni kare yok | logcat |
| 20:56:33.190-37.633 | 12 dokunuş zamanında `lodos-wl`'ye ulaştı | logcat |
| 20:56:48.157 | `DmabufMonitor alert ... comm=phoc:zfq0` | logcat |
| 20:56:48.181-.196 | klavye bekleyen tuşları topluca gördü | init.log |
| 20:56:49.325 | `present_rate=10.4fps frames=12 total=2015`: kareler yeniden akıyor | logcat |

Ölçülen süreler: klavyenin iki tuş kaydı arası 15,375 s (32.806 -> 48.181). h harfi 14,99 s bekledi (33.190 -> 48.181).

## Harf nerede bekledi
- Kanıtlı: Android -> `lodos-wl` zamanında. Bekleme `lodos-wl` ile klavye (squeekboard) arasında; aynı anda ekrana kare de gelmedi.
- Çıkarım, kanıt değil: ikisinin ortasındaki phoc durdu. O sırada phoc'un nerede beklediği KAYDEDİLMEDİ. GPU beklemesi ya da bir zaman aşımı olabilir; 15 s'lik bir sabit henüz bulunmadı.
- "e" 32.399'da klavyedeydi, "r" 32.806'da klavyedeydi ama ilk görüntüde yoktu.

## Denenen sürümler ve açılışlar
| Sürüm | Açılış | Sonuç |
|---|---|---|
| `c060eca7` | 1. (simgeden) | 15 s gecikme |
| `c060eca7` | 2. (ping.py ile, kapatıp açma) | çıktısı kayboldu, sonuç yok |
| `c060eca7` | 3. (20:57:42-20:58:18) | D-Bus çağrılarında 0,3 s üstü bekleme yok; harf YAZILMADI, gecikme ölçülmedi |
| `5c1ad95b` (birleştirmeden önce) | yok | denenmedi, derlenmedi |

Süreç birleştirmesi `7e91c26f`; ardından `2fa15fbb`, `27cb3628`, `c060eca7`.

## Elenenler
- Harf kaybı: hepsi geldi.
- Android'in ya da adb'nin dokunuşu geciktirmesi: dokunuşlar zamanında uygulamada.
- Düzenleyicinin tek başına yavaş olması: klavye de tuşları geç gördü.

Elenmeyenler: süreç birleştirmesi, phoc/GPU beklemesi, D-Bus (yalnız sonraki bir açılışta iyiydi, olay anında ölçülmedi), bellek baskısı (`LowMemDetector` kaydı 49.472'de, olaydan sonra), tawcroot. 42.49-48.80 arasında her ~1,25 s'de bir `busctl` çalışıyor; kimin çağırdığına bakılmadı.

## Aday (kanıt DEĞİL)
phoc grafik işini `kbase_subqueue_wait_seqno` içinde bekler; sınır phoc için bilerek 30 s (`PANVK_KBASE_WATCHDOG_S=30`, patch 0017, `GuestSessionService.kt`). Sınır dolmadan kurtulursa log yazmaz; ilk olayda log olmaması bununla uyumlu. Aynı belirti birleştirmeden önce de vardı: ai.md 12-11 18:30, 12-20 20:25 (T680; patch 0018 düzeltme adayıydı). Kanıt için takılma anında phoc'un yığını gerekiyor. 15 s'lik sabit bir sınır yamalarda ve `lodos-wl`'de bulunmadı.

## Ölçüm aracı
`build/lag/tool/` (git dışında): `series.sh <sürüm>` = 10 soğuk + 10 sıcak tur, `round.sh` = tek tur, `sampler.py` = phoc/klavye/düzenleyici nerede bekliyor, `report.py` = özet. Sonuçlar `build/lag/runs/<sürüm>.txt` ve `runs/<sürüm>/<tur>/`.
Soğuk = LodOS tamamen durdurulur, yeniden açılır, Bazaar + terminal + düzenleyici açılır. Sıcak = aynı oturumda düzenleyici kapatılıp açılır. Fark: düzenleyici simgeden değil `flatpak run --env=WAYLAND_DEBUG=1` ile açılıyor (harfin uygulamaya geliş saati için).
Eski sürüm: worktree `build/lag/wt-5c1ad95b`. Veri silmeden üstüne kurulabilir (sürüm numarası aynı).

## Sıradaki adımlar
1. `patches/panvk-kbase` ile `lodos-wl` içinde 15 s'lik zaman aşımını ara (arama başlatılmıştı, sonucu alınmadı).
2. Ölçüm betiği: her tuş için `lodos-wl`, klavye, uygulama ve ekrana çizim zamanı; duraklama sürerken phoc'un bütün iş parçacıklarının `wchan`/yığın kaydı. Her bekleme döngüsünde zaman sınırı olsun.
3. `5c1ad95b`'yi ayrı worktree'de derle. Eski sürümü yeninin üstüne kurmadan önce ev klasörü taşımasının (`HomeLinks`) ve sürüm numarasının buna izin verdiğine bak; veri silmek gerekirse önce kullanıcıya sor.
4. Aşağıdaki testler; sonra sebebe göre düzeltme.

## Kullanıcının test listesi
1. Birleştirmeden önceki ve sonraki sürüm, aynı telefon: **her sürümde 10 soğuk açılış (uygulama ve servisleri tamamen kapalıyken) + 10 sıcak açılış**. Kaçında gecikme çıktığını ve süreleri yaz. (İlk istek en az 5'ti, 10+10 oldu.)
2. Gecikme yalnız ilk harfte mi, her harfte mi? Yalnız ilk açılışta mı, hep mi?
3. Harf nerede bekliyor: klavye, giriş yöntemi, uygulama, çizim? Zaman damgasıyla göster.
4. Aynı düzenleyici fiziksel klavyeyle; ayrıca tawcroot yerine proot ile.
5. Sebep birleştirmeyse geri al, sonra düzelt. Bekleme süresini kısaltıp belirtiyi gizleme.
6. Sonra klavye: ğ ş ı İ ö ç, Ctrl/Alt/Tab/Esc/oklar, Wine penceresi, fiziksel klavye takıp çıkarma.
7. En son 30 dakika, Android süreç kısıtlaması AÇIKKEN, 4 uygulama + oyun. Ölen süreç var mı, logla göster.

Kurallar: bir kere çıkmaması düzeldiği anlamına gelmez; sebep gösterilmeden "çözüldü" denmez. Bu bitmeden yeni işe (temiz kurulum dahil) geçilmez. Push yok.
