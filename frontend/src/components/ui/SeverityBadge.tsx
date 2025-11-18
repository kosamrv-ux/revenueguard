import type { AnomalySeverity } from "@/types";

interface SeverityBadgeProps {
  severity: AnomalySeverity;
}

const SEVERITY_CONFIG: Record<
  AnomalySeverity,
  { label: string; className: string }
> = {
  critical: { label: "Critical", className: "badge-critical" },
  high: { label: "High", className: "badge-high" },
  medium: { label: "Medium", className: "badge-medium" },
  low: { label: "Low", className: "badge-low" },
};

export function SeverityBadge({ severity }: SeverityBadgeProps) {
  const config = SEVERITY_CONFIG[severity];
  return <span className={config.className}>{config.label}</span>;
}
