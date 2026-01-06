import React, { createContext, useContext, useEffect, useCallback } from "react";
import { useAuthStore } from "@/hooks/useAuthStore";
import { tokenStore } from "@/api/client";
import { authApi } from "@/api/endpoints";

interface AuthContextValue {
  isAuthenticated: boolean;
  isLoading: boolean;
  error: string | null;
  activeOrgId: number | null;
  signIn: (email: string, password: string) => Promise<void>;
  signOut: () => Promise<void>;
  refreshToken: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const store = useAuthStore();

  // Attempt token refresh on mount if a token exists but user is not loaded
  const refreshToken = useCallback(async () => {
    const token = tokenStore.get();
    if (!token || store.user) return;

    try {
      const result = await authApi.refreshToken();
      tokenStore.set(result.accessToken);
    } catch {
      // Token invalid — clear it
      tokenStore.clear();
      store.signOut();
    }
  }, [store]);

  useEffect(() => {
    refreshToken();
    // Refresh 5 minutes before token expiry (tokens are 24h by default)
    const REFRESH_INTERVAL_MS = 23 * 60 * 60 * 1000;
    const interval = setInterval(refreshToken, REFRESH_INTERVAL_MS);
    return () => clearInterval(interval);
  }, [refreshToken]);

  return (
    <AuthContext.Provider
      value={{
        isAuthenticated: store.isAuthenticated,
        isLoading: store.isLoading,
        error: store.error,
        activeOrgId: store.activeOrgId,
        signIn: store.signIn,
        signOut: store.signOut,
        refreshToken,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext);
  if (!ctx) {
    throw new Error("useAuth must be used within an AuthProvider");
  }
  return ctx;
}
