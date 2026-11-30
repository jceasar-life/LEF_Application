// FICO is voluntarily self-reported by the applicant. No credit bureau is contacted.
// Keep one validator for both form saves and staff display.
export function parseOptionalFicoScore(raw) {
  const value = String(raw ?? '').trim();
  if (!value) return null;
  if (!/^\d{3}$/.test(value)) {
    throw new Error('FICO score must be a whole number from 300 to 850, or left blank.');
  }
  const fico = Number(value);
  if (fico < 300 || fico > 850) {
    throw new Error('FICO score must be a whole number from 300 to 850, or left blank.');
  }
  return fico;
}
