# Couzee

Aplikasi video call ringan untuk dua sepupu (6–12 tahun) yang ingin main game
bareng: satu anak membagikan layar game-nya, keduanya saling melihat wajah dan
mendengar suara game serta obrolan. Mereka bisa bergantian berbagi layar.

- **Android (tablet):** layar + suara game, dering panggilan masuk, jendela kecil (PiP).
- **iPhone:** layar lewat ekstensi siaran ReplayKit, dipasang dengan SideStore (Apple ID gratis).
- **Biaya operasional Rp0:** WebRTC langsung antar-perangkat, Firebase (paket Spark),
  Cloudflare Workers + TURN (paket gratis), build di GitHub Actions (repo publik).

Cara memasang: lihat [PANDUAN.md](PANDUAN.md).

## Struktur

| Folder | Isi |
| --- | --- |
| `lib/` | Aplikasi Flutter (layar, panggilan WebRTC, sinyal Firestore) |
| `android/` | Layanan berbagi layar, perekam suara game, PiP |
| `ios/CouzeeBroadcast/` | Ekstensi siaran layar iPhone |
| `worker/` | Cloudflare Worker: dering tablet (FCM) dan kredensial TURN |
| `firebase/` | Aturan keamanan Firestore |
| `.github/workflows/` | Build APK dan IPA otomatis |

Tidak ada rahasia di repositori ini. Semua kunci disimpan di GitHub Secrets dan
pengaturan Cloudflare.

Font Fredoka dan Nunito memakai lisensi SIL Open Font License 1.1
(`assets/fonts/OFL.txt`).
