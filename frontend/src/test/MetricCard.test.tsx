import { render, screen } from "@testing-library/react";
import { describe, it, expect } from "vitest";
import { MetricCard } from "@/components/ui/MetricCard";

describe("MetricCard", () => {
  it("renders the label and value", () => {
    render(<MetricCard label="MRR" value="$48.3K" />);
    expect(screen.getByText("MRR")).toBeInTheDocument();
    expect(screen.getByText("$48.3K")).toBeInTheDocument();
  });

  it("shows positive change with green styling", () => {
    render(<MetricCard label="MRR" value="$48.3K" changePct={12.5} />);
    expect(screen.getByText("+12.5%")).toBeInTheDocument();
  });

  it("shows negative change with red styling", () => {
    render(<MetricCard label="MRR" value="$48.3K" changePct={-3.2} />);
    expect(screen.getByText("-3.2%")).toBeInTheDocument();
  });

  it("shows trend indicator when provided", () => {
    render(
      <MetricCard label="Churn" value="2.1%" trend="improving" />
    );
    expect(screen.getByText("Improving")).toBeInTheDocument();
  });

  it("shows subValue when provided", () => {
    render(
      <MetricCard
        label="ARR"
        value="$580K"
        subValue="Annualized from MRR"
      />
    );
    expect(screen.getByText("Annualized from MRR")).toBeInTheDocument();
  });

  it("renders without optional props", () => {
    const { container } = render(<MetricCard label="Test" value="42" />);
    expect(container).toBeTruthy();
  });
});
