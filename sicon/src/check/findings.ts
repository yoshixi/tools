export type Severity = "error" | "warn";

export type Finding = {
  severity: Severity;
  rule: string;
  element: string | null;
  message: string;
};

export function hasErrors(findings: Finding[]): boolean {
  return findings.some((f) => f.severity === "error");
}

export function formatFindings(findings: Finding[]): string {
  if (findings.length === 0) return "ok — no issues";
  return findings
    .map((f) => {
      const el = f.element ? ` ${f.element}` : "";
      return `${f.severity} [${f.rule}]${el}: ${f.message}`;
    })
    .join("\n");
}