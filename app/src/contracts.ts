import { parseAbi } from "viem";

export const CHAIN_ID = 84532; // Base Sepolia
export const EXPLORER = "https://sepolia.basescan.org";
export const REPO_URL = "https://github.com/0xAmirsadegh/plinth-rwa";
export const CANAL_URL = "https://canal-pay.netlify.app";

export type Address = `0x${string}`;

export const ZERO: Address = "0x0000000000000000000000000000000000000000";

/** Base Sepolia deployment (see the README's Deployments table). */
export const ADDRESSES: Record<"registry" | "token" | "offering", Address> = {
  registry: "0x0FcF141cbb209a2Ff45843ae778f40cc3a73593F",
  token: "0xe92eD7bEBc8F186617fbD25b415d8942D8aF4c8D",
  offering: "0x937b818E497DB8EbC5c83F3396e2a3486c7D93C3",
};

/** Rent and sale proceeds are paid in cUSD from the Canal project, and visitors get it from Canal's faucet. */
export const CUSD: Address = "0x190F1B0200b7aC3a288E5bA24F021F7F71640e5D";
export const CANAL_FAUCET: Address = "0x03120f69aa720Ae74d5d2243BeBAa0cC2D0f5d3D";

export const DEPLOYED = ADDRESSES.token !== ZERO;

/** Demo facts about the (fictional) property. On-chain numbers come from the contracts. */
export const PROPERTY = {
  name: "Elm Court Residences",
  units: 24,
  occupied: 23,
  valuation: 50_000, // cUSD
  monthlyRent: 300, // cUSD paid to holders per month (7.2% a year)
  yearBuilt: 2014,
};

export const registryAbi = parseAbi([
  "struct Identity { uint16 country; uint64 expiresAt; uint64 verifiedAt; }",
  "function isVerified(address investor) view returns (bool)",
  "function identityOf(address investor) view returns (Identity)",
  "function isCountryBlocked(uint16 country) view returns (bool)",
  "function investorCount() view returns (uint256)",
  "function registerIdentity(address investor, uint16 country, uint64 expiresAt)",
]);

export const tokenAbi = parseAbi([
  "function balanceOf(address account) view returns (uint256)",
  "function totalSupply() view returns (uint256)",
  "function maxSupply() view returns (uint256)",
  "function maxBalance() view returns (uint256)",
  "function maxHolders() view returns (uint256)",
  "function lockupPeriod() view returns (uint64)",
  "function lockedUntil(address account) view returns (uint64)",
  "function isFrozen(address account) view returns (bool)",
  "function paused() view returns (bool)",
  "function holderCount() view returns (uint256)",
  "function holders(uint256 offset, uint256 limit) view returns (address[] accounts, uint256[] balances)",
  "function detectTransferRestriction(address from, address to, uint256 value) view returns (uint8)",
  "function messageForTransferRestriction(uint8 code) pure returns (string)",
  "function transfer(address to, uint256 amount) returns (bool)",
  "function claim() returns (uint256)",
  "function claimableOf(address account) view returns (uint256)",
  "function claimedOf(address account) view returns (uint256)",
  "function earnedOf(address account) view returns (uint256)",
  "function totalDistributed() view returns (uint256)",
  "function distributionCount() view returns (uint256)",
  "function lastDistributionAt() view returns (uint64)",
  "function distribute(uint256 amount)",
]);

export const offeringAbi = parseAbi([
  "function buy(uint256 amount)",
  "function buyWithPermit(uint256 amount, uint256 deadline, uint8 v, bytes32 r, bytes32 s)",
  "function cost(uint256 amount) view returns (uint256)",
  "function available() view returns (uint256)",
  "function isOpen() view returns (bool)",
  "function pricePerShare() view returns (uint256)",
  "function sharesForSale() view returns (uint256)",
  "function sharesSold() view returns (uint256)",
  "function raised() view returns (uint256)",
  "function buyerCount() view returns (uint256)",
  "function eligibility(address buyer, uint256 amount) view returns (uint8)",
]);

export const erc20Abi = parseAbi([
  "function balanceOf(address account) view returns (uint256)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function approve(address spender, uint256 amount) returns (bool)",
  "function nonces(address owner) view returns (uint256)",
  "function eip712Domain() view returns (bytes1 fields, string name, string version, uint256 chainId, address verifyingContract, bytes32 salt, uint256[] extensions)",
]);

export const faucetAbi = parseAbi([
  "function tokenAmount() view returns (uint256)",
  "function ethAmount() view returns (uint256)",
  "function nextClaimAt(address account) view returns (uint256)",
  "function claimFor(address recipient)",
]);

export const registry = { address: ADDRESSES.registry, abi: registryAbi } as const;
export const token = { address: ADDRESSES.token, abi: tokenAbi } as const;
export const offering = { address: ADDRESSES.offering, abi: offeringAbi } as const;
export const faucet = { address: CANAL_FAUCET, abi: faucetAbi } as const;

/** ERC-1404 restriction messages, mirrored from PlinthToken for instant display. */
export const RESTRICTIONS: Record<number, string> = {
  0: "Allowed",
  1: "Transfers are paused",
  2: "Sender has no valid KYC",
  3: "Recipient has no valid KYC",
  4: "Sender is frozen",
  5: "Recipient is frozen",
  6: "Recipient's country is not eligible",
  7: "Recipient would exceed the 1,000-share limit",
  8: "Maximum number of holders reached",
  9: "Shares are still in lockup",
  10: "Not enough shares",
};

export const PERMIT_TYPES = {
  Permit: [
    { name: "owner", type: "address" },
    { name: "spender", type: "address" },
    { name: "value", type: "uint256" },
    { name: "nonce", type: "uint256" },
    { name: "deadline", type: "uint256" },
  ],
} as const;
