import { aiCatalog } from '@/lib/ard';

// ARD manifest (ARD v0.91 §5.1): consumers MUST look here.
export const revalidate = false;

export function GET() {
  return Response.json(aiCatalog());
}
