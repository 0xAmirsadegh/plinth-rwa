# Plinth

**Real-world asset tokenization: a property split into compliant on-chain shares. Verified investors buy them with a stablecoin, collect rent automatically, and can only trade them within the rules a regulated offering needs, all enforced by the token itself. Live dApp included.**

![CI](https://github.com/0xAmirsadegh/plinth-rwa/actions/workflows/test.yml/badge.svg)
![Solidity](https://img.shields.io/badge/Solidity-0.8.28-363636)
![License](https://img.shields.io/badge/license-MIT-green)

**Live demo: [plinth-rwa.netlify.app](https://plinth-rwa.netlify.app)**. Connect any browser wallet, get free test cUSD, pass a demo KYC (country only, no personal data), buy shares of Elm Court and watch rent arrive every hour.

> Demo project on Base Sepolia testnet. Elm Court Residences is fictional, its shares have no value, and the KYC step checks nothing. Not audited; not legal advice. Real offerings need a licensed issuer, a real KYC provider and an independent security review.

---

## How it works

```mermaid
flowchart LR
    KYC[KYC provider] -- registerIdentity --> IR[IdentityRegistry<br/>wallet → country, expiry]
    Investor -- buyWithPermit (cUSD) --> OF[PlinthOffering]
    OF -- payment --> T[Issuer treasury]
    OF -- mint --> PT[PlinthToken<br/>shares + compliance + rent]
    PT -. every transfer: detectTransferRestriction .-> IR
    Manager[Property manager] -- distribute rent (cUSD) --> PT
    Investor -- claim --> PT
```

| Contract | Purpose | Key features |
|---|---|---|
| [`IdentityRegistry`](src/IdentityRegistry.sol) | Who may hold the asset | KYC status, ISO country and expiry per wallet · agents register and revoke · country blocklist · shared by any number of tokens · no personal data on-chain |
| [`PlinthToken`](src/PlinthToken.sol) | Property shares (ELMC) | Compliance on every transfer and issuance, with ERC-1404 reason codes · per-investor limit, holder cap, lockup after issuance · freeze, forced transfer and redemption by agents · pause · fixed maximum supply · rent distributions in a stablecoin with exact pro-rata accounting · on-chain cap table |
| [`PlinthOffering`](src/PlinthOffering.sol) | Primary sale | Fixed price in cUSD · `buyWithPermit` for one-transaction purchases · proceeds go straight to the issuer's treasury · sale window, minimum, allocation · eligibility pre-check |

Rent and purchases use **cUSD from [Canal](https://github.com/0xAmirsadegh/canal-pay)**, the stablecoin payment gateway in this portfolio, and visitors get it from Canal's faucet.

## Compliance rules

Every transfer and issuance calls `detectTransferRestriction(from, to, amount)` first and reverts with its code if it isn't `0`. The dApp calls the same function to explain a refusal before anything is signed.

| Code | Rule |
|---|---|
| 1 | Token paused |
| 2 / 3 | Sender / recipient has no valid (unexpired) KYC |
| 4 / 5 | Sender / recipient frozen by an agent |
| 6 | Recipient's country is blocked |
| 7 | Recipient would hold more than the per-investor limit (1,000 shares, 10%) unless exempt |
| 8 | Holder cap reached (2,000) |
| 9 | Sender's shares are still in lockup (5 minutes in the demo, 6 to 12 months in practice) |
| 10 | Not enough shares |

Agents can `freeze`, `forcedTransfer` (court order, lost keys) and `burn` (redemption). These legal actions bypass the rules above, but a forced transfer still requires a verified recipient, and each one is an on-chain event.

## Rent distributions

`distribute(amount)` pulls cUSD from the property manager and raises a magnified income-per-share accumulator. Each holder's entitlement is `perShare × balance + correction`, and the correction absorbs every balance change, so:

- shares bought after a payout earn nothing from it,
- shares sold keep the income they already earned with the seller,
- no loop over holders: a payout costs the same gas with 5 holders or 5,000.

Holders `claim` whenever they want, even if the token is paused or their wallet is frozen: income already earned belongs to them. In the demo, a Netlify scheduled function pays one month's rent (300 cUSD) every hour so visitors see income quickly.

## Design decisions

- **Identity is separate from the asset.** One registry serves many tokens, so an investor verifies once. Only a country code and an expiry go on-chain; the KYC file stays with the provider.
- **Rules live in the token, not the front-end.** Wallets, DEXs and scripts all hit the same checks. ERC-1404 codes make refusals explainable instead of a bare revert.
- **The sale never holds money.** Payment goes straight to the issuer's treasury and shares are minted in the same transaction, capped by the token's maximum supply.
- **Least privilege by role.** Issuance (`MINTER_ROLE`, held by the offering), compliance (`AGENT_ROLE`) and income (`DISTRIBUTOR_ROLE`) are separate roles; settings sit with the admin.
- **Inspired by ERC-3643 (T-REX)**, simplified to one contract per concern so the whole system is easy to audit.

## Live demo dApp

The [`app/`](app) folder holds the front-end, deployed on Netlify.

- **Stack:** React, TypeScript, Vite, wagmi and viem. Browser wallets are discovered automatically through EIP-6963.
- **Three steps to invest:** get test cUSD and gas, verify (pick a country), buy shares with one permit signature and one transaction. Each step shows why the next one is blocked, using the contract's own rules.
- **Hold:** live position, ownership, lockup countdown, claimable rent with a claim button, a share transfer form that checks the rules as you type, and an on-chain cap table.
- **The facade is a chart:** each lit window on Elm Court is one apartment's worth of shares sold.
- **Backend functions:** [`/api/kyc`](app/netlify/functions/kyc.ts) registers demo identities, [`/api/faucet`](app/netlify/functions/faucet.ts) relays Canal's faucet and [`rent`](app/netlify/functions/rent.ts) pays the hourly rent. The relayer key lives only in Netlify's environment variables.

## Testing

```bash
forge test            # unit + fuzz tests
forge test --gas-report
```

57 tests, including:

- **Compliance:** every restriction code, `transferFrom` checked like `transfer`, expiry of KYC on both sides, blocked countries, per-investor limit and exemptions, holder cap with exits making room, lockup after issuance, pause
- **Legal actions:** forced transfers past a freeze and a lockup, refused to an unverified wallet, redemptions, role checks for every privileged function
- **Income:** pro-rata payouts, transfers between payouts, late buyers, burned shares, claims while frozen or paused, no payout with zero supply
- **Offering:** approval and permit purchases, front-run permit, sale window, sold out, minimum, not eligible (KYC, limit), pause, missing minter role
- **Fuzz:** payouts are never over-allocated and are fully claimable · purchase cost always matches proceeds

## Quick start

```bash
git clone https://github.com/0xAmirsadegh/plinth-rwa.git
cd plinth-rwa
forge install OpenZeppelin/openzeppelin-contracts@v5.1.0 foundry-rs/forge-std
forge build && forge test
```

## Deploy

```bash
cp .env.example .env && source .env
forge script script/Deploy.s.sol --rpc-url base_sepolia \
  --account deployer --sender <YOUR_ADDRESS> --broadcast --verify
```

## Deployments (Base Sepolia)

All contracts are verified on Basescan and Sourcify.

| Contract | Address |
|---|---|
| PlinthToken (ELMC) | [`0xe92eD7bEBc8F186617fbD25b415d8942D8aF4c8D`](https://sepolia.basescan.org/address/0xe92eD7bEBc8F186617fbD25b415d8942D8aF4c8D#code) |
| PlinthOffering | [`0x937b818E497DB8EbC5c83F3396e2a3486c7D93C3`](https://sepolia.basescan.org/address/0x937b818E497DB8EbC5c83F3396e2a3486c7D93C3#code) |
| IdentityRegistry | [`0x0FcF141cbb209a2Ff45843ae778f40cc3a73593F`](https://sepolia.basescan.org/address/0x0FcF141cbb209a2Ff45843ae778f40cc3a73593F#code) |
| cUSD (payout and payment token, from Canal) | [`0x190F1B0200b7aC3a288E5bA24F021F7F71640e5D`](https://sepolia.basescan.org/address/0x190F1B0200b7aC3a288E5bA24F021F7F71640e5D#code) |

Offering: 8,000 shares at 5 cUSD, open for 365 days. The issuer's treasury holds the other 2,000 shares. The first month's rent (300 cUSD) was [distributed at deployment](https://sepolia.basescan.org/tx/0xe683419f340728c8085c7ba006f50ad660c001de2f98fa85e57e35eb14dbb0fc).

### End to end on-chain

A fresh wallet going through the live dApp:

| Step | Transaction |
|---|---|
| Demo KYC with the blocked jurisdiction (code 999): registered, but the token refuses to issue shares to it | [`0xafff26f0…44e5`](https://sepolia.basescan.org/tx/0xafff26f03d34360ecbc6212491c484ceb091f6eefa10b26c2172d3fc531a44e5) |
| Demo KYC again, for Canada | [`0x21a215a7…7d5f`](https://sepolia.basescan.org/tx/0x21a215a755b63073192635d4dd75ec857e59c5beccf89a4b760c7a1cfe747d5f) |
| Investor buys 5 shares (permit + buy, one transaction) | [`0xbe6f4be3…fb3a`](https://sepolia.basescan.org/tx/0xbe6f4be3ec9459d9459408fe0fe0fa0686db28b70cf5abbea7cc2aa96124fb3a) |
| Scheduled function pays an hour's "month" of rent (300 cUSD) to all holders | [`0xf29b74c8…d48d`](https://sepolia.basescan.org/tx/0xf29b74c88a729283783d03ba4edf80aa92bba9a535fe2b1a65efbacbf8d0d48d) |
| Investor claims 1.4963 cUSD of rent | [`0xe6f05ad5…8572`](https://sepolia.basescan.org/tx/0xe6f05ad58ca10b3cf75b63322b64ebb11249499c3b64ffe471e7c02f8e308572) |

In the app, a transfer of these shares to a wallet without KYC was refused before signing ("Recipient has no valid KYC"), straight from `detectTransferRestriction`.

## Security notes

- Built on audited OpenZeppelin 5 modules (`ERC20`, `AccessControl`, `Pausable`, `ReentrancyGuard`, `SafeERC20`, `SafeCast`, `EnumerableSet`, `Ownable2Step`).
- In the demo one backend key registers KYC and pays rent. In production these are separate keys, ideally behind an HSM, and the admin role sits with a multisig.
- Agent powers (freeze, forced transfer, burn) are required by securities law but are trust assumptions: holders should know who holds `AGENT_ROLE`.

## License

MIT
