# Panduan pemasangan Couzee

Semua langkah di bawah gratis dan bisa dikerjakan dari laptop Windows.
Kerjakan sekali saja, urut dari atas. Perkiraan waktu: 1–2 jam.

Yang dibutuhkan: akun Google, akun GitHub (repo `couzee` ini), akun Cloudflare
(gratis), laptop Windows, kabel USB iPhone, dan Apple ID (dipakai di SideStore saja).

---

## 1. Firebase (sinyal panggilan + dering tablet)

1. Buka <https://console.firebase.google.com> → **Add project** → nama `couzee`.
   Google Analytics boleh dimatikan. Pastikan paketnya **Spark (gratis)**;
   jangan pernah menekan "Upgrade".
2. **Build → Authentication → Get started → Sign-in method → Anonymous → Enable.**
3. **Build → Firestore Database → Create database** → pilih lokasi
   `asia-southeast2 (Jakarta)` → mode **production**.
4. Di Firestore, tab **Rules**: hapus semua isinya, tempel isi file
   [`firebase/firestore.rules`](firebase/firestore.rules), lalu **Publish**.
5. **Project settings (ikon gerigi) → General → Your apps:**
   - Tambah aplikasi **Android** dengan package name `id.couzee.couzee`.
     File `google-services.json` tidak perlu diunduh.
   - Tambah aplikasi **iOS** dengan bundle ID `id.couzee.couzee`.
     File `GoogleService-Info.plist` tidak perlu diunduh.
6. Catat lima nilai ini (ada di Project settings → General):
   - **Web API Key** → `COUZEE_FB_API_KEY`
   - **Project ID** → `COUZEE_FB_PROJECT_ID`
   - **Project number** (tab Cloud Messaging: *Sender ID*) → `COUZEE_FB_SENDER_ID`
   - **App ID** aplikasi Android → `COUZEE_FB_ANDROID_APP_ID`
   - **App ID** aplikasi iOS → `COUZEE_FB_IOS_APP_ID`
7. **Project settings → Service accounts → Generate new private key.**
   Sebuah file JSON terunduh. Ini **rahasia**: jangan diunggah ke GitHub.
   Dipakai di langkah 3, lalu hapus dari laptop.

## 2. Cloudflare TURN (opsional, dilewati dulu)

Cloudflare meminta kartu untuk mengaktifkan Realtime walau tagihannya $0, jadi
langkah ini **dilewati dulu**. Panggilan memakai STUN gratis Google, biasanya
lancar di Wi-Fi rumah. Aktifkan nanti hanya jika panggilan sering gagal tersambung.


1. Daftar/masuk di <https://dash.cloudflare.com> (paket Free).
2. Menu **Realtime → TURN Server → Create** → beri nama `couzee`.
3. Catat **Turn Token ID** dan **API Token** yang muncul (API Token hanya
   ditampilkan sekali).

Kuota gratis 1.000 GB per bulan. Panggilan Couzee biasanya langsung antar-perangkat
di Wi-Fi rumah; TURN hanya dipakai jika jaringan memblokir sambungan langsung.

## 3. Cloudflare Worker (dering tablet + kredensial TURN)

1. Di dasbor Cloudflare: **Compute (Workers) → Create → Hello World** →
   nama `couzee` → **Deploy**.
2. **Edit code**: hapus semua isi, tempel isi [`worker/src/index.js`](worker/src/index.js),
   lalu **Deploy**.
3. Kembali ke Worker → **Settings → Variables and Secrets → Add**:

   | Jenis | Nama | Isi |
   | --- | --- | --- |
   | Text | `FIREBASE_PROJECT_ID` | Project ID dari langkah 1.6 |
   | Secret | `FCM_SERVICE_ACCOUNT` | seluruh isi file JSON dari langkah 1.7 |

   Jika suatu saat TURN diaktifkan, tambahkan juga `TURN_KEY_ID` (Text) dan
   `TURN_KEY_API_TOKEN` (Secret) dari langkah 2.

4. Catat alamat Worker, misalnya `https://couzee.namamu.workers.dev`
   → `COUZEE_WORKER_URL`.

