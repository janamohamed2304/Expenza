import client from "./client";
import { type Category } from "../types";

// NOTE: per the backend README (§10/§11), admin CRUD for categories lives in
// `feature/teams-categories`, which hasn't been built yet, so there is no
// GET /api/v1/categories endpoint on the server today. This calls the
// endpoint anyway (the obvious REST shape once it exists) and falls back to
// the fixed seed-data categories used throughout the curl test suite (§13.11)
// so the expense form still works in the meantime. Delete the fallback once
// the real endpoint ships.
const SEED_FALLBACK_CATEGORIES: Category[] = [
  { id: 1, name: "Travel" },
  { id: 2, name: "Meals" },
  { id: 3, name: "Equipment" },
  { id: 4, name: "Training" },
  { id: 5, name: "Legacy Perks" },
];

let cache: Category[] | null = null;

export async function listCategories(): Promise<Category[]> {
  if (cache) return cache;

  try {
    const res = await client.get<Category[] | { categories: Category[] }>("/categories");
    const data = res.data;
    const categories = Array.isArray(data) ? data : data.categories;
    cache = categories;
    return categories;
  } catch {
    cache = SEED_FALLBACK_CATEGORIES;
    return cache;
  }
}

export function categoriesEndpointIsFallback(): boolean {
  return cache === SEED_FALLBACK_CATEGORIES;
}
