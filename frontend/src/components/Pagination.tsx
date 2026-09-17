import React from "react";
import { type PaginationMeta } from "../types";

export default function Pagination({
  meta,
  onPageChange,
}: {
  meta: PaginationMeta;
  onPageChange: (page: number) => void;
}) {
  if (meta.total_pages <= 1) return null;

  return (
    <div className="pagination">
      <button
        className="btn btn-ghost"
        disabled={meta.current_page <= 1}
        onClick={() => onPageChange(meta.current_page - 1)}
      >
        Previous
      </button>
      <span className="pagination-status">
        Page {meta.current_page} of {meta.total_pages} · {meta.total_count} total
      </span>
      <button
        className="btn btn-ghost"
        disabled={meta.current_page >= meta.total_pages}
        onClick={() => onPageChange(meta.current_page + 1)}
      >
        Next
      </button>
    </div>
  );
}
