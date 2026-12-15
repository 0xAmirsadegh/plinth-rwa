/** Countries offered in the demo KYC form (ISO 3166-1 numeric codes). Shared by the UI and /api/kyc. */
export const COUNTRIES: { code: number; name: string }[] = [
  { code: 124, name: "Canada" },
  { code: 840, name: "United States" },
  { code: 826, name: "United Kingdom" },
  { code: 276, name: "Germany" },
  { code: 250, name: "France" },
  { code: 528, name: "Netherlands" },
  { code: 756, name: "Switzerland" },
  { code: 784, name: "United Arab Emirates" },
  { code: 702, name: "Singapore" },
  { code: 36, name: "Australia" },
  { code: 392, name: "Japan" },
  { code: 76, name: "Brazil" },
  // Blocked on-chain at deployment to demonstrate the jurisdiction rule.
  { code: 999, name: "Restricted jurisdiction (demo)" },
];

export const BLOCKED_DEMO_COUNTRY = 999;

export function countryName(code: number | undefined): string {
  return COUNTRIES.find((c) => c.code === code)?.name ?? (code ? `Country ${code}` : "—");
}
