// Regras puras do painel (sem tela nem rede), testadas em testes/painel-regras.test.js.

const DIAS = ['domingo', 'segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira', 'sexta-feira', 'sábado'];

// "09:05:00" -> "09:05"
export function hhmm(hora) {
  return String(hora ?? '').slice(0, 5);
}

// Soma dias a uma data AAAA-MM-DD, sem depender de fuso.
export function somarDias(iso, dias) {
  const [a, m, d] = iso.split('-').map(Number);
  return new Date(Date.UTC(a, m - 1, d + dias)).toISOString().slice(0, 10);
}

// "2026-11-12" -> "quinta-feira, 12/11/2026"
export function rotuloData(iso) {
  const [a, m, d] = iso.split('-').map(Number);
  const dia = DIAS[new Date(Date.UTC(a, m - 1, d)).getUTCDay()];
  return `${dia}, ${String(d).padStart(2, '0')}/${String(m).padStart(2, '0')}/${a}`;
}

// Agrupa pedidos (já ordenados) por data, mantendo a ordem: [[data, pedidos[]], ...]
export function agruparPorData(pedidos) {
  const mapa = new Map();
  for (const p of pedidos) {
    if (!mapa.has(p.data)) mapa.set(p.data, []);
    mapa.get(p.data).push(p);
  }
  return [...mapa.entries()];
}

// Total reservado por dispositivo em cada horário (data + início–fim), sem os cancelados.
export function usoPorHorario(pedidos, dispositivos) {
  const faixas = new Map();
  for (const p of pedidos) {
    if (p.andamento === 'cancelado') continue;
    const inicio = hhmm(p.inicio);
    const fim = hhmm(p.fim);
    const chave = `${p.data}|${inicio}|${fim}`;
    if (!faixas.has(chave)) {
      const uso = {};
      for (const d of dispositivos) uso[d.codigo] = 0;
      faixas.set(chave, { data: p.data, inicio, fim, uso });
    }
    const f = faixas.get(chave);
    f.uso[p.dispositivo] = (f.uso[p.dispositivo] ?? 0) + (p.quantidade_reservada ?? 0);
  }
  return [...faixas.values()].sort((x, y) =>
    x.data.localeCompare(y.data) || x.inicio.localeCompare(y.inicio) || x.fim.localeCompare(y.fim));
}

// Datas do filtro: campo vazio (ou inválido) volta para o padrão (hoje e hoje + 14 dias).
export function datasDoFiltro(de, ate, hoje) {
  const valida = (v) => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v);
  return { de: valida(de) ? de : hoje, ate: valida(ate) ? ate : somarDias(hoje, 14) };
}
