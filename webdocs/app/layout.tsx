import { RootProvider } from 'fumadocs-ui/provider/next';
import './global.css';
import { Inter } from 'next/font/google';
import type { Metadata } from 'next';
import { appName } from '@/lib/shared';
import SearchDialog from '@/components/search';
import { webmcpScript } from '@/lib/webmcp';

const inter = Inter({
  subsets: ['latin'],
});

export const metadata: Metadata = {
  metadataBase: new URL('https://nurl-lang.org'),
  title: {
    template: `%s | ${appName}`,
    default: appName,
  },
  description: 'Documentation for the NURL programming language.',
};

export default function Layout({ children }: LayoutProps<'/'>) {
  return (
    <html lang="en" className={inter.className} suppressHydrationWarning>
      <head>
        {/* Agentic Resource Discovery entry source (lib/ard.ts). */}
        <link rel="ard" href="/.well-known/ard.json" type="application/ai-catalog+json" />
      </head>
      <body className="flex flex-col min-h-screen">
        <RootProvider search={{ SearchDialog }}>{children}</RootProvider>
        {/* WebMCP tools for in-browser agents (lib/webmcp.ts). */}
        <script id="nurl-webmcp" dangerouslySetInnerHTML={{ __html: webmcpScript }} />
      </body>
    </html>
  );
}
