import React from "react";
import { type ExpenseStatus } from "../types";

export default function StatusBadge({ status }: { status: ExpenseStatus }) {
  return <span className={`status-badge status-${status}`}>{status}</span>;
}
