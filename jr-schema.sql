-- JR Veículos — schema v1
-- Cole inteiro no SQL Editor do Supabase e rode uma vez.
-- Vendedores são os próprios usuários do Supabase Auth.
-- A dona precisa ter role 'dono' no app_metadata; os outros ficam sem role.

create table veiculos (
  id          uuid primary key default gen_random_uuid(),
  marca       text not null,
  modelo      text not null,
  ano_fab     int,
  ano_modelo  int,
  km          int,
  preco       numeric(10,2),
  cor         text,
  cambio      text,
  combustivel text,
  opcionais   text[] default '{}',
  fotos       text[] default '{}',
  novo        boolean default false,
  destaque    boolean default false,
  status      text not null default 'disponivel'
              check (status in ('disponivel','reservado','vendido')),
  criado_em   timestamptz default now()
);

create table leads (
  id          uuid primary key default gen_random_uuid(),
  nome        text not null,
  telefone    text not null,
  origem      text check (origem in ('site','whatsapp','instagram','c2s','balcao','indicacao')),
  vendedor_id uuid references auth.users,
  veiculo_id  uuid references veiculos,       -- o carro que gerou o lead

  -- o que a pessoa procura: alimenta o match "chegou a Tracker"
  interesse_marca  text,
  interesse_modelo text,
  preco_max        numeric(10,2),

  status      text not null default 'novo'
              check (status in ('novo','em_atendimento','negociando','vendido','perdido')),
  motivo_perda text,
  nao_contatar boolean default false,          -- LGPD: opt-out de mensagem ativa

  criado_em            timestamptz default now(),
  primeiro_contato_em  timestamptz,            -- preenchido pelo trigger
  ultimo_contato_em    timestamptz
);

create table contatos (
  id          uuid primary key default gen_random_uuid(),
  lead_id     uuid not null references leads on delete cascade,
  vendedor_id uuid references auth.users,
  nota        text,
  criado_em   timestamptz default now()
);

create index on leads (vendedor_id, status);
create index on leads (primeiro_contato_em) where primeiro_contato_em is null;

-- Toda a lógica de "respondeu ou não" mora aqui. Um contato registrado
-- carimba o lead sozinho — o frontend não precisa lembrar de nada.
create function tocar_lead() returns trigger language plpgsql as $$
begin
  update leads set
    primeiro_contato_em = coalesce(primeiro_contato_em, new.criado_em),
    ultimo_contato_em   = new.criado_em,
    status = case when status = 'novo' then 'em_atendimento' else status end
  where id = new.lead_id;
  return new;
end $$;

create trigger contato_toca_lead after insert on contatos
for each row execute function tocar_lead();

-- O match da Tracker: cadastrou carro, chama isso e vem quem queria aquilo.
create function leads_para_veiculo(v_id uuid)
returns setof leads language sql stable as $$
  select l.* from leads l, veiculos v
  where v.id = v_id
    and l.status not in ('vendido','perdido')
    and l.nao_contatar = false
    and l.criado_em > now() - interval '90 days'
    and (
      lower(l.interesse_modelo) = lower(v.modelo)
      or (l.preco_max is not null
          and v.preco <= l.preco_max
          and lower(coalesce(l.interesse_marca,'')) = lower(v.marca))
    );
$$;

-- ---------- RLS ----------
alter table veiculos enable row level security;
alter table leads    enable row level security;
alter table contatos enable row level security;

-- o site público lê só o que está à venda (anon key no HTML)
create policy "estoque publico" on veiculos
  for select using (status = 'disponivel');

create policy "equipe gerencia estoque" on veiculos
  for all to authenticated using (true) with check (true);

-- vendedor enxerga a fila dele; a dona enxerga tudo
create policy "ver leads" on leads
  for select to authenticated using (
    vendedor_id = auth.uid()
    or (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

create policy "cadastrar e distribuir lead" on leads
  for insert to authenticated with check (
    (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

create policy "atualizar lead" on leads
  for update to authenticated using (
    vendedor_id = auth.uid()
    or (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );

create policy "registrar contato" on contatos
  for insert to authenticated with check (vendedor_id = auth.uid());

create policy "ver contatos" on contatos
  for select to authenticated using (
    vendedor_id = auth.uid()
    or (auth.jwt() -> 'app_metadata' ->> 'role') = 'dono'
  );
