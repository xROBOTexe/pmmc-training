import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });

function cleanIgn(s: string): string {
  return (s || "")
    .toLowerCase()
    .replace(/[\[\]\(\)\{\}\|•·\-_\*\~\s]/g, "")
    .trim();
}

function similarity(a: string, b: string): number {
  const s1 = cleanIgn(a);
  const s2 = cleanIgn(b);
  if (!s1 || !s2) return 0;
  if (s1 === s2) return 1;
  if (s1.length < 2 || s2.length < 2) return 0;
  const bigrams = (x: string) => {
    const m = new Map<string, number>();
    for (let i = 0; i < x.length - 1; i++) {
      const bg = x.slice(i, i + 2);
      m.set(bg, (m.get(bg) || 0) + 1);
    }
    return m;
  };
  const b1 = bigrams(s1);
  const b2 = bigrams(s2);
  let inter = 0;
  for (const [k, c] of b1.entries()) {
    inter += Math.min(c, b2.get(k) || 0);
  }
  return (2 * inter) / (s1.length - 1 + (s2.length - 1));
}

const SCHEMA = {
  type: "ARRAY",
  items: {
    type: "OBJECT",
    properties: {
      placement: { type: "INTEGER" },
      team_name_seen: { type: "STRING" },
      team_tag_seen: { type: "STRING" },
      players: {
        type: "ARRAY",
        items: {
          type: "OBJECT",
          properties: {
            ign_seen: { type: "STRING" },
            kills: { type: "INTEGER" },
          },
          required: ["ign_seen", "kills"],
        },
      },
      team_kills_shown: { type: "INTEGER" },
      unsure: { type: "ARRAY", items: { type: "STRING" } },
    },
    required: ["placement", "team_tag_seen", "players", "unsure"],
  },
};

