// Captura a referência visual Sinal em 2× e o inventário de texto de cada estado.
// Node 22 ou mais novo, sem pacotes: WebSocket global e o Chrome em modo headless.
//
// A referência é docs/referencia/sinal.html. Cada estado é um elemento com
// data-estado igual ao nome de tests/visual_estados.h. As janelas também saem no
// modo escuro, com o sufixo " escuro": a captura põe data-tema="escuro" no html.
// A saída fica em build/visual/referencia, que tests/visual_diff lê.
//
// O Chrome não conhece ui-monospace e não acha o SF Mono pelo nome: cairia no Menlo,
// mais estreito que o SF Mono do app. A captura lê o SF Mono do macOS do disco e o
// entrega à página como dado, à frente da pilha --mono. No Mac, sem SF Mono, falha.

import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, '..');
const html = resolve(process.argv[2] || resolve(repo, 'docs/referencia/sinal.html'));
const saida = resolve(repo, 'build/visual/referencia');
const chromeBin = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const porta = 51987;

const janelas = [
  'download antes do clique',
  'download em curso',
  'download falhou',
  'download pronto',
  'permissões',
  'permissões com 1 de 2',
  'bandeja com recortes',
  'bandeja vazia',
  'bandeja aviso copiado',
  'bandeja aviso apagado',
];

const estados = [
  'ocioso',
  'ocioso recolhido',
  'ocioso recolhido ouvindo',
  'download antes do clique',
  'download em curso',
  'download falhou',
  'download pronto',
  'permissões',
  'permissões com 1 de 2',
  'senha',
  'ouvindo',
  'ouvindo com o tempo que falta',
  'escrevendo',
  'entregue',
  'guardada',
  'descartada esc',
  'descartada áudio vazio',
  'descartada falha do modelo',
  'recortes no cartão',
  'recortes no cartão com Colado',
  'bandeja com recortes',
  'bandeja vazia',
  'bandeja aviso copiado',
  'bandeja aviso apagado',
  'hud ouvindo',
  'hud escrevendo',
  'hud entregue',
  'hud guardada',
  'hud descartada falha do modelo',
  'hud campo de senha',
  'menu da barra',
  'menu da barra recolhido',
  'menu da barra ouvindo',
  'item da barra',
  'ícone do Dock',
].map((nome) => ({ arquivo: nome, estado: nome, tema: '' }))
  .concat([...janelas, 'item da barra'].map((nome) => ({ arquivo: `${nome} escuro`, estado: nome, tema: 'escuro' })));

// O SF Mono variável do sistema, ou os arquivos estáticos que a Apple distribui para desenvolvedores.
const kMonoVariavel = ['/System/Library/Fonts/SFNSMono.ttf'];
const kMonoPastas = [
  '/Library/Fonts',
  resolve(homedir(), 'Library/Fonts'),
  '/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts',
  '/Applications/Utilities/Terminal.app/Contents/Resources/Fonts',
];
const kPesos = { light: 300, regular: 400, medium: 500, semibold: 600, bold: 700, heavy: 800 };

function fontesMono() {
  // FALA_MONO aponta outra fonte só para exercitar este caminho fora do Mac.
  if (process.env.FALA_MONO) return [{ caminho: process.env.FALA_MONO, peso: '100 1000', formato: 'truetype' }];
  const variavel = kMonoVariavel.find((caminho) => existsSync(caminho));
  if (variavel) return [{ caminho: variavel, peso: '100 1000', formato: 'truetype' }];
  for (const pasta of kMonoPastas) {
    if (!existsSync(pasta)) continue;
    const achadas = readdirSync(pasta)
      .map((nome) => ({ nome, casa: /^SF-?Mono-(Light|Regular|Medium|Semibold|Bold|Heavy)\.otf$/i.exec(nome) }))
      .filter(({ casa }) => casa)
      .map(({ nome, casa }) => ({ caminho: resolve(pasta, nome), peso: String(kPesos[casa[1].toLowerCase()]), formato: 'opentype' }));
    if (achadas.length > 0) return achadas;
  }
  return [];
}

function cssDoMono(fontes) {
  const faces = fontes.map(({ caminho, peso, formato }) => {
    const dado = readFileSync(caminho).toString('base64');
    const tipo = formato === 'truetype' ? 'font/ttf' : 'font/otf';
    return `@font-face{font-family:"Fala SF Mono";src:url(data:${tipo};base64,${dado}) format("${formato}");font-weight:${peso};font-style:normal}`;
  });
  return faces.join('\n') + '\n:root,:root[data-tema]{--mono:"Fala SF Mono",ui-monospace,"SF Mono",Menlo,monospace !important}';
}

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
  const perfil = `/tmp/fala-chrome-referencia-${process.pid}`;
  const argumentos = [
    '--headless=new',
    `--remote-debugging-port=${porta}`,
    `--user-data-dir=${perfil}`,
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-extensions',
    '--hide-scrollbars',
    '--force-color-profile=srgb',
    '--disable-background-timer-throttling',
  ];
  // Como root, o Chrome só abre sem a sandbox. No Mac do dono isso não acontece.
  if (typeof process.getuid === 'function' && process.getuid() === 0) argumentos.push('--no-sandbox');
  argumentos.push('about:blank');
  const chrome = spawn(chromeBin, argumentos, { stdio: ['ignore', 'pipe', 'pipe'] });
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
    :focus, :focus-visible { outline: none !important; }
  \`;
  document.head.appendChild(estilo);
})()
`;

