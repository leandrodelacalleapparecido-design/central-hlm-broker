-- Arquivos da Central (privados) e coleções da contabilidade.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('anexos','anexos',false,33554432,array['application/pdf','image/png','image/jpeg','image/webp','application/xml'])
on conflict (id) do nothing;
-- pasta "socios/" só para a Diretoria; o resto para Diretoria e Administrativo. Sem regra de apagar nem trocar: nota enviada não some.
create policy anexos_ler on storage.objects for select to authenticated
  using (bucket_id = 'anexos' and (public.meu_nivel() = 'socio' or (public.meu_nivel() = 'administrativo' and name not like 'socios/%')));
create policy anexos_enviar on storage.objects for insert to authenticated
  with check (bucket_id = 'anexos' and (public.meu_nivel() = 'socio' or (public.meu_nivel() = 'administrativo' and name not like 'socios/%')));
insert into public.colecoes (colecao, leitura, escrita) values
  ('contab_notas','administrativo','administrativo'), ('contab_socios','socio','socio') on conflict (colecao) do nothing;
select (select count(*) from storage.buckets where id='anexos' and not public) as bucket, (select count(*) from pg_policies where schemaname='storage' and policyname like 'anexos_%') as regras, (select count(*) from public.colecoes where colecao like 'contab_%') as colecoes;
