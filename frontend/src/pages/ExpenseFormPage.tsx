import React, { useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import axios from "axios";
import { createExpense, getExpense, updateExpense } from "../api/expenses";
import { listCategories } from "../api/categories";
import { type Category } from "../types";

export default function ExpenseFormPage() {
  const { id } = useParams();
  const isEdit = Boolean(id);
  const navigate = useNavigate();

  const [categories, setCategories] = useState<Category[]>([]);
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [amount, setAmount] = useState("");
  const [categoryId, setCategoryId] = useState<string>("");
  const [spentOn, setSpentOn] = useState("");

  const [loading, setLoading] = useState(isEdit);
  const [submitting, setSubmitting] = useState(false);
  const [fieldErrors, setFieldErrors] = useState<string[]>([]);
  const [formError, setFormError] = useState<string | null>(null);

  useEffect(() => {
    listCategories().then(setCategories).catch(() => setCategories([]));
  }, []);

  // Inactive categories can't be picked for a new selection (spec §3.4), but
  // if this draft already points at one (set before it was deactivated),
  // keep it selectable so the form doesn't silently drop the value.
  const selectableCategories = categories.filter(
    (c) => c.active !== false || String(c.id) === categoryId
  );

  useEffect(() => {
    if (!isEdit || !id) return;
    let cancelled = false;

    getExpense(id)
      .then((expense) => {
        if (cancelled) return;
        if (expense.status !== "draft") {
          setFormError("Only draft expenses can be edited.");
          return;
        }
        setTitle(expense.title);
        setDescription(expense.description ?? "");
        setAmount(expense.amount);
        setCategoryId(String(expense.category.id));
        setSpentOn(expense.spent_on);
      })
      .catch(() => setFormError("Couldn't load this expense."))
      .finally(() => !cancelled && setLoading(false));

    return () => {
      cancelled = true;
    };
  }, [id, isEdit]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setFormError(null);
    setFieldErrors([]);
    setSubmitting(true);

    const payload = {
      title,
      description: description || undefined,
      amount,
      category_id: Number(categoryId),
      spent_on: spentOn,
    };

    try {
      const expense = isEdit && id ? await updateExpense(id, payload) : await createExpense(payload);
      navigate(`/expenses/${expense.id}`, { replace: true });
    } catch (err) {
      if (axios.isAxiosError(err) && err.response?.status === 422) {
        const data = err.response.data as { errors?: string[]; error?: string };
        setFieldErrors(data.errors ?? (data.error ? [data.error] : ["Please fix the errors below."]));
      } else {
        setFormError("Couldn't save this expense. Please try again.");
      }
    } finally {
      setSubmitting(false);
    }
  };

  if (loading) return <p className="page-loading">Loading…</p>;

  return (
    <div className="page page-narrow">
      <h1>{isEdit ? "Edit expense" : "New expense"}</h1>

      {formError && <div className="alert alert-error">{formError}</div>}

      {fieldErrors.length > 0 && (
        <div className="alert alert-error">
          <ul>
            {fieldErrors.map((message) => (
              <li key={message}>{message}</li>
            ))}
          </ul>
        </div>
      )}

      <form className="card form" onSubmit={handleSubmit}>
        <label className="field">
          <span>Title</span>
          <input value={title} onChange={(e) => setTitle(e.target.value)} required maxLength={140} />
        </label>

        <label className="field">
          <span>Description (optional)</span>
          <textarea
            value={description}
            onChange={(e) => setDescription(e.target.value)}
            maxLength={2000}
            rows={3}
          />
        </label>

        <div className="field-row">
          <label className="field">
            <span>Amount</span>
            <input
              type="number"
              min="0.01"
              max="100000"
              step="0.01"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              required
            />
          </label>

          <label className="field">
            <span>Category</span>
            <select value={categoryId} onChange={(e) => setCategoryId(e.target.value)} required>
              <option value="" disabled>
                Select a category
              </option>
              {selectableCategories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
        </div>

        <label className="field">
          <span>Spent on</span>
          <input
            type="date"
            value={spentOn}
            max={new Date().toISOString().slice(0, 10)}
            onChange={(e) => setSpentOn(e.target.value)}
            required
          />
        </label>

        <div className="form-actions">
          <button className="btn btn-ghost" type="button" onClick={() => navigate(-1)}>
            Cancel
          </button>
          <button className="btn btn-primary" type="submit" disabled={submitting}>
            {submitting ? "Saving…" : "Save draft"}
          </button>
        </div>
      </form>
    </div>
  );
}
