import axios from "axios";
import { getAccessToken, setAccessToken, clearAccessToken } from "./tokenStore";

const client = axios.create({
  baseURL: import.meta.env.VITE_API_URL || "http://localhost:3000/api/v1",
  withCredentials: true, // required so the refresh cookie is sent/received
});

client.interceptors.request.use((config) => {
  const token = getAccessToken();
  if (token) config.headers.Authorization = `Bearer ${token}`;
  return config;
});

let refreshPromise = null;

client.interceptors.response.use(
  (response) => response,
  async (error) => {
    const original = error.config;
    const isAuthEndpoint = original?.url?.includes("/auth/");

    if (error.response?.status === 401 && !original._retried && !isAuthEndpoint) {
      original._retried = true;

      // Coalesce concurrent 401s into a single refresh call.
      refreshPromise ||= client.post("/auth/refresh")
        .then((res) => {
          setAccessToken(res.data.access_token);
          return res.data.access_token;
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
        original.headers.Authorization = `Bearer ${newToken}`;
        return client(original);
      } catch {
        // Refresh itself failed — the session is genuinely over.
        return Promise.reject(error);
      }
    }

    return Promise.reject(error);
  }
);

export default client;