import { useBalance, useReadContracts } from "wagmi";
import { CUSD, DEPLOYED, erc20Abi, faucet, offering, registry, token, type Address } from "./contracts";

const r = <T,>(data: { result?: unknown }[] | undefined, i: number, fallback: T): T =>
  (data?.[i]?.result as T | undefined) ?? fallback;

/** Offering and token numbers for the hero, the building art and the cap table. */
export function useProperty() {
  const { data } = useReadContracts({
    contracts: [
      { ...offering, functionName: "sharesSold" },
      { ...offering, functionName: "sharesForSale" },
      { ...offering, functionName: "pricePerShare" },
      { ...offering, functionName: "raised" },
      { ...offering, functionName: "isOpen" },
      { ...token, functionName: "totalSupply" },
      { ...token, functionName: "maxSupply" },
      { ...token, functionName: "holderCount" },
      { ...token, functionName: "totalDistributed" },
      { ...token, functionName: "distributionCount" },
      { ...token, functionName: "lastDistributionAt" },
      { ...token, functionName: "maxBalance" },
      { ...token, functionName: "lockupPeriod" },
      { ...token, functionName: "holders", args: [0n, 50n] },
      { ...registry, functionName: "investorCount" },
      { ...offering, functionName: "buyerCount" },
    ],
    query: { enabled: DEPLOYED, refetchInterval: 20_000 },
  });
  const holders = r<readonly [readonly Address[], readonly bigint[]]>(data, 13, [[], []]);
  return {
    sharesSold: r(data, 0, 0n),
    sharesForSale: r(data, 1, 8_000n),
    price: r(data, 2, 5_000000n),
    raised: r(data, 3, 0n),
    isOpen: r(data, 4, false),
    totalSupply: r(data, 5, 0n),
    maxSupply: r(data, 6, 10_000n),
    holderCount: r(data, 7, 0n),
    totalDistributed: r(data, 8, 0n),
    distributionCount: r(data, 9, 0n),
    lastDistributionAt: Number(r(data, 10, 0n)),
    maxBalance: r(data, 11, 1_000n),
    lockupPeriod: Number(r(data, 12, 0n)),
    capTable: holders[0].map((account, i) => ({ account, shares: holders[1][i] })),
    investorCount: r(data, 14, 0n),
    buyerCount: r(data, 15, 0n),
  };
}

export type Identity = { country: number; expiresAt: bigint; verifiedAt: bigint };

/** Everything about the connected investor: KYC, shares, income, cUSD. */
export function useInvestor(address: Address | undefined) {
  const enabled = DEPLOYED && !!address;
  const eth = useBalance({ address, query: { enabled: !!address } });
  const { data } = useReadContracts({
    contracts: [
      { ...registry, functionName: "isVerified", args: [address!] },
      { ...registry, functionName: "identityOf", args: [address!] },
      { ...token, functionName: "balanceOf", args: [address!] },
      { ...token, functionName: "lockedUntil", args: [address!] },
      { ...token, functionName: "isFrozen", args: [address!] },
      { ...token, functionName: "claimableOf", args: [address!] },
      { ...token, functionName: "claimedOf", args: [address!] },
      { ...token, functionName: "earnedOf", args: [address!] },
      { address: CUSD, abi: erc20Abi, functionName: "balanceOf", args: [address!] },
      { address: CUSD, abi: erc20Abi, functionName: "allowance", args: [address!, offering.address] },
      { ...faucet, functionName: "nextClaimAt", args: [address!] },
    ],
    query: { enabled, refetchInterval: 15_000 },
  });
  const identity = r<Identity | undefined>(data, 1, undefined);
  const country = identity ? Number(identity.country) : 0;
  return {
    eth: eth.data?.value,
    verified: r(data, 0, false),
    identity,
    country,
    shares: r(data, 2, 0n),
    lockedUntil: Number(r(data, 3, 0n)),
    frozen: r(data, 4, false),
    claimable: r(data, 5, 0n),
    claimed: r(data, 6, 0n),
    earned: r(data, 7, 0n),
    cusd: r(data, 8, 0n),
    allowance: r(data, 9, 0n),
    nextFaucetAt: Number(r(data, 10, 0n)),
  };
}
