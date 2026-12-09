import { aiCatalog } from '@/lib/ard';

// The same document at the AI Catalog path, which ARD's predecessor used
// and scanners still check.
export const revalidate = false;

export function GET() {
  return Response.json(aiCatalog());
}
