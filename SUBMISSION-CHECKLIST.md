# Checklist submit Pharos Track 1 (cutoff 14–15 Des 2026)

Status 13 Des ~11:05 WIB: deploy + setup SELESAI di Atlantic Testnet
(chain 688689), dikerjakan Muse atas izin user; file cohort_23.env
sudah dihapus dari workspace sesudahnya.

- PharosSponsor: 0x04DF87DF3fE0aACF914Ae38Cb75d0a1E1f17B9f1
- ReferenceApp: 0x8cd72Cc77b2804D5554e4DC24C0Eb99543Bb9207
- Wallet A/B/C cohort_23 saldo awal ~0,02 PHRS masing-masing (bukan
  0,32); sebagian saldo B+C digabung ke A buat deploy.
- Setup jalan: target + selector run di-allowlist, quota A dan B
  masing-masing 0,01 PHRS, quota C nol, vault sponsor didanai
  0,005 PHRS lewat Registry (probe ERC-165 lolos, tx fund sukses).

## Urutan sisa
- [x] Deploy PharosSponsor — alamat di atas
- [x] Setup: allowlist target + selector run, quota A/B 0,01 PHRS,
      quota C nol, fund vault 0,005 PHRS
- [ ] Verifikasi read-only ulang: quota B 10000000000000000, quota C 0,
      lockedBalance 5000000000000000
- [ ] Boundary test on-chain + catat tx hash dan quota sebelum/sesudah:
      B run(1) sponsored sukses; C run(1) unauthorized ditolak;
      A run(0) revert quota tetap kepotong; quota exhaustion ditolak.
      CATATAN: env sudah dihapus, jadi leg ini butuh user kirim ulang
      cohort_23.env (atau jalanin sendiri dari laptopnya).
- [ ] Repo GitHub publik: push track1 (tanpa .env, tanpa broadcast yang
      memuat key — broadcast json aman, isinya alamat + tx hash saja),
      README sudah final, tambah alamat sponsor + tx bukti boundary
- [ ] Video demo 3–5 menit pakai DEMO-SCRIPT.md, upload, ambil link
- [ ] Submit sebelum cutoff 14–15 Des: link repo, link video, alamat
      sponsor, ringkasan boundary test

## Yang TIDAK boleh masuk repo/video/submission
- Private key A/B/C dalam bentuk apa pun, termasuk screenshot terminal
- Isi cohort_23.env selain alamat publik A/B/C
