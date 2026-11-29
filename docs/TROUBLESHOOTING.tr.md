# LodOS Sorun Giderme Kılavuzu

> [English Troubleshooting (TROUBLESHOOTING.md)](TROUBLESHOOTING.md) · [SSS (TR)](FAQ.tr.md) · [Desteklenen Cihazlar](DEVICES.md)

Aşağıdaki her başlık, LodOS geliştirme sürecinde (`ai.md`, `docs/research/`)
gerçek cihaz ve PC testlerinde karşılaşılan sorunların kök nedenini, uygulanmış
çözümünü ve doğrulama komutunu özetler.

---

## Görüntü, Birleştirici (Compositor) ve GPU Çizimi

### `vk-bridge` üzerinden çalışan Zink uygulamalarında siyah ekran veya boş dokular

- **Neden:** Eski `vk-bridge` sürümlerinde `vkUpdateDescriptorSetWithTemplate`
  çağrısında `(set, template)` parametre sırası ters geçilmişti (`R55` / `T150`).
  Doku yüklemeleri çalışsa bile tanımlayıcı örneklemesi `(0, 0, 0, 0)` veya
  `(0, 0, 0, 255)` okuyordu.
- **Çözüm:** `native/vk-bridge` kodunu `T150` sonrasına güncelleyin ve `VKB_NO_BATCH=1`
  ile ve olmadan toplu komut (batching) davranışını doğrulayın.
- **Nasıl doğrulanır:** `bash scripts/selftest.sh` çalıştırın (veya `glesprobe` doku
  çiziminde `VKB_TRACE` çıktısını inceleyin).
- **Kanıt:** `ai.md` (`R55`, `T139`, `T150`), `docs/research/T097-zink-texture.md`

### Başsız `phoc` ekran dökümünde dikey ters dönmüş veya siyah görüntü

- **Neden:** Eski `wlroots` `LODOS_WLR_NODRM` okuma (readback) yolu OpenGL
  satırlarını Y ekseninde çevirmeden aşağıdan yukarıya aktarıyordu (`T164`) ya da
  tablette önceki derlemeden kalan önbellekli `.so` dosyası kullanılmıştı (`T186`).
- **Çözüm:** Güncel `patches/wlroots` yama serisiyle `wlroots` kütüphanesini
  yeniden derleyin (`corr` korelasyonu `1.000` olmalıdır) ve eski önbellekleri temizleyin.
- **Nasıl doğrulanır:** Başsız Phoc/PPM dökümünü alıp yönelimi ve siyah olmayan
  piksel dağılımını kontrol edin.
- **Kanıt:** `ai.md` (`T097`, `T164`, `T186`, `T191`), `patches/wlroots/README.md`, `docs/research/T097.md`

### İç içe `phoc`, GPU `gles2`/Zink yerine sessizce CPU `pixman` kullanıyor

- **Neden:** `proot` misafiri içinde `/dev/dri` DRM render düğümü bulunmadığından
  yukarı akış `wlroots` başsız/iç içe kipte `gles2`/`vulkan` açmayı reddeder
  (`R25`, `R33`). Ayrıca KGSL üzerinde yüzeysiz Zink için `WLR_RENDERER_ALLOW_SOFTWARE=1`
  gereklidir (`T186`).
- **Çözüm:** `patches/wlroots` `LODOS_WLR_NODRM` yamalarını tam ABI (`drm`,
  `libinput`, `xwayland`) ile derleyin; donanım DRM düğümü yokken `PHOC_RENDERER=zink`
  ve `WLR_RENDERER_ALLOW_SOFTWARE=1` ile başlatın.
- **Nasıl doğrulanır:** `G_MESSAGES_DEBUG=all` ayarlı `phoc` günlüğünde `pixman`
  yerine `zink` / `gles2` satırını arayın.
- **Kanıt:** `ai.md` (`R25`, `R33`, `R42`, `T073`, `T096`, `T186`), `docs/research/S2-gpu-desktop.md`