function seletor(estado) {
  return `[data-estado=${JSON.stringify(estado)}]`;
}

function expressaoCena(entrada) {
  return `
(() => {
  document.documentElement.dataset.tema = ${JSON.stringify(entrada.tema)};
  const alvo = document.querySelector(${JSON.stringify(seletor(entrada.estado))});
  if (!alvo) return { erro: 'sem alvo' };
  let parque = document.getElementById('fala-parque');
  if (!parque) {
    parque = document.createElement('div');
    parque.id = 'fala-parque';
    document.body.appendChild(parque);
  }
  parque.style.cssText = 'position:fixed;left:0;top:0;width:1400px;height:1600px;margin:0;padding:0;background:#000;z-index:100000;';
  if (!alvo.__falaCasa) alvo.__falaCasa = { pai: alvo.parentNode, depois: alvo.nextSibling };
  [...parque.children].forEach((filho) => {
    const casa = filho.__falaCasa;
    if (casa) casa.pai.insertBefore(filho, casa.depois);
  });
  parque.appendChild(alvo);
  alvo.style.position = 'absolute';
  alvo.style.left = '0px';
  alvo.style.top = '0px';
  alvo.style.margin = '0';
  const caixa = alvo.getBoundingClientRect();
  return { x: caixa.x, y: caixa.y, largura: alvo.offsetWidth, altura: alvo.offsetHeight };
})()
`;
}

function expressaoInventario(entrada) {
  return `
(() => {
  const raiz = document.querySelector(${JSON.stringify(seletor(entrada.estado))});
  if (!raiz) return { textos: [], icones: [] };
  const base = raiz.getBoundingClientRect();
  const visivel = (elemento) => {
    for (let no = elemento; no && no !== document.documentElement; no = no.parentElement) {
      if (no.hidden) return false;
      const estilo = getComputedStyle(no);
      if (estilo.display === 'none' || estilo.visibility === 'hidden') return false;
    }
    return true;
  };
  const corDe = (estilo) => corDoTexto(estilo.color);
  const corDoTexto = (valor) => {
    const encontrado = String(valor).match(/rgba?\\(([^)]+)\\)/);
    if (!encontrado) return [0, 0, 0, 255];
    const partes = encontrado[1].split(',').map((item) => Number(item.trim()));
    const alfa = partes.length > 3 ? Math.round(partes[3] * 255) : 255;
    return [Math.round(partes[0]), Math.round(partes[1]), Math.round(partes[2]), alfa];
  };
  const redondo = (valor) => Math.round(valor * 100) / 100;
  const walker = document.createTreeWalker(raiz, NodeFilter.SHOW_TEXT);
  const textos = [];
  while (walker.nextNode()) {
    const no = walker.currentNode;
    const pai = no.parentElement;
    if (!pai || !visivel(pai)) continue;
    const estilo = getComputedStyle(pai);
    let texto = no.textContent.replace(/\\s+/g, ' ').trim();
    if (!texto) continue;
    if (estilo.textTransform === 'uppercase') texto = texto.toLocaleUpperCase('pt-BR');
    if (estilo.textTransform === 'lowercase') texto = texto.toLocaleLowerCase('pt-BR');
    const faixa = document.createRange();
    faixa.selectNodeContents(no);
    const linhas = faixa.getClientRects();
    const caixa = faixa.getBoundingClientRect();
    if (caixa.width < 0.5 || caixa.height < 0.5) continue;
    const peso = Number.parseInt(estilo.fontWeight, 10);
    textos.push({
      texto,
      x: redondo(caixa.x - base.x),
      y: redondo(caixa.y - base.y),
      largura: redondo(caixa.width),
      altura: redondo(caixa.height),
      linhas: linhas.length,
      tamanho: Number.parseFloat(estilo.fontSize),
      peso: Number.isFinite(peso) ? peso : 400,
      cor: corDe(estilo),
    });
  }
  // Ícones: cada elemento com data-icone, com a caixa e a cor, como o app registra. No svg a cor é a do
  // traço; numa peça cheia, como as barras da marca na barra de menus, é a do fundo.
  const icones = [];
  for (const svg of raiz.querySelectorAll('[data-icone]')) {
    if (!visivel(svg)) continue;
    const caixa = svg.getBoundingClientRect();
    const forma = svg.querySelector('path, rect, circle') || svg;
    const traco = svg instanceof SVGElement ? getComputedStyle(forma).stroke : getComputedStyle(svg).backgroundColor;
    icones.push({
      nome: svg.dataset.icone,
      x: redondo(caixa.x - base.x),
      y: redondo(caixa.y - base.y),
      largura: redondo(caixa.width),
      altura: redondo(caixa.height),
      cor: /rgba?\\(/.test(traco) ? corDoTexto(traco) : corDe(getComputedStyle(svg)),
    });
  }
  return { textos, icones };
})()
`;
}

