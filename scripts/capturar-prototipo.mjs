// Captura o protótipo intacto em 2× e o inventário de texto de cada estado.
// Node 24, sem pacotes: WebSocket global e o Chrome em modo headless.

import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, '..');
const padrao = '/Users/vinicius/Library/Application Support/Open Design/namespaces/release-stable/data/projects/fala-qoder-deepseek/index.html';
const html = resolve(process.argv[2] || padrao);
const saida = resolve(repo, 'build/visual/prototipo');
const chromeBin = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const porta = 51987;
const shaEsperado = '12b424cd5cf0ef7b4e16b98a92e64a51ae54a6ddcd6ae65f46e8abeddd652398';

// Divergências autorizadas da referência. O resto fica proibido: não esconder
// um elemento (esconde) nem cobrir uma região (cobre).
//
// Permissões. Decisão do dono em 2026-11-04: "Pode remover a terceira linha,
// já que ela não é necessária." No macOS 26, com a Acessibilidade concedida,
// o tccd trata a escuta do teclado como concedida e o tap da Option direita
// nasce sem linha de ListenEvent. docs/decisions.tsv.
const divergenciaPermissoes = `
  const entrada = document.querySelector('[data-perm="input"]')?.closest('.perm-row');
  if (entrada) entrada.remove();
  const titulo = document.getElementById('permsTitle');
  if (titulo) titulo.textContent = 'Duas permissões, uma tomada.';
  const ajuda = document.querySelector('[data-perm="access"]')?.closest('.perm-row')?.querySelector('.perm-help');
  if (ajuda) ajuda.textContent = 'para colar e ler a Option direita';
`;
// Bandeja. ADR 0004 e a linha 79 de docs/decisions.tsv: o seletor Toque/Segura
// não escolhe o gesto. A barra mostra só Atalho e a tecla.
const divergenciaBandeja = `
  document.querySelectorAll('.tray-window .seg').forEach((no) => no.remove());
`;

const contagemDuas = `
  if (typeof permsCount !== 'undefined' && permsCount) {
    permsCount.textContent = permsCount.textContent.replace('de 3', 'de 2');
  }
`;

const baseEstado = `
if (!window.__falaSnippets) {
  window.__falaSnippets = state.snippets.map((item) => Object.assign({}, item));
}
state.snippets = window.__falaSnippets.map((item) => Object.assign({}, item));
state.perms = { mic: false, access: false, input: false };
state.variants[9] = 'esc';
state.mode = '⌥ direita';
pastedId = null;
`;

