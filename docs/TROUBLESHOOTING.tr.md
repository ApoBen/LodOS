# Sorun Giderme

> [English (TROUBLESHOOTING.md)](TROUBLESHOOTING.md) · [SSS](FAQ.tr.md) · [Cihazlar](DEVICES.md)

## Kurulum indirme hatasıyla duruyor
Bağlantıyı denetleyip yeniden deneyin; yarım kalan indirme sürer. "404", sürüm dosyaları yok demektir: kendi derlediğiniz APK, o sürüm yayımlanmadan bunları indiremez.

## "Yeterli alan yok"
Kurulum ekranı ne kadar gerektiğini söyler. O kadar yer açın ya da daha küçük sürümü seçin.

## Masaüstü kendiliğinden kapanıyor
Android durdurmuştur. Geliştirici seçeneklerinde alt süreç kısıtlamasını kapatın, LodOS'u pil kısıtlamasının dışında tutun, Xiaomi telefonlarda otomatik başlatmaya izin verin. LodOS'ta bunu anlatan bir ekran var.

## Ekran siyah ya da donuk kalıyor
LodOS'u Android'in son uygulamalar ekranından kapatıp yeniden açın. Yinelenirse hata bildirimi gönderin ve hemen öncesinde ne yaptığınızı yazın.

## Bir Linux programı açılmıyor
- Blender ve Audacity henüz çalışmıyor.
- Bazı programlar X11 OpenGL ister, o yok; uyarı verip yazılımla çizebilir ya da kapanabilirler.
- İletiyi görmek için uçbirimden başlatın.

## Bir Windows oyunu açılmıyor ya da yavaş
[OYUNLAR.md](OYUNLAR.md)'ye bakın. Steam'in kendi kopya korumasını kullanan ve hile korumalı oyunlar açılmaz. Oyun ayarlarından çözünürlüğü düşürmeyi deneyin.

## Mağaza, uygulamadan çok daha fazlasını indiriyor
İlk mağaza uygulaması gereken ortak tabanı da indirir, yaklaşık 700 MB.

## Mikrofondan ses yok
Android izni, bir Linux programı ilk kayıt yaptığında sorar. Reddettiyseniz LodOS'un Android ayarlarından izin verin.

## Hâlâ çözülmediyse
Uygulamadaki **Hata bildirimi**'ni kullanın, dosyayı gözden geçirip bir issue'ya ekleyin.
