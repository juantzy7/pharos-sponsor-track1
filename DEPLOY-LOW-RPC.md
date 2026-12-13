# Deploy + setup jalur hemat RPC (pengganti forge script)

Kenapa: `forge script` mensimulasikan di fork lokal dulu, jadi dia nembak RPC
berkali-kali (termasuk `eth_call` dengan parameter block yang RPC Atlantic
tolak / koneksinya diputus di tengah). Jalur di bawah ini satu transaksi per
perintah, gas limit dan gas price diisi eksplisit, jadi tidak ada estimasi
dan tidak ada simulasi fork. Hasil akhirnya sama persis dengan
`Deploy.s.sol` + `Setup.s.sol`: default constructor `PharosSponsor` sudah
minFee 0, maxFeeCap 1000 gwei, maxGasLimit 5.000.000, window kosong, jadi
`setFeeCaps`/`setTimeWindow` di script deploy memang redundan.

Semua perintah dari folder `track1`. Private key A hanya di terminal lo,
jangan screenshot terminal yang menampilkan key.

## 0. Dua bacaan murah dulu

```bash
RPC=https://atlantic.dplabs-internal.com
cast gas-price --rpc-url $RPC
cast nonce 0x7AaA07D3B20f537bB81D53C170Aa6B532B6BD050 --rpc-url $RPC
```

Catat gas price-nya (wei), dipakai sebagai `GAS_PRICE` di semua perintah
berikutnya. Catat juga nonce-nya: itu penanda sebelum deploy, buat cek
apakah deploy sebenarnya sudah masuk kalau koneksi putus di tengah.

## 1. Deploy sponsor (satu tx)

```bash
forge create contracts/PharosSponsor.sol:PharosSponsor \
  --rpc-url $RPC \
  --private-key PRIVATE_KEY_A \
  --broadcast --legacy \
  --gas-limit 3000000 --gas-price GAS_PRICE \
  --constructor-args 0x6971878D08a820dCd2ac83a879752788aDE4F6C5 0x7AaA07D3B20f537bB81D53C170Aa6B532B6BD050
```

Output-nya ngasih `Deployed to: 0x...` dan transaction hash. Simpan dua-duanya.

Kalau koneksi putus dan tidak jelas tx-nya masuk atau tidak, JANGAN langsung
ulang. Cek nonce lagi: kalau nonce naik 1 dari langkah 0, deploy sudah masuk
dan alamat kontraknya bisa diturunkan dari alamat A + nonce lama. Ulang hanya
kalau nonce belum berubah.

## 2. Deploy ReferenceApp (satu tx, lewati kalau ada target resmi)

```bash
forge create contracts/ReferenceApp.sol:ReferenceApp \
  --rpc-url $RPC \
  --private-key PRIVATE_KEY_A \
  --broadcast --legacy \
  --gas-limit 1000000 --gas-price GAS_PRICE
```

Simpan alamatnya sebagai `TARGET`. Kalau guide/cohort ngasih alamat reference
app resmi, pakai alamat itu sebagai `TARGET` dan lewati langkah ini.

## 3. Setup sponsor (enam tx kecil, urut)

Ganti `SPONSOR` dengan alamat dari langkah 1 dan `TARGET` dari langkah 2.
Jalankan satu per satu; kalau satu gagal koneksi, cek dulu apakah tx-nya
masuk (nonce / explorer) sebelum mengulang yang itu saja, jangan ulang dari
awal. Semua idempotent kecuali `fund` (mengulang fund = nambah dana vault,
bukan rusak, tapi catat).

```bash
cast send SPONSOR "setAllowedTarget(address,bool)" TARGET true \
  --rpc-url $RPC --private-key PRIVATE_KEY_A --legacy --gas-limit 100000 --gas-price GAS_PRICE

cast send SPONSOR "setAllowedSelector(address,bytes4,bool)" TARGET 0xa444f5e9 true \
  --rpc-url $RPC --private-key PRIVATE_KEY_A --legacy --gas-limit 100000 --gas-price GAS_PRICE

cast send SPONSOR "setQuota(address,uint256)" 0x7AaA07D3B20f537bB81D53C170Aa6B532B6BD050 10000000000000000 \
  --rpc-url $RPC --private-key PRIVATE_KEY_A --legacy --gas-limit 100000 --gas-price GAS_PRICE

cast send SPONSOR "setQuota(address,uint256)" 0x538f522896B9342dC7090D36e95A06d5bE41d48A 10000000000000000 \
  --rpc-url $RPC --private-key PRIVATE_KEY_A --legacy --gas-limit 100000 --gas-price GAS_PRICE

cast send SPONSOR "setQuota(address,uint256)" 0xee49591eA858612C774aBdc823c60dB92aad3832 0 \
  --rpc-url $RPC --private-key PRIVATE_KEY_A --legacy --gas-limit 100000 --gas-price GAS_PRICE

cast send SPONSOR "fund()" --value 0.05ether \
  --rpc-url $RPC --private-key PRIVATE_KEY_A --legacy --gas-limit 300000 --gas-price GAS_PRICE
```

`fund()` adalah titik probe ERC-165 Registry jalan; kalau tx ini revert,
dana tidak masuk dan itu sinyal sponsornya ditolak Registry, bukan masalah
koneksi. Funding baru efektif blok berikutnya.

## 4. Verifikasi read-only

```bash
cast call SPONSOR "remainingQuota(address)(uint256)" 0x538f522896B9342dC7090D36e95A06d5bE41d48A --rpc-url $RPC
cast call SPONSOR "remainingQuota(address)(uint256)" 0xee49591eA858612C774aBdc823c60dB92aad3832 --rpc-url $RPC
cast call SPONSOR "lockedBalance()(uint256)" --rpc-url $RPC
```

Harusnya quota B 10000000000000000, quota C 0, lockedBalance
50000000000000000. Sesudah itu kirim ke Muse alamat sponsor, alamat target,
dan tx hash fund-nya buat lanjut boundary test.