### Phosh kilit ekranında kalıyor veya pencere yeniden boyutlandırmayı yok sayıyor

- **Neden:** `phoc` dinamik `request_state` çözünürlük değişikliklerini dikkate
  almaz (`R19`) ve otomatik kilit açma verilmediğinde Phosh başlangıçta kilit
  ekranını ("Slide up to unlock") açar (`ai.md` satır 332).
- **Çözüm:** Çıktı çözünürlüğünü `phoc.ini` içine sabitleyin, Phosh'u `phosh --unlocked`
  ile başlatın ve `idle-delay 0` / `GSETTINGS_BACKEND` kalıcılığını `lodos-init`
  birimleri üzerinden yönetin (`R59`).
- **Nasıl doğrulanır:** `tools/wlctl.py` ile `toplevels` sayısını ve alınan
  PPM/PNG görüntüsünü kontrol edin.
- **Kanıt:** `ai.md` (`R19`, `R59`, `T110`), `tools/wlctl.py`, `docs/research/S3-phosh-guest.md`

### Samsung Galaxy Tab S9 Ultra'da düşük FPS (`glmark2` puanı ~200–230 civarında kalıyor)

- **Neden:** SM8550 tablet üzerinde arka plan veya ekran dışı (offscreen) testlerde
  Android `devfreq` yöneticisi Adreno `cur_freq` saat hızını en düşük `220 MHz`
  basamağında kilitli tutar (`ai.md` satır 410). `frame-end` gibi ortam değişkenleri
  saat ölçeklemesini açmaz (`T170`).
- **Çözüm:** Oyun kipinde ön plan `DisplayActivity` ve Android `PerformanceHint`
  (`ADPF`) ipuçlarını etkinleştirin (`D8`), ölçümleri ekran açık ve ısıl kısma
  olmadan yapın.
- **Nasıl doğrulanır:** Temel ve etkileşimli oturum günlüklerini
  `python3 -I tools/frame-stats.py --compare baseline.log active.log` ile karşılaştırın.
- **Kanıt:** `ai.md` (`D8`, `T162`, `T170`), `docs/research/turnip-tablet.md`, `tools/frame-stats.py`

### Akıcı animasyonlarda veya oyunlarda kare hızı ~40 FPS sınırına takılıyor

- **Neden:** Mevcut `lodos-wl` sunumu (`R23`) misafir tarafında geri okuma ve
  `Framebuffer` / `SurfaceView` üzerine CPU `wl_shm` bellek kopyası yapar.
- **Çözüm:** `AHB-WSI` sıfır-kopya boru hattını (`native/lodos-wl/src/ahb_server.rs`,
  `native/vk-bridge/icd/ahb_wsi_client.c`, `native/lodos-wl/src/ahb_import.rs`)
  tamamlayın ve tek tam ekran pencere için `ASurfaceTransaction_setBuffer` oyun
  kipini kullanın.
- **Nasıl doğrulanır:** Öncesi ve sonrası kare gecikmesini `python3 -I tools/frame-stats.py`
  ile ölçün.
- **Kanıt:** `ai.md` (`R3`, `R23`, `T220`), `docs/research/zero-copy-display.md`, `docs/research/surfaceflinger-present.md`

---

## GPU Sürücüleri (`/dev/mali0`, `/dev/kgsl-3d0`, PanVK, Turnip ve Zink)

### Misafir `/dev/mali0` veya `/dev/kgsl-3d0` aygıtını açamıyor (GPU algılanmadı)

- **Neden:** Aygıt düğümü `proot` içine bağlanmamıştır (`-b /dev/mali0` veya
  `/dev/kgsl-3d0`) ya da üretici çekirdeğindeki SELinux politikası uygulama
  alanından `gpu_device` erişimini kısıtlamıştır (`R1`, `R56`).
- **Çözüm:** `GuestGpuEnv` sınıfının `DeviceClass` / GPU ailesine uygun aygıt
  düğümünü bağladığını doğrulayın (`scripts/phone-guest-panvk.sh`) ve `ls -l /dev/mali0 /dev/kgsl-3d0`
  çıktısını inceleyin. SELinux engeli varsa `vk-bridge` yedek yoluna geçin (`D30`).
