import { create } from "zustand";
import { persist } from "zustand/middleware";
import type { AuthUser } from "@/types";
import { tokenStore } from "@/api/client";
import { authApi } from "@/api/endpoints";

interface AuthState {
  user: AuthUser | null;
  activeOrgId: number | null;
  isAuthenticated: boolean;
  isLoading: boolean;
  error: string | null;
  signIn: (email: string, password: string) => Promise<void>;
  signOut: () => Promise<void>;
  setActiveOrg: (orgId: number) => void;
}

// We intentionally don't use zustand's persist for token storage — tokens live in localStorage via tokenStore
export const useAuthStore = create<AuthState>()((set, get) => ({
  user: null,
  activeOrgId: null,
  isAuthenticated: !!tokenStore.get(),
  isLoading: false,
  error: null,

  signIn: async (email: string, password: string) => {
    set({ isLoading: true, error: null });
    try {
      const tokens = await authApi.signIn(email, password);
      tokenStore.set(tokens.accessToken);

      const firstOrgId = tokens.user.orgMemberships[0]?.orgId ?? null;

      set({
        user: tokens.user,
        activeOrgId: firstOrgId,
        isAuthenticated: true,
        isLoading: false,
        error: null,
      });
    } catch (err) {
      const message =
        err instanceof Error ? err.message : "Sign in failed. Check your credentials.";
      set({ isLoading: false, error: message, isAuthenticated: false });
      throw err;
    }
  },

  signOut: async () => {
    try {
      await authApi.signOut();
    } finally {
      tokenStore.clear();
      set({
        user: null,
        activeOrgId: null,
        isAuthenticated: false,
        isLoading: false,
        error: null,
      });
    }
  },

  setActiveOrg: (orgId: number) => {
    const { user } = get();
    const isMember = user?.orgMemberships.some((m) => m.orgId === orgId);
    if (!isMember) {
      console.error(`User is not a member of organization ${orgId}`);
      return;
    }
    set({ activeOrgId: orgId });
  },
}));
