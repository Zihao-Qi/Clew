/** A pairing code as typed, shown as Clew shows it: "123 456" (digits only, six at most). */
export function asPairingCode(typed: string): string {
  const digits = typed.replace(/\D/g, "").slice(0, 6);
  return digits.length > 3 ? `${digits.slice(0, 3)} ${digits.slice(3)}` : digits;
}