- **Nasıl doğrulanır:** Misafir içinde `vulkaninfo --summary` çalıştırıp `PanVK-G720`
  veya `Turnip Adreno (TM) 740` çıktısını görün.
- **Kanıt:** `ai.md` (`D28`, `D30`, `R1`, `R56`, `T145`, `T171`), `docs/research/turnip-tablet.md`

### `vulkaninfo` veya OpenGL uygulamaları yazılımsal `llvmpipe` / `swiftshader` yoluna düşüyor

- **Neden:** `VK_ICD_FILENAMES` eksik bir bildirim dosyasına bakıyordur (veya
  kullanıcının Ayarlar'dan seçtiği sürücü reddedilmiştir) ya da `MESA_LOADER_DRIVER_OVERRIDE=zink`
  ile `GALLIUM_DRIVER=zink` tanımlı değildir. DRM düğümü olmayan `proot` içinde
  standart Mesa `kopper` da LodOS yamaları olmadan açılmaz (`R25`).
- **Çözüm:** `VK_ICD_FILENAMES` yolunun geçerli bir `aarch64` ICD `.json` dosyasına
  ve `libvulkan_panfrost.so` / `libvulkan_freedreno.so` kitaplığına işaret ettiğini
  doğrulayın, `MESA_LOADER_DRIVER_OVERRIDE=zink` tanımlayın ve `llvmpipe` kurmayın (`D22`).
- **Nasıl doğrulanır:** `glxinfo` veya `glesprobe` çıktısında `llvmpipe` yerine
  `zink Vulkan` göründüğünü doğrulayın.
- **Kanıt:** `ai.md` (`D22`, `R25`, `T067`, `T151`, `T171`, `T185`), `patches/mesa/README.md`

### Ekran döndürüldüğünde Ayarlar'da seçilen PanVK sürücü dosyası kayboluyor

- **Neden:** İlk `SettingsActivity` uygulamasında seçilen SAF kitaplık URI'si
  yapılandırma değişikliği sırasında korunan geçici alan dışında tutuluyordu (`T185`).
- **Çözüm:** `T187` ile bekleyen kitaplık seçimi `onSaveInstanceState` içinde
  saklanır. Güncel APK sürümünü derleyip kurun.
- **Nasıl doğrulanır:** Ayarlar'dan `libvulkan_panfrost.so` seçin, ekranı çevirin
  ve ardından `panfrost_icd.aarch64.json` dosyasını seçerek içe aktarmayı tamamlayın.
- **Kanıt:** `ai.md` (`T185`, `T187`)

### Mali üzerinde `vkGetMemoryFdKHR(DMA_BUF)` `fd=-1` veriyor veya PanVK `ENOMEM` döndürüyor

- **Neden:** MediaTek Mali sürücüsü `DMA_BUF` desteğini **yalnızca içe aktarma**
  olarak sunar (`vkGetMemoryFdKHR` `VK_SUCCESS` döndürürken `fd = -1` verir) ve
  MediaTek `gralloc` `native_handle_t->data[0]` konumuna `anon_inode:gralloc_extra`,
  gerçek `dma-buf` tanımlayıcısını ise `data[1]` konumuna koyar (`R11`, `docs/research/ahb-dmabuf.md`).
- **Çözüm:** Paylaşılacak tamponları konak tarafında `AHardwareBuffer` olarak ayırın,
  `data[0]` varsayımı yerine `0..numFds` aralığındaki tüm tanımlayıcıları tarayın ve
  gerçek `dma-buf` fd'sini misafire aktarın (`docs/research/guest-dmabuf-import.md`).
- **Nasıl doğrulanır:** Cihazda `tools/ahbprobe` çalıştırıp `native_handle` dizinlerini
  kontrol edin.
- **Kanıt:** `ai.md` (`R11`, `T009`), `docs/research/ahb-dmabuf.md`, `docs/research/guest-dmabuf-import.md`

### DXVK veya `vkd3d-proton` Mali-G720 (`PanVK`) üzerinde başlatılamıyor

- **Neden:** `tools/vk-gap.py` ölçümü PanVK (`PAN_ARCH == 12`) üzerinde DXVK
  2.7.1 için gereken 6 çekirdek özelliğin (`textureCompressionBC`, `fillModeNonSolid`,
  `multiViewport`, `shaderClipDistance`, `shaderCullDistance`, varsayılan kapalı
  `geometryShader`) ve `vkd3d-proton` için 2 özelliğin (`VK_EXT_transform_feedback`,
  `robustImageAccess2`) eksik olduğunu gösterir.
- **Çözüm:** Anlık DXVK testleri için Adreno/Turnip tableti hedefleyin (`docs/research/hades-path.md`)
  veya Mali için compute BCn dönüştürme ve NIR indirme yol haritasını izleyin
  (`docs/research/panvk-missing-features-plan.md`).
- **Nasıl doğrulanır:** `python3 -I tools/vk-gap.py docs/research/panvk-features-g720.json data/vk-requirements/dxvk-2.7.1.json`.
- **Kanıt:** `docs/research/panvk-dxvk-gap.md`, `docs/research/panvk-missing-features-plan.md`, `tools/vk-gap.py`

### Özel Vulkan katmanlarında veya `vk-bridge` ICD yüklemesinde çökme oluyor

- **Neden:** Doğrudan `dlopen` ICD yükleyicileri `vk_icdGetInstanceProcAddr` ve
  dağıtım tablosu sihirli başlığını bekler (`R12`). Ayrıca katman kodunun `gdpa`
  yerine genel `vk*` sembollerini çağırması özyinelemeye/çökmeye yol açar (`D25`,
  `T078`), Android katmanları ise özel `libcutils` bağlayamaz (`T014`).
- **Çözüm:** Katmandaki tüm Vulkan çağrılarını `gdpa` dağıtım tablolarından geçirin
  (`D25`), `vk_icdGetInstanceProcAddr` sembolünü dışa aktarın ve NDK/libc uyumlu
  özellik katmanı kullanın (`T014`).
- **Nasıl doğrulanır:** `bash scripts/selftest.sh` (`vk-bridge-transport`, `lodos-fg-flow`, `ahb_wsi_proto`).
- **Kanıt:** `ai.md` (`D25`, `D27`, `R12`, `T014`, `T078`), `native/lodos-fg/README.md`

---

## Girdi, Klavye ve Ses

### Ekran klavyesi otomatik açılmıyor veya Türkçe harfler (`ğüşıöçİ`) yazılmıyor

- **Neden:** `LODOS_OSK=squeekboard` kullanırken GTK/Firefox/Chromium yalnızca
  `GDK_BACKEND=wayland` ve `--enable-wayland-ime` ile `text-input-v3` odağı bildirir
  (`ai.md` satır 287). Android klavyesi (`LODOS_IME=1`) kullanırken ise `lodos-ime`
  hizmetinin ham tuş kodları yerine `zwp_virtual_keyboard` üzerinden UTF-8 metin
  göndermesi gerekir (`D29`, `T148`, `T154`, `T160`).
- **Çözüm:** Ayarlar'dan klavye kipini (`squeekboard` / Android IME) ve düzenini
  (`XKB_DEFAULT_LAYOUT=tr`, `T158`) kontrol edin, `lodos-ime` ikilisinin misafirde
  bağlı olduğundan ve ayrı bir `proot` oturumu açılmadığından emin olun (`R59`).
- **Nasıl doğrulanır:** `lodos-ime` Türkçe metin E2E testini çalıştırın veya
  `docs/research/keyboard.md` adımlarını izleyin.
- **Kanıt:** `ai.md` (`D29`, `T147`, `T148`, `T154`–`T160`), `docs/research/keyboard.md`

### Fiziksel/dokunmatik `0–9` rakamları veya `Alt` / `Sol Shift` tuşları yanlış işleniyor

- **Neden:** `native/lodos-wl/src/input_map.rs` Android `KEYCODE_0..9` (`7..=16`)
  kodlarını evdev `2..=11` aralığına doğrusal eşleyerek tüm rakamları `+1` kaydırır;
  ayrıca `57..=58` (`Alt`) kodlarını `KEY_LEFTSHIFT` (`42`), `59` (`Sol Shift`)
  kodunu ise `KEY_RIGHTSHIFT` (`54`) olarak gönderir. Fiziksel Türkçe OEM noktalama
  tuşları (`71..=76`) da `None` döndürür.
- **Çözüm:** Bu davranışlar `T241` kapsamında `#[ignore = "bug: ..."]` testleri
  olarak belgelendi; kalıcı düzeltme gelene kadar Türkçe metin girişinde Android
  IME yolunu (`LODOS_IME=1`) kullanın.
- **Nasıl doğrulanır:** `docs/research/lodos-wl-test-findings.md` belgesini inceleyin
  ve `rustc --test native/lodos-wl/src/input_map.rs` çalıştırın.
- **Kanıt:** `native/lodos-wl/src/input_map.rs`, `docs/research/lodos-wl-test-findings.md`

### Linux uygulamalarından hiç ses gelmiyor

- **Neden:** Misafir PulseAudio `module-pipe-sink` akışı konak tarafındaki
  `lodos-audio` / `AudioBridge` (`GuestSessionService`) hizmetine ulaşamıyordur ya da
  `lodos-audio-relay` / `socat` sonlanmıştır (`D19`, `R24`, `T049`, `T054`, `T061`).
- **Çözüm:** APK içinde `liblodos_audio_relay.so` paketlendiğini ve `audio-start.sh`
  betiğinin `socat` yerine röleyi başlattığını, ayrıca ön plan `GuestSessionService`
  bildiriminin açık olduğunu doğrulayın.
- **Nasıl doğrulanır:** Misafirden `aplay` / `paplay` ile `440 Hz` test sesi
  çalın ve `dumpsys media.audio_flinger` çıktısında etkin ses akışını görün.
- **Kanıt:** `ai.md` (`D19`, `R24`, `T049`, `T054`, `T061`, `T087`), `docs/research/S5-audio.md`

---

## `proot`, `box64`, Hangover / Wine ve Oturum Yaşam Döngüsü

### `apt`, masaüstü açılışı veya çoklu dosya işlemleri `proot` altında çok yavaş

- **Neden:** `proot`, yol sistem çağrılarını `ptrace` ile yakaladığından `stat` /
  `open` yoğun işlerde yerel Linux'a göre ~3–10 kat gecikme ekler (`2,285` ns vs
  `17,109` ns ölçümü `docs/research/zero-copy-display.md`).
