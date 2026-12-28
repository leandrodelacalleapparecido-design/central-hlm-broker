-- Confirmação de presença: todos os que veem a agenda leem as respostas; cada um grava só a própria.
create table public.agenda_presencas (
  evento_id text not null references public.agenda_eventos(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nome text, voto text not null check (voto in ('sim','talvez','nao')),
  atualizado_em timestamptz not null default now(), primary key (evento_id, user_id)
);
alter table public.agenda_presencas enable row level security;
revoke all on public.agenda_presencas from anon, authenticated;
grant select, insert, update, delete on public.agenda_presencas to authenticated;
create policy presenca_ler on public.agenda_presencas for select to authenticated using (public.meu_nivel() in ('socio','superintendente','gestor'));
create policy presenca_criar on public.agenda_presencas for insert to authenticated with check (user_id = auth.uid() and public.meu_nivel() in ('socio','superintendente','gestor'));
create policy presenca_mudar on public.agenda_presencas for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public.meu_nivel() in ('socio','superintendente','gestor'));
create policy presenca_tirar on public.agenda_presencas for delete to authenticated using (user_id = auth.uid());
-- o nome vem sempre do cadastro, nunca do navegador
create function public.agenda_presenca_nome() returns trigger language plpgsql security definer set search_path = public as $f$
begin
  select coalesce(nullif(p.nome,''), split_part(p.email,'@',1)) into new.nome from public.perfis p where p.user_id = new.user_id;
  new.atualizado_em := now(); return new;
end $f$;
revoke all on function public.agenda_presenca_nome() from public, anon, authenticated;
create trigger agenda_presenca_nome before insert or update on public.agenda_presencas for each row execute function public.agenda_presenca_nome();
select (select count(*) from pg_policies where tablename='agenda_presencas') as regras, (select string_agg(column_name, ', ') from information_schema.columns where table_schema='public' and table_name='perfis') as perfis_colunas;
