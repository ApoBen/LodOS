# Telefon performans eşitliği: LodOS / Winlator / GameHub

Amaç, aynı POCO X7 Pro üzerinde aynı çözünürlük ve iş yükünü karşılaştırmaktır. `scripts/phone-bench.sh`, `phone-gpu-client.sh` ile aynı biçimde geçici, benzersiz Wayland/phoc oturumu açar; Plan B `MESA_VK_WSI_DEBUG=sw` + Zink/PanVK + pixman yolunu kullanır, üç koşu sonunda yalnız başlattığı süreçleri kapatır ve uygulama tercihlerini değiştirmez. GL tarafı 1280×720'de `build`, `texture` ve `shading` sahnelerini üç kez çalıştırır; vkmark varsayılan sahne setini kullanır. Her testte ortadaki puan raporlanır. Pil %20'nin altındaysa betik çalışmayı durdurur, pil ve `dumpsys thermalservice` durumu çıktıya eklenir. Sonuçlar uygulama sürümü, sürücü ve test tarihiyle birlikte saklanmalıdır.

| Test | LodOS | Winlator | GameHub | Android-native |
|---|---|---|---|---|
| glmark2 (build + texture + shading, 1280×720) | `scripts/phone-bench.sh` çıktısı `GLMARK2=` | user | user | user |
| vkmark (varsayılan sahneler, 1280×720) | `scripts/phone-bench.sh` çıktısı `VKMARK=` | user | user | user |
| Windows-path (Superposition Basic, 720p Custom) | Şu an çalıştırılamıyor; aşağıya bakın | user | user | user |

`glmark2` resmi deposu ve `vkmark` resmi projesi Linux odaklıdır; ikisi de Winlator/GameHub'a kurulabilen resmi Windows ikilisi yayımlamıyor. Bu nedenle Linux guest puanlarını Windows benchmark puanlarıyla doğrudan karşılaştırmayın. Windows-path satırı, üç Windows ortamının aynı Windows benchmark'ını çalıştırabilmesi için ayrı bir karşılaştırmadır.

## Kullanıcı için Winlator/GameHub adımları

1. Aynı POCO X7 Pro'da Winlator ve GameHub sürüm numarasını, kullanılan container/runner, DXVK veya WineD3D seçimini ve çözünürlüğü not edin. Telefon pilini tercihen %50 üstünde tutun; testi iki uygulamada da aynı pil/şarj koşulunda başlatın. Her uygulamayı sırayla ölçün, arka plan yükünü kapatın ve her koşuda termal durumun soğumasını bekleyin.
2. [UNIGINE Superposition resmi sayfasından](https://benchmark.unigine.com/superposition?lang=en) ücretsiz **Basic** sürümünü Windows container'ına indirin. Bu, Windows için resmi olarak sunulan ortak iş yüküdür; glmark2/vkmark ile aynı benchmark değildir.
3. Launcher'da **Custom** seçin; çözünürlüğü **1280×720**, API/renderer seçenekleri varsa aynı seçeneği (DX11), kaliteyi **Low**, fullscreen'i kapalı bırakın. Ayar aynı olmalı; varsa render scale'i 100% yapın. Uygulamanın kendi ölçeklendirme/FSR seçeneklerini kapatın.
4. Her uygulamada testi üç kere çalıştırın. Her koşunun **Score**, ortalama FPS, minimum FPS ve maksimum FPS değerlerini, sürücü/runner ayarını ve sıcaklık durumunu kaydedin. Ortadaki Score'u tabloya girin; puanları birbirine kıyaslarken Superposition sonuçlarını yalnızca aynı preset ve API ile karşılaştırın.
5. glmark2/vkmark için resmi Windows indirme/build paketi bulunmadığından bu adımlarla bu testleri Windows katmanında çalıştırmaya çalışmayın. Ortak Windows-path sonucu almak için yalnızca Superposition satırını doldurun. Android-native hücrelerine kullanıcı aynı cihazda native uygulama ile ölçüm yaparsa veri ekleyebilir.

UNIGINE'in [resmi kullanım kılavuzu](https://benchmark.unigine.com/docs/superposition/Superposition_Benchmark_User_Manual.pdf) benchmark ayarlarını ve sonuç ekranındaki Score/FPS ölçülerini açıklar. Uygulama sürümleri aynı değilse sonuçları ayrı kaydedin.

## LodOS Windows path

Box64 ve Wine/Hangover kaynakları ile Windows ikililerini çalıştırma yolu araştırıldı; T290 yalnızca Wine'ın Android executable mapping düzeltme yamasını ekledi, T196 ise tablet üzerinde tamamlanmamış Wine smoke testidir. Telefonda doğrulanmış bir Wine + Windows benchmark uçtan uca yolu yok. Superposition'ı LodOS'ta çalıştırmak için en azından telefon guest'inde çalışan Wine/Box64 veya ARM64EC runtime, Windows benchmark ikilisi, Windows grafik API'sinden LodOS'un Vulkan/OpenGL yoluna çalışan çeviri ve Mali sürücüsüyle uyum doğrulaması gerekiyor. T290 yaması tek başına bu bileşenleri sağlamaz; bu yüzden Windows-path için LodOS hücresi şimdilik çalıştırılamıyor.

Üç sahneli kısa GL seti, tam varsayılan sahne seti çok uzun sürdüğü için seçilmiştir: `glmark2-es2-wayland --fullscreen -s 1280x720 -b build -b texture -b shading`. Bu sonuçlar varsayılan tam sahne setiyle karşılaştırılmamalı; kullanılan sahne seti ölçüm notuna yazılmalıdır.

## Kaynaklar

- [glmark2 resmi upstream deposu](https://github.com/glmark2/glmark2) (Linux OpenGL/OpenGL ES benchmark)
- [vkmark resmi upstream deposu](https://github.com/vkmark/vkmark) (Vulkan benchmark)
- [UNIGINE Superposition resmi indirme sayfası](https://benchmark.unigine.com/superposition?lang=en)
- Yerel durum: `orch/tasks/T289.md`, `orch/tasks/T290.md`, `orch/tasks/parked/T196.md`, `docs/research/S4-wine.md`
