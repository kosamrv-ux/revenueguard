import { Navigate, useLocation } from "react-router-dom";
import { useAuth } from "@/contexts/AuthContext";

interface ProtectedRouteProps {
  children: React.ReactNode;
  requiredRole?: "owner" | "analyst" | "viewer";
}

/**
 * Wraps routes that require an authenticated session.
 * Redirects unauthenticated users to /login, preserving the intended destination
 * in location state so the login page can redirect back after sign-in.
 *
 * If `requiredRole` is specified, the user's role in the active organization is
 * checked. Insufficient role renders a 403 page instead of redirecting.
 */
export function ProtectedRoute({ children, requiredRole }: ProtectedRouteProps) {
  const { isAuthenticated, activeOrgId } = useAuth();
  const location = useLocation();

  if (!isAuthenticated) {
    return <Navigate to="/login" state={{ from: location }} replace />;
  }

  if (requiredRole && activeOrgId !== null) {
    // Role check is informational here — the API enforces it server-side.
    // Client-side check prevents rendering analyst-only UI for viewers.
    const store = window.__revenueguard_auth_store?.getState();
    const membership = store?.user?.orgMemberships?.find(
      (m: { orgId: number }) => m.orgId === activeOrgId
    );
    const roleHierarchy: Record<string, number> = { viewer: 0, analyst: 1, owner: 2 };
    const userLevel = roleHierarchy[membership?.role ?? "viewer"] ?? 0;
    const requiredLevel = roleHierarchy[requiredRole] ?? 0;

    if (userLevel < requiredLevel) {
      return (
        <div className="flex items-center justify-center h-full">
          <div className="text-center">
            <h2 className="text-xl font-semibold text-gray-900">Access Restricted</h2>
            <p className="mt-2 text-gray-500">
              You need {requiredRole} permissions to view this page.
            </p>
          </div>
        </div>
      );
    }
  }

  return <>{children}</>;
}