Paket gratis Workers: 100.000 permintaan per hari. Couzee memakai beberapa
permintaan per panggilan.

## 4. Kunci tanda tangan APK

File `kunci-apk-rahasia.txt` sudah dibuatkan dan dikirim di thread Couzee.
Isinya dipakai di langkah 5. Setelah selesai, simpan cadangannya di tempat aman
(misalnya pengelola sandi) lalu hapus file aslinya. Kunci yang sama membuat APK
versi baru bisa dipasang di atas versi lama tanpa menghapus data.

## 5. GitHub Secrets (total 5)

Di repo `couzee`: **Settings → Secrets and variables → Actions → New repository secret.**
Untuk setiap secret: isi **Name** dan **Secret**, klik **Add secret**, lalu klik
**New repository secret** lagi untuk secret berikutnya.

Nilai Firebase paling mudah diambil dari file `google-services.json`
(Firebase **Settings → General → Your apps → aplikasi Android → unduh**),
dibuka dengan Notepad.

| # | Name | Secret (isi) |
| --- | --- | --- |
| 1 | `COUZEE_DEFINES` | teks JSON di bawah |
| 2 | `ANDROID_KEYSTORE_BASE64` | teks panjang di bawah judul itu di `kunci-apk-rahasia.txt` |
| 3 | `ANDROID_KEYSTORE_PASSWORD` | baris di bawah judul itu di `kunci-apk-rahasia.txt` |
| 4 | `ANDROID_KEY_PASSWORD` | baris di bawah judul itu (sama dengan nomor 3) |
| 5 | `ANDROID_KEY_ALIAS` | `couzee` |

Isi `COUZEE_DEFINES` (ganti nilai `ISI_...`, jangan hapus tanda kutip dan koma):

```json
{
  "COUZEE_FB_API_KEY": "ISI_current_key (AIza...)",
  "COUZEE_FB_PROJECT_ID": "ISI_project_id",
  "COUZEE_FB_SENDER_ID": "ISI_project_number",
  "COUZEE_FB_ANDROID_APP_ID": "ISI_mobilesdk_app_id (1:...:android:...)",
  "COUZEE_FB_IOS_APP_ID": "ISI_App_ID_iOS (1:...:ios:...)",
  "COUZEE_WORKER_URL": "ISI_alamat_Worker (https://couzee.xxx.workers.dev)"
}
```

- `current_key`, `project_number`, `mobilesdk_app_id`, `project_id`: dari `google-services.json`.
- App ID iOS: Firebase **Settings → General → Your apps → aplikasi iOS**.
- Alamat Worker: dari langkah 3.

Setelah kelima secret tersimpan, hapus `google-services.json` dan
`kunci-apk-rahasia.txt` dari laptop (simpan cadangan kunci APK di tempat aman).

## 6. Build aplikasi

1. Repo → tab **Actions** → **Build Couzee** → **Run workflow**.
2. Tunggu ±20 menit. Jika berhasil, buka **Releases** (kanan halaman repo):
   ada `Couzee.apk` dan `Couzee.ipa`.

Repo publik membuat menit build GitHub Actions gratis tanpa batas.

## 7. Pasang di tablet Android (sepupu)

1. Di tablet, buka halaman **Releases** repo lewat browser, unduh `Couzee.apk`.
2. Buka file itu → izinkan "Instal aplikasi tidak dikenal" untuk browser → **Instal**.
3. Saat Couzee dibuka pertama kali, izinkan kamera, mikrofon, dan notifikasi.
4. Agar dering muncul di layar terkunci (Redmi/HyperOS):
   **Setelan → Aplikasi → Couzee →**
   - **Penghemat baterai → Tanpa batasan**
   - **Mulai otomatis → Aktif**
   - **Izin lainnya → Tampilkan di layar kunci** dan **Tampilkan jendela pop-up** → Izinkan.

### Memperbarui tablet

