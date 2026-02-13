import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen, fireEvent, waitFor } from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import AlertsPage from "@/pages/AlertsPage";
import { apiClient } from "@/api/client";

vi.mock("@/api/client", () => ({
  apiClient: {
    get: vi.fn(),
    post: vi.fn(),
  },
}));

vi.mock("@/contexts/AuthContext", () => ({
  useAuth: () => ({ activeOrgId: 1 }),
}));

const mockAlerts = [
  {
    id: 1,
    attributes: {
      channel: "email",
      severity: "critical",
      status: "sent",
      sent_at: "2026-02-12T10:00:00Z",
      resolved_at: null,
      message: "Revenue spike detected on Enterprise plan",
      anomaly_type: "revenue_spike",
      revenue_stream_name: "Enterprise Monthly",
    },
  },
  {
    id: 2,
    attributes: {
      channel: "slack",
      severity: "medium",
      status: "resolved",
      sent_at: "2026-02-11T08:00:00Z",
      resolved_at: "2026-02-11T09:00:00Z",
      message: null,
      anomaly_type: "revenue_drop",
      revenue_stream_name: "SMB Quarterly",
    },
  },
];

describe("AlertsPage", () => {
  beforeEach(() => {
    vi.mocked(apiClient.get).mockResolvedValue({ data: { data: mockAlerts } });
  });

  it("renders the page heading", async () => {
    render(
      <MemoryRouter>
        <AlertsPage />
      </MemoryRouter>
    );
    expect(await screen.findByText("Alerts")).toBeInTheDocument();
  });

  it("displays alert entries after loading", async () => {
    render(
      <MemoryRouter>
        <AlertsPage />
      </MemoryRouter>
    );
    expect(await screen.findByText("Enterprise Monthly")).toBeInTheDocument();
    expect(screen.getByText("SMB Quarterly")).toBeInTheDocument();
  });

  it("shows critical badge count in header", async () => {
    render(
      <MemoryRouter>
        <AlertsPage />
      </MemoryRouter>
    );
    await screen.findByText("Enterprise Monthly");
    // 1 unresolved critical alert
    expect(screen.getByText("1 critical")).toBeInTheDocument();
  });

  it("calls resolve API when Resolve button clicked", async () => {
    vi.mocked(apiClient.post).mockResolvedValue({});
    render(
      <MemoryRouter>
        <AlertsPage />
      </MemoryRouter>
    );
    await screen.findByText("Enterprise Monthly");

    const resolveBtn = screen.getAllByText("Resolve")[0];
    fireEvent.click(resolveBtn);

    await waitFor(() => {
      expect(apiClient.post).toHaveBeenCalledWith(
        expect.stringContaining("/alerts/1/resolve")
      );
    });
  });

  it("shows empty state when no alerts match filter", async () => {
    vi.mocked(apiClient.get).mockResolvedValue({ data: { data: [] } });
    render(
      <MemoryRouter>
        <AlertsPage />
      </MemoryRouter>
    );
    expect(await screen.findByText("No alerts match the current filter")).toBeInTheDocument();
  });

  it("renders severity tabs for filtering", async () => {
    render(
      <MemoryRouter>
        <AlertsPage />
      </MemoryRouter>
    );
    await screen.findByText("Enterprise Monthly");
    expect(screen.getByText("All")).toBeInTheDocument();
    expect(screen.getByText("Pending")).toBeInTheDocument();
    expect(screen.getByText("Resolved")).toBeInTheDocument();
  });
});
