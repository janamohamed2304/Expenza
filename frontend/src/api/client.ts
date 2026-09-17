import axios, { AxiosError,type InternalAxiosRequestConfig } from "axios";
import { getAccessToken, setAccessToken, clearAccessToken } from "./tokenStore";

interface RetriableConfig extends InternalAxiosRequestConfig {
  _retried?: boolean;
}

const client = axios.create({
  baseURL: import.meta.env.VITE_API_URL || "http://localhost:3000/api/v1",
  withCredentials: true, // required so the refresh cookie is sent/received
});

client.interceptors.request.use((config) => {
  const token = getAccessToken();
  if (token) {
    config.headers = config.headers ?? {};
    config.headers.Authorization = `Bearer ${token}`;
  }
  return config;
});

let refreshPromise: Promise<string> | null = null;

client.interceptors.response.use(
  (response) => response,
  async (error: AxiosError) => {
    const original = error.config as RetriableConfig | undefined;
    const isAuthEndpoint = original?.url?.includes("/auth/");

    if (error.response?.status === 401 && original && !original._retried && !isAuthEndpoint) {
      original._retried = true;

      refreshPromise ||= client
        .post("/auth/refresh")
        .then((res) => {
          const token = res.data.access_token as string;
          setAccessToken(token);
          return token;
        })
        .catch((refreshErr) => {
          clearAccessToken();
          throw refreshErr;
        })
        .finally(() => {
          refreshPromise = null;
        });

      try {
        const newToken = await refreshPromise;
        original.headers = original.headers ?? {};
        original.headers.Authorization = `Bearer ${newToken}`;
        return client(original);
      } catch {
        return Promise.reject(error);
      }
    }

    return Promise.reject(error);
  }
);

export default client;

// Pulls the backend's { error, errors } shape into a single display string.
export function extractErrorMessage(err: unknown, fallback = "Something went wrong."): string {
  if (axios.isAxiosError(err)) {
    const data = err.response?.data as { error?: string; errors?: string[] } | undefined;
    if (data?.error) return data.error;
    if (data?.errors?.length) return data.errors.join(", ");
    if (err.message) return err.message;
  }
  return fallback;
}
