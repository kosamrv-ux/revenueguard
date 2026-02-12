import { BrowserRouter, Routes, Route, Navigate } from "react-router-dom";
import { AuthProvider } from "@/contexts/AuthContext";
import { ProtectedRoute } from "@/components/auth/ProtectedRoute";
import { DashboardLayout } from "@/components/ui/DashboardLayout";
import ExecutiveDashboardPage from "@/pages/ExecutiveDashboardPage";
import AnomaliesPage from "@/pages/AnomaliesPage";
import BillingRecordsPage from "@/pages/BillingRecordsPage";
import AuditReportsPage from "@/pages/AuditReportsPage";
import AlertsPage from "@/pages/AlertsPage";
import ForecastPage from "@/pages/ForecastPage";
import AnalyticsDashboardPage from "@/pages/AnalyticsDashboardPage";
import CohortRetentionPage from "@/pages/CohortRetentionPage";
import OrganizationSettingsPage from "@/pages/OrganizationSettingsPage";
import LoginPage from "@/pages/LoginPage";
import RegisterPage from "@/pages/RegisterPage";
import NotFoundPage from "@/pages/NotFoundPage";

export default function App() {
  return (
    <BrowserRouter>
      <AuthProvider>
        <Routes>
          {/* Public routes */}
          <Route path="/login" element={<LoginPage />} />
          <Route path="/register" element={<RegisterPage />} />

          {/* Protected app routes */}
          <Route
            path="/"
            element={
              <ProtectedRoute>
                <DashboardLayout />
              </ProtectedRoute>
            }
          >
            <Route index element={<Navigate to="/dashboard" replace />} />
            <Route path="dashboard" element={<ExecutiveDashboardPage />} />
            <Route path="anomalies" element={<AnomaliesPage />} />
            <Route path="billing" element={<BillingRecordsPage />} />
            <Route path="alerts" element={<AlertsPage />} />
            <Route path="forecast" element={<ForecastPage />} />
            <Route path="analytics" element={<AnalyticsDashboardPage />} />
            <Route path="cohort-retention" element={<CohortRetentionPage />} />

            {/* Analyst+ routes */}
            <Route
              path="audit-reports"
              element={
                <ProtectedRoute requiredRole="analyst">
                  <AuditReportsPage />
                </ProtectedRoute>
              }
            />

            {/* Owner-only routes */}
            <Route
              path="settings"
              element={
                <ProtectedRoute requiredRole="owner">
                  <OrganizationSettingsPage />
                </ProtectedRoute>
              }
            />
          </Route>

          <Route path="*" element={<NotFoundPage />} />
        </Routes>
      </AuthProvider>
    </BrowserRouter>
  );
}
