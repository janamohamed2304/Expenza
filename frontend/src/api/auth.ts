import client from "./client";
import { type User } from "../types";

interface LoginResponse {
  access_token: string;
  expires_at: string;
  user: User;
}

interface RefreshResponse {
  access_token: string;
  expires_at: string;
}

export async function login(email: string, password: string): Promise<LoginResponse> {
  const res = await client.post<LoginResponse>("/auth/login", { email, password });
  return res.data;
}

export async function refresh(): Promise<RefreshResponse> {
  const res = await client.post<RefreshResponse>("/auth/refresh");
  return res.data;
}

export async function logout(): Promise<void> {
  await client.delete("/auth/logout");
}

export async function me(): Promise<User> {
  const res = await client.get<User>("/me");
  return res.data;
}