// Põe o SF Mono na página e confere, pelo próprio Chrome, a fonte que pinta o texto mono.
async function prepararMono(pagina) {
  const fontes = fontesMono();
  if (fontes.length === 0) {
    if (process.platform === 'darwin') throw new Error('não achei o SF Mono do macOS; sem ele o texto mono sai em Menlo');
    process.stderr.write('aviso: sem SF Mono fora do Mac, o texto mono usa a fonte que houver\n');
    return;
  }
  const css = cssDoMono(fontes);
  await avaliar(pagina, `(async () => {
    const estilo = document.createElement('style');
    estilo.id = 'fala-mono';
    estilo.textContent = ${JSON.stringify(css)};
    document.head.appendChild(estilo);
    await document.fonts.load('400 12px "Fala SF Mono"');
    await document.fonts.load('500 12px "Fala SF Mono"');
    await document.fonts.ready;
  })()`);
  await pagina.enviar('DOM.enable');
  await pagina.enviar('CSS.enable');
  const { root } = await pagina.enviar('DOM.getDocument', { depth: 0 });
  const { nodeId } = await pagina.enviar('DOM.querySelector', { nodeId: root.nodeId, selector: '.meta' });
  if (!nodeId) throw new Error('a referência não tem .meta para conferir a fonte mono');
  const { fonts } = await pagina.enviar('CSS.getPlatformFontsForNode', { nodeId });
  const usadas = fonts.map((fonte) => `${fonte.familyName}${fonte.isCustomFont ? ' (da captura)' : ''}`).join(', ');
  process.stdout.write(`mono: ${fontes.map(({ caminho }) => basename(caminho)).join(', ')} -> ${usadas}\n`);
  if (!fonts.some((fonte) => fonte.isCustomFont)) throw new Error(`o texto mono não usou o SF Mono: ${usadas}`);
}

function tamanhoPng(buffer) {
  return { largura: buffer.readUInt32BE(16), altura: buffer.readUInt32BE(20) };
}

async function main() {
  mkdirSync(saida, { recursive: true });
  const { pagina, chrome, ws } = await abrirChrome();
  let quebrados = 0;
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
    await avaliar(pagina, preparo);
    await prepararMono(pagina);
    for (const entrada of estados) {
      const caixa = await avaliar(pagina, expressaoCena(entrada));
      if (!caixa || caixa.erro) throw new Error(`${entrada.arquivo}: ${caixa?.erro || 'sem caixa'}`);
      await esperar(120);
      const foto = await pagina.enviar('Page.captureScreenshot', {
        format: 'png',
        fromSurface: true,
        captureBeyondViewport: true,
        clip: { x: caixa.x, y: caixa.y, width: caixa.largura, height: caixa.altura, scale: 1 },
      });
      const buffer = Buffer.from(foto.data, 'base64');
      const pixels = tamanhoPng(buffer);
      writeFileSync(resolve(saida, `${entrada.arquivo}.png`), buffer);
      const { textos, icones } = await avaliar(pagina, expressaoInventario(entrada));
      // Cada texto da referência ocupa uma linha, como o app desenha.
      const emDuas = textos.filter((texto) => texto.linhas > 1);
      emDuas.forEach((texto) => process.stderr.write(`${entrada.arquivo}: "${texto.texto}" quebrou em ${texto.linhas} linhas\n`));
      quebrados += emDuas.length;
      writeFileSync(resolve(saida, `${entrada.arquivo}.json`), JSON.stringify({ textos: textos.map(({ linhas, ...resto }) => resto), icones }, null, 2));
      process.stdout.write(`${entrada.arquivo} ${pixels.largura}x${pixels.altura} css ${caixa.largura}x${caixa.altura} textos ${textos.length} ícones ${icones.length}\n`);
    }
  } finally {
    try { ws.close(); } catch {}
    chrome.kill('SIGKILL');
  }
  if (quebrados > 0) {
    throw new Error(`${quebrados} textos quebraram em mais de uma linha`);
  }
}

main().catch((erro) => {
  console.error(erro);
  process.exit(1);
});
