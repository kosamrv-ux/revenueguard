import { useQuery } from "@tanstack/react-query";
import { anomaliesApi } from "@/api/endpoints";
import { useAuthStore } from "@/hooks/useAuthStore";

/**
 * Hook to get anomaly summary stats for use in the sidebar badge
 * and dashboard alert banners. Polls every 60 seconds.
 */
export function useAnomalyStats() {
  const activeOrgId = useAuthStore((s) => s.activeOrgId);

  return useQuery({
    queryKey: ["anomalies", "stats", activeOrgId],
    queryFn: async () => {
      const result = await anomaliesApi.list(activeOrgId!, {
        unacknowledged: true,
        perPage: 1,
      });
      return {
        unacknowledgedCount: result.meta.total,
        criticalCount: 0, // Would be a separate endpoint in production
      };
    },
    enabled: !!activeOrgId,
    refetchInterval: 60 * 1000,
    staleTime: 30 * 1000,
  });
}
