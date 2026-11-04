// Captura o cartão e a bandeja do protótipo em 2×.
// Node 24, sem pacotes: WebSocket global e o Chrome em modo headless.

import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, '..');
const padrao = '/Users/vinicius/Library/Application Support/Open Design/namespaces/release-stable/data/projects/fala-qoder-deepseek/index.html';
const html = resolve(process.argv[2] || padrao);
const saida = resolve(repo, 'tests/visual/prototipo');
const chromeBin = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const porta = 51987;

const estados = [
  { arquivo: 'ocioso', cena: 10, variante: 'bandeja', seletor: '.notch', copia: 'ocioso' },
  { arquivo: 'download em curso', cena: 1, variante: 'curso', seletor: '#dlWindow', copia: 'download-curso' },
  { arquivo: 'download falhou', cena: 1, variante: 'falha', seletor: '#dlWindow', copia: 'download-falha' },
  { arquivo: 'permissões', cena: 3, variante: null, seletor: '#permsWindow', copia: 'permissoes' },
  { arquivo: 'senha', cena: 4, variante: null, seletor: '.notch', copia: 'senha' },
  { arquivo: 'ouvindo', cena: 5, variante: null, seletor: '.notch', copia: 'ouvindo' },
  { arquivo: 'ouvindo com o tempo que falta', cena: 5, variante: null, seletor: '.notch', copia: 'ouvindo-falta' },
  { arquivo: 'escrevendo', cena: 6, variante: null, seletor: '.notch', copia: 'escrevendo' },
  { arquivo: 'entregue', cena: 7, variante: null, seletor: '.notch', copia: 'entregue' },
  { arquivo: 'guardada', cena: 8, variante: null, seletor: '.notch', copia: 'guardada' },
  { arquivo: 'descartada esc', cena: 9, variante: 'esc', seletor: '.notch', copia: 'descartada-esc' },
  { arquivo: 'descartada áudio vazio', cena: 9, variante: 'audio', seletor: '.notch', copia: 'descartada-audio' },
  { arquivo: 'descartada falha do modelo', cena: 9, variante: 'modelo', seletor: '.notch', copia: 'descartada-modelo' },
  { arquivo: 'recortes no cartão', cena: 10, variante: 'recortes', seletor: '.notch', copia: 'recortes' },
  { arquivo: 'bandeja com recortes', cena: 10, variante: 'bandeja', seletor: '.tray-window', copia: 'bandeja' },
  { arquivo: 'bandeja vazia', cena: 10, variante: 'bandeja', seletor: '.tray-window', copia: 'bandeja-vazia' },
];

function esperar(ms) {
  return new Promise((resolveEspera) => setTimeout(resolveEspera, ms));
}

function arquivoUrl(caminho) {
  return 'file://' + caminho.split('/').map((parte, indice) => (indice === 0 ? '' : encodeURIComponent(parte))).join('/');
}

class Cdp {
  constructor(ws) {
    this.ws = ws;
    this.seq = 0;
    this.pendentes = new Map();
    this.eventos = new Map();
    ws.addEventListener('message', (evento) => {
      const mensagem = JSON.parse(evento.data);
      if (mensagem.id && this.pendentes.has(mensagem.id)) {
        const { resolve, reject } = this.pendentes.get(mensagem.id);
        this.pendentes.delete(mensagem.id);
        if (mensagem.error) reject(new Error(JSON.stringify(mensagem.error)));
        else resolve(mensagem.result);
        return;
      }
      if (mensagem.method) {
        const fila = this.eventos.get(mensagem.method) || [];
        fila.forEach((ouvinte) => ouvinte(mensagem.params || {}));
      }
    });
  }

