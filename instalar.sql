-- ============================================================
-- INSTALACAO COMPLETA DO PAINEL — rode num projeto Supabase novo
-- ============================================================
--
-- Antes de rodar, troque as duas marcacoes abaixo EM TODO O ARQUIVO:
--   __URL_DO_PAINEL__   ex: https://loja-x.netlify.app
--   __SEGREDO_PUSH__    o mesmo valor da variavel PUSH_SEGREDO no Netlify
--
-- Se esquecer de trocar, o primeiro bloco para tudo com erro. Sem essa trava
-- o banco aceitava as marcacoes como texto comum, e o aviso de lead novo
-- morria calado: o lead entrava, o painel abria normal, nenhum celular apitava.
--
-- Pode rodar de novo sem medo: tudo aqui e "se nao existir" ou "substitui".
-- ============================================================

do $$
begin
  if position('__' in '__URL_DO_PAINEL__') > 0
     or position('__' in '__SEGREDO_PUSH__') > 0 then
    raise exception 'Troque __URL_DO_PAINEL__ e __SEGREDO_PUSH__ antes de rodar este arquivo.';
  end if;
end $$;


-- ---------- 1. TABELAS ----------

create table if not exists veiculos (
  id          uuid primary key default gen_random_uuid(),
  marca       text not null,
  modelo      text not null,          -- so o nome curto: "Tracker"
  versao      text,                   -- o resto: "1.2T Premier"
  ano_fab     int,
  ano_modelo  int,
  km          int,
  preco       numeric(10,2),
  cor         text,
  cambio      text,
  combustivel text,
  carroceria  text,
  opcionais   text[] default '{}',
  fotos       text[] default '{}',
  descricao   text,
  novo        boolean default false,
  destaque    boolean default false,
  status      text not null default 'disponivel'
              check (status in ('disponivel','reservado','vendido')),
  criado_em   timestamptz default now()
);

create table if not exists leads (
  id          uuid primary key default gen_random_uuid(),
  nome        text not null,
  telefone    text not null,
  origem      text check (origem in ('site','whatsapp','instagram','c2s','balcao','indicacao')),
  vendedor_id uuid references auth.users,
  veiculo_id  uuid references veiculos,

  interesse_marca  text,
  interesse_modelo text,
  preco_max        numeric(10,2),

  status      text not null default 'novo'
              check (status in ('novo','em_atendimento','negociando','vendido','perdido')),
  motivo_perda text,
  nao_contatar boolean default false,        -- pediu pra nao ser mais procurado

  criado_em           timestamptz default now(),
  primeiro_contato_em timestamptz,           -- carimbado pelo gatilho
  ultimo_contato_em   timestamptz,
  fechado_em          timestamptz            -- quando virou vendido/perdido
);

create table if not exists contatos (
  id          uuid primary key default gen_random_uuid(),
  lead_id     uuid not null references leads on delete cascade,
  vendedor_id uuid references auth.users,
  nota        text,
  criado_em   timestamptz default now()
);

-- O Supabase guarda os usuarios numa area protegida que o navegador nao le.
-- Sem esta tabela, o painel mostraria codigos no lugar dos nomes.
create table if not exists perfis (
  id       uuid primary key references auth.users on delete cascade,
  nome     text not null,
  telefone text,
  ativo    boolean default true
);

create table if not exists push_subs (
  endpoint  text primary key,
  user_id   uuid not null references auth.users on delete cascade,
  p256dh    text not null,
  auth      text not null,
  criado_em timestamptz default now(),
  visto_em  timestamptz default now()        -- ultima vez que o painel abriu neste aparelho
);
-- Bancos instalados antes de 10/09/2026 nao tinham esta coluna.
alter table push_subs add column if not exists visto_em timestamptz default now();

-- Avisos de lead que o servidor tentou mandar e nao chegaram. Preenchida de
-- hora em hora a partir do log do pg_net, que so guarda as respostas por ~6h.
-- Sem esta tabela, push falhando era indistinguivel de push funcionando.
create table if not exists push_falhas (
  id      bigint primary key,                -- o mesmo id da requisicao no pg_net
  quando  timestamptz not null,
  status  int,
  detalhe text
);

create index if not exists leads_fila     on leads (vendedor_id, status);
create index if not exists leads_sem_toque on leads (primeiro_contato_em)
  where primeiro_contato_em is null;


