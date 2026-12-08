# Instalar o painel numa loja nova — ~30 minutos

Cada loja ganha **um Supabase e um Netlify próprios**. Isso é de propósito:
os dados de uma loja nunca encostam nos da outra, e você não escreve uma linha
de código nova. Vale até uns 5 ou 6 clientes — depois disso compensa fazer o
multi-empresa.

---

## 1. Banco (5 min)

1. [supabase.com](https://supabase.com) → **New project**
   Nome: `painel-NOMEDALOJA` · Região: **South America (São Paulo)**
2. Anote a senha do banco.
3. **SQL Editor** → cole o `instalar.sql` inteiro
4. **Antes de rodar**, troque as duas marcações no arquivo:
   - `__URL_DO_PAINEL__` → o endereço que a loja vai ter (passo 3)
   - `__SEGREDO_PUSH__` → gere com: `node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"`
5. **Run**

> Se o `pg_cron` reclamar, ligue em **Database → Extensions** e rode de novo.

## 2. Usuários (5 min)

**Authentication → Add user → Create new user**, um por pessoa,
sempre com **Auto Confirm User** marcado.

Depois, no SQL Editor:

```sql
update auth.users set raw_app_meta_data = raw_app_meta_data || '{"role":"dono"}'
where email in ('dono@loja.com', 'socio@loja.com');
```

E ajuste os nomes em **Table Editor → perfis** (vêm do e-mail, minúsculos).

## 3. Painel (10 min)

1. Copie a pasta `site/` para uma pasta nova da loja
2. Troque no `index.html`:
   - `SUPABASE_URL` e `SUPABASE_ANON_KEY` → **Settings → API** do projeto novo
     (a **publishable key**, nunca a secret)
   - `CARS_URL` → o `cars.js` do site da loja, **ou apague o bloco de estoque**
     se ela não tiver site (ver observação no fim)
   - `VAPID_PUBLIC` → gere um par novo: `npx web-push generate-vapid-keys --json`
3. Troque `jr-logo.png` pela logo da loja e gere os ícones:
   os dois PNG quadrados (192 e 512), logo centralizada em fundo branco
4. Ajuste as cores no `:root` do CSS para as da loja

## 4. No ar (5 min)

```bash
netlify deploy --prod --dir=site
```

Depois **Site configuration → Change site name** para `painel-nomedaloja`.

## 5. Notificação (5 min)

```bash
netlify env:set VAPID_PUBLIC  "<publica gerada no passo 3>"
netlify env:set VAPID_PRIVATE "<privada gerada no passo 3>"
netlify env:set PUSH_SEGREDO  "<o mesmo do passo 1>"
netlify env:set VAPID_EMAIL   "contato@loja.com"
```

Depois `netlify deploy --prod` de novo, para as variáveis valerem.

## 6. Conferir antes de entregar

- [ ] Login funciona
- [ ] Dono vê o formulário e a aba Relatório; vendedor **não** vê nenhum dos dois
- [ ] Cadastrar lead → celular do vendedor apita
- [ ] Botão verde abre o WhatsApp **e** o cartão sai da lista de "ninguém encostou"
- [ ] PDF sai com as barras coloridas
- [ ] A chave no `index.html` é a **publishable**, não a secret

---

## Observação sobre o estoque

O cruzamento "chegou um carro que alguém queria" hoje lê o `cars.js` do site
da JR. **Loja sem site nesse formato não tem esse recurso.**

Duas saídas quando aparecer um cliente assim:

- **Desligar o bloco de estoque** (a lista de leads funciona sem ele), ou
- **Trazer de volta a aba de cadastro de veículo** — o `instalar.sql` já cria a
  tabela `veiculos` e a função `leads_para_veiculo`, então falta só a tela.

A segunda é o caminho certo pro produto virar SaaS de verdade: não dá pra
depender do site de cada cliente ter o arquivo no formato do site da JR.
