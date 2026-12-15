import { parseSignature, type PublicClient } from "viem";
import { CHAIN_ID, PERMIT_TYPES, erc20Abi, type Address } from "./contracts";

type SignTypedData = (args: {
  domain: { name: string; version: string; chainId: number; verifyingContract: Address };
  types: typeof PERMIT_TYPES;
  primaryType: "Permit";
  message: { owner: Address; spender: Address; value: bigint; nonce: bigint; deadline: bigint };
}) => Promise<`0x${string}`>;

/**
 * Signs an EIP-2612 permit for exactly `value` and returns the pieces a contract's
 * `...WithPermit` function expects. The token's EIP-712 domain is read on-chain (EIP-5267).
 */
export async function signPermit(
  client: PublicClient,
  sign: SignTypedData,
  token: Address,
  owner: Address,
  spender: Address,
  value: bigint,
) {
  const [domain, nonce] = await Promise.all([
    client.readContract({ address: token, abi: erc20Abi, functionName: "eip712Domain" }),
    client.readContract({ address: token, abi: erc20Abi, functionName: "nonces", args: [owner] }),
  ]);
  const deadline = BigInt(Math.floor(Date.now() / 1000) + 20 * 60);
  const signature = await sign({
    domain: { name: domain[1], version: domain[2], chainId: Number(domain[3]) || CHAIN_ID, verifyingContract: domain[4] },
    types: PERMIT_TYPES,
    primaryType: "Permit",
    message: { owner, spender, value, nonce, deadline },
  });
  const { r, s, v, yParity } = parseSignature(signature);
  return { deadline, v: v !== undefined ? Number(v) : yParity + 27, r, s };
}
