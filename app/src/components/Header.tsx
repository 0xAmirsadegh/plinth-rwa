import { useState } from "react";
import { useAccount, useConnect, useDisconnect, useSwitchChain } from "wagmi";
import { CHAIN_ID } from "../contracts";
import { addressUrl, errorMessage, shortAddress } from "../format";

export function Header() {
  return (
    <header className="header">
      <a className="brand" href="#top" aria-label="Plinth home">
        <PlinthMark size={28} />
        <span className="brand-name">Plinth</span>
      </a>
      <nav className="nav" aria-label="Sections">
        <a href="#property">Property</a>
        <a href="#invest">Invest</a>
        <a href="#income">Income</a>
        <a href="#compliance">Compliance</a>
      </nav>
      <div className="header-right">
        <span className="network-pill">
          <span className="dot" aria-hidden="true" />
          Base Sepolia
        </span>
        <WalletButton />
      </div>
    </header>
  );
}

/** Logo: a building standing on its plinth. */
export function PlinthMark({ size = 28 }: { size?: number }) {
  return (
    <svg className="brand-mark" aria-hidden="true" width={size} height={size} viewBox="0 0 32 32">
      <rect x="2" y="2" width="28" height="28" rx="7" fill="#A6492A" />
      <path d="M16 6.5 24.5 12H7.5z" fill="#fff" />
      <path d="M10 13.5v7M14 13.5v7M18 13.5v7M22 13.5v7" stroke="#fff" strokeWidth="2" strokeLinecap="round" />
      <rect x="7" y="22" width="18" height="3.5" rx="1" fill="#fff" />
    </svg>
  );
}

export function WalletButton() {
  const { address, isConnected, chainId } = useAccount();
  const { connectors, connect, isPending, error } = useConnect();
  const { disconnect } = useDisconnect();
  const { switchChain, isPending: switching } = useSwitchChain();
  const [open, setOpen] = useState(false);

  if (isConnected && address) {
    if (chainId !== CHAIN_ID) {
      return (
        <button className="btn btn-warn" onClick={() => switchChain({ chainId: CHAIN_ID })} disabled={switching}>
          {switching ? "Switching…" : "Switch to Base Sepolia"}
        </button>
      );
    }
    return (
      <div className="account">
        <a className="account-chip" href={addressUrl(address)} target="_blank" rel="noreferrer">
          <span className="dot" aria-hidden="true" />
          {shortAddress(address)}
        </a>
        <button className="btn btn-ghost btn-sm" onClick={() => disconnect()}>
          Disconnect
        </button>
      </div>
    );
  }

  // EIP-6963 discovers each installed wallet; hide the generic fallback when real ones exist.
  const wallets = connectors.length > 1 ? connectors.filter((c) => c.id !== "injected") : connectors;
  const hasBrowserWallet = typeof window !== "undefined" && "ethereum" in window;

  if (wallets.length === 1 && wallets[0].id === "injected" && !hasBrowserWallet) {
    return (
      <a className="btn btn-primary" href="https://metamask.io/download/" target="_blank" rel="noreferrer">
        Install a wallet
      </a>
    );
  }

  if (wallets.length === 1) {
    return (
      <div className="wallet-wrap">
        <button className="btn btn-primary" onClick={() => connect({ connector: wallets[0] })} disabled={isPending}>
          {isPending ? "Connecting…" : "Connect wallet"}
        </button>
        {error && <p className="field-error">{errorMessage(error)}</p>}
      </div>
    );
  }

  return (
    <div className="wallet-wrap">
      <button className="btn btn-primary" onClick={() => setOpen((o) => !o)} aria-expanded={open} disabled={isPending}>
        {isPending ? "Connecting…" : "Connect wallet"}
      </button>
      {open && (
        <div className="wallet-menu" role="menu">
          {wallets.map((connector) => (
            <button
              key={connector.uid}
              className="wallet-option"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                connect({ connector });
              }}
            >
              {connector.icon && <img src={connector.icon} alt="" width={22} height={22} />}
              {connector.name}
            </button>
          ))}
        </div>
      )}
      {error && <p className="field-error">{errorMessage(error)}</p>}
    </div>
  );
}
