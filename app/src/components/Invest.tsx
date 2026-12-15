import { useState, type ReactNode } from "react";
import { useAccount, usePublicClient, useSignTypedData } from "wagmi";
import { useQueryClient } from "@tanstack/react-query";
import { CANAL_URL, CUSD, RESTRICTIONS, offering, token, type Address } from "../contracts";
import { BLOCKED_DEMO_COUNTRY, COUNTRIES, countryName } from "../countries";
import { date, duration, fmt, fmtEth, txUrl } from "../format";
import { signPermit } from "../permit";
import { useNow } from "../useNow";
import { useInvestor, useProperty } from "../usePlinth";
import { useTx } from "../useTx";
import { useWrite } from "../useWrite";
import { AddTokenButton } from "./AddTokenButton";
import { WalletButton } from "./Header";
import { TxStatus } from "./TxStatus";

/** POSTs to one of our relayer endpoints and refreshes on-chain reads once the tx lands. */
function useRelayer() {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  const [hash, setHash] = useState<string>();

  async function call(path: string, body: unknown) {
    setBusy(true);
    setError(undefined);
    try {
      const res = await fetch(path, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      const out = (await res.json()) as { hash?: string; already?: boolean; error?: string };
      if (!res.ok) throw new Error(out.error ?? "Request failed.");
      if (out.hash) setHash(out.hash);
      setTimeout(() => queryClient.invalidateQueries(), 4_000);
      setTimeout(() => queryClient.invalidateQueries(), 9_000);
      return out;
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }
  return { call, busy, error, hash };
}

export function Invest() {
  const { address, isConnected } = useAccount();
  const investor = useInvestor(address);

  if (!isConnected || !address) {
    return (
      <div className="card connect-box">
        <p className="muted">Connect a wallet on Base Sepolia to get test cUSD, pass the demo KYC and buy shares.</p>
        <WalletButton />
      </div>
    );
  }

  return (
    <ol className="steps">
      <FundsStep me={address} investor={investor} />
      <KycStep me={address} investor={investor} />
      <BuyStep me={address} investor={investor} />
    </ol>
  );
}

type Investor = ReturnType<typeof useInvestor>;

function Step(props: { n: number; done: boolean; title: string; children: ReactNode }) {
  return (
    <li className={`step ${props.done ? "step-done" : ""}`}>
      <span className="step-num" aria-hidden="true">
        {props.done ? "✓" : props.n}
      </span>
      <div className="step-body">
        <h3>{props.title}</h3>
        {props.children}
      </div>
    </li>
  );
}

function FundsStep({ me, investor }: { me: Address; investor: Investor }) {
  const relayer = useRelayer();
  const now = Math.floor(useNow(1000) / 1000);
  const wait = investor.nextFaucetAt - now;
  return (
    <Step n={1} done={investor.cusd > 0n} title="Get test cUSD">
      <p className="muted">
        100 cUSD and a little gas, free once a day from the{" "}
        <a href={CANAL_URL} target="_blank" rel="noreferrer">
          Canal
        </a>{" "}
        faucet. Rent is paid in the same cUSD.
      </p>
      <p className="balance-line">
        <strong>{fmt(investor.cusd)} cUSD</strong> <span className="muted">· {fmtEth(investor.eth)} ETH</span>
      </p>
      <div className="row">
        <button className="btn btn-ghost btn-sm" disabled={relayer.busy || wait > 0} onClick={() => relayer.call("/api/faucet", { address: me })}>
          {relayer.busy ? "Sending…" : wait > 0 ? `Next top-up in ${duration(wait)}` : "Get 100 cUSD + gas"}
        </button>
        <AddTokenButton address={CUSD} symbol="cUSD" decimals={6} />
      </div>
      {relayer.hash && (
        <p className="tx tx-ok">
          On its way.{" "}
          <a href={txUrl(relayer.hash)} target="_blank" rel="noreferrer">
            view tx
          </a>
        </p>
      )}
      {relayer.error && <p className="tx tx-error">{relayer.error}</p>}
    </Step>
  );
}

function KycStep({ me, investor }: { me: Address; investor: Investor }) {
  const relayer = useRelayer();
  const [country, setCountry] = useState<number>(COUNTRIES[0].code);
  const [agree, setAgree] = useState(false);
  const blocked = investor.verified && investor.country === BLOCKED_DEMO_COUNTRY;

  return (
    <Step n={2} done={investor.verified && !blocked} title="Verify (demo KYC)">
      {investor.verified ? (
        <>
          <p className={blocked ? "tx tx-error" : "tx tx-ok"}>
            Verified for {countryName(investor.country)} until{" "}
            {investor.identity ? date(Number(investor.identity.expiresAt)) : "—"}.
            {blocked && " This jurisdiction is blocked: you can't receive shares. Re-verify with another country."}
          </p>
          {blocked && <KycForm country={country} setCountry={setCountry} agree={agree} setAgree={setAgree} relayer={relayer} me={me} />}
        </>
      ) : (
        <>
          <p className="muted">
            Security tokens can only be held by verified investors. The registry stores just your wallet, a country code
            and an expiry date; no name, no documents.
          </p>
          <KycForm country={country} setCountry={setCountry} agree={agree} setAgree={setAgree} relayer={relayer} me={me} />
        </>
      )}
    </Step>
  );
}

function KycForm(props: {
  me: Address;
  country: number;
  setCountry: (c: number) => void;
  agree: boolean;
  setAgree: (a: boolean) => void;
  relayer: ReturnType<typeof useRelayer>;
}) {
  const { relayer } = props;
  return (
    <div className="kyc-form">
      <label className="field">
        <span className="field-label">Country of residence</span>
        <select className="text-input" value={props.country} onChange={(e) => props.setCountry(Number(e.target.value))}>
          {COUNTRIES.map((c) => (
            <option key={c.code} value={c.code}>
              {c.name}
            </option>
          ))}
        </select>
      </label>
      <label className="check">
        <input type="checkbox" checked={props.agree} onChange={(e) => props.setAgree(e.target.checked)} />
        <span>I understand this is a demo: no identity check takes place and the shares have no value.</span>
      </label>
      <button
        className="btn btn-primary btn-sm"
        disabled={!props.agree || relayer.busy}
        onClick={() => relayer.call("/api/kyc", { address: props.me, country: props.country })}
      >
        {relayer.busy ? "Verifying…" : "Verify my wallet"}
      </button>
      {relayer.hash && (
        <p className="tx tx-ok">
          Registered on-chain.{" "}
          <a href={txUrl(relayer.hash)} target="_blank" rel="noreferrer">
            view tx
          </a>
        </p>
      )}
      {relayer.error && <p className="tx tx-error">{relayer.error}</p>}
    </div>
  );
}

function BuyStep({ me, investor }: { me: Address; investor: Investor }) {
  const property = useProperty();
  const client = usePublicClient();
  const { signTypedDataAsync } = useSignTypedData();
  const write = useWrite();
  const tx = useTx();
  const [amount, setAmount] = useState("20");

  const shares = /^\d+$/.test(amount) ? BigInt(amount) : 0n;
  const cost = shares * property.price;
  const roomLeft = property.maxBalance > investor.shares ? property.maxBalance - investor.shares : 0n;
  const affordable = property.price > 0n ? investor.cusd / property.price : 0n;
  const maxBuy = [roomLeft, affordable, property.sharesForSale - property.sharesSold].reduce((a, b) => (a < b ? a : b));

  // Mirror PlinthToken.detectTransferRestriction for an issuance, so the button explains itself.
  let code = 0;
  if (!investor.verified) code = 3;
  else if (investor.frozen) code = 5;
  else if (investor.country === BLOCKED_DEMO_COUNTRY) code = 6;
  else if (investor.shares + shares > property.maxBalance) code = 7;
  const reason =
    shares === 0n
      ? "Enter a number of whole shares."
      : code !== 0
        ? RESTRICTIONS[code]
        : cost > investor.cusd
          ? `You need ${fmt(cost - investor.cusd)} more cUSD.`
          : !property.isOpen
            ? "The offering is closed."
            : undefined;

  async function buy() {
    if (!client) return;
    await tx.run(async () => {
      if (investor.allowance >= cost) {
        return write({ ...offering, functionName: "buy", args: [shares] });
      }
      const p = await signPermit(client, signTypedDataAsync, CUSD, me, offering.address, cost);
      return write({ ...offering, functionName: "buyWithPermit", args: [shares, p.deadline, p.v, p.r, p.s] });
    });
  }

  return (
    <Step n={3} done={investor.shares > 0n} title="Buy shares">
      <p className="muted">
        {fmt(property.price, 6, 0)} cUSD per share, paid to the issuer's treasury. You'll sign a free permit for the exact
        cost, then confirm one transaction. New shares are locked for {Math.round(property.lockupPeriod / 60)} minutes.
      </p>
      <div className="buy-row">
        <div className="input-row">
          <input inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, ""))} aria-label="Shares" />
          <span className="unit">shares</span>
          <button className="max" type="button" onClick={() => setAmount(maxBuy.toString())} disabled={maxBuy === 0n}>
            Max
          </button>
        </div>
        <p className="cost">
          = <strong>{fmt(cost)} cUSD</strong>
        </p>
      </div>
      <button className="btn btn-primary" onClick={buy} disabled={!!reason || tx.busy}>
        {tx.busy ? "Buying…" : `Buy ${shares.toString()} share${shares === 1n ? "" : "s"}`}
      </button>
      {reason && <p className="muted small">{reason}</p>}
      <TxStatus tx={tx} signingText="Sign the permit, then confirm the purchase…" doneText="Shares bought." />
      {investor.shares > 0n && <AddTokenButton address={token.address} symbol="ELMC" decimals={0} />}
    </Step>
  );
}
