# LodOS Oyun Başlatıcı (Launcher) — geliştirici yapay zeka için brief

Bu dosya, LodOS Android uygulamasına **oyun kütüphanesi / başlatıcı arayüzü** ekleyecek yapay zeka içindir.
Önce bunu baştan sona oku. Sorun çıkarsa koda değil kullanıcıya sor.

## 1. LodOS nedir (kısa)
- Root'suz Android uygulaması (`org.lodos.app`). Uygulama içinde proot ile glibc tabanlı bir Linux (Debian) çalıştırır.
- Görüntü: kendi Wayland kompozitörümüz `lodos-wl` (Rust, `native/lodos-wl`) guest pencerelerini Android `DisplayActivity` ekranına basar.
- GPU: Mali'de PanVK-kbase (Vulkan) + zink (OpenGL), Adreno'da Turnip.
- Windows oyunları: box64 + wine (+ DXVK) guest içinde.
- Lisans: **GPL-3.0-or-later**. Her yeni kaynak dosyanın başına:
  ```
  // SPDX-License-Identifier: GPL-3.0-or-later
  // Copyright (C) 2026 LodOS contributors
  ```

## 2. Senin işin (kapsam)
Lutris / Heroic benzeri, **Android tarafında** çalışan bir oyun kütüphanesi arayüzü:
1. Oyun listesi (grid/liste): ad, kapak görseli (isteğe bağlı), son oynanma.
2. Oyun ekle: ad + guest içindeki çalıştırılabilir dosyanın **guest mutlak yolu** (`.exe`, `.bat`, `.msi` ya da Linux binary) + argümanlar.
   - Telefonun paylaşılan depolaması guest'te `/sdcard` olarak bağlı. Örnek: `/sdcard/Games/Hades/Hades.exe`.
