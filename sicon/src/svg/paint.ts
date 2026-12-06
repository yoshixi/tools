/** Skip geometry rules for invisible helper paths (e.g. Tabler clip rect). */
export function shapePaintsNothing(attrs: Record<string, string>): boolean {
  const stroke = (attrs.stroke ?? "currentcolor").trim().toLowerCase();
  const fill = (attrs.fill ?? "none").trim().toLowerCase();
  if (stroke !== "none") return false;
  return fill === "none" || fill === "transparent";
}