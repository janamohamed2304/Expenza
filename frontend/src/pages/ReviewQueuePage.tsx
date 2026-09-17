import React, { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { approveExpense, rejectExpense, reviewQueue } from "../api/expenses";
import { extractErrorMessage } from "../api/client";
import type { Expense, PaginationMeta } from "../types";
import Pagination from "../components/Pagination";

export default function ReviewQueuePage() {
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [meta, setMeta] = useState<PaginationMeta | null>(null);
  const [page, setPage] = useState(1);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [rejectTarget, setRejectTarget] = useState<number | null>(null);
  const [comment, setComment] = useState("");

  const load = () => {
    setLoading(true);
    setError(null);
    reviewQueue(page)
      .then((res) => {
        setExpenses(res.expenses);
        setMeta(res.meta);
      })
      .catch((err) => setError(extractErrorMessage(err, "Couldn't load the review queue.")))
      .finally(() => setLoading(false));
  };

  useEffect(load, [page]);

  const handleApprove = async (id: number) => {
    setBusyId(id);
    setError(null);
    try {
      await approveExpense(id);
      load();
    } catch (err) {
      setError(extractErrorMessage(err, "Couldn't approve this expense."));
    } finally {
      setBusyId(null);
    }
  };

  const handleReject = async (id: number) => {
    if (!comment.trim()) return;
    setBusyId(id);
    setError(null);
    try {
      await rejectExpense(id, comment);
      setRejectTarget(null);
      setComment("");
      load();
    } catch (err) {
      setError(extractErrorMessage(err, "Couldn't reject this expense."));
    } finally {
      setBusyId(null);
    }
  };

  return (
    <div className="page">
      <h1>Review queue</h1>
      <p className="page-subtitle">Expenses waiting on your decision.</p>

      {error && <div className="alert alert-error">{error}</div>}

      {loading ? (
        <p className="page-loading">Loading…</p>
      ) : expenses.length === 0 ? (
        <p className="empty-state">Nothing waiting for review right now.</p>
      ) : (
        <table className="table">
          <thead>
            <tr>
              <th>Title</th>
              <th>Submitted by</th>
              <th>Category</th>
              <th>Amount</th>
              <th>Spent on</th>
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
                  <td>{expense.spent_on}</td>
                  <td className="table-actions">
                    <button
                      className="btn btn-primary btn-sm"
                      disabled={busyId === expense.id}
                      onClick={() => handleApprove(expense.id)}
                    >
                      Approve
                    </button>
                    <button
                      className="btn btn-danger btn-sm"
                      disabled={busyId === expense.id}
                      onClick={() => setRejectTarget(expense.id)}
                    >
                      Reject
                    </button>
                  </td>
                </tr>
                {rejectTarget === expense.id && (
                  <tr>
                    <td colSpan={6}>
                      <div className="inline-form">
                        <label className="field">
                          <span>Reason for rejection (required)</span>
                          <textarea
                            value={comment}
                            onChange={(e) => setComment(e.target.value)}
                            rows={2}
                          />
                        </label>
                        <div className="form-actions">
                          <button
                            className="btn btn-ghost"
                            onClick={() => {
                              setRejectTarget(null);
                              setComment("");
                            }}
                          >
                            Cancel
                          </button>
                          <button
                            className="btn btn-danger"
                            disabled={busyId === expense.id || !comment.trim()}
                            onClick={() => handleReject(expense.id)}
                          >
                            Confirm rejection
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
    </div>
  );
}
