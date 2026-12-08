// Recebe um lead recém-criado e dispara a notificação para os aparelhos do
// vendedor responsável.
//
// Quem chama isto é um gatilho no Postgres, que já manda as inscrições de push
// junto no corpo. De propósito: assim esta função não precisa de nenhuma
// credencial do banco, e não existe chave de acesso ao Supabase fora do Supabase.
const webpush = require("web-push");

exports.handler = async (event) => {
  if (event.httpMethod !== "POST") {
    return { statusCode: 405, body: "use POST" };
  }
  // Sem isso, qualquer um que descobrisse a URL mandaria notificação
  // em nome da loja pro celular dos vendedores.
  // A primeira metade da condição importa: numa loja nova que subiu antes de
  // configurar a variável, undefined === undefined deixava a porta aberta.
  const segredo = process.env.PUSH_SEGREDO;
  if (!segredo || event.headers["x-segredo"] !== segredo) {
    return { statusCode: 401, body: "nao autorizado" };
  }

  let corpo;
  try { corpo = JSON.parse(event.body || "{}"); }
  catch (e) { return { statusCode: 400, body: "json invalido" }; }

  // Dois remetentes usam esta função:
  //   - o gatilho de lead novo manda { lead }
  //   - o agendamento semanal de reativação manda { aviso } já pronto
  const lead = corpo.lead;
  const avisoPronto = corpo.aviso;
  const subs = Array.isArray(corpo.subs) ? corpo.subs : [];
  if (!lead && !avisoPronto) return { statusCode: 400, body: "sem lead nem aviso" };
  // Vendedor sem nenhum aparelho registrado não é erro: ele simplesmente
  // ainda não ativou o aviso. O lead continua na fila dele normalmente.
  if (!subs.length) return { statusCode: 200, body: "nenhum aparelho inscrito" };

  webpush.setVapidDetails(
    "mailto:" + (process.env.VAPID_EMAIL || "contato@jrveiculos.com.br"),
    process.env.VAPID_PUBLIC,
    process.env.VAPID_PRIVATE
  );

  const procura = lead
    ? [lead.interesse_marca, lead.interesse_modelo].filter(Boolean).join(" ")
    : "";
  const aviso = JSON.stringify(avisoPronto || {
    // Nome é opcional no cadastro: sem ele o título fica curto — o telefone já vai no corpo.
    titulo: String(lead.nome || "").trim() ? "Novo lead: " + String(lead.nome).trim() : "Novo lead",
    corpo: [lead.telefone, procura && "procura " + procura, lead.origem]
      .filter(Boolean).join(" · "),
    // Uma tag por lead: dois leads diferentes viram duas notificações,
    // mas o mesmo lead reenviado não duplica na tela.
    tag: "lead-" + lead.id,
    url: "/"
  });

  const resultados = await Promise.all(subs.map(async (s) => {
    try {
      await webpush.sendNotification(
        { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
        aviso
      );
      return { ok: true };
    } catch (e) {
      // 404/410 = o aparelho desinstalou o app ou limpou os dados. A inscrição
      // morta não é apagada daqui (esta função não tem acesso ao banco): ela
      // aparece no vigia push_falhas e sai na faxina semanal pelo visto_em.
      return { ok: false, status: e.statusCode || 0, morta: [404, 410].includes(e.statusCode) };
    }
  }));

  const enviadas = resultados.filter(r => r.ok).length;
  return {
    // 502 quando nenhum aparelho recebeu. Antes voltava 200 mesmo com 100% de
    // falha — e o banco, que só enxerga o status da resposta, não distinguia
    // aviso entregue de aviso perdido. O vigia coletar_falhas_push conta tudo
    // que não for 200, e os 200 que tiveram aparelho morto no meio.
    statusCode: enviadas ? 200 : 502,
    body: JSON.stringify({
      enviadas,
      falhas: resultados.length - enviadas,
      mortas: resultados.filter(r => r.morta).length
    })
  };
};