const estados = [
  { arquivo: 'ocioso', seletor: '.notch', chamada: "applyScene(10, { variant: 'bandeja' })" },
  { arquivo: 'download em curso', seletor: '#dlWindow', chamada: "applyScene(1, { variant: 'curso' })", depois: 'stopDownloadLoop(); paintDownloadProgress(62);' },
  { arquivo: 'download falhou', seletor: '#dlWindow', chamada: "applyScene(1, { variant: 'falha' })" },
  { arquivo: 'download pronto', seletor: '#dlWindow', chamada: 'applyScene(2)' },
  { arquivo: 'permissões', seletor: '#permsWindow', chamada: 'applyScene(3)', extra: divergenciaPermissoes, depois: contagemDuas },
  { arquivo: 'permissões com 1 de 2', seletor: '#permsWindow', chamada: 'applyScene(3)', extra: divergenciaPermissoes + 'state.perms = { mic: true, access: false };', depois: contagemDuas },
  { arquivo: 'senha', seletor: '.notch', chamada: 'applyScene(4)' },
  { arquivo: 'ouvindo', seletor: '.notch', chamada: 'applyScene(5)', depois: 'cancelFlow(); paintListening(0);' },
  { arquivo: 'ouvindo com o tempo que falta', seletor: '.notch', chamada: 'applyScene(5)', depois: 'cancelFlow(); paintListening(25);' },
  { arquivo: 'escrevendo', seletor: '.notch', chamada: 'applyScene(6)', depois: 'cancelFlow();' },
  { arquivo: 'entregue', seletor: '.notch', chamada: 'applyScene(7)' },
  { arquivo: 'guardada', seletor: '.notch', chamada: 'applyScene(8)' },
  { arquivo: 'descartada esc', seletor: '.notch', chamada: "applyScene(9, { variant: 'esc' })" },
  { arquivo: 'descartada áudio vazio', seletor: '.notch', chamada: "applyScene(9, { variant: 'audio' })" },
  { arquivo: 'descartada falha do modelo', seletor: '.notch', chamada: "applyScene(9, { variant: 'modelo' })" },
  { arquivo: 'recortes no cartão', seletor: '.notch', chamada: "applyScene(10, { variant: 'recortes' })" },
  { arquivo: 'recortes no cartão com Colado', seletor: '.notch', chamada: "applyScene(10, { variant: 'recortes' })", depois: "pasteSnippet('s1', 'snippets');" },
  { arquivo: 'bandeja com recortes', seletor: '.tray-window', chamada: "applyScene(10, { variant: 'bandeja' })", extra: divergenciaBandeja },
  { arquivo: 'bandeja vazia', seletor: '.tray-window', chamada: "applyScene(10, { variant: 'bandeja' })", extra: divergenciaBandeja + 'state.snippets = [];' },
  { arquivo: 'bandeja aviso copiado', seletor: '.tray-window', chamada: "applyScene(10, { variant: 'bandeja' })", extra: divergenciaBandeja, depois: "showTrayToast('Recorte copiado.', false);" },
  { arquivo: 'bandeja aviso apagado', seletor: '.tray-window', chamada: "applyScene(10, { variant: 'bandeja' })", extra: divergenciaBandeja, depois: "showTrayToast('Recorte apagado.', true);" },
  { arquivo: 'hud ouvindo', seletor: '.hud', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });', hud: "state.noNotch = true; state.menuOpen = false; state.phase = 'listening';", apos: 'paintListening(0);' },
  { arquivo: 'hud escrevendo', seletor: '.hud', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });', hud: "state.noNotch = true; state.menuOpen = false; state.phase = 'writing';" },
  { arquivo: 'hud entregue', seletor: '.hud', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });', hud: "state.noNotch = true; state.menuOpen = false; state.phase = 'delivered';" },
  { arquivo: 'hud guardada', seletor: '.hud', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });', hud: "state.noNotch = true; state.menuOpen = false; state.phase = 'saved';" },
  { arquivo: 'hud descartada falha do modelo', seletor: '.hud', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });', hud: "state.noNotch = true; state.menuOpen = false; state.variants[9] = 'modelo'; state.phase = 'discarded';" },
  { arquivo: 'hud campo de senha', seletor: '.hud', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });', hud: "state.noNotch = true; state.menuOpen = false; state.phase = 'blocked';" },
  { arquivo: 'menu da barra', seletor: '.menu-pop', chamada: 'applyScene(11)' },
  { arquivo: 'item da barra', seletor: '#falaMenuItem', chamada: 'applyScene(11)', depois: 'closeMenu({ restoreFocus: false, silent: true });' },
  { arquivo: 'ícone do Dock', seletor: '.tile-fala', chamada: "applyScene(10, { variant: 'bandeja' })" },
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
  const stage = document.getElementById('stage');
  if (stage) stage.style.transform = 'none';
  window.__falaCopia = () => {
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const nos = [];
    while (walker.nextNode()) nos.push(walker.currentNode);
    for (const no of nos) {
      no.textContent = no.textContent.replace(/\\bFala(?!!)\\b/g, 'Fala!');
    }
    document.querySelectorAll('button').forEach((botao) => {
      for (const filho of botao.childNodes) {
        if (filho.nodeType === 3 && filho.textContent.trim() === 'Colar') filho.textContent = 'cola';
      }
    });
  };
})()
`;

function expressaoCena(estado) {
  return `
(() => {
  const stage = document.getElementById('stage');
  if (stage) stage.style.transform = 'none';
  window.__falaCopia();
  const alvo = document.querySelector(${JSON.stringify(estado.seletor)});
  if (!alvo) return { erro: 'sem alvo' };
  alvo.hidden = false;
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
  alvo.style.margin = '0';
  alvo.style.transform = 'none';
  alvo.style.opacity = '1';
  alvo.style.animation = 'none';
  alvo.style.transition = 'none';
  const caixa = alvo.getBoundingClientRect();
  return {
    x: caixa.x, y: caixa.y, largura: caixa.width, altura: caixa.height,
    offsetLargura: alvo.offsetWidth, offsetAltura: alvo.offsetHeight,
  };
})()
`;
}

function expressaoInventario(estado) {
  return `
