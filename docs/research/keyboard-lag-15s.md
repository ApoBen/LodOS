# 15 saniyelik harf gecikmesi (açık, sebep bulunmadı)

Son güncelleme: 2026-12-22 akşamı. Durum: **düzeltme denemede** (patch 0019), kabul testi bitmeden çözüldü sayılmaz. Telefonda `build/lag/fix-0019b.apk` kurulu (sürücü sha256 b9eed910..).
Kanıt klasörü (git dışında, başka uygulamaların logları da içinde, paylaşma): `build/lag/ilk-olay-20261222-2056/`, kalıcı kopya `~/backups/lodos-lag-20261222/`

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
| `5c1ad95b` (birleştirmeden önce) | yok | derlendi, denenmedi |

Süreç birleştirmesi `7e91c26f`; ardından `2fa15fbb`, `27cb3628`, `c060eca7`.

## Elenenler
- Harf kaybı: hepsi geldi.
- Android'in ya da adb'nin dokunuşu geciktirmesi: dokunuşlar zamanında uygulamada.
- Düzenleyicinin tek başına yavaş olması: klavye de tuşları geç gördü.

Elenmeyenler: süreç birleştirmesi, phoc/GPU beklemesi, D-Bus (yalnız sonraki bir açılışta iyiydi, olay anında ölçülmedi), bellek baskısı (`LowMemDetector` kaydı 49.472'de, olaydan sonra), tawcroot. 42.49-48.80 arasında her ~1,25 s'de bir `busctl` çalışıyor; kimin çağırdığına bakılmadı.

## Yakalanan mekanizma (ölçüm sürücüsü, ana test tur 1, 21:17:46-49)
1. Düzenleyicinin (pid 19529) üç alt kuyruğu da aynı yerde durdu: seqno 307, verilen iş 313, işaret için gereken 310, extract < insert, `active 0`, hata yok. Yani iş bitmemiş, grup GPU'da değil; SYNC_WAIT'te askıda olmasıyla uyumlu (doğrudan okunamıyor).
2. phoc tam bu işareti bekliyordu (iki tarafta da aynı ad: `mali-0-19529_1378-10204-kcpu102`). phoc'un kendi üç alt kuyruğunun işi bitmişti (656/656).
3. Düzenleyiciden tek `CS_EVENT_SIGNAL`: işaret hemen geldi, phoc 3,01 s'de açıldı.
0018 bunu neden önlemiyor: dürtme yalnız programın kendisi GPU'yu CPU'dan beklerken yapılıyor. Burada düzenleyici beklemiyor, phoc bekliyor; düzenleyicinin grubunu kimse dürtmüyor.
Eksik kanıt: kontrol grubu (dürtülmeyen olaylar), daha çok örnek ve eski sürüm.

## 20 açılışın sonucu (`c060eca7`, normal sürücü)
Soğuk 4/10, sıcak 2/10 takılma. En uzun phoc beklemesi: soğuk-4 18,41 / soğuk-7 18,44 / soğuk-8 12,29 / sıcak-2 18,44 / sıcak-5 18,41 s (soğuk-2'de araç kaçırdı; harf 18,1 s bekledi). Hepsi yaklaşık 6,14 s'nin katı: yavaş iş değil, sabit bir zamanlayıcıyla düzelen kaçmış uyandırma. Hangi zamanlayıcı olduğu bilinmiyor.
Soğuk 4 ve 7 ile sıcak 2 ve 5'te phoc aynı yerde bekliyordu. Telefondaki sürücü dosyasında 0018 var (sha256 542c46f5.., APK ile aynı).

## Düzeltme: patch 0019
İşareti veren program, işaret 32 ms'de gelmezse kendi aygıtına `CS_EVENT_SIGNAL` gönderir, sonra seyrekleşerek (en çok 512 ms) tekrarlar. 0018'in döngüsü de 32 ms'den başlar.
**Bilinen sınır:** kaçan uyandırmayı telafi eder, önlemez. Nerede kaybolduğu (çekirdek sürücüsü r49 ya da GPU yazılımı) bulunamadı; kaynak elde yok.
**Geçersiz ana turlar:** telefonda `gtk-launch` olmadığı için ölçüm sürücüsünün 15 turunda ve son halin ilk 5 turunda dört uygulama AÇILMADI; bunlar yalnız düzenleyici açılışıdır. Betikler `gio launch` kullanacak ve uygulamaların açıldığını kendisi doğrulayacak şekilde düzeltildi (`scripts/phone-gc-open-loop.sh` de).

Ölçüm sürücüsüyle 15 düzenleyici açılışı (`c060eca7`): 4 turda 5 olay, hepsi düzenleyicide, üç alt kuyruk da `active 0`. Beşi de rastgele "dürtme" koluna düştü, kontrol 0; 4'ü dürtmeyle hemen açıldı, 1'i test uygulamayı kapatınca (2,63 s). Kontrol yerine normal sürücülü 20 açılış alındı (dürtme yok, 12,3-18,4 s).

| Sürücü | Soğuk | Sıcak | En uzun phoc beklemesi |
|---|---|---|---|
| 0018 (`c060eca7`) | 4/10 takılma | 2/10 | 18,44 s |
| 0019 ilk hali | 0/10 | 0/10 | 0,64 s |
| 0019 son hali | 0/10 | 0/10 | 0,64 s |

Loglardaki "released by the event" sayısı tek başına kanıt değildir: çoğu 32-37 ms'de, o anda kendiliğinden biten yavaş kare de olabilir. Geç işaretlerin büyük çoğunluğu ~100 ms sürüyor.

Dayanıklılık (telefon, son hali): `tests/guest/fence-watch-test.c`, 100 kez sürücü aç/kapat, 200 işaret, iki aygıt, fork: çökme yok.
Kalan ayrı açık: phoc bir uygulamayı sınırsız bekler (T682, başlanmadı).

## Nerede bekliyor (c060eca7, soğuk 2/4/7; adresler `nm` ile çözüldü)
Seri sürüyor; ilk 8 soğuk açılışın 4'ünde takılma: soğuk-2 18,1 s, soğuk-4 16,4 s, soğuk-7 12,8 s, soğuk-8 12,3 s (klavye daha açılmamıştı; 15 dokunuşun hiçbiri harf olmadı, yani bu kez harfler KAYBOLDU).
- phoc ana iş parçacığı futex'te, libgallium (zink) içinde: gönderme iş parçacığını bekliyor.
- phoc:zfq0 (soğuk-4): `panvk_v12_gpu_queue_submit` -> `vk_sync_wait` -> `kbase_cpu_sync_wait_many` -> `kbase_sync_file_wait_func+0x5c` -> `poll(1 fd)`. Yani phoc işi GPU'ya vermeden önce bir "iş bitti" işaretini (sync_file) bekliyor.
- phoc'un kendi eventfd işçisi (`kbase_eventfd_worker+0xcc`) boşta. Beklenen işaret bu yüzden büyük olasılıkla başka bir programdan geliyor. Hangi program: KAYDEDİLMEDİ.
- **Eski adayım yanlıştı:** `kbase_subqueue_wait_seqno` (30 s sınırı ve 0018'in dürtmesi orada) bu yığında bekleme yeri değil. Bu yolda sınır da dürtme de yok. T680'deki üç alt kuyruk belirtisiyle aynı arıza olduğu da gösterilmedi.

Güçlü aday (henüz kanıt DEĞİL): uygulamalar işareti çekirdeğin KCPU kuyruğundan veriyor (patch 0008). Patch 0015'in notu bu yolda phoc için 12,29-18,4 s'lik takılma yazıyor; çözüm yalnız phoc'a uygulanmış, uygulamalar 0008'de kalmış. Ölçtüğümüz 12,8-18,1 s aynı aralık. `CS_EVENT_SIGNAL`'in yalnız çağıran programın kendi GPU bağlamını uyandırdığı da doğrulanmalı.

Patch 0018: kurduğum APK'nın sürücüsünde var (`CS_EVENT_SIGNAL failed` dizgisi, sha256 542c46f5..). Telefondaki dosyanın kendisi seri bitince kontrol edilecek.

## Eski sürüm uyumu (kod karşılaştırması, telefonda denenmedi)
Ayarlar uyumlu (tek fark mikrofon anahtarının adı). `HomeLinks` eski klasörleri yeniden kurar, veri silmez. Uyumsuz: yeni sürümün yazdığı üç D-Bus dosyası (`org.freedesktop.impl.portal.desktop.gtk`, `org.freedesktop.secrets`, `org.freedesktop.impl.portal.Secret`) eski betiği yanlış çağırır; eski sürüm ölçülmeden önce paketteki asıl içerikleri geri konmalı. Yeni sürüm her açılışta kendi içeriğini yeniden yazar.

## Ölçüm sürücüsü
`build/lag/diag/` (`patch.py`, `build.sh`). Yalnız ölçüm için, yayına girmez. 1 s geciken işarette `FENCEDIAG` satırları yazar: beklenen işaretin adı, veren programın üç alt kuyruğu, sonra rastgele yarısında 3. saniyede tek `CS_EVENT_SIGNAL` (nudge), yarısında hiçbir şey (control). SYNC_WAIT doğrudan okunamıyor; "active 0 + iş bitmemiş" ile dolaylı görülür.

## Ölçüm aracı
`build/lag/tool/` (git dışında): `series.sh <sürüm>` = 10 soğuk + 10 sıcak tur, `round.sh` = tek tur, `sampler.py` = phoc/klavye/düzenleyici nerede bekliyor, `report.py` = özet. Sonuçlar `build/lag/runs/<sürüm>.txt` ve `runs/<sürüm>/<tur>/`.
Soğuk = LodOS tamamen durdurulur, yeniden açılır, Bazaar + terminal + düzenleyici açılır. Sıcak = aynı oturumda düzenleyici kapatılıp açılır. Fark: düzenleyici simgeden değil `flatpak run --env=WAYLAND_DEBUG=1` ile açılıyor (harfin uygulamaya geliş saati için).
Eski sürüm: worktree `build/lag/wt-5c1ad95b`. Veri silmeden üstüne kurulabilir (sürüm numarası aynı).

## Sıradaki adımlar
1. Süren seri (10 soğuk + 10 sıcak) bitsin; bozma.
2. Aracı düzelt: phoc için boşta = ana döngünün poll'u (73). Soğuk-2'de 18 s'lik takılma bu yüzden dökülmedi.
3. Ölçüm sürücüsü: işaret 1 s'de gelmezse veren programı, üç alt kuyruğun insert/extract/active/seqno/hedefini, SYNC_WAIT durumunu yazsın; sonra bir kez `CS_EVENT_SIGNAL` gönderip işaretin gelip gelmediğini kaydetsin.
4. Telefondaki sürücüde 0018'i doğrula.
5. Eski sürüm `5c1ad95b` (derlendi, `build/lag/old-5c1ad95b.apk`; sürücü, tawcroot ve lodos-wl aynı): ayar/veri uyumuna bak, uyumsuzsa kurma, sor. Ölçüm bitince güncel sürümü geri kur ve doğrula.
6. Sebebe göre düzeltme.

## 0019 maliyeti ve ana test (22:12-22:40, cihazda)
- Ana test, dört uygulama her turda açık (4/4): 15 turda 0 takılma, en uzun phoc beklemesi 0,90 s, phoc aynı.
- glmark2, 0018'li ve 0019'lu sürücü dönüşümlü, 4'er çalıştırma: build 154-165 / 157-165 FPS, terrain 45-46 / 45-46 FPS; fark yok. Oyunda ölçülmedi.
- Boştaki 30 saniyede izleyici iş parçacığı hiç uyanmıyor.
- Açık soru: ilk iki dönüşümlü seride (22:25-22:28) ikinci sahne İKİ sürücüde de birkaç kez 1-2 FPS'ye düştü; sonra aynı düzende 8, yeni sürücüyle ayrıca 9 çalıştırmada görülmedi. Nedeni bilinmiyor.

## Kök neden adayı: işaretlerin kapsamı (0020 denemesi)
Bizde üç alt kuyruk üç AYRI CSG (`panvk_vX_gpu_queue.c` `kbase_create_group`), ama birbirlerine CSG kapsamlı işaret gönderiyorlar. Fikir: zenithblue-oss/panvk-kbase-android `csf-v11/077` (kod kopyalanmadı). Deneme: işaretler SYSTEM kapsamında, 0019 YOK. 20 açılışta takılma çıkarsa aday düşer, 0019 kalır.

Sonuç (cihazda, 0019 YOK, yalnız SYSTEM kapsamı, sürücü 85fbf06ac212d566): 10 soğuk + 10 sıcak açılış 0 takılma, en uzun phoc beklemesi 0,3 s'nin altında (0019 ile 0,64 s). Ana test 16 tur (15'inde 4/4 uygulama): 0 takılma, en uzun 0,54 s. Öncesi 6/20 takılma. Kök neden için güçlü kanıt; askıdaki grubun kaçırdığı işaret doğrudan okunamıyor. Yayın: 0020 + emniyet olarak 0019 (sürücü 8e32c32c59bf9153).

## Ayrı hata: kayıp harf
sys-0020 sıcak 3'te "flatpak" -> "latpak" (300 harfte 1; diğer serilerde 1335 harfte 0). Klavye dokunmayı aldı (22:51:07.704), uygulamaya gelmedi. Düzenleyici satır atladığı için kayarken 07.523-07.697 arası ~60/s imleç bildirimi gönderiyordu; wlroots eski sıra numaralı commit'i atıyor (`wlr_input_method_v2.c` im_commit), protokol "normal devam et" diyor. Düzeltme: `patches/wlroots/0008`. Satır kayarken hızlı yazma (`build/lag/tool2/scroll.sh`, cihazda): düzeltmesiz 150 harfte 2 kayıp, düzeltmeli 450 harfte 0.

Son paket (0020+0019+wlroots 0008), cihazda: 20 açılış + 5 ana tur 0 takılma, 0 kayıp harf (ilk ana tur 3/4 uygulama).

## Klavye listesi (cihazda, 23:20-23:45)
- Türkçe klavye HİÇ yoktu: masaüstü `org.gnome.desktop.input-sources` listesini boş bırakıyordu; menüde Emoji/Uçbirim de soluktu. Düzeltildi (sistem dili Türkçe ve liste boşsa tr+us), yeniden kurulumda kendiliğinden geldi. ğ ş ç ö ü ı i ve büyükleri düzenleyicide geçti.
- Uçbirimde gelen baytlarla doğrulandı: Tab, Ctrl+C, Alt, oklar (Ctrl+Alt ile de), Esc, Del, F1, PgDn, Home, Backspace, Enter. Ctrl/Alt ikinci basışa kadar açık kalır.
- Küçük kusur: uçbirim klavyesinin üst sırasındaki "Shift" + a -> "a"; soldaki ok tuşu büyük harf yapıyor.
- Siyah ekran: DisplayActivity açıkken ana ekran onu kapatarak yeniden açılırsa (CLEAR_TASK), kapanan ekran yeninin sunucusunu durduruyordu; 10 s sonra "display socket timeout", toparlanma yok. Aynı test: önce 5'te 3, `serverOwner` düzeltmesiyle 10'da 0. (İlk deneme yalnız releaseWindow'u koruyordu, yetmedi; asıl durduran onDestroy/stop.)
- Wine penceresi (cihazda, 23 Aralık 00:05-00:20, `tests/wine/keys_probe.c`, `input keyevent` ile): harf, rakam, noktalama, Shift, Ctrl+C, Alt, Esc, Enter, Backspace, oklar, F tuşları doğru geldi. Tab YANLIŞTI: Wine VK_TAB (09) yerine VK_OEM_8 (DF) görüyordu, çünkü sanal klavye yolu tuş haritasına keysym yerine karakteri (9) yazıyordu. Düzeltildi (`Keyboard.onVirtualKeyEvent`), aynı testte 09 geldi. Birim testi yazıldı ama ÇALIŞTIRILMADI (winlator test kütüphaneleri PC'de eksik).
- Açık: oyun ekranında ekran klavyesi açma yolu YOK (menü: Devam, Ayarlar, Oyundan çık). Fiziksel klavyesiz Windows programına yazı yazılamıyor; Türkçe harf bu yüzden Wine'da denenmedi.
- Açık: LodOS önde açıkken paket güncellenince Android ekranı ek bilgi olmadan geri açıyor, masaüstü yerine yeşil test istemcisi başlıyor (bir kez görüldü, 00:07:53). LodOS'u kapatıp açınca düzeliyor.
- proot ile aynı düzenleyici (cihazda, 23 Aralık 00:12-00:15): ÖLÇÜLEMEDİ. "Hızlı çalıştırma" kapatılınca tawcroot altında kurulmuş flatpak uygulamaları "kurulu değil" oluyor: tawcroot sabit bağları `tawcroot:link:N` simgesel bağı olarak saklıyor (ör. uygulamanın `metadata` dosyası), proot bunu okuyamıyor. Ayar geri açılınca uygulama yine açılıyor. Açık hata: ayar mağaza uygulamalarını bozuyor, uyarı yok.
- **30 dakikalık test, süreç sınırı AÇIK: KALDI** (cihazda, 23 Aralık 00:15). Bazaar + Console + Nautilus + Metin Düzenleyici + Mayın Tarlası = 35 süreç (masaüstü 25, Wine 10), sınır 32. 1,5. dakikada (00:17:26) Android lodos-init, dbus-daemon ve phoc'u öldürdü ("Trimming phantom processes"). Masaüstü kendiliğinden yeniden açıldı ama dört uygulama kapandı; oyun yaşadı. Test bu yüzden 30 dakika sürdürülmedi. Bilinen, çözülmemiş sorun.

## Kullanıcının test listesi
0. (21:15 eki) ASIL TEST, iki sürümde de en az 15 tur: `scripts/phone-gc-open-loop.sh` gibi Console+Bazaar+Files+Game Center art arda, sonra düzenleyicide harf yaz. Temiz seri "sorun yok" sayılmaz (T680'de 40/40 temiz döngü yanıltmıştı). `WATCHDOG_S`'yi düşürmek çözüm değil.
1. Birleştirmeden önceki ve sonraki sürüm, aynı telefon: **her sürümde 10 soğuk açılış (uygulama ve servisleri tamamen kapalıyken) + 10 sıcak açılış**. Kaçında gecikme çıktığını ve süreleri yaz. (İlk istek en az 5'ti, 10+10 oldu.)
2. Gecikme yalnız ilk harfte mi, her harfte mi? Yalnız ilk açılışta mı, hep mi?
3. Harf nerede bekliyor: klavye, giriş yöntemi, uygulama, çizim? Zaman damgasıyla göster.
4. Aynı düzenleyici fiziksel klavyeyle; ayrıca tawcroot yerine proot ile.
5. Sebep birleştirmeyse geri al, sonra düzelt. Bekleme süresini kısaltıp belirtiyi gizleme.
6. Sonra klavye: ğ ş ı İ ö ç, Ctrl/Alt/Tab/Esc/oklar, Wine penceresi, fiziksel klavye takıp çıkarma.
7. En son 30 dakika, Android süreç kısıtlaması AÇIKKEN, 4 uygulama + oyun. Ölen süreç var mı, logla göster.

Kurallar: bir kere çıkmaması düzeldiği anlamına gelmez; sebep gösterilmeden "çözüldü" denmez. Bu bitmeden yeni işe (temiz kurulum dahil) geçilmez. Push yok.
