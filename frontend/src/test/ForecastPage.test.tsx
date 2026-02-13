import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen } from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import ForecastPage from "@/pages/ForecastPage";
import { apiClient } from "@/api/client";

vi.mock("@/api/client", () => ({
  apiClient: {
    get: vi.fn(),
  },
}));

vi.mock("@/contexts/AuthContext", () => ({
  useAuth: () => ({ activeOrgId: 1 }),
}));

// Recharts renders SVG — stub it to simplify DOM assertions
vi.mock("recharts", () => ({
  ResponsiveContainer: ({ children }: { children: React.ReactNode }) => <div>{children}</div>,
  LineChart: ({ children }: { children: React.ReactNode }) => <div>{children}</div>,
  Line: () => null,
  XAxis: () => null,
  YAxis: () => null,
  CartesianGrid: () => null,
  Tooltip: () => null,
  Legend: () => null,
  ReferenceLine: () => null,
}));

const mockForecastData = {
  forecast: [
    { month: "2026-03-01", forecasted_mrr: 50000, lower_bound: 45000, upper_bound: 55000 },
    { month: "2026-04-01", forecasted_mrr: 52000, lower_bound: 46000, upper_bound: 58000 },
    { month: "2026-05-01", forecasted_mrr: 54000, lower_bound: 47000, upper_bound: 61000 },
  ],
  churn_risk: {
    score: 0.12,
    tier: "healthy",
    signals: {
      payment_failure_rate: 0.02,
      days_since_last_payment: 3,
      anomaly_frequency_per_month: 0.5,
      mrr_trend_pct: 0.04,
      invoice_dispute_count: 0,
    },
  },
  model_params: { alpha: 0.3, beta: 0.1, final_level: 50000, final_trend: 2000 },
  history_months_used: 6,
};

describe("ForecastPage", () => {
  beforeEach(() => {
    vi.mocked(apiClient.get).mockResolvedValue({ data: { data: mockForecastData } });
  });

  it("renders page heading", async () => {
    render(
      <MemoryRouter>
        <ForecastPage />
      </MemoryRouter>
    );
    expect(await screen.findByText("Revenue Forecast")).toBeInTheDocument();
  });

  it("displays churn risk tier banner for healthy org", async () => {
    render(
      <MemoryRouter>
        <ForecastPage />
      </MemoryRouter>
    );
    expect(await screen.findByText(/Churn Risk: Healthy/i)).toBeInTheDocument();
  });

  it("renders forecast table with months", async () => {
    render(
      <MemoryRouter>
        <ForecastPage />
      </MemoryRouter>
    );
    expect(await screen.findByText("2026-03-01")).toBeInTheDocument();
    expect(screen.getByText("2026-04-01")).toBeInTheDocument();
    expect(screen.getByText("2026-05-01")).toBeInTheDocument();
  });

  it("shows insufficient history message when forecast is empty", async () => {
    vi.mocked(apiClient.get).mockResolvedValue({
      data: { data: { ...mockForecastData, forecast: [], history_months_used: 2 } },
    });
    render(
      <MemoryRouter>
        <ForecastPage />
      </MemoryRouter>
    );
    expect(
      await screen.findByText(/Insufficient billing history/i)
    ).toBeInTheDocument();
  });

  it("renders horizon selector buttons", async () => {
    render(
      <MemoryRouter>
        <ForecastPage />
      </MemoryRouter>
    );
    await screen.findByText("Revenue Forecast");
    expect(screen.getByText("1M")).toBeInTheDocument();
    expect(screen.getByText("3M")).toBeInTheDocument();
    expect(screen.getByText("6M")).toBeInTheDocument();
  });

  it("displays payment failure rate from churn signals", async () => {
    render(
      <MemoryRouter>
        <ForecastPage />
      </MemoryRouter>
    );
    await screen.findByText(/Churn Risk/i);
    expect(screen.getByText(/2.0%/)).toBeInTheDocument();
  });
});