- **Çözüm:** 4–6 GB cihazlarda Hafif Kipi (`LiteMode.kt`) kullanın, ilk kurulum
  çıkartmasının yerel JNI `lodos-rootfs` ile çalışmasını sağlayın (`199s` yerine `1.95s`
  `T026`) ve gereksiz alt kabuk başlatmaktan kaçının. Uzun vadede `tawcroot` (`seccomp`
  + `SIGSYS`) `stat` maliyetini ~7.5 kat azaltır.
- **Nasıl doğrulanır:** `docs/research/tawcroot.md` içindeki `true200` karşılaştırma
  sonuçlarını inceleyin.
- **Kanıt:** `ai.md` (`D4`, `T026`, `T176`, `T179`), `docs/research/tawcroot.md`, `docs/research/zero-copy-display.md`

### İkinci bir `proot` kabuğundan açılan grafik uygulaması çalışan Phosh oturumuna bağlanamıyor

- **Neden:** Ayrı başlatılan `proot` örnekleri oturumun D-Bus/Wayland soketlerini ve
  `GSETTINGS_BACKEND=memory` durumunu `lodos-init` olmadan paylaşamaz (`R59`).
- **Çözüm:** Grafik uygulamalarını `lodos-init` birimi olarak veya doğrudan açık
  masaüstü (`foot` / uygulama başlatıcı) içinden çalıştırıp `XDG_RUNTIME_DIR` ve
  `WAYLAND_DISPLAY` ortam değişkenlerini koruyun.
