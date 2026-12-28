-- Central HLM Broker: estrutura completa do banco, extraída do Supabase em 28/12/2026. Só estrutura, sem dados.
-- Serve de base para criar um banco novo (ainda não foi testado em um banco vazio). Os outros desta pasta são o histórico das mudanças de dezembro.
-- Depois de rodar: publicar a função checkin-sync, cadastrar CHECKIN_EMAIL e CHECKIN_SENHA, trocar o endereço em checkin_disparar
-- e preencher perfis e equipes_sup.
set check_function_bodies = off;

-- ===== Extensões =====
create extension if not exists pg_cron;
create extension if not exists pg_net;
create extension if not exists pgcrypto;


-- ===== Tabelas =====
create table public.agenda_eventos (
  id text not null,
  dia date not null,
  tipo text not null,
  titulo text not null,
  horario text default 'Horário a confirmar'::text not null,
  descricao text,
  atualizado_em timestamp with time zone default now() not null,
  constraint agenda_eventos_pkey PRIMARY KEY (id)
);
alter table public.agenda_eventos enable row level security;
create table public.agenda_presencas (
  evento_id text not null,
  user_id uuid default auth.uid() not null,
  nome text,
  voto text not null,
  atualizado_em timestamp with time zone default now() not null,
  constraint agenda_presencas_pkey PRIMARY KEY (evento_id, user_id),
  constraint agenda_presencas_evento_id_fkey FOREIGN KEY (evento_id) REFERENCES agenda_eventos(id) ON DELETE CASCADE,
  constraint agenda_presencas_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  constraint agenda_presencas_voto_check CHECK ((voto = ANY (ARRAY['sim'::text, 'talvez'::text, 'nao'::text])))
);
alter table public.agenda_presencas enable row level security;
create table public.checkin_config (
  chave text not null,
  valor text not null,
  constraint checkin_config_pkey PRIMARY KEY (chave)
);
alter table public.checkin_config enable row level security;
create table public.checkin_pessoas (
  id text not null,
  nome text,
  papel text,
  equipe text,
  ativo boolean,
  atualizado_em timestamp with time zone default now() not null,
  constraint checkin_pessoas_pkey PRIMARY KEY (id)
);
alter table public.checkin_pessoas enable row level security;
create table public.checkin_sync (
  id bigserial not null,
  em timestamp with time zone default now() not null,
  ok boolean not null,
  registros integer,
  mensagem text,
  constraint checkin_sync_pkey PRIMARY KEY (id)
);
alter table public.checkin_sync enable row level security;
create table public.checkins (
  id text not null,
  dia date not null,
  corretor_id text not null,
  corretor text,
  equipe text,
  stand text,
  construtora text,
  entrada_em timestamp with time zone not null,
  saida_em timestamp with time zone,
  atrasado boolean default false not null,
  primeiro_do_dia boolean,
  distancia_m numeric,
  atualizado_em timestamp with time zone default now() not null,
  constraint checkins_pkey PRIMARY KEY (id)
);
alter table public.checkins enable row level security;
create table public.colecoes (
  colecao text not null,
  leitura text not null,
  escrita text not null,
  por_equipe boolean default false not null,
  constraint colecoes_pkey PRIMARY KEY (colecao),
  constraint colecoes_escrita_check CHECK ((escrita = ANY (ARRAY['socio'::text, 'administrativo'::text, 'time'::text]))),
  constraint colecoes_leitura_check CHECK ((leitura = ANY (ARRAY['socio'::text, 'administrativo'::text, 'time'::text])))
);
alter table public.colecoes enable row level security;
create table public.docs (
  colecao text not null,
  id text not null,
  dados jsonb default '{}'::jsonb not null,
  versao integer default 1 not null,
  atualizado_em timestamp with time zone default now() not null,
  atualizado_por uuid,
  constraint docs_pkey PRIMARY KEY (colecao, id),
  constraint docs_colecao_fkey FOREIGN KEY (colecao) REFERENCES colecoes(colecao)
);
alter table public.docs enable row level security;
create table public.equipes_sup (
  equipe text not null,
  superintendencia text not null,
  constraint equipes_sup_pkey PRIMARY KEY (equipe)
);
alter table public.equipes_sup enable row level security;
create table public.perfis (
  user_id uuid not null,
  nome text default ''::text not null,
  email text default ''::text not null,
  nivel text not null,
  superintendencia text,
  equipe text,
  ativo boolean default true not null,
  criado_em timestamp with time zone default now() not null,
  constraint perfis_pkey PRIMARY KEY (user_id),
  constraint perfis_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  constraint perfis_escopo CHECK ((((nivel <> 'superintendente'::text) OR (superintendencia = ANY (ARRAY['Césares'::text, 'Hidra'::text]))) AND ((nivel <> 'gestor'::text) OR (COALESCE(equipe, ''::text) <> ''::text)))),
  constraint perfis_nivel_check CHECK ((nivel = ANY (ARRAY['socio'::text, 'administrativo'::text, 'superintendente'::text, 'gestor'::text])))
);
alter table public.perfis enable row level security;
create table public.perfis_pendentes (
  email text not null,
  nome text not null,
  nivel text not null,
  equipe text,
  superintendencia text,
  constraint perfis_pendentes_pkey PRIMARY KEY (email)
);
alter table public.perfis_pendentes enable row level security;


