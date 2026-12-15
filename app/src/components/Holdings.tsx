import { useState } from "react";
import { isAddress, getAddress } from "viem";
import { useAccount, useReadContract } from "wagmi";
import { PROPERTY, RESTRICTIONS, token, type Address } from "../contracts";
import { addressUrl, dateTime, duration, fmt, shortAddress } from "../format";
import { useNow } from "../useNow";
import { useInvestor, useProperty } from "../usePlinth";
import { useTx } from "../useTx";
import { useWrite } from "../useWrite";
import { TxStatus } from "./TxStatus";

/** Your shares and the rent they earn. Rent arrives hourly in the demo (one month per hour). */
export function Income() {
  const { address } = useAccount();
  const investor = useInvestor(address);
  const property = useProperty();
  const write = useWrite();
  const tx = useTx();
  const now = Math.floor(useNow(1000) / 1000);

  const ownership = property.totalSupply > 0n ? (Number(investor.shares) * 100) / Number(property.totalSupply) : 0;
  // Netlify runs the hourly job about a minute after the hour (UTC).
  const nextPayout = 3600 - ((now - 60) % 3600);
  const perShareMonth = property.totalSupply > 0n ? (PROPERTY.monthlyRent * 1e6) / Number(property.totalSupply) : 0;
  const yourMonth = perShareMonth * Number(investor.shares);
  const locked = investor.lockedUntil > now;

  return (
    <div className="two-col">
      <article className="card">
        <header className="card-head">
          <h3>Your position</h3>
        </header>
        <dl className="facts">
          <div>
            <dt>Shares</dt>
            <dd className="big">{investor.shares.toString()}</dd>
          </div>
          <div>
            <dt>Ownership</dt>
            <dd className="big">{ownership.toFixed(2)}%</dd>
          </div>
          <div>
            <dt>Rent per month</dt>
            <dd>{fmt(BigInt(Math.floor(yourMonth)))} cUSD</dd>
          </div>
          <div>
            <dt>Lockup</dt>
            <dd>{investor.shares === 0n ? "—" : locked ? `${duration(investor.lockedUntil - now)} left` : "Unlocked"}</dd>
          </div>
        </dl>
        {investor.frozen && <p className="tx tx-error">This wallet is frozen by a compliance agent. It can still claim rent.</p>}
      </article>

      <article className="card">
        <header className="card-head">
          <h3>Rental income</h3>
          <p className="muted">
            Paid in cUSD to every shareholder, pro rata. Demo clock: one month's rent ({PROPERTY.monthlyRent} cUSD) is
            paid every hour. Next payout in about {duration(nextPayout)}.
          </p>
        </header>
        <p className="claimable">
          {fmt(investor.claimable, 6, 4)} <span>cUSD to claim</span>
        </p>
        <p className="muted small">
          Earned {fmt(investor.earned, 6, 4)} · claimed {fmt(investor.claimed, 6, 4)}
        </p>
        <button
          className="btn btn-primary"
          disabled={investor.claimable === 0n || tx.busy}
          onClick={() => tx.run(() => write({ ...token, functionName: "claim" }))}
        >
          {tx.busy ? "Claiming…" : "Claim rent"}
        </button>
        <TxStatus tx={tx} doneText="Rent sent to your wallet." />
        <p className="muted small">
          {property.distributionCount.toString()} {property.distributionCount === 1n ? "payout" : "payouts"} so far, {fmt(property.totalDistributed, 6, 0)} cUSD in total
          {property.lastDistributionAt > 0 && `, last on ${dateTime(property.lastDistributionAt)}`}.
        </p>
      </article>
    </div>
  );
}

/** Send shares to another investor, with the compliance check shown before anything is signed. */
export function Transfer() {
  const { address } = useAccount();
  const investor = useInvestor(address);
  const write = useWrite();
  const tx = useTx();
  const [to, setTo] = useState("");
  const [amount, setAmount] = useState("1");

  const recipient = isAddress(to) ? (getAddress(to) as Address) : undefined;
  const shares = /^\d+$/.test(amount) ? BigInt(amount) : 0n;
  const { data: code } = useReadContract({
    ...token,
    functionName: "detectTransferRestriction",
    args: [address!, recipient!, shares],
    query: { enabled: !!address && !!recipient && shares > 0n, refetchInterval: 10_000 },
  });

  const status =
    !recipient || shares === 0n ? undefined : code === undefined ? "Checking the rules…" : RESTRICTIONS[Number(code)];

  return (
    <article className="card">
      <header className="card-head">
        <h3>Transfer shares</h3>
        <p className="muted">
          Shares move only between verified investors, within the limits. The token checks every rule on-chain; this
          form asks the same function first, so you see the answer before signing.
        </p>
      </header>
      <label className="field">
        <span className="field-label">Recipient</span>
        <input className="text-input mono" placeholder="0x…" value={to} onChange={(e) => setTo(e.target.value.trim())} />
      </label>
      <div className="input-row narrow-input">
        <input inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, ""))} aria-label="Shares" />
        <span className="unit">shares</span>
      </div>
      {status && (
        <p className={`rule-check ${code === 0 ? "ok" : code === undefined ? "" : "bad"}`}>
          {code === 0 ? "✓ " : code === undefined ? "" : "✗ "}
          {status}
        </p>
      )}
      <button
        className="btn btn-primary"
        disabled={code !== 0 || tx.busy || shares > investor.shares}
        onClick={() => tx.run(() => write({ ...token, functionName: "transfer", args: [recipient!, shares] }))}
      >
        {tx.busy ? "Sending…" : "Send shares"}
      </button>
      <TxStatus tx={tx} doneText="Shares transferred." />
    </article>
  );
}

/** Live cap table, read straight from the token. */
export function CapTable() {
  const { address } = useAccount();
  const property = useProperty();
  const rows = [...property.capTable].sort((a, b) => (b.shares > a.shares ? 1 : b.shares < a.shares ? -1 : 0));
  const total = property.totalSupply;
  const largest = rows[0]?.shares ?? 1n;

  return (
    <article className="card">
      <header className="card-head">
        <h3>Cap table</h3>
        <p className="muted">
          {property.holderCount.toString()} {property.holderCount === 1n ? "holder" : "holders"} of {Number(total).toLocaleString("en-US")} shares issued. Read from the token, no database.
        </p>
      </header>
      <ul className="cap-list">
        {rows.slice(0, 12).map((row) => {
          const pct = total > 0n ? (Number(row.shares) * 100) / Number(total) : 0;
          const bar = Number((row.shares * 1_000n) / (largest || 1n)) / 10;
          const me = !!address && row.account.toLowerCase() === address.toLowerCase();
          return (
            <li key={row.account} className={me ? "me" : ""}>
              <a className="mono" href={addressUrl(row.account)} target="_blank" rel="noreferrer">
                {shortAddress(row.account)}
              </a>
              {me && <span className="you">you</span>}
              <span className="cap-bar" aria-hidden="true">
                <span style={{ width: `${Math.max(bar, 1)}%` }} />
              </span>
              <span className="cap-num">
                {Number(row.shares).toLocaleString("en-US")} <span className="muted">· {pct.toFixed(2)}%</span>
              </span>
            </li>
          );
        })}
      </ul>
    </article>
  );
}
