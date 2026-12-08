-- ============================================================
-- MIGRACAO DA JR — auditoria de 10/09/2026
-- Rodar UMA vez no SQL Editor do Supabase da JR (pode rodar de novo sem estrago).
--
-- Nao mexe em nenhum dado de lead. Muda so regras, gatilhos e vigias.
-- Nao precisa de URL nem de segredo: nenhuma funcao que envia push foi alterada.
-- ============================================================


-- 1) PLACAR SO CONTA O PROPRIO VENDEDOR (decisao do dono)
--    Contato de quem nao e o vendedor do lead continua gravado, mas nao tira o
--    lead da fila dele nem melhora o tempo de resposta dele.
create or replace function tocar_lead() returns trigger language plpgsql as $$
begin
  update leads set
    primeiro_contato_em = coalesce(primeiro_contato_em, now()),
    ultimo_contato_em   = now(),
    status = case when status = 'novo' then 'em_atendimento' else status end
  where id = new.lead_id
    and (vendedor_id is null or vendedor_id = new.vendedor_id);
  return new;
end $$;


-- 2) VENDEDOR NAO REESCREVE MAIS AS DATAS DO PLACAR PELO CONSOLE
create or replace function proteger_carimbos() returns trigger language plpgsql as $$
begin
  if coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'dono' then
    return new;
  end if;
  new.criado_em := old.criado_em;
  if new.primeiro_contato_em is distinct from old.primeiro_contato_em then
    new.primeiro_contato_em := coalesce(old.primeiro_contato_em, now());
  end if;
  if new.ultimo_contato_em is distinct from old.ultimo_contato_em then
    new.ultimo_contato_em := now();
  end if;
  return new;
end $$;

drop trigger if exists lead_protege_carimbos on leads;
create trigger lead_protege_carimbos before update on leads
for each row execute function proteger_carimbos();


-- 3) SO O DONO MEXE NA TABELA DE VEICULOS (antes: qualquer pessoa logada)
drop policy if exists "equipe gerencia estoque" on veiculos;
drop policy if exists "dono gerencia estoque" on veiculos;
create policy "dono gerencia estoque" on veiculos
  for all to authenticated
  using      ((auth.jwt() -> 'app_metadata' ->> 'role') = 'dono')
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'dono');


-- 4) NINGUEM DE FORA CHAMA MAIS AS FUNCOES QUE RODAM COMO DONA DO BANCO
--    avisar_frios: qualquer um com a chave do HTML fazia os celulares apitarem.
--    limpar_push_mortos: qualquer um apagava inscricoes.
--    status_notificacao: a dona logada continua chamando (so sai anon/public).
revoke execute on function avisar_frios()       from public, anon, authenticated;
revoke execute on function limpar_push_mortos() from public, anon, authenticated;
revoke execute on function status_notificacao() from public, anon;


-- 5) VIGIA DE AVISO QUE NAO CHEGOU
--    Antes, push falhando era indistinguivel de push funcionando: o banco
--    disparava e ninguem olhava a resposta. Agora falha vira numero na tela da dona.
create table if not exists push_falhas (
  id      bigint primary key,
  quando  timestamptz not null,
  status  int,
  detalhe text
);
alter table push_falhas enable row level security;

create or replace function coletar_falhas_push() returns void
language sql security definer set search_path = public as $$
  insert into push_falhas (id, quando, status, detalhe)
  select r.id, r.created, r.status_code, left(coalesce(r.content, ''), 300)
    from net._http_response r
   where r.status_code is distinct from 200
      or coalesce(substring(r.content from '"falhas":([0-9]+)')::int, 0) > 0
  on conflict (id) do nothing;
$$;
revoke execute on function coletar_falhas_push() from public, anon, authenticated;

select cron.unschedule('coletar-falhas-push')
  where exists (select 1 from cron.job where jobname = 'coletar-falhas-push');
select cron.schedule('coletar-falhas-push', '7 * * * *', 'select coletar_falhas_push()');

create or replace function falhas_push_7d() returns int
language sql security definer set search_path = public stable as $$
  select case when (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
              then (select count(*)::int from push_falhas
                     where quando > now() - interval '7 days')
              else 0 end;
$$;
revoke execute on function falhas_push_7d() from public, anon;

-- A faxina semanal passa a limpar tambem as falhas antigas.
create or replace function limpar_push_mortos() returns void
language sql security definer set search_path = public as $$
  delete from push_subs   where visto_em < now() - interval '60 days';
  delete from push_falhas where quando   < now() - interval '30 days';
$$;
revoke execute on function limpar_push_mortos() from public, anon, authenticated;

-- Pega ja o que estiver no log agora, sem esperar a primeira hora cheia.
select coletar_falhas_push();


-- ============================================================
-- CONFERENCIA (ultima consulta: e o resultado que aparece na tela)
-- Todas as linhas com anon_pode = false. status_notificacao e falhas_push_7d
-- com logado_pode = true; as outras tres com logado_pode = false.
-- ============================================================
select p.proname                                                 as funcao,
       has_function_privilege('anon', p.oid, 'EXECUTE')          as anon_pode,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as logado_pode
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace
   and p.proname in ('avisar_frios','limpar_push_mortos','coletar_falhas_push',
                     'status_notificacao','falhas_push_7d')
 order by p.proname;