3. Oyun başına ayar ekranı: mevcut `GameProfile` alanlarını düzenler (FPS sınırı, FSR/upscale, sharpness, frame generation, uyumluluk preset'i, termal otomatik FPS).
4. "Oyna" düğmesi: aşağıdaki **başlatma sözleşmesini** çağırır (bölüm 4).
5. Oyun sil / düzenle.

Kapsam DIŞI (bunlara dokunma, başka bir ekip yapıyor):
- Oyunun guest'te nasıl çalıştırıldığı, masaüstünü atlayan "oyun modu" görüntü yolu, gamescope, zero-copy, sürücüler.
- `native/`, `scripts/`, `orch/`, `patches/` klasörleri.
- `GuestSessionService`, `GuestLaunch`, `DisplayActivity` iç mantığı (yalnızca okuyabilirsin).
- GOG/Epic/Steam hesap entegrasyonu (sonraki aşama; şimdilik yerel dosya yeter).

## 3. Mevcut kod (yeniden kullan, kopyalama)
Paket kökü: `android/app/src/main/java/org/lodos/app/`
- `game/GameProfile.kt` — oyun başına ayarlar (veri sınıfı + JSON). Alanları ve `require` kontrollerini KORU.
- `game/GameProfileStore.kt` — `filesDir/game-profiles.json` okuma/yazma, exe adına göre (glob) profil eşleme.
- `game/GameProfilesActivity.kt`, `game/GameProfileForm.kt` — mevcut basit profil ekranı. Yeni arayüz bunu ya geliştirsin ya da yerine geçsin; ikisi ayrı ayrı yaşamasın.
- `game/GameLaunch.kt` — exe yolu + profil -> guest komutu ve ortam değişkenleri (`GameLaunchPlan`). **Komutu sen kurma**, bunu kullan.
- `compat/CompatPresets.kt` — uyumluluk preset listesi (profil ekranındaki seçim kutusu buradan dolar).
- `settings/LodosSettingsStore.kt` — global ayarlar.
- `lite/LiteModeStore.kt` — düşük donanım modu: açıksa animasyon yok, ağır görsel yok.

Kütüphane verisi için yeni dosya: `filesDir/game-library.json` (`{"version":1,"games":[{"id","name","exe","args":[],"cover":null,"lastPlayed":null}]}`).
Profil verisi `game-profiles.json`'da kalır; oyun ↔ profil bağı exe dosya adıyla (`GameProfileStore.match`) kurulur, iki yerde tekrar tutma.

## 4. Başlatma sözleşmesi (arka uçla sınır)
Arayüz oyunu yalnızca şu Intent ile başlatır:
```kotlin
context.startActivity(Intent("org.lodos.app.game.LAUNCH").setPackage(context.packageName)
    .putExtra("exe", "/sdcard/Games/Hades/Hades.exe")     // guest mutlak yolu
    .putExtra("args", arrayOf<String>())                   // argümanlar
    .putExtra("name", "Hades"))                            // gösterim adı
```
- Bu Intent'i karşılayan Activity'yi **arka uç ekibi** yazacak (oyun modu). Sen yazma.
- O hazır olana kadar: Intent çözümlenemiyorsa (`resolveActivity == null`) kullanıcıya "Oyun modu henüz hazır değil" göster ve `GameLaunch.resolve(...)` ile üretilen komutu Logcat'e yaz (`Log.i("LodOS.Launcher", ...)`). Uygulama çökmesin.

## 5. Teknik kurallar
- Dil: Kotlin. Arayüz: **mevcut proje gibi düz Android View** (XML layout ya da koddan). Compose, Material ya da başka kütüphane EKLEME; `build.gradle`'a yeni bağımlılık eklemek gerekirse önce kullanıcıya sor.
- minSdk 29, compileSdk 36. Telefon (dikey) ve tablet (yatay) ikisinde de düzgün görünmeli. Klavye/gamepad ile gezilebilir olsun (odak sırası).
- Activity'leri `AndroidManifest.xml`'e ekle (`exported="false"`). Ana ekrandan (`MainActivity`) kütüphaneye bir giriş düğmesi koy.
- Metinler `res/values/strings.xml`'de; Türkçe varsayılan, İngilizce `values-en`.
- Testler: saf mantık (kütüphane JSON okuma/yazma, doğrulama) için `android/app/src/test/` altında JUnit testi yaz.
- Derle ve test et:
  ```bash
  cd android && ./gradlew testDebugUnitTest assembleDebug
  ```
  İkisi de yeşil olmadan iş bitmiş sayılmaz.

## 6. Güvenlik ve gizlilik (zorunlu)
- Dosyalara telefon seri numarası, e-posta, kullanıcı adı ya da `/home/<kullanıcı>` yolu YAZMA.
- Kullanıcı girdisi (exe yolu, argümanlar) doğrulansın: boş olamaz, `/` ile başlamalı, JSON bozuksa uygulama çökmemeli (hata mesajı göster, dosyayı silme).
- Shell komutu kurma/çalıştırma YOK (`Runtime.exec` vb.). Başlatma yalnızca bölüm 4'teki Intent ile.

## 7. Git ve çalışma düzeni
- Bu depoda arka planda bir otomasyon (runner) sürekli çalışıp `master`'a commit atıyor ve gradle derlemesi yapıyor.
  **Ayrı bir dalda çalış**:
  ```bash
  git worktree add ../LodOS-launcher -b launcher-ui
  ```
  ve tüm işi `../LodOS-launcher` içinde yap. `master`'a doğrudan commit atma; bitince kullanıcı birleştirir.
- Dokunma: `ai.md`, `CLAUDE.md`, `GEMINI.md`, `orch/`, `lodosai.md`.
- Bitince kullanıcıya kısa özet ver: eklenen dosyalar, ekran görüntüsü (varsa), test sonucu, bilinen eksikler.

## 8. Bitti tanımı
- [ ] Kütüphane ekranı: ekle / düzenle / sil / listele, veriler uygulama yeniden açılınca duruyor.
- [ ] Oyun başına ayar ekranı `GameProfile` alanlarının hepsini düzenliyor, geçersiz değerde uyarı veriyor.
- [ ] "Oyna" bölüm 4'teki Intent'i gönderiyor; arka uç yoksa çökmeden uyarı + Logcat'e plan.
- [ ] `testDebugUnitTest` ve `assembleDebug` yeşil.
- [ ] Lite modda animasyon yok.
