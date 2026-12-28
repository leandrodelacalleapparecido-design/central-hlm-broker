-- Agenda HLM Broker: leitura para sócios, superintendentes e gerentes. Ninguém grava pela Central.
create table if not exists public.agenda_eventos (
  id text primary key, dia date not null, tipo text not null, titulo text not null,
  horario text not null default 'Horário a confirmar', descricao text, atualizado_em timestamptz not null default now()
);
alter table public.agenda_eventos enable row level security;
revoke all on public.agenda_eventos from anon, authenticated;
grant select on public.agenda_eventos to authenticated;
create policy agenda_ler on public.agenda_eventos for select to authenticated
  using (public.meu_nivel() in ('socio','superintendente','gestor'));
insert into public.agenda_eventos (id, dia, tipo, titulo, horario, descricao) values
 ('geral-0104','2027-01-04','geral','Reunião geral HLM Broker','Horário a confirmar','Abertura de 2027 e homenagem aos campeões de 2026.'),
 ('alin-0111','2027-01-11','alin','Alinhamento com superintendentes e gestores','Horário a confirmar','Alinhamento de metas e ideias para o ano.'),
 ('alin-0118','2027-01-18','alin','Alinhamento com superintendentes e gestores','Horário a confirmar','Alinhamento de metas e ideias para o ano.'),
 ('alin-0125','2027-01-25','alin','Alinhamento com superintendentes e gestores','Horário a confirmar','Alinhamento de metas e ideias para o ano.'),
 ('coruja-0107','2027-01-07','coruja','Corujão no MOB','17:00 às 20:00','Plantão estendido no MOB.'),
 ('coruja-0114','2027-01-14','coruja','Corujão no MOB','17:00 às 20:00','Plantão estendido no MOB.'),
 ('coruja-0121','2027-01-21','coruja','Corujão no MOB','17:00 às 20:00','Plantão estendido no MOB.'),
 ('coruja-0128','2027-01-28','coruja','Corujão no MOB','17:00 às 20:00','Plantão estendido no MOB.')
on conflict (id) do nothing;
select count(*) as eventos, (select count(*) from pg_policies where tablename='agenda_eventos') as regras from public.agenda_eventos;
