import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { useEffect, useState } from "react";

import { Card } from "@/components/aso/ui";
import { ago } from "@/lib/aso/format";
import { keywordStatus } from "@/lib/aso/server";
import {
  applyRecoveryCode,
  formatCode,
  getDevice,
  pushNow,
  useSyncState,
  useWorkspace,
} from "@/lib/aso/workspace";

export const Route = createFileRoute("/settings")({
  head: () => ({
    meta: [
      { title: "Sync · ASO" },
      { name: "description", content: "Use the same workspace on the web, iPhone and Mac." },
    ],
  }),
  component: Settings,
});

function Settings() {
  const ws = useWorkspace();
  const sync = useSyncState();
  const [code, setCode] = useState("");
  const [mine, setMine] = useState("");
  const [msg, setMsg] = useState<string | null>(null);
  const status = useQuery({ queryKey: ["kwStatus"], queryFn: keywordStatus });
  useEffect(() => setMine(formatCode(getDevice())), [sync.status]);

  return (
    <div className="mx-auto max-w-2xl space-y-6">
      <h1 className="text-2xl font-semibold">Sync</h1>
      <Card title="Your recovery code">
        <p className="mb-3 text-sm text-muted-foreground">
          Enter this code in the iPhone or Mac app (Settings → Sync) to see the same{" "}
          {ws.apps.length} apps there. Keep it private: anyone with it can read and change this
          workspace.
        </p>
        <div className="flex flex-wrap gap-2">
          <code className="min-w-0 flex-1 rounded-lg bg-muted px-3 py-2.5 text-xs break-all">
            {mine}
          </code>
          <button
            onClick={() => navigator.clipboard.writeText(mine)}
            className="h-10 rounded-lg border px-3 text-sm"
          >
            Copy
          </button>
          <button onClick={() => pushNow()} className="h-10 rounded-lg border px-3 text-sm">
            Sync now
          </button>
        </div>
        <p className="mt-2 text-xs text-muted-foreground">
          {sync.status === "error"
            ? `Not synced: ${sync.error}`
            : sync.status === "saved"
              ? `Saved ${ago(sync.at)}`
              : sync.status === "saving"
                ? "Saving…"
                : "Saves automatically after each change."}
        </p>
      </Card>
      <Card title="Use a code from another device">
        <form
          className="flex flex-wrap gap-2"
          onSubmit={async (e) => {
            e.preventDefault();
            setMsg(null);
            try {
              const n = await applyRecoveryCode(code);
              setMsg(`Loaded ${n} apps.`);
              setCode("");
            } catch (err) {
              setMsg((err as Error).message);
            }
          }}
        >
          <input
            value={code}
            onChange={(e) => setCode(e.target.value)}
            placeholder="ASO1-…"
            className="h-10 min-w-0 flex-1 rounded-lg border px-3 text-sm"
          />
          <button className="h-10 rounded-lg bg-primary px-4 text-sm font-medium text-primary-foreground">
            Load
          </button>
        </form>
        {msg && <p className="mt-2 text-sm">{msg}</p>}
      </Card>
      <Card title="Keyword data">
        <ul className="space-y-1 text-sm">
          <li>SerpApi: {status.data ? (status.data.serpapi ? "connected" : "no key yet") : "…"}</li>
          <li>
            SearchApi:{" "}
            {status.data ? (status.data.searchapi ? "connected (fallback)" : "no key yet") : "…"}
          </li>
          {status.data && (
            <li className="text-muted-foreground">
              {status.data.usedToday} of {status.data.dailyLimit} searches used today
            </li>
          )}
        </ul>
        <p className="mt-3 text-xs text-muted-foreground">
          Keyword ranks and Google Trends interest come through SerpApi, with SearchApi when SerpApi
          fails. Their keys live on the server as Supabase secrets SERPAPI_API_KEY and
          SEARCHAPI_API_KEY.
        </p>
      </Card>
    </div>
  );
}
