# Catatan Danus

Aplikasi pencatatan penjualan dan pengeluaran danus, dibuat dengan Flutter dan Firebase.

## Fitur
- Masuk dengan nama (login anonim)
- Catat penjualan dan pengeluaran
- Ubah dan hapus transaksi
- Riwayat dengan filter tanggal
- Tambah dan hapus produk

## Persiapan
- Flutter SDK (cek dengan `flutter doctor`)
- HP Android (USB debugging aktif), emulator, atau Chrome
- Koneksi internet

## Cara Menjalankan
```bash
git clone https://github.com/maelindasafira/Danus-Vol-6.git
cd Danus-Vol-6
flutter pub get
flutter devices
flutter run
```

Untuk mencoba di browser: `flutter run -d chrome`

## Setup Firebase (jika memakai project baru)
1. Buat project di Firebase Console.
2. Aktifkan **Authentication > Anonymous**.
3. Buat **Firestore Database** dan pasang Rules.
4. Jalankan `flutterfire configure`.

## Membuat APK
```bash
flutter build apk --release
```
Hasilnya ada di `build/app/outputs/flutter-apk/app-release.apk`.

## Skenario Testing
1. Masuk dengan nama.
2. Tambah produk.
3. Catat penjualan, lalu cek totalnya di Beranda.
4. Catat pengeluaran, lalu cek "Sisa hari ini".
5. Ubah dan hapus transaksi.
6. Filter tanggal di Riwayat.