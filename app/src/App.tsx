import type { ReactNode } from "react";
import { useAccount } from "wagmi";
import { ADDRESSES, CANAL_URL, CUSD, DEPLOYED, PROPERTY, REPO_URL } from "./contracts";
import { addressUrl, fmt, shortAddress } from "./format";
import { useInvestor, useProperty } from "./usePlinth";
import { Header } from "./components/Header";
import { BuildingArt } from "./components/BuildingArt";
import { Invest } from "./components/Invest";
import { CapTable, Income, Transfer } from "./components/Holdings";

export default function App() {
  const property = useProperty();
  const { address } = useAccount();
  const investor = useInvestor(address);
  const soldRatio = property.sharesForSale > 0n ? Number(property.sharesSold) / Number(property.sharesForSale) : 0;
  const pctSold = (soldRatio * 100).toLocaleString("en-US", { maximumFractionDigits: 1 });

  return (
    <div className="page" id="top">
      <Header />
      {!DEPLOYED && <p className="notice">Contracts are not deployed yet: addresses are filled in after deployment.</p>}

      <main>
        <section className="hero">
          <BuildingArt soldRatio={soldRatio} />
          <p className="eyebrow">Real-world assets · Live demo on Base Sepolia</p>
          <h1>Own a share of a building.</h1>
          <p className="lead">
            Plinth turns a property into compliant on-chain shares. Verified investors buy them with a stablecoin, collect
            rent automatically, and can trade them only within the rules a regulated offering needs: KYC, jurisdiction,
            ownership limits and lockups, all enforced by the token itself.
          </p>
          <div className="hero-actions">
            <a className="btn btn-primary" href="#invest">
              Invest in Elm Court
            </a>
            <a className="btn btn-ghost" href="#compliance">
              See the rules
            </a>
          </div>
          <dl className="hero-stats">
            <div>
              <dt>Offering sold</dt>
              <dd>
                {pctSold}% <span>of {Number(property.sharesForSale).toLocaleString("en-US")} shares</span>
              </dd>
            </div>
            <div>
              <dt>Price</dt>
              <dd>
                {fmt(property.price, 6, 0)} <span>cUSD / share</span>
              </dd>
            </div>
            <div>
              <dt>Shareholders</dt>
              <dd>{property.holderCount.toString()}</dd>
            </div>
            <div>
              <dt>Rent paid out</dt>
              <dd>
                {fmt(property.totalDistributed, 6, 0)} <span>cUSD</span>
              </dd>
            </div>
          </dl>
        </section>

        <section className="section" id="property">
          <div className="section-head">
            <p className="eyebrow">The asset</p>
            <h2>{PROPERTY.name}</h2>
            <p className="muted">A fictional 24-apartment building, split into 10,000 shares. Facts below are for the demo.</p>
          </div>
          <div className="property">
            <dl className="property-facts">
              <div>
                <dt>Apartments</dt>
                <dd>
                  {PROPERTY.units} <span>{PROPERTY.occupied} let</span>
                </dd>
              </div>
              <div>
                <dt>Valuation</dt>
                <dd>
                  {PROPERTY.valuation.toLocaleString("en-US")} <span>cUSD</span>
                </dd>
              </div>
              <div>
                <dt>Net rent</dt>
                <dd>
                  {PROPERTY.monthlyRent} <span>cUSD / month</span>
                </dd>
              </div>
              <div>
                <dt>Yield</dt>
                <dd>{((PROPERTY.monthlyRent * 12 * 100) / PROPERTY.valuation).toFixed(1)}%</dd>
              </div>
              <div>
                <dt>Shares</dt>
                <dd>
                  {property.maxSupply.toLocaleString()} <span>2,000 kept by the issuer</span>
                </dd>
              </div>
              <div>
                <dt>Raised</dt>
                <dd>
                  {fmt(property.raised, 6, 0)} <span>cUSD</span>
                </dd>
              </div>
            </dl>
            <div className="progress" aria-label={`${pctSold}% of the offering sold`}>
              <span style={{ width: `${Math.max(soldRatio * 100, 0.5)}%` }} />
            </div>
            <p className="muted small">
              {Number(property.sharesSold).toLocaleString("en-US")} of {Number(property.sharesForSale).toLocaleString("en-US")} shares sold to{" "}
              {property.buyerCount.toString()} {property.buyerCount === 1n ? "investor" : "investors"}. Every lit window on
              the facade above is one apartment's worth of shares sold.
            </p>
          </div>
        </section>

        <section className="section" id="invest">
          <div className="section-head">
            <p className="eyebrow">Invest</p>
            <h2>Three steps, about two minutes</h2>
          </div>
          <Invest />
        </section>

        <section className="section" id="income">
          <div className="section-head">
            <p className="eyebrow">Hold</p>
            <h2>Collect rent, trade within the rules</h2>
          </div>
          {address && investor.shares > 0n ? (
            <>
              <Income />
              <div className="two-col">
                <Transfer />
                <CapTable />
              </div>
            </>
          ) : (
            <div className="two-col">
              <article className="card muted-card">
                <h3>After you buy</h3>
                <ul className="checks">
                  <li>Your share of each rent payment accrues to your wallet and can be claimed any time.</li>
                  <li>Shares bought mid-month only earn from then on; nobody's past income moves.</li>
                  <li>You can send shares to other verified investors once the lockup ends.</li>
                </ul>
              </article>
              <CapTable />
            </div>
          )}
        </section>

        <section className="section" id="compliance">
          <div className="section-head">
            <p className="eyebrow">Enforced by the token</p>
            <h2>Compliance rules</h2>
            <p className="muted">
              Every transfer and every issuance asks <code>detectTransferRestriction</code> (ERC-1404) first. The same
              function powers the checks you see in this app.
            </p>
          </div>
          <div className="feature-grid">
            <Rule title="Verified investors only">
              Sender and recipient need valid KYC in the shared identity registry. KYC expires and must be renewed.
            </Rule>
            <Rule title="Jurisdictions">
              The issuer can block countries. Try the "Restricted jurisdiction" option in the KYC form to see it refuse.
            </Rule>
            <Rule title="Concentration limit">
              No investor may hold more than 1,000 shares (10%), apart from exempt wallets such as the issuer's treasury.
            </Rule>
            <Rule title="Holder cap and lockup">
              At most 2,000 holders, and new shares are locked for 5 minutes in the demo (6 to 12 months in practice).
            </Rule>
            <Rule title="Agent powers, on the record">
              Compliance agents can freeze a wallet, force a transfer (court order, lost keys) or redeem shares. Each is
              an on-chain event.
            </Rule>
            <Rule title="Income stays yours">
              A frozen wallet, or a paused token, can still claim rent it already earned. Distributions are exact even as
              shares change hands.
            </Rule>
          </div>
        </section>

        <section className="section">
          <div className="section-head">
            <h2>Verified contracts</h2>
            <p className="muted">Built on audited OpenZeppelin 5 modules. Tests run in CI on every commit.</p>
          </div>
          <ul className="contract-list">
            <ContractRow name="PlinthToken (ELMC)" note="Property shares, compliance, rent" address={ADDRESSES.token} />
            <ContractRow name="PlinthOffering" note="Primary sale at 5 cUSD per share" address={ADDRESSES.offering} />
            <ContractRow name="IdentityRegistry" note="KYC status, country and expiry per wallet" address={ADDRESSES.registry} />
            <ContractRow name="cUSD (from Canal)" note="Stablecoin for purchases and rent" address={CUSD} />
          </ul>
        </section>
      </main>

      <footer className="footer">
        <p>
          Plinth is a demo on Base Sepolia testnet. Elm Court is fictional and its shares have no value. Not audited. cUSD
          comes from <a href={CANAL_URL}>Canal</a>.
        </p>
        <a href={REPO_URL} target="_blank" rel="noreferrer">
          Source on GitHub
        </a>
      </footer>
    </div>
  );
}

function Rule({ title, children }: { title: string; children: ReactNode }) {
  return (
    <article className="feature">
      <h3>{title}</h3>
      <p className="muted">{children}</p>
    </article>
  );
}

function ContractRow({ name, note, address }: { name: string; note: string; address: string }) {
  return (
    <li>
      <div>
        <p className="contract-name">{name}</p>
        <p className="muted small">{note}</p>
      </div>
      <a className="mono" href={`${addressUrl(address)}#code`} target="_blank" rel="noreferrer">
        {shortAddress(address)} ↗
      </a>
    </li>
  );
}
