import { getPageImage, source } from '@/lib/source';
import { notFound } from 'next/navigation';
import { docsCardImage } from '@/components/og-cards';
import { docsDescription } from '@/lib/shared';

export const revalidate = false;

export async function GET(_req: Request, { params }: RouteContext<'/og/docs/[...slug]'>) {
  const { slug } = await params;
  const page = source.getPage(slug.slice(0, -1));
  if (!page) notFound();

  return docsCardImage(page.data.title, page.data.description ?? docsDescription);
}

export function generateStaticParams() {
  return source.getPages().map((page) => ({
    lang: page.locale,
    slug: getPageImage(page).segments,
  }));
}
