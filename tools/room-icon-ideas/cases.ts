// The cases of room_icon_ideas.json (fixture.sh): every keyword of the emoji table, accents, one-word and empty
// names, each with no color, a color and the purple, over three rounds of "Gerar outras".
import { iconIdeas } from "./iconIdeas";

const titles = [
  "Aurora Casa · lançamento",
  "Design review",
  "Financeiro",
  "Lançamento da loja",
  "Plano de marketing",
  "Produto",
  "Sala de teste",
  "Suporte",
  "Time de Dados",
  "Viagem pra Europa 2027",
  "a",
  "deco.chat ios",
  "Ünïcödé façade",
  "ética e compliance",
  "  ·  ",
  "",
  "Orçamento & billing 2026",
  "SAC ajuda",
  "Mídia e growth",
  "Roadmap do produto",
  "CRM de vendas",
  "Site e-commerce",
  "API do app",
  "Relatório de métricas",
  "Família em casa",
  "Férias de julho",
  "Música e podcast",
  "Receita do jantar",
  "RH contratação",
  "Jurídico contratos",
  "Festa de fim de ano",
  "Curso de inglês",
  "Saúde e treino",
  "Bugs e QA",
  "Brainstorm de ideias",
  "Celular Android",
  "Vídeos do YouTube",
  "Fotos da viagem",
  "Ana",
  "Ölçek İstanbul",
  "日本 チーム",
  "🚀 Launch",
  "x y z",
  "Ñandú",
  "the of and",
];
const tints = [null, "blue", "purple", "unknown"];
const rows: string[] = [];
for (const title of titles)
  for (const tint of tints)
    for (const round of [0, 1, 2])
      rows.push(
        JSON.stringify([
          title,
          tint,
          round,
          iconIdeas(title, tint, round)
            .map((idea) => `${idea.kind}:${idea.text}:${idea.tint}`)
            .join("|"),
        ]),
      );
console.log(`[\n${rows.join(",\n")}\n]`);