(() => {
  const raiz = document.querySelector(${JSON.stringify(estado.seletor)});
  if (!raiz) return [];
  const base = raiz.getBoundingClientRect();
  const visivel = (elemento) => {
    for (let no = elemento; no && no !== document.documentElement; no = no.parentElement) {
      if (no.hidden) return false;
      const estilo = getComputedStyle(no);
      if (estilo.display === 'none' || estilo.visibility === 'hidden') return false;
    }
    return true;
  };
  const corDe = (estilo) => {
    const encontrado = estilo.color.match(/rgba?\\(([^)]+)\\)/);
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
    const caixa = faixa.getBoundingClientRect();
    if (caixa.width < 0.5 || caixa.height < 0.5) continue;
    const peso = Number.parseInt(estilo.fontWeight, 10);
    textos.push({
      texto,
      x: redondo(caixa.x - base.x),
      y: redondo(caixa.y - base.y),
      largura: redondo(caixa.width),
      altura: redondo(caixa.height),
      tamanho: Number.parseFloat(estilo.fontSize),
      peso: Number.isFinite(peso) ? peso : 400,
      cor: corDe(estilo),
    });
  }
  return textos;
})()
`;
}

function tamanhoPng(buffer) {
  return { largura: buffer.readUInt32BE(16), altura: buffer.readUInt32BE(20) };
}

function conferirSha() {
  const hash = createHash('sha256').update(readFileSync(html)).digest('hex');
  if (hash !== shaEsperado) {
    throw new Error(`o protótipo não é o arquivo fixado: ${hash}`);
  }
}

function linhaDa(fonte, marca) {
  const linhas = fonte.split('\n');
  const indice = linhas.findIndex((linha) => linha.includes(marca));
  if (indice < 0) throw new Error(`não achei ${marca} no protótipo`);
  return indice;
}

async function chamarComEstado(pagina, scriptId, linha, chamada, mutacao) {
  const criado = await pagina.enviar('Debugger.setBreakpoint', {
    location: { scriptId, lineNumber: linha },
  });
  const breakpointId = criado.breakpointId;
  const pausa = pagina.esperarEvento('Debugger.paused');
  const execucao = avaliar(pagina, chamada);
  const quadro = await pausa;
  const frame = quadro.callFrames[0].callFrameId;
  const avaliado = await pagina.enviar('Debugger.evaluateOnCallFrame', {
    callFrameId: frame,
    expression: mutacao,
    returnByValue: true,
  });
  if (avaliado.exceptionDetails) {
    throw new Error(avaliado.exceptionDetails.text || 'mutação do estado falhou');
  }
  await pagina.enviar('Debugger.removeBreakpoint', { breakpointId });
  const seguiu = pagina.esperarEvento('Debugger.resumed');
  await pagina.enviar('Debugger.resume');
  await seguiu;
  await execucao;
}

async function main() {
  conferirSha();
  mkdirSync(saida, { recursive: true });
  const sessao = await abrirChrome();
  const { pagina, chrome, ws } = sessao;
  try {
    await pagina.enviar('Page.enable');
    await pagina.enviar('Runtime.enable');
    await pagina.enviar('Debugger.enable');
    const scriptPronto = pagina.esperarEvento('Debugger.scriptParsed', (params) => {
      return typeof params.url === 'string' && params.url.startsWith('file:');
    });
    await pagina.enviar('Emulation.setDeviceMetricsOverride', {
      width: 1400,
      height: 1600,
      deviceScaleFactor: 2,
      mobile: false,
    });
    const carregou = pagina.esperarEvento('Page.loadEventFired');
    await pagina.enviar('Page.navigate', { url: arquivoUrl(html) });
    await carregou;
    const script = await scriptPronto;
    const fonte = await pagina.enviar('Debugger.getScriptSource', { scriptId: script.scriptId });
    if (!fonte.scriptSource.includes('function applyScene')) {
      throw new Error(`script inesperado ${script.url} linhas ${fonte.scriptSource.split('\n').length}`);
    }
    const linhaApply = linhaDa(fonte.scriptSource, 'function applyScene(n, options = {})');
    const linhaHud = linhaDa(fonte.scriptSource, 'function renderHud()');
    const ajuste = script.startLine || 0;
    process.stderr.write(`script ${script.scriptId} start ${ajuste} apply ${linhaApply} hud ${linhaHud}\n`);
    await esperar(200);
    await avaliar(pagina, preparo);
    for (const estado of estados) {
      await chamarComEstado(pagina, script.scriptId, linhaApply + 1 + ajuste, estado.chamada, baseEstado + (estado.extra || ''));
      if (estado.depois) await avaliar(pagina, estado.depois);
      if (estado.hud) {
        await chamarComEstado(pagina, script.scriptId, linhaHud + 1 + ajuste, 'renderHud()', estado.hud);
      }
      if (estado.apos) await avaliar(pagina, estado.apos);
      const caixa = await avaliar(pagina, expressaoCena(estado));
      if (!caixa || caixa.erro) throw new Error(`${estado.arquivo}: ${caixa?.erro || 'sem caixa'}`);
      await esperar(200);
      const fresco = await avaliar(pagina, `
        (() => {
          const alvo = document.querySelector(${JSON.stringify(estado.seletor)});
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
      writeFileSync(resolve(saida, `${estado.arquivo}.png`), buffer);
      const textos = await avaliar(pagina, expressaoInventario(estado));
      writeFileSync(resolve(saida, `${estado.arquivo}.json`), JSON.stringify({ textos }, null, 2));
      process.stdout.write(`${estado.arquivo} ${pixels.largura}x${pixels.altura} css ${fresco.largura}x${fresco.altura} textos ${textos.length}\n`);
    }
  } finally {
    try { ws.close(); } catch {}
    chrome.kill('SIGKILL');
  }
}

main().catch((erro) => {
  console.error(erro);
  process.exit(1);
});