-- ---------- 2. GATILHOS ----------

-- Toda a logica de "respondeu ou nao" mora aqui. Um contato registrado carimba
-- o lead sozinho, entao nao tem como o vendedor "esquecer" de marcar.
--
-- So conta pro placar o PROPRIO vendedor do lead (decisao do dono, 10/09/2026).
-- Antes, a dona tocando no WhatsApp de um lead do Rodrigo tirava o lead da fila
-- dele e melhorava o tempo de resposta dele — sem o Rodrigo ter visto o lead.
-- O contato de quem nao e o vendedor continua gravado, so nao mexe no lead.
-- Lead sem vendedor nao e placar de ninguem: ai qualquer contato conta.
--
-- now() e nao new.criado_em: a data do contato vem do celular e pode ser escrita
-- a mao; a hora do banco nao.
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

drop trigger if exists contato_toca_lead on contatos;
create trigger contato_toca_lead after insert on contatos
for each row execute function tocar_lead();


-- Venda conta no mes em que FECHOU, nao no mes em que o lead entrou.
-- Se voltar pra negociacao, a data limpa: evita venda fantasma no relatorio.
create or replace function marcar_fechamento() returns trigger language plpgsql as $$
begin
  if new.status in ('vendido','perdido')
     and old.status is distinct from new.status then
    new.fechado_em := now();
  elsif new.status not in ('vendido','perdido') then
    new.fechado_em := null;
  end if;
  return new;
end $$;

drop trigger if exists lead_fechou on leads;
create trigger lead_fechou before update on leads
for each row execute function marcar_fechamento();


-- O placar confia nas datas de contato. A regra de acesso deixa o vendedor
-- atualizar o proprio lead — e, pelo console do navegador, isso incluia
-- reescrever primeiro_contato_em pra parecer que respondeu em 1 minuto.
-- Pra quem nao e dono, as datas so podem andar pra "agora", que e exatamente
-- o que o botao do WhatsApp ja faz: o clique continua funcionando igual.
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


-- Usuario novo vira perfil sozinho. Sem isso seria preciso rodar SQL toda vez
-- que a loja contratasse alguem.
create or replace function criar_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into perfis (id, nome) values (new.id, split_part(new.email, '@', 1))
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists novo_usuario_vira_perfil on auth.users;
create trigger novo_usuario_vira_perfil after insert on auth.users
for each row execute function criar_perfil();


-- ---------- 3. MATCH CARRO x LEAD ----------
-- Usado quando a loja cadastra o estoque aqui dentro. Se o estoque vier do
-- site dela (como na JR), o painel faz esse cruzamento no navegador.
create or replace function leads_para_veiculo(v_id uuid)
returns setof leads language sql stable as $$
  select l.* from leads l, veiculos v
  where v.id = v_id
    and l.status not in ('vendido','perdido')
    and l.nao_contatar = false
    and l.criado_em > now() - interval '90 days'
    and (
      lower(l.interesse_modelo) = lower(v.modelo)
      or (l.preco_max is not null and v.preco <= l.preco_max
          and lower(coalesce(l.interesse_marca,'')) = lower(v.marca))
    );
$$;


-- ---------- 4. REGRAS DE ACESSO ----------

alter table veiculos    enable row level security;
alter table leads       enable row level security;
alter table contatos    enable row level security;
alter table perfis      enable row level security;
alter table push_subs   enable row level security;
-- Sem nenhuma regra de proposito: so o banco (os gatilhos e o cron) le e grava.
alter table push_falhas enable row level security;

-- O site publico da loja le o estoque disponivel com a chave publica.
drop policy if exists "estoque publico" on veiculos;
create policy "estoque publico" on veiculos
  for select using (status = 'disponivel');

-- So o dono mexe no estoque. Antes era qualquer pessoa logada: um vendedor
-- desligado com a sessao ainda aberta apagava o catalogo inteiro.
drop policy if exists "equipe gerencia estoque" on veiculos;
drop policy if exists "dono gerencia estoque" on veiculos;
create policy "dono gerencia estoque" on veiculos
  for all to authenticated
  using      ((auth.jwt() -> 'app_metadata' ->> 'role') = 'dono')
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'dono');

