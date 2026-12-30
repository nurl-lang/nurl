// What a link to a page of the project shows when it is shared (WhatsApp,
// Telegram, LinkedIn, Slack, …): the Open Graph tags of this site's pages,
// and the pictures, which app/og draws at build time (components/og-cards.tsx).
// The playground (nurlapi/static/*.html) and the registry
// (registry/src/index.ts) write their own tags and use the pictures of this
// site by URL, so a name in `previewCards` is public.
import type { Metadata } from 'next';
import { siteUrl } from './shared';

export const previewSize = { width: 1200, height: 630 };

export const previewCards = {
  home: 'NURL, a compiled language for generated code',
  playground: 'The NURL playground: a program in the editor and its output',
  registry: 'The NURL registry: packages for the NURL language',
} as const;

export type PreviewCard = keyof typeof previewCards;

export const previewCardUrl = (card: PreviewCard) => `/og/${card}.png`;

/** The Open Graph tags of one page. Next derives the twitter:* tags from them. */
export function openGraph({ title, description, path, image, alt }: {
  title: string;
  description: string;
  /** The page's path; its public URL becomes og:url. */
  path?: string;
  image: string;
  alt: string;
}): Metadata['openGraph'] {
  return {
    type: 'website',
    siteName: 'NURL',
    locale: 'en_US',
    title,
    description,
    ...(path && { url: new URL(path, siteUrl) }),
    images: [{ url: image, ...previewSize, type: 'image/png', alt }],
  };
}
