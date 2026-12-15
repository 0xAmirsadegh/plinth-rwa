// Scheduled function: pays one month of rent to all shareholders every hour.
// Real buildings pay monthly; the demo speeds the clock up so a visitor sees income within the
// hour. The relayer holds DISTRIBUTOR_ROLE and a cUSD budget for this. Netlify runs scheduled
// functions on the published deploy only.
import { createPublicClient, createWalletClient, fallback, http, maxUint256, type Hex } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { baseSepolia } from "viem/chains";
import { ADDRESSES, CUSD, PROPERTY, erc20Abi, tokenAbi } from "../../src/contracts";
import { RPC_URLS } from "../../src/rpc";

const RENT = BigInt(PROPERTY.monthlyRent) * 1_000_000n; // cUSD has 6 decimals
const MIN_GAP = 50 * 60; // never pay twice in the same hour, even if a run is retried

export default async () => {
  const key = process.env.RELAYER_PRIVATE_KEY;
  if (!key) {
    console.error("rent: relayer key is not configured");
    return;
  }
  const account = privateKeyToAccount((key.startsWith("0x") ? key : `0x${key}`) as Hex);
  const urls = [process.env.RPC_URL, ...RPC_URLS].filter((u): u is string => !!u);
  const transport = fallback(urls.map((url) => http(url, { timeout: 8_000, retryCount: 1 })));
  const publicClient = createPublicClient({ chain: baseSepolia, transport });
  const walletClient = createWalletClient({ account, chain: baseSepolia, transport });

  try {
    const [last, allowance] = await Promise.all([
      publicClient.readContract({ address: ADDRESSES.token, abi: tokenAbi, functionName: "lastDistributionAt" }),
      publicClient.readContract({
        address: CUSD,
        abi: erc20Abi,
        functionName: "allowance",
        args: [account.address, ADDRESSES.token],
      }),
    ]);
    if (Math.floor(Date.now() / 1000) - Number(last) < MIN_GAP) {
      console.log("rent: already paid this hour");
      return;
    }

    if (allowance < RENT) {
      const approve = await walletClient.writeContract({
        address: CUSD,
        abi: erc20Abi,
        functionName: "approve",
        args: [ADDRESSES.token, maxUint256],
      });
      await publicClient.waitForTransactionReceipt({ hash: approve, timeout: 20_000 });
    }

    const { request } = await publicClient.simulateContract({
      account,
      address: ADDRESSES.token,
      abi: tokenAbi,
      functionName: "distribute",
      args: [RENT],
    });
    const hash = await walletClient.writeContract(request);
    console.log("rent: distributed", hash);
  } catch (error) {
    console.error("rent: failed", (error as Error).message);
  }
};

export const config = { schedule: "@hourly" };
