# Runbook — deploy sampai siap boundary test (13 Des 2026)

Urutan persis di terminal laptop, dari folder `track1` hasil extract.
Private key akun A hanya di terminal lo, jangan dikirim ke chat mana pun.

## 0. Cek base fee dulu (buat sizing quota)

```bash
cast base-fee --rpc-url https://atlantic.dplabs-internal.com
```

Quota default setup 0,01 PHRS per akun A/B. Quota dipotong di muka sebesar
`gasLimit * maxFeePerGas`. Kalau satu tx sponsored kira-kira melebihi itu,
naikkan `QUOTA_A_WEI` / `QUOTA_B_WEI` di langkah 2.

## 1. Deploy sponsor (akun A)

Kalau sudah deploy dari zip sebelumnya, JANGAN deploy ulang — lanjut langkah 2
pakai alamat kontrak yang sudah ada. Alamatnya ada di output forge dan di
`broadcast/Deploy.s.sol/688689/run-latest.json` (field contractAddress).

```bash
forge script script/Deploy.s.sol:DeployPharosSponsor \
  --rpc-url https://atlantic.dplabs-internal.com \
  --private-key PRIVATE_KEY_A --broadcast
```

Deploy polos ini belum bisa mensponsori apa pun: target belum di-allowlist,
quota semua nol, vault belum didanai. Itu semua langkah 2.

## 2. Setup satu broadcast (target + quota + fund)

```bash
SPONSOR_ADDRESS=0xALAMAT_SPONSOR \
forge script script/Setup.s.sol:SetupPharosSponsor \
  --rpc-url https://atlantic.dplabs-internal.com \
  --private-key PRIVATE_KEY_A --broadcast
```

Yang terjadi: kalau `TARGET_APP` tidak diisi, script deploy `ReferenceApp`
sendiri (interface run/ping yang sama dengan reference app resmi, run(0)
revert) lalu allowlist target + selector run(uint256), set quota A dan B
masing-masing 0,01 PHRS, quota C eksplisit nol, dan fund vault 0,05 PHRS
lewat Registry (di sinilah probe ERC-165 jalan; kalau probe gagal, tx fund
revert dan tidak ada dana masuk).

Kalau di paket cohort_23 / guide ada alamat reference app resmi, pakai itu:
tambah `TARGET_APP=0x...` di depan perintah yang sama, dan jangan deploy
ReferenceApp sendiri.

Funding baru efektif blok berikutnya (Registry baca vault di blok N-1),
jadi tunggu satu blok sebelum tx sponsored pertama.

## 3. Verifikasi read-only (tanpa key)

```bash
cast call 0xALAMAT_SPONSOR "remainingQuota(address)(uint256)" 0x538f522896B9342dC7090D36e95A06d5bE41d48A --rpc-url https://atlantic.dplabs-internal.com
cast call 0xALAMAT_SPONSOR "remainingQuota(address)(uint256)" 0xee49591eA858612C774aBdc823c60dB92aad3832 --rpc-url https://atlantic.dplabs-internal.com
cast call 0xALAMAT_SPONSOR "lockedBalance()(uint256)" --rpc-url https://atlantic.dplabs-internal.com
```

Harusnya: quota B 10000000000000000, quota C 0, lockedBalance 50000000000000000.

## 4. Sesudah itu

Kirim ke Muse: alamat sponsor, alamat target, dan tx hash setup. Dari situ
boundary test-nya: B kontrol run(1) sponsored, C unauthorized run(1) harus
ditolak, A run(0) revert tapi quota tetap kepotong, lalu quota exhaustion.
Catat tx hash + quota sebelum/sesudah tiap tes buat bukti submission.
