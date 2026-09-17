import React, { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import axios from "axios";
import { listExpenses, reimburseExpense } from "../api/expenses";
import { fetchReportSummary } from "../api/reports";
import { extractErrorMessage } from "../api/client";
import type { Expense, PaginationMeta, ReportRow } from "../types";
import Pagination from "../components/Pagination";

function firstOfMonthDaysAgo(days: number): string {
  const d = new Date();
  d.setDate(d.getDate() - days);
  return d.toISOString().slice(0, 10);
}

function ReimbursementSection() {
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [meta, setMeta] = useState<PaginationMeta | null>(null);
  const [page, setPage] = useState(1);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [refTarget, setRefTarget] = useState<number | null>(null);
  const [reference, setReference] = useState("");

  const load = () => {
    setLoading(true);
    setError(null);
    listExpenses({ status: "approved", scope: "all", page, per_page: 10, sort_by: "spent_on", sort_dir: "asc" })
      .then((res) => {
        setExpenses(res.expenses);
        setMeta(res.meta);
      })
      .catch((err) => setError(extractErrorMessage(err, "Couldn't load approved expenses.")))
      .finally(() => setLoading(false));
  };

  useEffect(load, [page]);

  const handleReimburse = async (id: number) => {
    if (!reference.trim()) return;
    setBusyId(id);
    setError(null);
    try {
      await reimburseExpense(id, reference);
      setRefTarget(null);
      setReference("");
      load();
    } catch (err) {
      setError(extractErrorMessage(err, "Couldn't mark this expense reimbursed."));
    } finally {
      setBusyId(null);
    }
  };

  return (
    <section className="card">
      <h2>Pending reimbursement</h2>
      {error && <div className="alert alert-error">{error}</div>}
      {loading ? (
        <p className="page-loading">Loading…</p>
      ) : expenses.length === 0 ? (
        <p className="empty-state">Nothing approved and waiting on reimbursement.</p>
      ) : (
        <table className="table">
          <thead>
            <tr>
              <th>Title</th>
              <th>Owner</th>
              <th>Category</th>
              <th>Amount</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            {expenses.map((expense) => (
              <React.Fragment key={expense.id}>
                <tr>
                  <td>
                    <Link to={`/expenses/${expense.id}`}>{expense.title}</Link>
                  </td>
                  <td>{expense.user.name}</td>
                  <td>{expense.category.name}</td>
                  <td>{expense.amount}</td>
                  <td className="table-actions">
                    <button
                      className="btn btn-primary btn-sm"
                      disabled={busyId === expense.id}
                      onClick={() => setRefTarget(expense.id)}
                    >
                      Mark reimbursed
                    </button>
                  </td>
                </tr>
                {refTarget === expense.id && (
                  <tr>
                    <td colSpan={5}>
                      <div className="inline-form">
                        <label className="field">
                          <span>Payment reference (required)</span>
                          <input value={reference} onChange={(e) => setReference(e.target.value)} />
                        </label>
                        <div className="form-actions">
                          <button
                            className="btn btn-ghost"
                            onClick={() => {
                              setRefTarget(null);
                              setReference("");
                            }}
                          >
                            Cancel
                          </button>
                          <button
                            className="btn btn-primary"
                            disabled={busyId === expense.id || !reference.trim()}
                            onClick={() => handleReimburse(expense.id)}
                          >
                            Confirm
                          </button>
                        </div>
                      </div>
                    </td>
                  </tr>
                )}
              </React.Fragment>
            ))}
          </tbody>
        </table>
      )}
      {meta && <Pagination meta={meta} onPageChange={setPage} />}
    </section>
  );
}

function ReportSection() {
  const [from, setFrom] = useState(firstOfMonthDaysAgo(90));
  const [to, setTo] = useState(firstOfMonthDaysAgo(0));
  const [rows, setRows] = useState<ReportRow[]>([]);
  const [loading, setLoading] = useState(false);
  const [unavailable, setUnavailable] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const runReport = () => {
    setLoading(true);
    setError(null);
    setUnavailable(false);
    fetchReportSummary(from, to)
      .then(setRows)
      .catch((err) => {
        if (axios.isAxiosError(err) && err.response?.status === 404) {
          setUnavailable(true);
        } else {
          setError(extractErrorMessage(err, "Couldn't load the report."));
        }
      })
      .finally(() => setLoading(false));
  };

  useEffect(runReport, []); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <section className="card">
      <h2>Report — approved &amp; reimbursed totals by category and month</h2>

      <div className="filters-bar">
        <label className="field-inline">
          <span>From</span>
          <input type="date" value={from} onChange={(e) => setFrom(e.target.value)} />
        </label>
        <label className="field-inline">
          <span>To</span>
          <input type="date" value={to} onChange={(e) => setTo(e.target.value)} />
        </label>
        <button className="btn btn-primary" onClick={runReport} disabled={loading}>
          {loading ? "Loading…" : "Run report"}
        </button>
      </div>

      {error && <div className="alert alert-error">{error}</div>}

      {unavailable ? (
        <p className="empty-state">
          The report endpoint (<code>GET /api/v1/reports/summary</code>) isn't live on the backend
          yet — this table will populate as soon as it ships.
        </p>
      ) : loading ? (
        <p className="page-loading">Loading…</p>
      ) : rows.length === 0 ? (
        <p className="empty-state">No approved or reimbursed expenses in this range.</p>
      ) : (
        <table className="table">
          <thead>
            <tr>
              <th>Month</th>
              <th>Category</th>
              <th>Approved total</th>
              <th>Approved count</th>
              <th>Reimbursed total</th>
              <th>Reimbursed count</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={`${row.month}-${row.category}`}>
                <td>{row.month}</td>
                <td>{row.category}</td>
                <td>{row.approved_total}</td>
                <td>{row.approved_count}</td>
                <td>{row.reimbursed_total}</td>
                <td>{row.reimbursed_count}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  );
}

export default function AdminPage() {
  return (
    <div className="page">
      <h1>Admin</h1>
      <ReimbursementSection />
      <ReportSection />
    </div>
  );
}