- **Nasıl doğrulanır:** `foot` içinden `env` çıktısını ve `ctl` `toplevels` sayısını
  denetleyin.
- **Kanıt:** `ai.md` (`R59`, `T045`, `T050`)

### `box64` `program break not found` / 39-bit VA uyarısı veriyor veya `stdout` çıktısı kayboluyor

- **Neden:** `proot` (`libproot-loader.so`) altında `/proc/self/maps` içinde çekirdek
  `[heap]` bölgesi bulunmaz, Android 15 ARM64 çekirdekleri 39-bit sanal adres alanı
  sunar ve `BOX64_LOG>=1` `stdout` akışını bayt kipli yaparak `wprintf` kullanan
  programların çıktısını bozar (`T024`). Ayrıca root olmayan `proot` ortamında `binfmt_misc` çalışmaz.
- **Çözüm:** `x86_64` programlarını her zaman açıkça `box64 <ikili>` biçiminde
  çalıştırın, `BOX64_LOG=0` ve `BOX64_NOBANNER=1` ayarlayın; çok iş parçacıklı
  oyunlarda `BOX64_DYNAREC_STRONGMEM=1` ekleyin.
- **Nasıl doğrulanır:** `BOX64_LOG=0 BOX64_NOBANNER=1 box64 /opt/x64root/usr/bin/hello`
  komutunu `docs/research/S4-box64.md` rehberine göre test edin.
