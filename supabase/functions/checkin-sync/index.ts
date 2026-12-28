// Edge Function "checkin-sync": copia o app Check-in Stands para as tabelas checkins e checkin_pessoas.
// Roda pelo pg_cron às 10h15, 12h e 16h (horário de Brasília), via public.checkin_disparar().
// Segredos: CHECKIN_EMAIL e CHECKIN_SENHA. O token de chamada fica na tabela checkin_config (gerado pelo banco).
// Grava pela conexão direta do banco (SUPABASE_DB_URL), sem depender das chaves de API.
// Corpo opcional: {"semanas": 6} para buscar mais semanas para trás (padrão 2: a atual e a anterior).
import postgres from "npm:postgres@3.4.5";

const API = "https://web-production-fa0d2b4c.up.railway.app/api";
const somaDias = (d: string, n: number) => { const t = new Date(d + "T12:00:00Z"); t.setUTCDate(t.getUTCDate() + n); return t.toISOString().slice(0, 10); };
const segunda = (d: string) => { const w = new Date(d + "T12:00:00Z").getUTCDay(); return somaDias(d, -((w + 6) % 7)); };

Deno.serve(async (req) => {
  const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 1 });
  try {
    const [cfg] = await sql`select valor from public.checkin_config where chave = 'sync_token'`;
    if (!cfg || !cfg.valor || req.headers.get("x-sync-token") !== cfg.valor) return new Response("não autorizado", { status: 401 });
    let semanas = 2; try { const b = await req.json(); if (b && b.semanas) semanas = Math.min(26, Math.max(1, Number(b.semanas))); } catch (_) { /* sem corpo */ }
    try {
      const lg = await fetch(API + "/login", { method: "POST", headers: { "Content-Type": "application/json", "x-checkin": "1" },
        body: JSON.stringify({ email: Deno.env.get("CHECKIN_EMAIL"), senha: Deno.env.get("CHECKIN_SENHA") }) });
      if (!lg.ok) throw new Error("login no Check-in recusado (" + lg.status + "): " + (await lg.text()).slice(0, 200));
      const cookie = lg.headers.getSetCookie().map((c) => c.split(";")[0]).join("; ");
      const get = async (p: string) => { const r = await fetch(API + p, { headers: { cookie, "x-checkin": "1" } }); if (!r.ok) throw new Error(p + " respondeu " + r.status); return r.json(); };

      const base = await get("/base");
      const eqNome = new Map<string, string>(base.equipes.map((e: any) => [e.id, e.nome]));
      const coNome = new Map<string, string>(base.construtoras.map((c: any) => [c.id, c.nome]));
      const stand = new Map<string, any>(base.stands.map((s: any) => [s.id, s]));
      const pes = new Map<string, any>(base.pessoas.map((p: any) => [p.id, p]));
      const agora = new Date().toISOString();
      const linha = (corretorId: string, equipeId: string | null, dia: string, c: any) => {
        const st = stand.get(c.standId) || {}, p = pes.get(corretorId) || {};
        return { id: corretorId + "_" + c.entradaEm, dia, corretor_id: corretorId, corretor: p.nome || null,
          equipe: eqNome.get(equipeId || p.equipeId) || null, stand: st.nome || null, construtora: coNome.get(st.construtoraId) || null,
          entrada_em: c.entradaEm, saida_em: c.saidaEm || null, atrasado: !!c.atrasado,
          primeiro_do_dia: c.primeiroDoDia ?? null, distancia_m: c.distanciaM ?? null, atualizado_em: agora };
      };
      const rows = new Map<string, any>();
      const seg0 = segunda(base.hoje);
      for (let w = 0; w < semanas; w++) {
        const seg = somaDias(seg0, -7 * w);
        const sem = await get("/semana?inicio=" + seg);
        for (const p of sem) (p.dias || []).forEach((lst: any[], i: number) => (lst || []).forEach((c) => { const r = linha(p.corretorId, null, somaDias(seg, i), c); rows.set(r.id, r); }));
      }
      for (const c of await get("/presenca")) { const r = linha(c.corretorId, c.equipeId, c.dia, c); rows.set(r.id, r); }   // hoje, com a equipe do momento do check-in

      const lista = [...rows.values()];
      for (let i = 0; i < lista.length; i += 500) {
        await sql`insert into public.checkins ${sql(lista.slice(i, i + 500))}
          on conflict (id) do update set dia = excluded.dia, corretor = excluded.corretor, equipe = excluded.equipe, stand = excluded.stand,
            construtora = excluded.construtora, entrada_em = excluded.entrada_em, saida_em = excluded.saida_em, atrasado = excluded.atrasado,
            primeiro_do_dia = coalesce(excluded.primeiro_do_dia, checkins.primeiro_do_dia), distancia_m = coalesce(excluded.distancia_m, checkins.distancia_m),
            atualizado_em = excluded.atualizado_em`;
      }
      const pessoas = base.pessoas.map((p: any) => ({ id: p.id, nome: p.nome, papel: p.papel, equipe: eqNome.get(p.equipeId) || null, ativo: !!p.ativo, atualizado_em: agora }));
      if (pessoas.length) await sql`insert into public.checkin_pessoas ${sql(pessoas)}
        on conflict (id) do update set nome = excluded.nome, papel = excluded.papel, equipe = excluded.equipe, ativo = excluded.ativo, atualizado_em = excluded.atualizado_em`;
      try { await fetch(API + "/logout", { method: "POST", headers: { cookie, "x-checkin": "1" } }); } catch (_) { /* tanto faz */ }
      await sql`insert into public.checkin_sync (ok, registros, mensagem) values (true, ${lista.length}, ${semanas + " semana(s) + hoje"})`;
      return Response.json({ ok: true, registros: lista.length, pessoas: pessoas.length });
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      await sql`insert into public.checkin_sync (ok, registros, mensagem) values (false, 0, ${msg})`;
      return Response.json({ ok: false, erro: msg }, { status: 500 });
    }
  } finally {
    await sql.end();
  }
});
