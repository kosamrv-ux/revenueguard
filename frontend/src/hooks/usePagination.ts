import { useState, useCallback } from "react";

interface PaginationState {
  page: number;
  perPage: number;
}

interface PaginationActions {
  goToPage: (page: number) => void;
  nextPage: () => void;
  prevPage: () => void;
  setPerPage: (perPage: number) => void;
  reset: () => void;
}

/**
 * Reusable pagination hook for TanStack Query driven tables.
 * Automatically resets to page 1 when perPage changes.
 */
export function usePagination(
  initialPage = 1,
  initialPerPage = 25
): [PaginationState, PaginationActions] {
  const [page, setPage] = useState(initialPage);
  const [perPage, setPerPageState] = useState(initialPerPage);

  const goToPage = useCallback((newPage: number) => {
    setPage(newPage);
  }, []);

  const nextPage = useCallback(() => setPage((p) => p + 1), []);
  const prevPage = useCallback(() => setPage((p) => Math.max(1, p - 1)), []);

  const setPerPage = useCallback((newPerPage: number) => {
    setPerPageState(newPerPage);
    setPage(1);
  }, []);

  const reset = useCallback(() => {
    setPage(initialPage);
    setPerPageState(initialPerPage);
  }, [initialPage, initialPerPage]);

  return [
    { page, perPage },
    { goToPage, nextPage, prevPage, setPerPage, reset },
  ];
}