- **Kanıt:** `ai.md` (`T024`), `docs/research/S4-box64.md`, `scripts/guest-box64.sh`

### Wine `wineboot` Mono indirirken takılıyor veya `proot` içinde çöküyor (`esync` / `.wcp`)

- **Neden:** Winlator/GameNative kaynaklı Bionic `.wcp` Proton paketleri Debian
  glibc ortamında ABI uyumsuzluğu nedeniyle çalışmaz (`D33`, `T194`), Hangover'da
  otomatik `wine-mono` indirmesi takılabilir ve `proot` içinde `fsync`/`ntsync`
  aygıt düğümleri yoktur (`S4-wine.md`).
- **Çözüm:** Yalnızca glibc hedefli `hangover_11.16_debian13_trixie_arm64.tar`
  (`scripts/fetch-hangover.sh`) veya Kron4ek `amd64-wow64` kullanın; ön eki
  `WINEDEBUG=wininet wine wineboot -u` ile başlatın, `/dev/shm` alanını `--sysvipc`
  ile yazılabilir tutun ve önce `WINEESYNC=0` deneyin.
- **Nasıl doğrulanır:** `bash scripts/guest-hangover-dxvk.sh` (`DRY_RUN` / ön ek kurulumu).
- **Kanıt:** `ai.md` (`D33`, `T194`, `T195`, `T199`), `docs/research/S4-wine.md`, `docs/research/S4-wine-prebuilt.md`

### `systemd` servisleri, `docker` / `flatpak` / `snap` veya çekirdek anti-cheat çalışmıyor

- **Neden:** Root yetkisiz `proot` ortamının aşılamayan çekirdek sınırları (`ai.md`
  `HARD LIMITS`): PID1 ad alanları (`userns`) yoktur, `cgroup2` salt okunurdur ve
  çekirdek modülü yüklenemez. `elogind` de `proot` altında zararsız `Inhibit FileNotFound`
  uyarısı üretir (`T021`).
- **Çözüm:** `systemd` yerine LodOS'un `native/lodos-init` + `systemctl` katmanını
  (`D3`, `T031`) ve standart `dbus` + `elogind` ikilisini kullanın; uygulamaları
  Flatpak/Snap/Docker yerine yerel `.deb` veya açılmış `AppImage` olarak kurun.
