-- Check-in nos stands: cópia do app Check-in Stands, gravada só pela Edge Function checkin-sync (service role).
-- Leitura: sócios e administrativo veem tudo; superintendência e gerente só as equipes que vejo_equipe libera.
create table if not exists public.checkins (
  id text primary key,                 -- corretorId + "_" + entradaEm
  dia date not null,
  corretor_id text not null,
  corretor text,
  equipe text,
  stand text,
  construtora text,
  entrada_em timestamptz not null,
  saida_em timestamptz,
  atrasado boolean not null default false,
  primeiro_do_dia boolean,
  distancia_m numeric,
  atualizado_em timestamptz not null default now()
);
create index if not exists checkins_dia_idx on public.checkins (dia);
create table if not exists public.checkin_pessoas (
  id text primary key, nome text, papel text, equipe text, ativo boolean, atualizado_em timestamptz not null default now()
);
create table if not exists public.checkin_sync (
  id bigserial primary key, em timestamptz not null default now(), ok boolean not null, registros int, mensagem text
);
alter table public.checkins enable row level security;
alter table public.checkin_pessoas enable row level security;
alter table public.checkin_sync enable row level security;
drop policy if exists checkins_ler on public.checkins;
create policy checkins_ler on public.checkins for select to authenticated
  using (public.meu_nivel() in ('socio','administrativo') or public.vejo_equipe(equipe));
drop policy if exists checkin_pessoas_ler on public.checkin_pessoas;
create policy checkin_pessoas_ler on public.checkin_pessoas for select to authenticated
  using (public.meu_nivel() in ('socio','administrativo') or public.vejo_equipe(equipe));
drop policy if exists checkin_sync_ler on public.checkin_sync;
create policy checkin_sync_ler on public.checkin_sync for select to authenticated using (true);
