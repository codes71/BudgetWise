import { listBudgets } from "@/lib/budgets";
export { getCategoriesForUser } from "@/lib/categories";

export async function getBudgetsForUser(userId: string): Promise<{ category: string; limit: number }[]> {
  const rows = await listBudgets(userId);
  return rows.map((b) => ({ category: b.category, limit: b.limit }));
}
