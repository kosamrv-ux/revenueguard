import { render, screen } from "@testing-library/react";
import { describe, it, expect } from "vitest";
import { SeverityBadge } from "@/components/ui/SeverityBadge";
import type { AnomalySeverity } from "@/types";

describe("SeverityBadge", () => {
  const severities: AnomalySeverity[] = ["critical", "high", "medium", "low"];

  severities.forEach((severity) => {
    it(`renders ${severity} badge with correct label`, () => {
      render(<SeverityBadge severity={severity} />);
      const labels: Record<AnomalySeverity, string> = {
        critical: "Critical",
        high: "High",
        medium: "Medium",
        low: "Low",
      };
      expect(screen.getByText(labels[severity])).toBeInTheDocument();
    });
  });

  it("applies badge-critical class for critical severity", () => {
    const { container } = render(<SeverityBadge severity="critical" />);
    expect(container.firstChild).toHaveClass("badge-critical");
  });

  it("applies badge-high class for high severity", () => {
    const { container } = render(<SeverityBadge severity="high" />);
    expect(container.firstChild).toHaveClass("badge-high");
  });
});