-- ===== Índices =====
CREATE INDEX checkins_dia_idx ON public.checkins USING btree (dia);
CREATE INDEX docs_colecao_idx ON public.docs USING btree (colecao);


-- ===== Funções (perfis e quem vê o quê) =====
CREATE OR REPLACE FUNCTION public.agenda_presenca_nome()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  select coalesce(nullif(p.nome,''), split_part(p.email,'@',1)) into new.nome from public.perfis p where p.user_id = new.user_id;
  new.atualizado_em := now(); return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.aplica_perfil_pendente()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.perfis (user_id, nome, email, nivel, equipe, superintendencia, ativo)
  select new.id, p.nome, new.email, p.nivel, p.equipe, p.superintendencia, true
  from public.perfis_pendentes p where lower(p.email) = lower(new.email)
  on conflict (user_id) do nothing;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.checkin_disparar(semanas integer DEFAULT 2)
 RETURNS bigint
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select net.http_post(
    url := 'https://udpekyobubxeeouviftv.supabase.co/functions/v1/checkin-sync',
    headers := jsonb_build_object('Content-Type','application/json','x-sync-token',(select valor from public.checkin_config where chave='sync_token')),
    body := jsonb_build_object('semanas', semanas),
    timeout_milliseconds := 120000);
$function$
;
CREATE OR REPLACE FUNCTION public.meu_nivel()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select nivel from public.perfis where user_id = auth.uid() and ativo $function$
;
CREATE OR REPLACE FUNCTION public.posso(col text, modo text, d jsonb)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when public.meu_nivel() is null then false
    when public.meu_nivel() = 'socio' then true
    else exists (
      select 1 from public.colecoes c
      where c.colecao = col and (
        (public.meu_nivel() = 'administrativo'
          and (case when modo = 'ler' then c.leitura else c.escrita end) in ('administrativo','time')
          and not (col = 'adm_corretores' and coalesce(d->>'tipo','') ilike '%clt%'))
        or (public.meu_nivel() in ('superintendente','gestor')
          and (case when modo = 'ler' then c.leitura else c.escrita end) = 'time'
          and not (col = 'adm_corretores' and coalesce(d->>'tipo','') ilike '%clt%')
          and (col <> 'ger_lembretes' or public.vejo_lembrete(d))
          and (not c.por_equipe or public.vejo_equipe(coalesce(nullif(d->>'equipeNome',''), d->>'equipe'))))
      )
    )
  end
$function$
;
CREATE OR REPLACE FUNCTION public.vejo_equipe(eq text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 select exists (
  select 1 from public.perfis p
  where p.user_id = auth.uid() and p.ativo and eq is not null and eq <> ''
  and (
   (p.nivel = 'gestor' and lower(p.equipe) = lower(eq))
   or (p.nivel = 'superintendente' and lower(p.superintendencia) = lower(coalesce(
        (select e.superintendencia from public.equipes_sup e where lower(e.equipe) = lower(eq) limit 1), 'HLM geral')))
  )
 )
$function$
;
CREATE OR REPLACE FUNCTION public.vejo_lembrete(d jsonb)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.perfis p
    where p.user_id = auth.uid() and p.ativo and (
      (p.nivel = 'superintendente' and coalesce(d->>'alvoNome','') = 'Superintendência ' || p.superintendencia)
      or public.vejo_equipe(regexp_replace(coalesce(d->>'alvoNome',''), '^Equipe ', ''))
    )
  )
$function$
;


-- ===== Regras de acesso (RLS) =====
create policy agenda_ler on public.agenda_eventos for select to authenticated
  using ((meu_nivel() = ANY (ARRAY['socio'::text, 'superintendente'::text, 'gestor'::text])));
create policy presenca_criar on public.agenda_presencas for insert to authenticated
  with check (((user_id = auth.uid()) AND (meu_nivel() = ANY (ARRAY['socio'::text, 'superintendente'::text, 'gestor'::text]))));
create policy presenca_ler on public.agenda_presencas for select to authenticated
  using ((meu_nivel() = ANY (ARRAY['socio'::text, 'superintendente'::text, 'gestor'::text])));
create policy presenca_mudar on public.agenda_presencas for update to authenticated
  using ((user_id = auth.uid()))
  with check (((user_id = auth.uid()) AND (meu_nivel() = ANY (ARRAY['socio'::text, 'superintendente'::text, 'gestor'::text]))));
create policy presenca_tirar on public.agenda_presencas for delete to authenticated
  using ((user_id = auth.uid()));
create policy checkin_pessoas_ler on public.checkin_pessoas for select to authenticated
  using (((meu_nivel() = ANY (ARRAY['socio'::text, 'administrativo'::text])) OR vejo_equipe(equipe)));
create policy checkin_sync_ler on public.checkin_sync for select to authenticated
  using (true);
