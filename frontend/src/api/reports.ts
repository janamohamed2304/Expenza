import client from "./client";
import { type ReportRow } from "../types";

// NOTE: GET /api/v1/reports/summary is listed as "not implemented yet" in
// the backend README (§10). This calls it with the shape described in the
// spec (§3.7: total amount + count of approved/reimbursed expenses per
// category per month) and lets the caller handle a 404 until it ships.
export async function fetchReportSummary(from: string, to: string): Promise<ReportRow[]> {
  const res = await client.get<ReportRow[] | { rows: ReportRow[] }>("/reports/summary", {
    params: { from, to },
  });
  const data = res.data;
  return Array.isArray(data) ? data : data.rows;
}
