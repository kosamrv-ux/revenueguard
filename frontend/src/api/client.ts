import axios, {
  type AxiosInstance,
  type AxiosRequestConfig,
  type InternalAxiosRequestConfig,
} from "axios";
import type { ApiError } from "@/types";

// -----------------------------------------------
// Token storage
// -----------------------------------------------

const TOKEN_KEY = "rg_access_token";

export const tokenStore = {
  get: (): string | null => localStorage.getItem(TOKEN_KEY),
  set: (token: string): void => localStorage.setItem(TOKEN_KEY, token),
  clear: (): void => localStorage.removeItem(TOKEN_KEY),
};

// -----------------------------------------------
// Axios instance
// -----------------------------------------------

const createApiClient = (): AxiosInstance => {
  const client = axios.create({
    baseURL: import.meta.env.VITE_API_BASE_URL || "",
    timeout: 30_000,
    headers: {
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    withCredentials: true, // Required for refresh token cookie
  });

  // Request interceptor: attach JWT
  client.interceptors.request.use((config: InternalAxiosRequestConfig) => {
    const token = tokenStore.get();
    if (token && config.headers) {
      config.headers.Authorization = `Bearer ${token}`;
    }
    return config;
  });

  // Response interceptor: handle token refresh and auth errors
  client.interceptors.response.use(
    (response) => response,
    async (error) => {
      const originalRequest = error.config as AxiosRequestConfig & {
        _retried?: boolean;
      };

      if (
        error.response?.status === 401 &&
        !originalRequest._retried &&
        !originalRequest.url?.includes("/auth/")
      ) {
        originalRequest._retried = true;

        try {
          const refreshResponse = await client.post("/auth/refresh");
          const newToken = refreshResponse.data.access_token as string;
          tokenStore.set(newToken);

          if (originalRequest.headers) {
            (originalRequest.headers as Record<string, string>).Authorization =
              `Bearer ${newToken}`;
          }

          return client(originalRequest);
        } catch {
          // Refresh failed — clear token and redirect to login
          tokenStore.clear();
          window.location.href = "/login";
          return Promise.reject(error);
        }
      }

      return Promise.reject(error);
    }
  );

  return client;
};

export const apiClient = createApiClient();

// -----------------------------------------------
// Typed API helpers
// -----------------------------------------------

export async function get<T>(
  url: string,
  params?: Record<string, unknown>
): Promise<T> {
  const response = await apiClient.get<T>(url, { params });
  return response.data;
}

export async function post<T>(url: string, data?: unknown): Promise<T> {
  const response = await apiClient.post<T>(url, data);
  return response.data;
}

export async function patch<T>(url: string, data?: unknown): Promise<T> {
  const response = await apiClient.patch<T>(url, data);
  return response.data;
}

export async function del<T>(url: string): Promise<T> {
  const response = await apiClient.delete<T>(url);
  return response.data;
}

// -----------------------------------------------
// Error extraction
// -----------------------------------------------

export function extractApiError(error: unknown): string {
  if (axios.isAxiosError(error)) {
    const apiError = error.response?.data as ApiError | undefined;
    if (apiError?.error?.message) {
      return apiError.error.message;
    }
    if (error.response?.status === 401) return "Session expired. Please sign in again.";
    if (error.response?.status === 403) return "You do not have permission to perform this action.";
    if (error.response?.status === 404) return "The requested resource was not found.";
    if (error.response?.status === 429) return "Too many requests. Please wait and try again.";
    if (error.response?.status && error.response.status >= 500) return "Server error. Our team has been notified.";
    return error.message;
  }
  if (error instanceof Error) return error.message;
  return "An unexpected error occurred.";
}