async function callGemini(apiKey: string, prompt: string, images: Array<{ data: string; mimeType: string }>) {
  const parts: unknown[] = [{ text: prompt }];
  for (const img of images) {
    parts.push({ inline_data: { mime_type: img.mimeType, data: img.data } });
  }
  const models = ["gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-2.5-flash"];
  let lastErr = "GEMINI_ERROR";
  for (const model of models) {
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(apiKey)}`;
    const res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [{ parts }],
        generationConfig: {
          responseMimeType: "application/json",
          responseSchema: SCHEMA,
        },
      }),
    });
    if (!res.ok) {
      let shortMsg = res.statusText || "ERROR";
      try {
        const errTxt = (await res.text()).slice(0, 240);
        const parsedErr = JSON.parse(errTxt);
        if (parsedErr?.error?.message) shortMsg = String(parsedErr.error.message).slice(0, 100);
      } catch {
        // ignore non-JSON body
      }
      console.error("read-scoreboard gemini error", model, res.status, shortMsg);
      lastErr = `${model}:HTTP_${res.status}:${shortMsg}`.slice(0, 160);
      continue;
    }
    const payload = await res.json();
    const rawText = String(payload?.candidates?.[0]?.content?.parts?.[0]?.text || "[]")
      .replace(/^```(?:json)?\s*/i, "")
      .replace(/\s*```$/i, "")
      .trim();
    try {
      return JSON.parse(rawText || "[]");
    } catch {
      lastErr = `${model}:BAD_JSON_OUTPUT`;
      console.error("read-scoreboard parse error", model);
    }
  }
  throw new Error(lastErr);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  const authHeader = req.headers.get("Authorization") || "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const supabaseAnon = Deno.env.get("SUPABASE_ANON_KEY") || "";
  const geminiKey = Deno.env.get("GEMINI_API_KEY") || "";

  if (!supabaseUrl || !supabaseAnon) return json({ error: "SERVER_CONFIG" }, 500);
  if (!geminiKey) return json({ error: "MISSING_AI_KEY" }, 500);
  if (!authHeader) return json({ error: "UNAUTHORIZED" }, 401);

  const sb = createClient(supabaseUrl, supabaseAnon, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });

  const { data: role, error: roleErr } = await sb.rpc("staff_whoami");
  if (roleErr || !role) return json({ error: "FORBIDDEN" }, 403);

  let body: { match_id?: string; images?: Array<{ data: string; mimeType: string }> };
  try {
    body = await req.json();
  } catch {
    return json({ error: "BAD_JSON" }, 400);
  }

  const matchId = body.match_id || "";
  const images = body.images || [];
  if (!matchId || images.length < 1 || images.length > 4) {
    return json({ error: "BAD_INPUT" }, 400);
  }
  for (const img of images) {
    const approxBytes = Math.ceil((img.data || "").length * 0.75);
    if (!img.data || !img.mimeType?.startsWith("image/") || approxBytes > 4 * 1024 * 1024) {
      return json({ error: "IMAGE_TOO_LARGE" }, 400);
    }
  }

  const { data: matchData, error: mErr } = await sb.rpc("results_get", { p_match: matchId });
  if (mErr || !matchData) return json({ error: "NO_SUCH_MATCH" }, 404);

  const { data: remaining, error: qErr } = await sb.rpc("ai_consume_quota", { p_match: matchId });
  if (qErr) {
    const msg = String(qErr.message || "");
    if (msg.includes("AI_LIMIT_REACHED")) return json({ error: "AI_LIMIT_REACHED" }, 429);
    return json({ error: "QUOTA_ERROR" }, 500);
  }

  try {
    const promptA =
      "Extract PUBG Mobile end-of-match scoreboard rows from these screenshots. Return placement (1..25), team_name_seen, team_tag_seen, each player's ign_seen and kills (0..30), team_kills_shown, and list any blurry or uncertain field names in unsure.";
    const promptB =
      "Double-check the PUBG Mobile scoreboard screenshots carefully: verify every rank number, team name, clan tag, player IGN spelling, and exact kill digit. Return the JSON array and mark any ambiguous field in unsure.";

    const readA = await callGemini(geminiKey, promptA, images);
    let readB: unknown = null;
    try {
      readB = await callGemini(geminiKey, promptB, images);
    } catch (e) {
      console.warn("read-scoreboard readB skipped:", String(e));
      readB = null;
    }

    const bByPlace = new Map<number, any>();
    for (const r of Array.isArray(readB) ? readB : []) {
      bByPlace.set(Number(r.placement), r);
    }

    const teams = (matchData.teams || []) as Array<{
      registration_id: string;
      team_name: string;
      team_tag: string;
      players: Array<{ player_id: string; ign: string }>;
    }>;

    const rows = (Array.isArray(readA) ? readA : []).map((rowA: any) => {
      const unsure = new Set<string>(Array.isArray(rowA.unsure) ? rowA.unsure : []);
      if (!readB) {
        unsure.add("single_pass");
      }
      const rowB = bByPlace.get(Number(rowA.placement));
      if (readB && !rowB) {
        unsure.add("placement");
      } else if (rowB) {
        if (cleanIgn(rowA.team_tag_seen) !== cleanIgn(rowB.team_tag_seen)) unsure.add("team_tag_seen");
        if (rowA.team_kills_shown !== rowB.team_kills_shown) unsure.add("team_kills_shown");
      }

      // Match team by tag similarity, team name similarity, or best player IGN match
      let bestTeam: (typeof teams)[0] | null = null;
      let bestTeamScore = 0;
      for (const t of teams) {
        let score = Math.max(
          similarity(rowA.team_tag_seen || "", t.team_tag || ""),
          similarity(rowA.team_name_seen || "", t.team_name || ""),
        );
        for (const pSeen of rowA.players || []) {
          for (const pReg of t.players || []) {
            score = Math.max(score, similarity(pSeen.ign_seen || "", pReg.ign || ""));
          }
        }
        if (score > bestTeamScore) {
          bestTeamScore = score;
          bestTeam = t;
        }
      }

      const matchedTeam = bestTeamScore >= 0.8 ? bestTeam : null;
      if (bestTeamScore < 0.8) unsure.add("team");

      const playersOut = (rowA.players || []).map((pSeen: any, idx: number) => {
        const pB = rowB?.players?.[idx];
        if (readB && (!pB || Number(pB.kills) !== Number(pSeen.kills))) unsure.add(`kills_${idx}`);
        let bestP: { player_id: string; ign: string } | null = null;
        let bestPScore = 0;
        const pool = matchedTeam ? matchedTeam.players : teams.flatMap((t) => t.players);
        for (const cand of pool) {
          const sc = similarity(pSeen.ign_seen || "", cand.ign || "");
          if (sc > bestPScore) {
            bestPScore = sc;
            bestP = cand;
          }
        }
        return {
          ign_seen: pSeen.ign_seen,
          kills: Math.max(0, Math.min(30, Number(pSeen.kills) || 0)),
          matched_player_id: bestPScore >= 0.8 && bestP ? bestP.player_id : null,
          confidence: Number(bestPScore.toFixed(2)),
        };
      });

      return {
        placement: Number(rowA.placement) || null,
        team_name_seen: rowA.team_name_seen || "",
        team_tag_seen: rowA.team_tag_seen || "",
        matched_registration_id: matchedTeam ? matchedTeam.registration_id : null,
        confidence: Number(bestTeamScore.toFixed(2)),
        team_kills_shown: rowA.team_kills_shown ?? null,
        players: playersOut,
        unsure: [...unsure],
      };
    });

    return json({ remaining_today: remaining, rows });
  } catch (err) {
    console.error("read-scoreboard failed:", err);
    return json(
      {
        error: "AI_READ_FAILED",
        detail: String(err instanceof Error ? err.message : err || "").slice(0, 180),
      },
      502,
    );
  }
});