  enviar(method, params = {}) {
    const id = ++this.seq;
    return new Promise((resolve, reject) => {
      this.pendentes.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  esperarEvento(method, predicado = () => true) {
    return new Promise((resolve) => {
      const fila = this.eventos.get(method) || [];
      const ouvinte = (params) => {
        if (!predicado(params)) return;
        const atual = this.eventos.get(method) || [];
        this.eventos.set(method, atual.filter((item) => item !== ouvinte));
        resolve(params);
      };
      fila.push(ouvinte);
      this.eventos.set(method, fila);
    });
  }
}

async function abrirChrome() {
  const perfil = `/tmp/fala-chrome-prototipo-${process.pid}`;
  const chrome = spawn(chromeBin, [
    '--headless=new',
    `--remote-debugging-port=${porta}`,
    `--user-data-dir=${perfil}`,
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-extensions',
    '--hide-scrollbars',
    '--force-color-profile=srgb',
    '--disable-background-timer-throttling',
    'about:blank',
  ], { stdio: ['ignore', 'pipe', 'pipe'] });
  const prazo = esperar(12000).then(() => {
    throw new Error('o Chrome não abriu a porta de depuração');
  });
  const pronto = new Promise((resolve, reject) => {
    let texto = '';
    const ler = (pedaço) => {
      texto += pedaço.toString();
      if (texto.includes('DevTools listening')) resolve();
    };
    chrome.stderr.on('data', ler);
    chrome.stdout.on('data', ler);
    chrome.on('exit', (codigo) => reject(new Error(`Chrome saiu com ${codigo}: ${texto}`)));
  });
  await Promise.race([pronto, prazo]);
  let paginaAlvo = null;
  for (let tentativa = 0; tentativa < 40 && !paginaAlvo; tentativa += 1) {
    const lista = await fetch(`http://127.0.0.1:${porta}/json/list`).then((resposta) => resposta.json());
    paginaAlvo = lista.find((alvo) => alvo.type === 'page' && alvo.webSocketDebuggerUrl);
    if (!paginaAlvo) await esperar(100);
  }
  if (!paginaAlvo) throw new Error('o Chrome não ofereceu uma página');
  const ws = new WebSocket(paginaAlvo.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.addEventListener('open', resolve);
    ws.addEventListener('error', () => reject(new Error('WebSocket do Chrome falhou')));
  });
  return { chrome, pagina: new Cdp(ws), ws };
}

async function avaliar(pagina, expressao) {
  const resultado = await pagina.enviar('Runtime.evaluate', {
    expression: expressao,
    awaitPromise: true,
    returnByValue: true,
  });
  if (resultado.exceptionDetails) {
    throw new Error(resultado.exceptionDetails.text + ' ' + JSON.stringify(resultado.exceptionDetails.exception || ''));
  }
  return resultado.result?.value;
}

const preparo = `
(() => {
  const estilo = document.createElement('style');
  estilo.id = 'fala-captura';
  estilo.textContent = \`
    *, *::before, *::after {
      animation: none !important;
      transition: none !important;
      caret-color: transparent !important;
    }
    :focus, :focus-visible { outline: none !important; box-shadow: none !important; }
  \`;
  document.head.appendChild(estilo);
  document.title = 'Fala!';
  const palavra = document.querySelector('.mast-word');
  if (palavra) palavra.textContent = 'Fala!';
  document.querySelectorAll('.mast-line').forEach((no) => { no.textContent = 'uma tomada por vez.'; });
  document.querySelectorAll('.mast-meta span').forEach((no) => {
    no.textContent = no.textContent.replace(/protótipo clicável/g, 'neste Mac').replace(/ditado/gi, '');
  });
  document.querySelectorAll('.side-label, .side-foot').forEach((no) => {
    no.innerHTML = no.innerHTML.replace(/iCloud/g, 'neste Mac');
  });
  const stage = document.getElementById('stage');
  if (stage) stage.style.transform = 'none';
  window.__falaCobertos = [];
})()
`;

function expressaoCena(estado) {
  const variante = estado.variante ? `, { variant: '${estado.variante}' }` : '';
  return `
(() => {
  window.__falaCobertos = [];
  const stage = document.getElementById('stage');
  if (stage) stage.style.transform = 'none';
  applyScene(${estado.cena}${variante});
  if (typeof cancelFlow === 'function' && ${estado.cena} >= 5 && ${estado.cena} <= 6) cancelFlow();
  if (typeof stopDownloadLoop === 'function') stopDownloadLoop();
  if ('${estado.copia}' === 'ouvindo' && typeof paintListening === 'function') paintListening(0);
  if ('${estado.copia}' === 'ouvindo-falta' && typeof paintListening === 'function') paintListening(25);
  if ('${estado.copia}' === 'download-curso' && typeof paintDownloadProgress === 'function') paintDownloadProgress(62);
  document.querySelectorAll('button').forEach((botao) => {
    const texto = botao.textContent.trim();
    if (texto === 'Colar' || texto === 'Colado') botao.textContent = 'cola';
  });
  const troca = (id, texto) => {
    const no = document.getElementById(id);
    if (no && texto != null) no.textContent = texto;
  };
  const esconde = (seletor) => {
    document.querySelectorAll(seletor).forEach((no) => { no.style.display = 'none'; });
  };
  const cobre = (seletor, cor) => {
    document.querySelectorAll(seletor).forEach((no) => {
      no.style.background = cor;
      no.style.color = cor;
      no.style.borderColor = cor;
      no.style.boxShadow = 'none';
      no.style.fill = cor;
      no.style.stroke = cor;
      no.querySelectorAll('*').forEach((filho) => {
        filho.style.background = cor;
        filho.style.color = cor;
        filho.style.borderColor = cor;
        filho.style.boxShadow = 'none';
        filho.style.fill = cor;
        filho.style.stroke = cor;
      });
      window.__falaCobertos.push(seletor + ' ' + cor);
    });
  };
  const copia = '${estado.copia}';
  if (copia === 'download-curso' || copia === 'download-falha') {
    troca('dlTitle', copia === 'download-falha' ? 'O download falhou.' : 'O Fala! precisa do modelo neste Mac.');
    esconde('#dlWindow .fw-kicker');
    esconde('#dlSub');
    esconde('#dlFine');
    esconde('#dlNote');
    const titulo = document.querySelector('#dlWindow .fw-title');
    if (titulo) titulo.textContent = 'Fala!';
    if (copia === 'download-curso') cobre('#dlEta', '#f7f1e5');
    const acao = document.getElementById('dlAction');
    if (acao && copia === 'download-falha') acao.textContent = 'Tentar de novo';
  }
  if (copia === 'permissoes') {
    esconde('#permsWindow .fw-kicker');
    esconde('#permsTitle');
    esconde('#permsWindow .fw-sub');
    const frases = [
      'O microfone deixa o Fala! ouvir a tomada.',
      'A acessibilidade deixa o Fala! escrever no campo ativo.',
      'O monitoramento de entrada deixa o Fala! reconhecer a Option direita.',
    ];
    document.querySelectorAll('#permsWindow .perm-row').forEach((linha, indice) => {
      const nome = linha.querySelector('.perm-name');
      const ajuda = linha.querySelector('.perm-help');
      if (nome) nome.textContent = frases[indice] || '';
      if (ajuda) ajuda.style.display = 'none';
    });
    const barra = document.querySelector('#permsWindow .fw-title');
    if (barra) barra.textContent = 'Fala!';
    cobre('#permsWindow .switch', '#f7f1e5');
    cobre('#permsContinue', '#f7f1e5');
    const contagem = document.getElementById('permsCount');
    if (contagem) contagem.textContent = '';
  }
  if (copia === 'senha') {
    const titulo = document.querySelector('#notch .n-title');
    if (titulo) titulo.textContent = 'O Fala! não dita ali.';
    esconde('#notch .n-meta');
    esconde('#notch .n-line');
    esconde('#notch .n-sub');
  }
  if (copia === 'ouvindo') {
    const meta = document.getElementById('notchMeta');
    if (meta) meta.textContent = '';
  }
  if (copia === 'entregue') esconde('#notch .n-foot');
  if (copia === 'guardada') {
    const titulo = document.querySelector('#notch .n-title');
    if (titulo) titulo.textContent = 'O texto não entrou no campo.';
    esconde('#notch .n-meta');
    document.querySelectorAll('#notch .n-btn').forEach((botao) => { botao.textContent = 'cola'; });
  }
  if (copia === 'descartada-esc' || copia === 'descartada-audio' || copia === 'descartada-modelo') {
    const frase = copia === 'descartada-audio'
      ? 'Não havia fala.'
      : copia === 'descartada-modelo'
        ? 'O modelo falhou.'
        : 'A tomada foi descartada.';
    const linha = document.querySelector('#notch .n-line');
    if (linha) linha.textContent = frase;
    esconde('#notch .n-meta');
    esconde('#notch .n-foot');
    esconde('#notch .n-sub');
    if (copia === 'descartada-modelo') cobre('#notch [data-notch-retry]', '#050607');
  }
  if (copia === 'bandeja' || copia === 'bandeja-vazia') {
    document.querySelectorAll('#trayWindow .fw-sub').forEach((no) => {
      no.textContent = 'Recortes prontos para a cola.';
    });
    document.querySelectorAll('#trayWindow .keycap').forEach((no) => { no.textContent = 'Option direita'; });
    const barra = document.querySelector('#trayWindow .fw-title');
    if (barra) barra.textContent = 'Fala!';
    cobre('#trayWindow .seg', '#efe7d8');
    cobre('#trayUndo', '#26221b');
    if (copia === 'bandeja-vazia') {
      const lista = document.getElementById('trayList');
      const vazio = document.getElementById('trayEmpty');
      if (lista) lista.innerHTML = '';
      if (vazio) vazio.hidden = false;
      const contagem = document.getElementById('trayCount');
      if (contagem) contagem.textContent = '0 de 30';
    }
  }
  const alvo = document.querySelector('${estado.seletor}');
  if (!alvo) return { erro: 'sem alvo' };
  alvo.hidden = false;
  alvo.style.display = '';
  let parque = document.getElementById('fala-parque');
  if (!parque) {
    parque = document.createElement('div');
    parque.id = 'fala-parque';
    document.body.appendChild(parque);
  }
  parque.style.cssText = 'position:fixed;left:0;top:0;width:1400px;height:1600px;margin:0;padding:0;background:#000;z-index:100000;';
  if (stage) {
    [...parque.children].forEach((filho) => stage.appendChild(filho));
  }
  parque.appendChild(alvo);
  alvo.style.position = 'absolute';
  alvo.style.left = '0px';
  alvo.style.top = '0px';
  alvo.style.transform = 'none';
  alvo.style.margin = '0';
  alvo.style.opacity = '1';
  alvo.style.animation = 'none';
  alvo.style.transition = 'none';
  alvo.style.visibility = 'visible';
  const caixa = alvo.getBoundingClientRect();
  return {
    x: caixa.x, y: caixa.y, largura: caixa.width, altura: caixa.height,
    offsetLargura: alvo.offsetWidth, offsetAltura: alvo.offsetHeight,
    cobertos: window.__falaCobertos.slice(),
  };
})()
`;
}

function medidas(estado) {
  return `
(() => {
  const raiz = document.querySelector('${estado.seletor}');
  if (!raiz) return [];
  const base = raiz.getBoundingClientRect();
  const nos = [raiz, ...raiz.querySelectorAll('*')];
  return nos.map((no) => {
    const caixa = no.getBoundingClientRect();
    const estilo = getComputedStyle(no);
    const texto = [...no.childNodes].filter((filho) => filho.nodeType === 3).map((filho) => filho.textContent.trim()).join(' ').trim();
    return {
      tag: no.tagName.toLowerCase(),
      cls: String(no.className || '').slice(0, 80),
      texto: texto.slice(0, 120),
      x: Math.round((caixa.x - base.x) * 100) / 100,
      y: Math.round((caixa.y - base.y) * 100) / 100,
      w: Math.round(caixa.width * 100) / 100,
      h: Math.round(caixa.height * 100) / 100,
      tamanho: estilo.fontSize,
      peso: estilo.fontWeight,
      familia: estilo.fontFamily,
      cor: estilo.color,
      entrelinha: estilo.lineHeight,
      fundo: estilo.backgroundColor,
      raio: estilo.borderRadius,
    };
  }).filter((item) => item.w > 0 && item.h > 0);
})()
`;
}

function tamanhoPng(buffer) {
  return { largura: buffer.readUInt32BE(16), altura: buffer.readUInt32BE(20) };
}

async function main() {
  mkdirSync(saida, { recursive: true });
  const sessao = await abrirChrome();
  const { pagina, chrome, ws } = sessao;
  try {
    await pagina.enviar('Page.enable');
    await pagina.enviar('Runtime.enable');
    await pagina.enviar('Emulation.setDeviceMetricsOverride', {
      width: 1400,
      height: 1600,
      deviceScaleFactor: 2,
      mobile: false,
    });
    const carregou = pagina.esperarEvento('Page.loadEventFired');
    await pagina.enviar('Page.navigate', { url: arquivoUrl(html) });
    await carregou;
    await esperar(400);
    await avaliar(pagina, preparo);
    const relatorio = [];
    for (const estado of estados) {
      const caixa = await avaliar(pagina, expressaoCena(estado));
      if (!caixa || caixa.erro) throw new Error(`${estado.arquivo}: ${caixa?.erro || 'sem caixa'}`);
      await esperar(450);
      const fresco = await avaliar(pagina, `
        (() => {
          const alvo = document.querySelector('${estado.seletor}');
          const caixa = alvo.getBoundingClientRect();
          return { x: caixa.x, y: caixa.y, largura: alvo.offsetWidth, altura: alvo.offsetHeight };
        })()
      `);
      const foto = await pagina.enviar('Page.captureScreenshot', {
        format: 'png',
        fromSurface: true,
        captureBeyondViewport: true,
        clip: {
          x: fresco.x,
          y: fresco.y,
          width: fresco.largura,
          height: fresco.altura,
          scale: 1,
        },
      });
      const buffer = Buffer.from(foto.data, 'base64');
      const pixels = tamanhoPng(buffer);
      const caminho = resolve(saida, `${estado.arquivo}.png`);
      writeFileSync(caminho, buffer);
      const layout = await avaliar(pagina, medidas(estado));
      relatorio.push({
        arquivo: estado.arquivo,
        css: { largura: fresco.largura, altura: fresco.altura },
        png: pixels,
        cobertos: caixa.cobertos,
      });
      writeFileSync(`/tmp/fala-layout-${estado.arquivo}.json`, JSON.stringify(layout, null, 2));
      process.stdout.write(`${estado.arquivo} ${pixels.largura}x${pixels.altura} css ${fresco.largura}x${fresco.altura}\n`);
    }
    writeFileSync('/tmp/fala-captura.json', JSON.stringify(relatorio, null, 2));
  } finally {
    try { ws.close(); } catch {}
    chrome.kill('SIGKILL');
  }
}

main().catch((erro) => {
  console.error(erro);
  process.exit(1);
});