- **Nasıl doğrulanır:** `scripts/pc-guest-init.sh` ile `lodos-init` açılışında
  ölümcül `dbus` hatası olmadığını doğrulayın.
- **Kanıt:** `ai.md` (`D3`, `HARD LIMITS`, `R15`, `T021`, `T025`, `T031`)

---

## Android Sistem Kısıtları, Depolama, Kurulum ve Geliştirme Araçları

### Arka plandaki Linux işlemleri bir süre sonra sessizce sonlandırılıyor (Android 12+)

- **Neden:** Android'in **Phantom Process Killer** mekanizması ~32 alt işlemi
  aşan arka plan süreç ağaçlarını kapatır (`R6`, `T072`); ayrıca üretici pil
  tasarrufu `GuestSessionService` hizmetini durdurabilir.
- **Çözüm:** LodOS ilk kurulum rehberini (`OnboardingChecks.kt`) tamamlayın: pil
  optimizasyonunu kaldırın ("Kısıtlama yok") ve Android 14+ üzerinde Geliştirici
  seçeneklerinden **Alt işlem kısıtlamalarını devre dışı bırak** ayarını açın
  (veya ADB ile `settings put global settings_enable_monitor_phantom_procs 0`).
- **Nasıl doğrulanır:** LodOS başlangıç rehberini yeniden açıp "Ek bir arka plan
  kısıtlaması algılanmadı" (`onboarding_all_clear`) mesajını görün.
- **Kanıt:** `ai.md` (`R6`, `T072`, satır 339), `android/app/src/main/res/values-tr/strings.xml`, `docs/FAQ.tr.md`

### Xiaomi / POCO / Redmi (`MIUI` / `HyperOS`) ilk ADB kurulumunu veya oturumu engelliyor

- **Neden:** HyperOS GuardProvider ilk `adb install` işlemini engelleyebilir (`R7`)
  ve MIUI pil/güvenlik yöneticisi Otomatik başlatma verilmemiş uzun oturumları sonlandırır.
- **Çözüm:** İlk APK kurulumunu cihaz ekranından elle yapın (sonraki ADB güncellemeleri
  izinli çalışır); Güvenlik ve Pil ayarlarından LodOS için **Otomatik başlatma** ve
  **Kısıtlama yok** seçeneklerini açın (`onboarding_oem_detail`).
- **Nasıl doğrulanır:** Ekran kapalıyken `GuestSessionService` oturumunun 10+ dakika
  kesintisiz sürdüğünü kontrol edin.
- **Kanıt:** `ai.md` (`R7`, `T002`, `T072`), `android/app/src/main/res/values-tr/strings.xml`

### Kök dosya sistemi (rootfs) indirmesi başarısız oluyor veya "Yeterli alan yok" hatası veriyor

- **Neden:** Yukarı akış LXC rootfs bağlantıları ~3 günde bir yenilenir (`R9`),
  sürüm öncesi bildirimde yer tutucu adresler olabilir (`R28`) ve `RootfsSpace.kt`
  sıkıştırılmış arşivin `4x` katı boş iç depolama alanı zorunlu kılar (`T079`).
- **Çözüm:** Önbelleği ve uygulama depolamasını temizleyerek arşivin en az 4 katı
  boş yer açın (~560 MB+ ve kurulacak paketler için ek alan) ya da **Hafif Kip**
  (`~76.5 MB` arşiv, `T100`, `T102`) seçin; yerelde `scripts/make-rootfs-release.sh`
  kullanın.
- **Nasıl doğrulanır:** Cihazda `df -h /data` çıktısını ve `RootfsSpace` JVM testlerini
  çalıştırın.
- **Kanıt:** `ai.md` (`R9`, `R28`, `T060`, `T079`, `T100`, `T102`), `docs/research/P1-rootfs-release.md`

### Android 16+ tablet hata ayıklama APK'sında "16 KB uyumlu değil" uyarısı gösteriyor

