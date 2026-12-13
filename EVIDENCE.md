# Evidence pack (Atlantic Testnet, 2026-12-13)

## Deployed contracts
- PharosSponsor: 0x04DF87DF3fE0aACF914Ae38Cb75d0a1E1f17B9f1
  deploy tx 0x5094d684ef76c5c3d70aaee17c78e69feed5421bf07a04ee84963d57e5a2f229
- ReferenceApp: 0x8cd72Cc77b2804D5554e4DC24C0Eb99543Bb9207
  deploy tx 0xa3eb443dd1368ff249e0c589879959e774258f4e6b8f46163a1952b5bf04b2c1
- SponsorRegistry: 0x6971878D08a820dCd2ac83a879752788aDE4F6C5
- Explorer: https://atlantic.pharosscan.xyz

## Configuration (all owner txs successful)
setAllowedTarget(ReferenceApp,true), setAllowedSelector(ReferenceApp,0xa444f5e9,true),
setQuota(A,0.01 PHRS), setQuota(B,0.01 PHRS), setQuota(C,0),
fund() 0.005 PHRS then 0.02 PHRS via Registry lockFor.
Final fund tx 0xc8f389ffa81643a229f2a1900bdea8f0485b3d25095a1d15f082e15a7861dfc5
(Registry log emitted, ERC-165 probes passed at lock time).

## Boundary transaction attempt
Hand-rolled type-0x53 encoder (RLP 14-field envelope, sender-signed,
payer = PharosSponsor, payer_data empty, target ReferenceApp.run(1),
gasLimit 200000). Submitted for account B (control, quota 0.01) and
account C (quota 0) at maxFeePerGas 5 gwei and 1 gwei. Node response
both times, before willPay was reached:

  {"code":-32600,"message":"errcode: 165, errmsg: TX_SPONSOR_GASPRICE_TOO_HIGH"}

At maxFeePerGas 0 the node instead returns
"INVALID_PARAMS: effective gas price less than base fee" (base fee 1 gwei).

## Water level arithmetic
Registry admission requires locked_balance >= maxTxPerBlock x
maxGasPerTx x payer maxGasPrice. Starter-kit guidance: a 10 gwei cap
needs about 200 PROS locked on Atlantic, i.e. about 20 PROS at a
1 gwei cap (the minimum viable cap, equal to base fee). This vault
holds 0.025 PHRS, roughly 800x below the 1 gwei water level, and the
cohort wallet pack funds each account with about 0.02 PHRS. No cap
setting admits a sponsored transaction from a vault of this size.

## Invocation semantics validation (starter kit, Atlantic v0.19.0)
- The node builds PaymentContext from the signed transaction and calls
  willPay(ctx) as the sender; msg.sender inside willPay is the real
  sender. The kit explicitly recommends requiring ctx.sender ==
  msg.sender, which this contract does.
- willPay runs on the transaction gas, non-statically: approved quota
  accounting survives a target revert, which is the behaviour this
  contract's upfront deduction relies on.
- The pool also runs willPay at admission only to infer read/write
  sets and never rejects on that result; a decision counts at
  execution. Admission runs therefore do not consume quota.
