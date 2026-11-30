'use client';

import { useEffect, useRef, useState } from 'react';
import { Check, Copy, X } from 'lucide-react';

type CopyState = 'idle' | 'copied' | 'failed';

// A small "copy to clipboard" button for the homepage's command blocks.
// "Copied" shows only after the write succeeds; when the Clipboard API is
// missing or refuses (no permission, insecure context), the button says so
// and the reader selects the text instead.
export function CopyButton({ text, label = 'Copy command' }: { text: string; label?: string }) {
  const [state, setState] = useState<CopyState>('idle');
  // One pending reset at a time: a new result restarts the two seconds,
  // and an unmounted button leaves no timer behind.
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  const show = (next: CopyState) => {
    clearTimeout(timer.current);
    setState(next);
    timer.current = setTimeout(() => setState('idle'), 2000);
  };
  const title = state === 'copied' ? 'Copied' : state === 'failed' ? 'Copy failed: select the text to copy it' : label;

  async function copy() {
    try {
      if (!navigator.clipboard?.writeText) throw new Error('Clipboard API unavailable');
      await navigator.clipboard.writeText(text);
      show('copied');
    } catch {
      show('failed');
    }
  }

  return (
    <button
      type="button"
      aria-label={title}
      title={title}
      onClick={() => void copy()}
      className="inline-flex size-7 shrink-0 items-center justify-center rounded-md text-fd-muted-foreground transition-colors hover:bg-fd-accent hover:text-fd-foreground"
    >
      {state === 'copied' ? <Check className="size-3.5 text-fd-primary" /> : state === 'failed' ? <X className="size-3.5 text-red-500" /> : <Copy className="size-3.5" />}
      <span className="sr-only" aria-live="polite">{state === 'idle' ? '' : title}</span>
    </button>
  );
}
