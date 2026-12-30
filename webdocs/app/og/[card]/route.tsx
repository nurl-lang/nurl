import { notFound } from 'next/navigation';
import { previewCardImage } from '@/components/og-cards';
import { previewCards, type PreviewCard } from '@/lib/link-preview';

export const revalidate = false;
export const dynamicParams = false;

export async function GET(_req: Request, { params }: RouteContext<'/og/[card]'>) {
  const name = (await params).card.replace(/\.png$/, '');
  if (!(name in previewCards)) notFound();
  return previewCardImage(name as PreviewCard);
}

export function generateStaticParams() {
  return Object.keys(previewCards).map((card) => ({ card: `${card}.png` }));
}
