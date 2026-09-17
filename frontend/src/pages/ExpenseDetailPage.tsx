import React, { useEffect, useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import {
  approveExpense,
  deleteExpense,
  getExpense,
  reimburseExpense,
  rejectExpense,
  reopenExpense,
  submitExpense,
} from "../api/expenses";
import { extractErrorMessage } from "../api/client";
import { useAuth } from "../context/AuthContext";
import { type Expense } from "../types";
import StatusBadge from "../components/StatusBadge";
import HistoryTimeline from "../components/HistoryTimeline";

export default function ExpenseDetailPage() {
  const { id } = useParams();
  const navigate = useNavigate();
  const { user } = useAuth();

  const [expense, setExpense] = useState<Expense | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const [rejectComment, setRejectComment] = useState("");
  const [showRejectBox, setShowRejectBox] = useState(false);
  const [paymentReference, setPaymentReference] = useState("");
  const [showReimburseBox, setShowReimburseBox] = useState(false);

  const load = () => {
    if (!id) return;
    setLoading(true);
    getExpense(id)
      .then(setExpense)
      .catch((err) => setError(extractErrorMessage(err, "This expense could not be found.")))
      .finally(() => setLoading(false));
  };

  useEffect(load, [id]);

  if (loading) return <p className="page-loading">Loading…</p>;
  if (error) return <div className="page alert alert-error">{error}</div>;
  if (!expense || !user) return null;

  const isOwner = expense.user.id === user.id;
  const isReviewerRole = user.role === "manager" || user.role === "admin";
  const canEdit = isOwner && expense.status === "draft";
  const canSubmit = isOwner && expense.status === "draft";
  const canReopen = isOwner && expense.status === "rejected";
  // The server is the source of truth on eligibility (team membership etc. —
  // see backend Expense#eligible_reviewer?); this only hides buttons that
  // are obviously not applicable so the UI isn't cluttered with actions that
  // will always 403/404. A denied attempt still shows the server's message.
  const canReview = isReviewerRole && expense.status === "submitted" && !isOwner;
  const canReimburse = user.role === "admin" && expense.status === "approved";

  const runAction = async (fn: () => Promise<Expense>) => {
    setBusy(true);
    setActionError(null);
    try {
      const updated = await fn();
      setExpense(updated);
      setShowRejectBox(false);
      setShowReimburseBox(false);
      setRejectComment("");
      setPaymentReference("");
    } catch (err) {
      setActionError(extractErrorMessage(err, "That action couldn't be completed."));
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async () => {
    if (!confirm("Delete this draft? This can't be undone.")) return;
    setBusy(true);
    setActionError(null);
    try {
      await deleteExpense(expense.id);
      navigate("/expenses", { replace: true });
    } catch (err) {
      setActionError(extractErrorMessage(err, "Couldn't delete this draft."));
      setBusy(false);
    }
  };

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1>{expense.title}</h1>
        <StatusBadge status={expense.status} />
      </div>

      {actionError && <div className="alert alert-error">{actionError}</div>}

      <div className="card detail-grid">
        <div>
          <span className="detail-label">Owner</span>
          <p>{expense.user.name}</p>
        </div>
        <div>
          <span className="detail-label">Category</span>
          <p>{expense.category.name}</p>
        </div>
        <div>
          <span className="detail-label">Amount</span>
          <p>{expense.amount}</p>
        </div>
        <div>
          <span className="detail-label">Spent on</span>
          <p>{expense.spent_on}</p>
        </div>
        <div>
          <span className="detail-label">Submitted</span>
          <p>{expense.submitted_at ? new Date(expense.submitted_at).toLocaleString() : "—"}</p>
        </div>
        <div>
          <span className="detail-label">Payment reference</span>
          <p>{expense.payment_reference || "—"}</p>
        </div>
        {expense.description && (
          <div className="detail-full">
            <span className="detail-label">Description</span>
            <p>{expense.description}</p>
          </div>
        )}
      </div>

      <div className="action-bar">
        {canEdit && (
          <Link className="btn btn-ghost" to={`/expenses/${expense.id}/edit`}>
            Edit
          </Link>
        )}
        {canEdit && (
          <button className="btn btn-danger" disabled={busy} onClick={handleDelete}>
            Delete
          </button>
        )}
        {canSubmit && (
          <button
            className="btn btn-primary"
            disabled={busy}
            onClick={() => runAction(() => submitExpense(expense.id))}
          >
            Submit
          </button>
        )}
        {canReopen && (
          <button
            className="btn btn-primary"
            disabled={busy}
            onClick={() => runAction(() => reopenExpense(expense.id))}
          >
            Reopen as draft
          </button>
        )}
        {canReview && (
          <button
            className="btn btn-primary"
            disabled={busy}
            onClick={() => runAction(() => approveExpense(expense.id))}
          >
            Approve
          </button>
        )}
        {canReview && (
          <button className="btn btn-danger" disabled={busy} onClick={() => setShowRejectBox(true)}>
            Reject
          </button>
        )}
        {canReimburse && (
          <button className="btn btn-primary" disabled={busy} onClick={() => setShowReimburseBox(true)}>
            Mark reimbursed
          </button>
        )}
      </div>

      {showRejectBox && (
        <div className="card inline-form">
          <label className="field">
            <span>Reason for rejection (required)</span>
            <textarea
              value={rejectComment}
              onChange={(e) => setRejectComment(e.target.value)}
              rows={2}
            />
          </label>
          <div className="form-actions">
            <button className="btn btn-ghost" onClick={() => setShowRejectBox(false)}>
              Cancel
            </button>
            <button
              className="btn btn-danger"
              disabled={busy || !rejectComment.trim()}
              onClick={() => runAction(() => rejectExpense(expense.id, rejectComment))}
            >
              Confirm rejection
            </button>
          </div>
        </div>
      )}

      {showReimburseBox && (
        <div className="card inline-form">
          <label className="field">
            <span>Payment reference (required)</span>
            <input
              value={paymentReference}
              onChange={(e) => setPaymentReference(e.target.value)}
            />
          </label>
          <div className="form-actions">
            <button className="btn btn-ghost" onClick={() => setShowReimburseBox(false)}>
              Cancel
            </button>
            <button
              className="btn btn-primary"
              disabled={busy || !paymentReference.trim()}
              onClick={() => runAction(() => reimburseExpense(expense.id, paymentReference))}
            >
              Confirm reimbursement
            </button>
          </div>
        </div>
      )}

      <h2>History</h2>
      <HistoryTimeline history={expense.history ?? []} />
    </div>
  );
}