Saat ada build baru, beranda Couzee di tablet menampilkan pesan "Ada Couzee versi baru".
Ketuk pesan itu (atau tahan logo) → jawab soal orang tua → **Unduh build ...** → buka
`Couzee.apk` → **Perbarui**. Panggilan tetap bisa dipakai walau belum diperbarui.
Menu orang tua juga menampilkan nomor build kedua perangkat.

## 8. Pasang di iPhone (anak) dengan SideStore

Sekali saja di laptop:

1. iPhone: **Setelan → Privasi & Keamanan → Mode Pengembang → Aktif** (iPhone
   akan mulai ulang).
2. Laptop: pasang **iTunes** versi dari situs Apple (bukan Microsoft Store), lalu
   pasang **iloader** dari <https://github.com/nab138/iloader/releases>.
3. Sambungkan iPhone dengan kabel, ketuk **Percayai** di iPhone.
4. Buka iloader → masuk dengan **Apple ID** (hanya di iloader dan SideStore,
   tidak di Setelan iPhone) → **Install SideStore**. iloader juga memasang
   *pairing file* untuk SideStore.
5. iPhone: **Setelan → Umum → VPN & Manajemen Perangkat** → percayai Apple ID tersebut.
6. Pasang **LocalDevVPN** dari App Store (gratis); SideStore memakainya untuk
   menyegarkan aplikasi tanpa laptop.

Memasang Couzee:

7. Di iPhone buka **Releases** repo di Safari, unduh `Couzee.ipa`.
8. Buka SideStore → **My Apps → +** → pilih `Couzee.ipa`.
9. Saat Couzee dibuka pertama kali, izinkan kamera dan mikrofon.

Penting: aplikasi dari Apple ID gratis harus **disegarkan setiap 7 hari**.
SideStore melakukannya sendiri di latar (dengan LocalDevVPN aktif), atau buka
SideStore → **Refresh All** seminggu sekali.

## 9. Menghubungkan kedua perangkat

1. Di **iPhone**: pilih peran **Anak**, isi nama, tekan **Buat kode baru**,
   lalu **Simpan**. Pilih avatar atau foto.
2. Di **tablet**: pilih peran **Sepupu**, isi nama, ketik kode yang sama.
3. Kode pasangan berfungsi seperti kata sandi. Jangan dibagikan ke orang lain.
   Kode bisa dilihat lagi di menu orang tua (tekan lama logo Couzee).

## 10. Cara pakai (untuk anak)

- **Telepon**: tombol hijau besar. Tablet akan berdering walau aplikasinya tertutup.
  iPhone hanya bisa ditelepon saat Couzee terbuka (batasan Apple ID gratis).
- **Bagikan**: tampilkan layar game. Di iPhone, pilih **Couzee** di jendela
  rekam layar lalu **Mulai Siaran**, kemudian buka game.
  Di tablet, sentuh **Mulai** di jendela izin, lalu **Buka Roblox**. Seluruh
  layar otomatis dibagikan. Untuk selesai, sentuh gelembung wajah untuk kembali
  ke Couzee, lalu **Berhenti berbagi**.
- **Sembunyi**: kecilkan wajah agar game terlihat penuh.
- **Tutup**: tombol merah untuk mengakhiri.

## Hal yang perlu diuji pertama kali

1. **Suara Roblox di tablet**: beberapa game memblokir rekaman suaranya.
   Jika suara game tidak terdengar, obrolan tetap jalan.
2. **Kamera iPhone saat Roblox terbuka**: iOS 18 mengizinkan kamera tetap
   menyala untuk aplikasi panggilan; perlu dicoba dengan Apple ID gratis.
3. **Berbagi layar iPhone lewat SideStore**: SideStore bisa mengganti nama App Group.
   Couzee mencoba beberapa nama otomatis. Jika tombol Bagikan di iPhone tidak
   menampilkan layar, laporkan di thread Couzee.

## Batasan versi 1

- iPhone tidak bisa berdering saat Couzee tertutup (tanpa akun Apple berbayar).
- Suara game dari iPhone belum ikut terkirim; suara obrolan tetap terdengar.
- Jendela kecil (PiP) baru ada di tablet Android. Di iPhone, wajah disembunyikan
  dengan tombol Sembunyi.