- **Neden:** Android 16 cihazlar `jniLibs` içindeki herhangi bir `.so` kitabında
  `0x4000` (`16 KB`) ELF `PT_LOAD` hizalaması yoksa uyarı gösterir (`ai.md` satır 338, `T140`).
- **Çözüm:** Tüm C/Rust/Termux yerel kütüphanelerini `-Wl,-z,max-page-size=16384`
  (`android/app/build.gradle.kts`) bayrağıyla derleyin ve `zipalign -P 16` uygulayın.
- **Nasıl doğrulanır:** APK içindeki her `.so` dosyası için `readelf -l <lib>.so`
  çıktısında `Align 0x4000` değerini kontrol edin.
- **Kanıt:** `ai.md` (`T140`, satır 338), `android/app/build.gradle.kts`

### `shell` kullanıcı kimliğiyle ADB testleri `AF_UNIX` soketi açarken `EACCES` alıyor

- **Neden:** SELinux, `/data/local/tmp` altında `shell` (`uid 2000`) süreçlerinin
  dosya sistemi `AF_UNIX` soketi bağlamasını engeller (`R13`, `T013`); uygulama
  kimliği (`untrusted_app`) ise `<filesDir>/run` altında serbestçe bağlar (`T017`).
- **Çözüm:** Gerçek APK soketlerini `<filesDir>/run` içinde tutun, `adb shell`
  denemelerinde `@` önekli soyut soketler (`LODOS_WL_CTL=@...`, `native/unix2abstract`)
  ve `adb forward localabstract:...` kullanın (`D15`).
- **Nasıl doğrulanır:** `native/lodos-wl/src/ctl.rs` soyut soket kodunu ve `T017`
  notlarını inceleyin.
- **Kanıt:** `ai.md` (`D15`, `R13`, `T013`, `T017`), `native/lodos-wl/src/ctl.rs`

### Türkçe yerel ayar (`tr_TR.UTF-8`) `[A-Za-z]` ifadelerini, derlemeyi veya metin kaynaklarını bozuyor

- **Neden:** Türkçe büyük/küçük harf kurallarında `i` -> `İ` ve `I` -> `ı` dönüşümü
  kabuk/grep/kabul betiklerindeki `[A-Za-z]` aralıklarını bozar (`D14`, `R66`).
  Ayrıca `values-tr/strings.xml` içindeki kaçışsız `'` kesme işaretleri veya uyumsuz
  `%1$s`/`%1$d%%` yer tutucuları Android kaynak derlemesini ve `String.format` çağrısını
  çökertir.
- **Çözüm:** Derleme ve kabul betiklerini daima `export LC_ALL=C.UTF-8` (veya `C`)
  ile çalıştırın; Android çeviri dosyalarını `python3 -I tools/check-strings.py android/app/src/main/res`
  ile doğrulayın.
- **Nasıl doğrulanır:** `python3 -I tools/check-strings.py android/app/src/main/res` -> `missing=0 errors=0`.
- **Kanıt:** `ai.md` (`D14`, `R66`, `T012`), `tools/check-strings.py`, `android/app/src/main/res/values-tr/strings.xml`

### Misafir `elogind` `proot` içinde `Inhibit FileNotFound` veya sıfır oturum uyarısı yazıyor

- **Neden:** Root yetkisiz `proot`, salt okunur bir `cgroup2` ağacı sunduğundan
  `elogind` / `polkit` cgroup tabanlı oturum açamaz (`R15`, `T021`).
- **Çözüm:** Zararsızdır ve güvenle yok sayılabilir (`T025`): `dbus` sistem yolu
  ve Phosh masaüstü `elogind` oturum kaydı olmadan sorunsuz çalışır.
- **Nasıl doğrulanır:** Misafir masaüstü açılışında `dbus-daemon` sürecinin ayakta
  kaldığını kontrol edin.
- **Kanıt:** `ai.md` (`R15`, `T021`, `T025`)
