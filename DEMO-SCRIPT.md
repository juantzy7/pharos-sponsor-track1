# Naskah video demo Pharos Track 1 (3–5 menit)

Rekam sesudah deploy + Setup + boundary test selesai, karena video butuh
alamat sponsor dan tx hash asli. Isi placeholder `0x...` dari output-mu.
Narasi bahasa Inggris (penilai program), urutan layar di bawah tiap bagian.

## 0:00–0:30 — Masalah dan kontraknya
Layar: README repo, scroll ke daftar policy.
Narasi: "This is PharosSponsor, a policy-enforcing sponsor contract for
Pharos native sponsored transactions, type 0x53, on Atlantic Testnet.
It decides during validation, before the target call runs, whether gas
is covered: target and selector allowlist, per-address quota, fee caps,
time window, and a rejection reason code for every refusal."

## 0:30–1:15 — Kode intinya
Layar: contracts/PharosSponsor.sol, tunjuk willPay dan urutan ceknya,
lalu supportsInterface.
Narasi: "willPay checks the caller, chain ID, fee and gas caps, the
allowlist for every call, then quota. On acceptance it deducts the
worst case, gasLimit times maxFeePerGas, up front. It also answers the
exact ERC-165 probes the SponsorRegistry runs at funding time, without
which the Registry refuses to fund the sponsor at all."

## 1:15–1:45 — Tes lokal
Layar: terminal, jalankan `forge test`, tunjuk 33 passed.
Narasi: "Thirty-three Foundry tests cover every rejection path,
including quota exhaustion and the revert case."

## 1:45–3:30 — Bukti on-chain (boundary test)
Layar: explorer atlantic.pharosscan.xyz, buka satu-satu:
1. Tx deploy sponsor `0x...` dan tx Setup (allowlist, quota, fund 0.05 PHRS).
2. B kontrol: run(1) sponsored, sukses, quota B berkurang.
3. C unauthorized: run(1) ditolak, quota C nol, tidak ada potongan.
4. A run(0): call revert, quota A tetap kepotong sesuai aturan protokol.
5. Quota exhaustion: ulangi sampai quota habis, tx berikutnya ditolak.
Narasi per tx: sebut siapa pengirimnya, apa yang diharapkan, apa yang
terjadi, dan quota sebelum/sesudah. Angka quota dari cast call
remainingQuota di RUNBOOK langkah 3.

## 3:30–4:15 — Penutup
Layar: README bagian Deploy + alamat kontrak.
Narasi: "The sponsor is live at 0x... on Atlantic Testnet, chain 688689.
The repo contains the contract, tests, deploy and setup scripts, and a
runbook to reproduce everything. Thank you."

## Checklist sebelum rekam
- [ ] Alamat sponsor + target + tx hash deploy/Setup/boundary terkumpul
- [ ] Quota sebelum/sesudah tiap boundary test tercatat
- [ ] Terminal bersih: TIDAK ada private key terlihat di layar/history
- [ ] Repo GitHub publik sudah ter-push, link dibuka di tab sebelah
