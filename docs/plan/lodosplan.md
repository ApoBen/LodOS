## GENEL KURALLAR
- Play Store'da yayınlanmayacak, bu yüzden `targetSdk 28` kullanılacak.
- **Onay Kuralı:** Telefonda gerçek cihaz üzerinde çalıştırılıp benim tarafımdan doğrulanmadan hiçbir aşamayı "bitti" işaretleme ve sonraki aşamaya geçme. (PC'de test geçti sayılmayacak.)
- **Kapsam Dışı (Donduruldu):** GNOME 51 ve Flatpak. Oyunla ilgili tüm aşamalar benim tarafımdan onaylanmadan bunlara dokunulmayacak.

---

## AŞAMA 1: Telefonda İlk Çalışan Oyun (AKTİF — Şu an sadece bu yapılacak)
- **Ekran ve FPS Doğrulaması:** Telefonda `phoc` üzerinden ekrana yansıyan görüntünün sabit 60+ FPS verdiğini ve dokunmatik kaydırmada takılma (stutter) olmadığını doğrula.
- **GameNative + System Driver Kurulumu:** `targetSdk 28` üzerinden GameNative'in Wine/Box64 paketini ve Mali sistem sürücüsü köprüsünü telefona kur.
- **İlk Ateşleme:** Arayüzle uğraşmadan doğrudan terminalden (veya tek bir script ile) **oyun modunda** (phoc/phosh yok, Xwayland doğrudan lodos-wl üzerinde) **Hades + MangoHud** başlat. (Kullanıcı 12-03: Hades önce, phoc akıcılığı sonra)
- **Kabul Kriteri:** Telefonda Hades'in açılması, çökmemesi ve köşede MangoHud'ın gerçek FPS değerini göstermesi.

---

## SON KULLANICI HAZIR (ölçüt — Claude önerisi 12-03, kullanıcı değiştirebilir)
Her madde telefonda kullanıcı tarafından doğrulanır. Yeni özellik yerine önce bu listeyi ilerleten iş yapılır; kullanıcının telefonda bulduğu hata her zaman önce gelir.
- [ ] İlk açılış: APK kur → kurulum bir kez, gerçek ilerleme; sonraki açılışlarda kurulum ekranı yok (T431)
- [ ] Masaüstü ≤15 sn'de açılır, 60+ FPS, kaydırma takılmasız (T417)
- [ ] Arka plana atıp geri gelince oturum yaşıyor; çökerse anlaşılır hata + hata raporu
- [ ] Android klavye (Türkçe), ses, telefon dosyaları (/sdcard) çalışıyor
- [ ] Hades oyun modunda açılıyor, FPS göstergesi gerçek (T418)
- [ ] Boşta masaüstü telefonu ısıtmıyor / pili hızlı bitirmiyor
- [ ] İkinci bir cihazda (tablet ya da başka Mali telefon) aynı akış çalışıyor

---

## AŞAMA 2: GameCenter Uygulaması (KİLİTLİ — Aşama 1 telefonda onaylanmadan başlanmayacak)
Linux içerisinde native bir uygulama gibi görünecek; oyunları PanVK yerine System Driver hattıyla başlatacak ve oyun bazlı ayrıntılı profil özelleştirmesi sunacak.

- **Grafik:** Game resolution, GPU model spoofing, MangoHud overlay, Window manager disable, GPU driver seçimi, DXVK sürümü, VKD3D sürümü, VRAM limiti.
- **Uyumluluk:** Compatibility layer (ARM uyumlu Proton/Wine sürümleri), CPU translator, CPU core limiti.
- **Input:** Virtual buttons (sanal butonlar), sanal buton özelleştirme, bilinen sembollerle ergonomik varsayılan kontrolcü düzeni (ve fiziksel gamepad passthrough).