create policy checkins_ler on public.checkins for select to authenticated
  using (((meu_nivel() = ANY (ARRAY['socio'::text, 'administrativo'::text])) OR vejo_equipe(equipe)));
create policy colecoes_ler on public.colecoes for select to authenticated
  using ((meu_nivel() IS NOT NULL));
create policy docs_alterar on public.docs for update to authenticated
  using (posso(colecao, 'gravar'::text, dados))
  with check (posso(colecao, 'gravar'::text, dados));
create policy docs_apagar on public.docs for delete to authenticated
  using (posso(colecao, 'gravar'::text, dados));
create policy docs_criar on public.docs for insert to authenticated
  with check (posso(colecao, 'gravar'::text, dados));
create policy docs_ler on public.docs for select to authenticated
  using (posso(colecao, 'ler'::text, dados));
create policy equipes_sup_ler on public.equipes_sup for select to authenticated
  using ((meu_nivel() IS NOT NULL));
create policy equipes_sup_socio on public.equipes_sup for all to authenticated
  using ((meu_nivel() = 'socio'::text))
  with check ((meu_nivel() = 'socio'::text));
create policy perfis_ler on public.perfis for select to authenticated
  using (((user_id = auth.uid()) OR (meu_nivel() = 'socio'::text)));
create policy perfis_socio on public.perfis for all to authenticated
  using ((meu_nivel() = 'socio'::text))
  with check ((meu_nivel() = 'socio'::text));
create policy anexos_enviar on storage.objects for insert to authenticated
  with check (((bucket_id = 'anexos'::text) AND ((meu_nivel() = 'socio'::text) OR ((meu_nivel() = 'administrativo'::text) AND (name !~~ 'socios/%'::text)))));
create policy anexos_ler on storage.objects for select to authenticated
  using (((bucket_id = 'anexos'::text) AND ((meu_nivel() = 'socio'::text) OR ((meu_nivel() = 'administrativo'::text) AND (name !~~ 'socios/%'::text)))));


-- ===== Gatilhos =====
CREATE TRIGGER agenda_presenca_nome BEFORE INSERT OR UPDATE ON public.agenda_presencas FOR EACH ROW EXECUTE FUNCTION agenda_presenca_nome();
CREATE TRIGGER trg_perfil_pendente AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION aplica_perfil_pendente();


-- ===== Permissões =====
grant select on public.agenda_eventos to authenticated;
grant delete, insert, select, update on public.agenda_presencas to authenticated;
grant select on public.checkin_pessoas to authenticated;
grant select on public.checkin_sync to authenticated;
grant select on public.checkins to authenticated;
grant references, trigger on public.colecoes to anon;
grant references, select, trigger on public.colecoes to authenticated;
grant references, trigger on public.docs to anon;
grant delete, insert, references, select, trigger, update on public.docs to authenticated;
grant references, trigger on public.equipes_sup to anon;
grant delete, insert, references, select, trigger, update on public.equipes_sup to authenticated;
grant references, trigger on public.perfis to anon;
grant delete, insert, references, select, trigger, update on public.perfis to authenticated;
grant references, trigger on public.perfis_pendentes to anon;
grant references, trigger on public.perfis_pendentes to authenticated;


-- ===== Coleções: quem lê e quem grava cada uma =====
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('acesso_gestao', 'administrativo', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('acesso_socios', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_config', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_corretores', 'time', 'administrativo', true) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_descontos', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_docs', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_entrevistas', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_historico', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_nfs', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_notebooks', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_pagamentos', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('adm_rotina', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('caixa_empresa', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('campanha', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('contab_notas', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('contab_socios', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('contas', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('corretores', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('custos', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('equipes', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('fechamento', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('ger_checklist', 'time', 'time', true) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('ger_lembretes', 'time', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('lancamentos', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('previsao', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('realizado', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('vendas', 'time', 'administrativo', true) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('vendas_fin', 'socio', 'socio', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('verba_corretor', 'administrativo', 'administrativo', false) on conflict do nothing;
insert into public.colecoes (colecao, leitura, escrita, por_equipe) values ('vgv', 'administrativo', 'administrativo', false) on conflict do nothing;


-- ===== Agendamentos do check-in (horário UTC: 10h15, 12h e 16h de Brasília) =====
select cron.schedule('checkin-10h15', '15 13 * * *', 'select public.checkin_disparar()');
select cron.schedule('checkin-12h', '0 15 * * *', 'select public.checkin_disparar()');
select cron.schedule('checkin-16h', '0 19 * * *', 'select public.checkin_disparar()');


-- ===== Atualização ao vivo =====
alter publication supabase_realtime add table public.docs;


-- ===== Arquivos (bucket privado) e token do check-in =====
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('anexos','anexos',false,33554432,array['application/pdf','image/png','image/jpeg','image/webp','application/xml']) on conflict (id) do nothing;
insert into public.checkin_config (chave, valor) values ('sync_token', encode(extensions.gen_random_bytes(24), 'hex')) on conflict (chave) do nothing;
