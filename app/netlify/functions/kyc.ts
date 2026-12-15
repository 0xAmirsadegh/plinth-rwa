// Demo KYC provider: POST /api/kyc { "address": "0x...", "country": 124 }
// A real provider would check documents first; this demo approves instantly and stores only what
// the chain needs: the wallet, an ISO country code and an expiry. No personal data is collected.
// The relayer holds AGENT_ROLE on the IdentityRegistry.
import { createPublicClient, createWalletClient, fallback, getAddress, http, isAddress, type Hex } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { baseSepolia } from "viem/chains";
import { ADDRESSES, registryAbi } from "../../src/contracts";
import { COUNTRIES } from "../../src/countries";
import { RPC_URLS } from "../../src/rpc";

const KYC_VALIDITY = 30 * 24 * 60 * 60; // 30 days

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

export default async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Use POST." }, 405);

  let address: unknown;
  let country: unknown;
  try {
    ({ address, country } = (await req.json()) as { address?: unknown; country?: unknown });
  } catch {
    return json({ error: "Invalid request body." }, 400);
  }
  if (typeof address !== "string" || !isAddress(address)) return json({ error: "Invalid wallet address." }, 400);
  if (!COUNTRIES.some((c) => c.code === country)) return json({ error: "Choose a country from the list." }, 400);

  const key = process.env.RELAYER_PRIVATE_KEY;
  if (!key) return json({ error: "KYC service is not configured." }, 500);

  const investor = getAddress(address);
  const account = privateKeyToAccount((key.startsWith("0x") ? key : `0x${key}`) as Hex);
  const urls = [process.env.RPC_URL, ...RPC_URLS].filter((u): u is string => !!u);
  const transport = fallback(urls.map((url) => http(url, { timeout: 8_000, retryCount: 1 })));
  const publicClient = createPublicClient({ chain: baseSepolia, transport });
  const walletClient = createWalletClient({ account, chain: baseSepolia, transport });

  try {
    const now = Math.floor(Date.now() / 1000);
    const current = await publicClient.readContract({
      address: ADDRESSES.registry,
      abi: registryAbi,
      functionName: "identityOf",
      args: [investor],
    });
    // Already verified for this country with more than a week left: nothing to do.
    if (current.country === country && Number(current.expiresAt) > now + 7 * 24 * 60 * 60) {
      return json({ already: true });
    }

    const { request } = await publicClient.simulateContract({
      account,
      address: ADDRESSES.registry,
      abi: registryAbi,
      functionName: "registerIdentity",
      args: [investor, country as number, BigInt(now + KYC_VALIDITY)],
    });
    const hash = await walletClient.writeContract(request);
    return json({ hash });
  } catch (error) {
    const e = error as { shortMessage?: string; message?: string };
    console.error("kyc failed", e.message);
    return json({ error: e.shortMessage ?? "Verification failed. Please try again." }, 502);
  }
};

export const config = { path: "/api/kyc" };
