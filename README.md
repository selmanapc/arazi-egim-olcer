# Arazi Eğim 3B - Flutter Mobil Uygulaması

Bu tek ZIP arşivi, sahada GPS ve barometre/irtifa verilerinden 3 boyutlu eğim haritası çıkaran Flutter Android projesini içerir.

## Telefonda Kurulum (APK Derleme)

1. Bilgisayarınızda **Flutter SDK** kurulu olsun ve Android telefonunuzda **USB Hata Ayıklama (USB Debugging)** açık olsun.
2. ZIP dosyasını çıkarın ve klasör içinde terminali açın:
   ```bash
   flutter pub get
   flutter build apk --release
   ```
3. Oluşan APK dosyasını telefonunuza aktarın ve kurun:
   `build/app/outputs/flutter-apk/app-release.apk`
   *(Telefon kablo ile bağlıysa doğrudan `flutter install` komutuyla da kurabilirsiniz.)*