-- Vendedor enxerga a fila dele; o dono enxerga tudo.
drop policy if exists "ver leads" on leads;
create policy "ver leads" on leads
  for select to authenticated using (
    vendedor_id = auth.uid()
    or (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

drop policy if exists "cadastrar e distribuir lead" on leads;
create policy "cadastrar e distribuir lead" on leads
  for insert to authenticated with check (
    (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

drop policy if exists "atualizar lead" on leads;
create policy "atualizar lead" on leads
  for update to authenticated using (
    vendedor_id = auth.uid()
    or (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

-- So o dono apaga. Se o vendedor pudesse, ele apagaria o que ignorou e o
-- placar viraria mentira -- some justamente o que o sistema existe pra mostrar.
drop policy if exists "dono apaga lead" on leads;
create policy "dono apaga lead" on leads
  for delete to authenticated using (
    (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

drop policy if exists "registrar contato" on contatos;
create policy "registrar contato" on contatos
  for insert to authenticated with check (vendedor_id = auth.uid());

drop policy if exists "ver contatos" on contatos;
create policy "ver contatos" on contatos
  for select to authenticated using (
    vendedor_id = auth.uid()
    or (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

drop policy if exists "equipe ve perfis" on perfis;
create policy "equipe ve perfis" on perfis
  for select to authenticated using (true);

drop policy if exists "cada um cuida da sua inscricao" on push_subs;
create policy "cada um cuida da sua inscricao" on push_subs
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());


-- ---------- 5. NOTIFICACAO ----------

create extension if not exists pg_net;

-- SECURITY DEFINER e obrigatorio: quem cadastra o lead e o dono, e as regras
-- de push_subs so deixam cada um ver as proprias inscricoes -- sem isso o
-- gatilho nao enxergaria os aparelhos do vendedor.
create or replace function avisar_lead_novo() returns trigger
language plpgsql security definer set search_path = public as $$
declare aparelhos jsonb;
begin
  if new.vendedor_id is null then return new; end if;

  if TG_OP = 'UPDATE' and old.vendedor_id is not distinct from new.vendedor_id then
    return new;   -- salvou de novo sem trocar de vendedor: nao avisa duas vezes
  end if;

  select coalesce(jsonb_agg(to_jsonb(s)), '[]'::jsonb) into aparelhos
    from push_subs s where s.user_id = new.vendedor_id;
  if aparelhos = '[]'::jsonb then return new; end if;

  perform net.http_post(
    url     := '__URL_DO_PAINEL__/.netlify/functions/avisar-lead',
    headers := jsonb_build_object('Content-Type','application/json',
                                  'x-segredo','__SEGREDO_PUSH__'),
    body    := jsonb_build_object('lead', to_jsonb(new), 'subs', aparelhos)
  );
  return new;
end $$;

drop trigger if exists lead_avisa_vendedor on leads;
create trigger lead_avisa_vendedor after insert or update of vendedor_id on leads
for each row execute function avisar_lead_novo();


-- ---------- 6. REATIVACAO SEMANAL ----------

create extension if not exists pg_cron;

create or replace function avisar_frios() returns void
language plpgsql security definer set search_path = public as $$
declare v record; aparelhos jsonb;
begin
  for v in
    select vendedor_id, count(*) as qtd
      from leads
     where vendedor_id is not null
       and status not in ('vendido','perdido')
       and nao_contatar = false
       and coalesce(ultimo_contato_em, primeiro_contato_em, criado_em)
           < now() - interval '30 days'
     group by vendedor_id
  loop
    select coalesce(jsonb_agg(to_jsonb(s)), '[]'::jsonb) into aparelhos
      from push_subs s where s.user_id = v.vendedor_id;

    if aparelhos <> '[]'::jsonb then
      perform net.http_post(
        url     := '__URL_DO_PAINEL__/.netlify/functions/avisar-lead',
        headers := jsonb_build_object('Content-Type','application/json',
                                      'x-segredo','__SEGREDO_PUSH__'),
        body    := jsonb_build_object(
          'aviso', jsonb_build_object(
            'titulo', v.qtd || ' cliente(s) esfriaram',
            'corpo',  'Ninguem fala com eles ha mais de 30 dias. Toque para reativar.',
            'tag', 'frios', 'url', '/'),
          'subs', aparelhos)
      );
    end if;
  end loop;
end $$;

-- Toda funcao nasce executavel por qualquer um, e o Supabase publica as funcoes
-- do schema public na API. Esta roda como dona do banco: sem o revoke, qualquer
-- pessoa com a chave publica do HTML fazia os celulares da equipe apitarem em
-- loop e gastava a cota do Netlify. O pg_cron continua rodando, porque roda como
-- dono da funcao.
revoke execute on function avisar_frios() from public, anon, authenticated;

-- Segunda-feira, 9h de Brasilia (12h UTC).
select cron.unschedule('avisar-frios')
  where exists (select 1 from cron.job where jobname = 'avisar-frios');
select cron.schedule('avisar-frios', '0 12 * * 1', 'select avisar_frios()');


-- ---------- 7. VIGIAS DA NOTIFICACAO ----------

-- Quem da equipe pode nao estar recebendo aviso. SECURITY DEFINER com trava
-- interna: a dona precisa ver o status da equipe, mas ninguem pode ler o
-- endereco de push de outra pessoa -- a funcao devolve so nome, quantidade e data.
create or replace function status_notificacao()
returns table (pessoa text, aparelhos int, ultima_vez timestamptz)
language sql security definer set search_path = public stable as $$
  select p.nome, count(s.endpoint)::int, max(s.visto_em)
    from perfis p
    left join push_subs s on s.user_id = p.id
   where p.ativo
     and (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
   group by p.nome;
$$;
-- A dona (logada) precisa continuar chamando. Tirar de authenticated mataria o
-- alarme calado.
revoke execute on function status_notificacao() from public, anon;


-- Le o log do pg_net e guarda o que falhou: qualquer resposta diferente de 200
-- (sem resposta, 401 segredo errado, 404/405 endereco mudou, 502 nada entregue)
-- e os 200 que tiveram aparelho morto no meio. De hora em hora, porque o pg_net
-- apaga o log depois de ~6h.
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


-- Quantos avisos falharam nos ultimos 7 dias. So a dona recebe o numero de
-- verdade; qualquer outra pessoa recebe 0.
create or replace function falhas_push_7d() returns int
language sql security definer set search_path = public stable as $$
  select case when (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
              then (select count(*)::int from push_falhas
                     where quando > now() - interval '7 days')
              else 0 end;
$$;
revoke execute on function falhas_push_7d() from public, anon;


-- Faxina semanal: aparelho que nao abre o painel ha 60 dias nao existe mais, e
-- falha de push com mais de 30 dias ja nao diz nada sobre hoje.
-- Como o painel regrava a inscricao toda vez que abre, inscricao velha significa
-- que a pessoa sumiu, nao que ela esta offline.
create or replace function limpar_push_mortos() returns void
language sql security definer set search_path = public as $$
  delete from push_subs   where visto_em < now() - interval '60 days';
  delete from push_falhas where quando   < now() - interval '30 days';
$$;
revoke execute on function limpar_push_mortos() from public, anon, authenticated;

select cron.unschedule('limpar-push')
  where exists (select 1 from cron.job where jobname = 'limpar-push');
select cron.schedule('limpar-push', '0 5 * * 1', 'select limpar_push_mortos()');


-- ============================================================
-- DEPOIS DE RODAR ISTO, FALTA SO:
--
--   1. Criar os usuarios em Authentication -> Add user
--      (marcando "Auto Confirm User")
--
--   2. Marcar quem e dono:
--        update auth.users
--        set raw_app_meta_data = raw_app_meta_data || '{"role":"dono"}'
--        where email = 'EMAIL_DO_DONO';
--      (a pessoa precisa sair e entrar de novo pra valer)
--
--   3. Ajustar os nomes em Table Editor -> perfis
--
-- QUANDO ALGUEM SAIR DA LOJA (nao apague o usuario: o historico depende dele):
--   - Table Editor -> perfis: ativo = false   (para de receber lead novo)
--   - Authentication -> o usuario -> trocar a senha   (corta o acesso)
--   - delete from push_subs where user_id = '<id da pessoa>';   (para de apitar)
--   - update leads set vendedor_id = '<id de quem assume>'
--      where vendedor_id = '<id da pessoa>' and status not in ('vendido','perdido');
--     (o vendedor novo e avisado sozinho)
-- ============================================================
