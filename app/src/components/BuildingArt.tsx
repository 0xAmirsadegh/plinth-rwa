/**
 * Elm Court's facade: 24 apartments, one window each. Windows light up as investors buy shares,
 * so the picture is a live chart of how much of the offering has sold.
 */
export function BuildingArt({ soldRatio }: { soldRatio: number }) {
  const floors = 6;
  const perFloor = 4;
  const lit = Math.round(Math.min(1, Math.max(0, soldRatio)) * floors * perFloor);
  const windows = [];
  for (let f = 0; f < floors; f++) {
    for (let c = 0; c < perFloor; c++) {
      // Fill from the ground floor up, left to right.
      const index = (floors - 1 - f) * perFloor + c;
      const on = index < lit;
      windows.push(
        <rect
          key={`${f}-${c}`}
          x={98 + c * 60}
          y={94 + f * 38}
          width={34}
          height={26}
          rx={2}
          fill={on ? "var(--accent)" : "var(--window)"}
          stroke="var(--ink)"
          strokeWidth={1.5}
        />,
      );
    }
  }
  return (
    <svg className="hero-art" viewBox="0 0 420 420" role="img" aria-label={`${lit} of 24 apartments' worth of shares sold`}>
      <path d="M70 70 210 22 350 70Z" fill="var(--surface)" stroke="var(--ink)" strokeWidth={2} strokeLinejoin="round" />
      <rect x="62" y="70" width="296" height="12" fill="var(--ink)" />
      <rect x="78" y="82" width="264" height="268" fill="var(--surface)" stroke="var(--ink)" strokeWidth={2} />
      {windows}
      <rect x="192" y="318" width="36" height="32" rx="2" fill="var(--ink)" />
      <rect x="40" y="350" width="340" height="22" fill="var(--accent)" />
      <rect x="26" y="372" width="368" height="18" fill="var(--ink)" />
    </svg>
  );
}
