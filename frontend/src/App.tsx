import React from "react";
import { Navigate, Route, Routes } from "react-router-dom";
import { AuthProvider, useAuth } from "./context/AuthContext";
import ProtectedRoute from "./components/ProtectedRoute";
import Navbar from "./components/Navbar";
import LoginPage from "./pages/LoginPage";
import MyExpensesPage from "./pages/MyExpensesPage";
import ExpenseFormPage from "./pages/ExpenseFormPage";
import ExpenseDetailPage from "./pages/ExpenseDetailPage";
import ReviewQueuePage from "./pages/ReviewQueuePage";
import AdminPage from "./pages/AdminPage";

function Shell() {
  const { user, loading } = useAuth();

  if (loading) {
    return <div className="page-loading full-screen">Loading ExpenseFlow…</div>;
  }

  return (
    <>
      {user && <Navbar />}
      <main className="app-main">
        <Routes>
          <Route path="/login" element={<LoginPage />} />

          <Route
            path="/expenses"
            element={
              <ProtectedRoute>
                <MyExpensesPage />
              </ProtectedRoute>
            }
          />
          <Route
            path="/expenses/new"
            element={
              <ProtectedRoute>
                <ExpenseFormPage />
              </ProtectedRoute>
            }
          />
          <Route
            path="/expenses/:id"
            element={
              <ProtectedRoute>
                <ExpenseDetailPage />
              </ProtectedRoute>
            }
          />
          <Route
            path="/expenses/:id/edit"
            element={
              <ProtectedRoute>
                <ExpenseFormPage />
              </ProtectedRoute>
            }
          />
          <Route
            path="/review-queue"
            element={
              <ProtectedRoute roles={["manager", "admin"]}>
                <ReviewQueuePage />
              </ProtectedRoute>
            }
          />
          <Route
            path="/admin"
            element={
              <ProtectedRoute roles={["admin"]}>
                <AdminPage />
              </ProtectedRoute>
            }
          />

          <Route path="/" element={<Navigate to="/expenses" replace />} />
          <Route path="*" element={<Navigate to="/expenses" replace />} />
        </Routes>
      </main>
    </>
  );
}

export default function App() {
  return (
    <AuthProvider>
      <Shell />
    </AuthProvider>
  );
}
