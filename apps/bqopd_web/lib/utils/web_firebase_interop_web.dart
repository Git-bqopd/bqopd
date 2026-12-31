@JS()
library web_firebase_interop_web;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import 'web_firebase_interop.dart';

class WebSubscription implements FirebaseSubscription {
  final JSFunction _jsFunction;
  WebSubscription(this._jsFunction);

  @override
  void callAsFunction() {
    _jsFunction.callAsFunction();
  }
}

@JS('renderMapCoverPage')
external JSPromise<JSString>? _renderMapCoverPage(JSString configJson);

void _ensureRenderMapCoverPageScript() {
  final jsWin = web.window as JSObject;
  if (jsWin.has('renderMapCoverPage')) {
    final fn = jsWin['renderMapCoverPage'];
    if (fn != null) return;
  }

  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.id = 'dynamic-render-map-cover-polyfill';
  script.text = r'''
window.renderMapCoverPage = async (configJson) => {
    const config = typeof configJson === 'string' ? JSON.parse(configJson) : configJson;
    const center = config.center || { lat: 43.8396, lng: -91.2436, address: "La Crosse, WI" };
    const letters = Array.isArray(config.letters) ? config.letters : [];
    const folioTitle = config.title || `Letters near ${center.address}`;
    const shortCode = (config.shortCode || "").toString().trim();

    const canvas = document.createElement('canvas');
    canvas.width = 2000;
    canvas.height = 3200;
    const ctx = canvas.getContext('2d');

    ctx.fillStyle = '#e5e3df';
    ctx.fillRect(0, 0, 2000, 3200);

    const allCoords = [];
    if (center.lat != null && center.lng != null) {
        allCoords.push({ lat: Number(center.lat), lng: Number(center.lng), isCenter: true });
    }
    letters.forEach((l) => {
        const lat = parseFloat(l.lat);
        const lng = parseFloat(l.lng);
        if (!isNaN(lat) && !isNaN(lng)) {
            allCoords.push({
                lat: lat,
                lng: lng,
                isCenter: false
            });
        }
    });

    if (allCoords.length === 0) {
        allCoords.push({ lat: 43.8396, lng: -91.2436, isCenter: true });
    }

    let minLat = allCoords[0].lat, maxLat = allCoords[0].lat;
    let minLng = allCoords[0].lng, maxLng = allCoords[0].lng;
    allCoords.forEach(c => {
        if (c.lat < minLat) minLat = c.lat;
        if (c.lat > maxLat) maxLat = c.lat;
        if (c.lng < minLng) minLng = c.lng;
        if (c.lng > maxLng) maxLng = c.lng;
    });

    const latSpan = Math.max(0.02, maxLat - minLat);
    const lngSpan = Math.max(0.02, maxLng - minLng);
    minLat -= latSpan * 0.20;
    maxLat += latSpan * 0.20;
    minLng -= lngSpan * 0.20;
    maxLng += lngSpan * 0.20;

    const centerLat = (minLat + maxLat) / 2;
    const centerLng = (minLng + maxLng) / 2;

    function latToRad(lat) {
        const sin = Math.sin(lat * Math.PI / 180);
        return Math.log((1 + sin) / (1 - sin)) / 2;
    }

    const TILE_SIZE = 512;

    function calculateZoom() {
        const latFraction = (latToRad(maxLat) - latToRad(minLat)) / Math.PI;
        const lngFraction = (maxLng - minLng) / 360;
        const latZoom = Math.floor(Math.log(3200 / TILE_SIZE / Math.max(0.0001, latFraction)) / Math.LN2);
        const lngZoom = Math.floor(Math.log(2000 / TILE_SIZE / Math.max(0.0001, lngFraction)) / Math.LN2);
        return Math.max(4, Math.min(14, Math.min(latZoom, lngZoom)));
    }

    const zoom = calculateZoom();

    function projectToWorld(lat, lng, z) {
        const scale = TILE_SIZE * Math.pow(2, z);
        const x = (lng + 180) / 360 * scale;
        const sin = Math.sin(lat * Math.PI / 180);
        const y = (0.5 - Math.log((1 + sin) / (1 - sin)) / (4 * Math.PI)) * scale;
        return { x: x, y: y };
    }

    const centerWorld = projectToWorld(centerLat, centerLng, zoom);
    const originX = centerWorld.x - 1000;
    const originY = centerWorld.y - 1600;

    let mapLoaded = false;
    try {
        const fns = typeof window.ensureFirebaseFunctions === 'function'
            ? await window.ensureFirebaseFunctions()
            : functions;
        const fnResult = await fns.httpsCallable('fetch_static_map')({
            markers: allCoords.map(c => ({ lat: c.lat, lng: c.lng, isCenter: c.isCenter })),
            center: `${centerLat},${centerLng}`,
            zoom: zoom,
            width: 400,
            height: 640,
            scale: 2
        });
        if (fnResult && fnResult.data && fnResult.data.status === 'success' && fnResult.data.data_url) {
            await new Promise((resolve) => {
                const img = new Image();
                img.onload = () => { ctx.drawImage(img, 0, 0, 2000, 3200); mapLoaded = true; resolve(); };
                img.onerror = () => resolve();
                img.src = fnResult.data.data_url;
            });
        }
    } catch (_) {}

    if (!mapLoaded) {
        const tileCount = Math.pow(2, zoom);
        const minTileX = Math.floor(originX / TILE_SIZE);
        const maxTileX = Math.floor((originX + 2000) / TILE_SIZE);
        const minTileY = Math.max(0, Math.floor(originY / TILE_SIZE));
        const maxTileY = Math.min(tileCount - 1, Math.floor((originY + 3200) / TILE_SIZE));

        const subdomains = ['a', 'b', 'c', 'd'];
        const tilePromises = [];

        for (let tx = minTileX; tx <= maxTileX; tx++) {
            const wrappedTx = ((tx % tileCount) + tileCount) % tileCount;
            for (let ty = minTileY; ty <= maxTileY; ty++) {
                const sub = subdomains[Math.abs(tx + ty) % subdomains.length];
                const tileUrl = `https://${sub}.basemaps.cartocdn.com/rastertiles/voyager/${zoom}/${wrappedTx}/${ty}@2x.png`;
                const destX = tx * TILE_SIZE - originX;
                const destY = ty * TILE_SIZE - originY;

                tilePromises.push(new Promise((resolve) => {
                    const tImg = new Image();
                    tImg.crossOrigin = "anonymous";
                    tImg.onload = () => { ctx.drawImage(tImg, destX, destY, TILE_SIZE, TILE_SIZE); resolve(); };
                    tImg.onerror = () => resolve();
                    tImg.src = tileUrl;
                }));
            }
        }
        await Promise.all(tilePromises);
    }

    function drawPin(x, y, isCenter) {
        ctx.save();
        const scale = isCenter ? 1.25 : 1.0;
        const radius = 28 * scale;
        const pinHeight = 58 * scale;
        const headY = y - pinHeight;

        ctx.beginPath();
        ctx.ellipse(x + 4 * scale, y + 2 * scale, 15 * scale, 6.5 * scale, 0, 0, Math.PI * 2);
        ctx.fillStyle = 'rgba(0, 0, 0, 0.3)';
        ctx.fill();

        ctx.beginPath();
        ctx.arc(x, headY, radius, Math.PI * 0.18, Math.PI * 0.82, true);
        ctx.lineTo(x, y);
        ctx.closePath();

        ctx.fillStyle = isCenter ? '#b71c1c' : '#ea4335';
        ctx.fill();
        ctx.lineWidth = 3.5 * scale;
        ctx.strokeStyle = '#ffffff';
        ctx.stroke();

        if (isCenter) {
            ctx.beginPath();
            ctx.arc(x, headY, radius * 0.52, 0, Math.PI * 2);
            ctx.fillStyle = '#ffebee';
            ctx.fill();

            ctx.beginPath();
            ctx.arc(x, headY, radius * 0.24, 0, Math.PI * 2);
            ctx.fillStyle = '#b71c1c';
            ctx.fill();
        } else {
            ctx.beginPath();
            ctx.arc(x, headY, radius * 0.34, 0, Math.PI * 2);
            ctx.fillStyle = '#761214';
            ctx.fill();
        }

        ctx.restore();
    }

    if (!mapLoaded) {
        allCoords.filter(c => !c.isCenter).forEach(c => {
            const pt = projectToWorld(c.lat, c.lng, zoom);
            drawPin(pt.x - originX, pt.y - originY, false);
        });

        const centerCoord = allCoords.find(c => c.isCenter);
        if (centerCoord) {
            const pt = projectToWorld(centerCoord.lat, centerCoord.lng, zoom);
            drawPin(pt.x - originX, pt.y - originY, true);
        }
    }

    ctx.strokeStyle = '#000000';
    ctx.lineWidth = 11;
    ctx.strokeRect(5.5, 5.5, 2000 - 11, 3200 - 11);

    function getScaled(targetW, targetH) {
        const c = document.createElement('canvas');
        c.width = targetW; c.height = targetH;
        c.getContext('2d').drawImage(canvas, 0, 0, 2000, 3200, 0, 0, targetW, targetH);
        return c.toDataURL('image/webp', 0.8).split(',')[1];
    }

    return JSON.stringify({
        original: canvas.toDataURL('image/webp', 0.9).split(',')[1],
        list: getScaled(800, 1280),
        grid: getScaled(450, 720),
        text: `Map Cover: ${folioTitle}\nCenter: ${center.address}\nLetters: ${letters.length}`
    });
};
globalThis.renderMapCoverPage = window.renderMapCoverPage;
''';
  web.document.head?.append(script);
}

Future<String> renderMapCoverPage(String configJson) async {
  try {
    _ensureRenderMapCoverPageScript();
    final promise = _renderMapCoverPage(configJson.toJS);
    if (promise != null) {
      final jsResult = await promise.toDart;
      return jsResult.toDart;
    }
  } catch (e) {
    print('[renderMapCoverPage Error] $e');
  }
  return '{}';
}

void _ensureRenderPublisherPagesScript() {
  final jsWin = web.window as JSObject;
  if (jsWin.has('renderPublisherPages') && jsWin.has('measurePublisherPages')) {
    final fn = jsWin['renderPublisherPages'];
    if (fn != null) return;
  }

  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.id = 'dynamic-render-publisher-pages-polyfill';
  script.text = r'''
// Reusable scratch 2D context for zero-allocation text measurement
let _scratchMeasureCtx = null;
function getScratchMeasureCtx() {
    if (!_scratchMeasureCtx) {
        const c = document.createElement('canvas');
        c.width = 1;
        c.height = 1;
        _scratchMeasureCtx = c.getContext('2d');
    }
    return _scratchMeasureCtx;
}

function _extractImgDimensionsJS(rawParams) {
    let width = null, height = null, ratio = null;
    const dimMatch = /(\d+)\s*[xX]\s*(\d+)/.exec(rawParams);
    if (dimMatch) {
        width = parseFloat(dimMatch[1]);
        height = parseFloat(dimMatch[2]);
    }
    const wMatch = /width=(\d+(?:\.\d+)?)/i.exec(rawParams);
    if (wMatch) width = parseFloat(wMatch[1]);
    const hMatch = /height=(\d+(?:\.\d+)?)/i.exec(rawParams);
    if (hMatch) height = parseFloat(hMatch[1]);
    const rMatch = /(?:ratio|aspectRatio)=(\d+(?:\.\d+)?)/i.exec(rawParams);
    if (rMatch) ratio = parseFloat(rMatch[1]);
    if (ratio === null && width && height && height > 0) {
        ratio = width / height;
    }
    return { width, height, aspectRatio: ratio };
}

function _toVisualDisplayTextJS(raw) {
    if (!raw) return raw;
    let cleaned = raw.replace(/\[\[(.*?)\]\]/g, (_, inner) => {
        const pipeIdx = inner.indexOf('|');
        return (pipeIdx >= 0 ? inner.substring(0, pipeIdx) : inner).trim();
    });
    cleaned = cleaned.replace(/\*\*(.+?)\*\*/g, '$1');
    return cleaned;
}

window.measurePublisherPages = (text) => {
    if (!text || typeof text !== 'string' || !text.trim()) {
        return 0;
    }

    const GRID_TOP = 33;
    const ROW_HEIGHT = 49;
    const colWidth = 608;
    const maxY = 3120;
    const ctx = getScratchMeasureCtx();
    const hrRegex = /^(?:-{3,}|\*{3,}|_{3,})$/;

    function gridStepForFontSize(fontSize) {
        const rows = Math.max(1, Math.ceil(fontSize / ROW_HEIGHT));
        return rows * ROW_HEIGHT;
    }

    function calcImageHeight(dims) {
        if (dims && dims.aspectRatio && dims.aspectRatio > 0) return colWidth / dims.aspectRatio;
        if (dims && dims.width && dims.height && dims.width > 0 && dims.height > 0) return colWidth * (dims.height / dims.width);
        return colWidth / 0.625;
    }

    let pageCount = 0;
    let colIndex = 0;
    let currentY = GRID_TOP;

    function advanceToNextColumn() {
        colIndex++;
        currentY = GRID_TOP;
        if (colIndex >= 3) {
            pageCount++;
            colIndex = 0;
        }
    }

    function wrapText(textToWrap, fontSize, fontName, bold, italic = false) {
        ctx.font = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontName}", Arimo, sans-serif`;
        const words = textToWrap.split(' ');
        const lines = [];
        let currentLine = "";
        for (let word of words) {
            const testLine = currentLine ? currentLine + " " + word : word;
            if (ctx.measureText(testLine).width > colWidth) {
                if (currentLine) lines.push(currentLine);
                currentLine = word;
            } else {
                currentLine = testLine;
            }
        }
        if (currentLine) lines.push(currentLine);
        return lines;
    }

    const lines = text.split('\n');
    const blocks = [];
    let currentParagraph = "";

    function commitParagraph() {
        const pText = currentParagraph.trim();
        if (!pText) return;

        const imageRegex = /^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$/i;
        const templateRegex = /^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$/i;
        const colBreakRegex = /^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$/i;
        const pageBreakRegex = /^(?:\{\{|\[\[)PAGE_BREAK(?:\}\}|\]\])$/i;
        const noGapRegex = /^(?:\{\{|\[\[)NO_GAP(?:\}\}|\]\])$/i;

        const match = imageRegex.exec(pText);
        const tMatch = templateRegex.exec(pText);
        const cbMatch = colBreakRegex.exec(pText);
        const pbMatch = pageBreakRegex.exec(pText);
        const ngMatch = noGapRegex.exec(pText);

        if (match) {
            const rawArg = match[1] ? match[1].trim() : '';
            const parts = rawArg.split('|');
            const url = parts[0].trim();
            const rawParams = parts.length > 1 ? parts.slice(1).join('|') : '';
            blocks.push({ type: 'image', url: url, dims: _extractImgDimensionsJS(rawParams) });
        } else if (tMatch) {
            let targetRow = null;
            const rest = tMatch[3].trim();
            let captionText = rest;
            const rowMatch = /^row=(\d+)\s*\|\s*(.*)$/i.exec(captionText);
            if (rowMatch) {
                targetRow = parseInt(rowMatch[1]);
                captionText = rowMatch[2].trim();
            }
            blocks.push({ type: 'column_break' });
            blocks.push({
                type: 'template_block',
                templateNum: parseInt(tMatch[1]),
                url: tMatch[2].trim(),
                content: captionText,
                targetRow: targetRow,
                dims: _extractImgDimensionsJS(rest)
            });
            blocks.push({ type: 'column_break' });
        } else if (cbMatch || pText.toLowerCase() === 'column-break' || pText.toLowerCase() === 'column_break') {
            blocks.push({ type: 'column_break' });
        } else if (pbMatch || pText.toLowerCase() === 'page-break' || pText.toLowerCase() === 'page_break') {
            blocks.push({ type: 'page_break' });
        } else if (ngMatch) {
            blocks.push({ type: 'no_gap' });
        } else if (hrRegex.test(pText)) {
            blocks.push({ type: 'horizontal_rule' });
        } else if (pText.startsWith('#### ')) {
            blocks.push({ type: 'h4', content: pText.substring(5).trim(), raw: pText });
        } else if (pText.startsWith('### ')) {
            blocks.push({ type: 'h3', content: pText.substring(4).trim(), raw: pText });
        } else if (pText.startsWith('## ')) {
            blocks.push({ type: 'h2', content: pText.substring(3).trim(), raw: pText });
        } else if (pText.startsWith('# ')) {
            blocks.push({ type: 'h1', content: pText.substring(2).trim(), raw: pText });
        } else if (pText.startsWith('* ') || pText.startsWith('- ')) {
            blocks.push({ type: 'bullet', content: pText.substring(2).trim(), raw: pText });
        } else {
            blocks.push({ type: 'text', content: pText, raw: pText });
        }
        currentParagraph = "";
    }

    for (let line of lines) {
        const cleanLine = line.trim();
        if (cleanLine === "") {
            commitParagraph();
        } else if (
            cleanLine.startsWith('# ') ||
            cleanLine.startsWith('## ') ||
            cleanLine.startsWith('### ') ||
            cleanLine.startsWith('#### ') ||
            cleanLine.startsWith('* ') ||
            cleanLine.startsWith('- ') ||
            cleanLine.startsWith('{{') ||
            cleanLine.startsWith('[[') ||
            hrRegex.test(cleanLine)
        ) {
            commitParagraph();
            currentParagraph = cleanLine;
            commitParagraph();
        } else {
            currentParagraph = currentParagraph ? currentParagraph + " " + cleanLine : cleanLine;
        }
    }
    commitParagraph();

    for (let bIdx = 0; bIdx < blocks.length; bIdx++) {
        const block = blocks[bIdx];
        if (block.type === 'no_gap') {
            continue;
        }
        if (block.type === 'column_break') {
            if (currentY > GRID_TOP) {
                advanceToNextColumn();
            }
            continue;
        }
        if (block.type === 'page_break') {
            const isExplicitRepeat = bIdx > 0 && blocks[bIdx - 1].type === 'page_break';
            if (currentY > GRID_TOP || colIndex > 0 || isExplicitRepeat) {
                pageCount++;
                colIndex = 0;
                currentY = GRID_TOP;
            }
            continue;
        }
        if (block.type === 'horizontal_rule') {
            if (currentY + ROW_HEIGHT > maxY) {
                advanceToNextColumn();
            }
            currentY += ROW_HEIGHT;
            continue;
        }

        if (block.type === 'image') {
            const drawHeight = calcImageHeight(block.dims);
            const rowsNeeded = Math.max(1, Math.ceil(drawHeight / ROW_HEIGHT));
            const totalImageBlockHeight = rowsNeeded * ROW_HEIGHT;

            if (currentY + totalImageBlockHeight > maxY) {
                advanceToNextColumn();
            }
            currentY += totalImageBlockHeight;
        } else if (block.type === 'template_block' && block.templateNum === 1) {
            const imgHeight = calcImageHeight(block.dims);
            const fontSize = 40;
            const fontName = 'Arimo';
            const captionStep = gridStepForFontSize(fontSize);
            const linesToDraw = wrapText(_toVisualDisplayTextJS(block.content), fontSize, fontName, false, false);
            const totalTextHeight = linesToDraw.length * captionStep;

            if (block.targetRow !== null && block.targetRow !== undefined) {
                let targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
                let targetYTop = targetYBottom - imgHeight;
                if (currentY > targetYTop || targetYBottom + totalTextHeight > maxY) {
                    advanceToNextColumn();
                    targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
                    targetYTop = targetYBottom - imgHeight;
                }
                let captionY = targetYBottom;
                for (let line of linesToDraw) {
                    if (captionY + captionStep > maxY) {
                        advanceToNextColumn();
                        captionY = currentY;
                    }
                    captionY += captionStep;
                }
                currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
            } else {
                const imgRowsNeeded = Math.max(1, Math.ceil(imgHeight / ROW_HEIGHT));
                const imgBlockHeight = imgRowsNeeded * ROW_HEIGHT;
                const totalBlockHeight = imgBlockHeight + totalTextHeight;
                if (currentY + totalBlockHeight > maxY) {
                    advanceToNextColumn();
                }
                let captionY = currentY + imgBlockHeight;
                for (let line of linesToDraw) {
                    if (captionY + captionStep > maxY) {
                        advanceToNextColumn();
                        captionY = currentY;
                    }
                    captionY += captionStep;
                }
                currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
            }
        } else {
            let fontSize, fontName, bold = false, italic = false;
            if (block.type === 'h1') {
                fontSize = 60; fontName = 'Anton'; bold = false;
            } else if (block.type === 'h2') {
                fontSize = 46; fontName = 'Anton'; bold = false;
            } else if (block.type === 'h3') {
                fontSize = 40; fontName = 'Anton'; bold = false;
            } else if (block.type === 'h4') {
                fontSize = 30; fontName = 'Arimo'; bold = false; italic = true;
            } else {
                fontSize = 40; fontName = 'Arimo'; bold = false;
            }
            const step = gridStepForFontSize(fontSize);

            const isBullet = block.type === 'bullet';
            const visualContent = _toVisualDisplayTextJS(block.content);
            const textToWrap = isBullet ? "    " + visualContent : visualContent;
            const linesToDraw = wrapText(textToWrap, fontSize, fontName, bold, italic);

            for (let i = 0; i < linesToDraw.length; i++) {
                if (currentY + step > maxY) {
                    advanceToNextColumn();
                }
                currentY += step;
            }
            const suppressTrailingRow = (bIdx + 1 < blocks.length && blocks[bIdx + 1].type === 'no_gap');
            if (!suppressTrailingRow) {
                currentY += ROW_HEIGHT;
            }
        }
    }

    if (currentY > GRID_TOP || colIndex > 0) {
        pageCount++;
    }

    return pageCount;
};
globalThis.measurePublisherPages = window.measurePublisherPages;

window.renderPublisherPages = async (text) => {
    const pagesResults = [];
    const GRID_TOP = 33;
    const ROW_HEIGHT = 49;
    const columnsX = [33, 696, 1359];
    const colWidth = 608;
    const maxY = 3120;
    const hrRegex = /^(?:-{3,}|\*{3,}|_{3,})$/;

    function gridStepForFontSize(fontSize) {
        const rows = Math.max(1, Math.ceil(fontSize / ROW_HEIGHT));
        return rows * ROW_HEIGHT;
    }

    function initPageCanvas() {
        const c = document.createElement('canvas');
        c.width = 2000;
        c.height = 3200;
        const context = c.getContext('2d');
        context.fillStyle = '#ffffff';
        context.fillRect(0, 0, 2000, 3200);
        context.lineWidth = 11;
        context.strokeStyle = '#000000';
        context.strokeRect(5.5, 5.5, 2000 - 11, 3200 - 11);
        context.fillStyle = '#000000';
        context.fillRect(663, 99, 11, 3200 - 198);
        context.fillRect(1326, 99, 11, 3200 - 198);
        return { canvas: c, ctx: context };
    }

    let active = initPageCanvas();
    let canvas = active.canvas;
    let ctx = active.ctx;
    let colIndex = 0;
    let currentY = GRID_TOP;
    let currentPageTextParts = [];

    function wrapText(textToWrap, fontSize, fontName, bold, italic = false) {
        ctx.font = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontName}", Arimo, sans-serif`;
        const words = textToWrap.split(' ');
        const lines = [];
        let currentLine = "";
        for (let word of words) {
            const testLine = currentLine ? currentLine + " " + word : word;
            if (ctx.measureText(testLine).width > colWidth) {
                if (currentLine) lines.push(currentLine);
                currentLine = word;
            } else {
                currentLine = testLine;
            }
        }
        if (currentLine) lines.push(currentLine);
        return lines;
    }

    function loadImage(url) {
        return new Promise((resolve) => {
            if (!url || typeof url !== 'string' || !url.trim()) {
                resolve(null);
                return;
            }
            const img = new Image();
            let timer = null;
            let settled = false;
            function finish(result) {
                if (settled) return;
                settled = true;
                if (timer) clearTimeout(timer);
                resolve(result);
            }
            timer = setTimeout(() => {
                console.warn('[loadImage Timeout] Bypassing stalled image:', url);
                finish(null);
            }, 3500);
            if (url.startsWith('http://') || url.startsWith('https://')) {
                img.crossOrigin = "anonymous";
            }
            img.onload = () => finish(img);
            img.onerror = () => finish(null);
            img.src = url;
        });
    }

    function finalizeCurrentPage() {
        function getScaledBase64(targetWidth, targetHeight) {
            const scaledCanvas = document.createElement('canvas');
            scaledCanvas.width = targetWidth;
            scaledCanvas.height = targetHeight;
            const sCtx = scaledCanvas.getContext('2d');
            sCtx.drawImage(canvas, 0, 0, 2000, 3200, 0, 0, targetWidth, targetHeight);
            return scaledCanvas.toDataURL('image/webp', 0.8).split(',')[1];
        }

        const originalBase64 = canvas.toDataURL('image/webp', 0.9).split(',')[1];
        const listBase64 = getScaledBase64(800, 1280);
        const gridBase64 = getScaledBase64(450, 720);
        const pageText = currentPageTextParts.join('\n\n').trim();

        pagesResults.push({
            original: originalBase64,
            list: listBase64,
            grid: gridBase64,
            text: pageText
        });

        active = initPageCanvas();
        canvas = active.canvas;
        ctx = active.ctx;
        colIndex = 0;
        currentY = GRID_TOP;
        currentPageTextParts = [];
    }

    function advanceToNextColumn() {
        colIndex++;
        currentY = GRID_TOP;
        if (colIndex >= 3) {
            finalizeCurrentPage();
        }
    }

    const lines = text.split('\n');
    const blocks = [];
    let currentParagraph = "";

    function commitParagraph() {
        const pText = currentParagraph.trim();
        if (!pText) return;

        const imageRegex = /^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$/i;
        const templateRegex = /^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$/i;
        const colBreakRegex = /^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$/i;
        const pageBreakRegex = /^(?:\{\{|\[\[)PAGE_BREAK(?:\}\}|\]\])$/i;
        const noGapRegex = /^(?:\{\{|\[\[)NO_GAP(?:\}\}|\]\])$/i;

        const match = imageRegex.exec(pText);
        const tMatch = templateRegex.exec(pText);
        const cbMatch = colBreakRegex.exec(pText);
        const pbMatch = pageBreakRegex.exec(pText);
        const ngMatch = noGapRegex.exec(pText);

        if (match) {
            const rawArg = match[1] ? match[1].trim() : '';
            const parts = rawArg.split('|');
            const url = parts[0].trim();
            const rawParams = parts.length > 1 ? parts.slice(1).join('|') : '';
            blocks.push({ type: 'image', url: url, dims: _extractImgDimensionsJS(rawParams) });
        } else if (tMatch) {
            let targetRow = null;
            const rest = tMatch[3].trim();
            let captionText = rest;
            const rowMatch = /^row=(\d+)\s*\|\s*(.*)$/i.exec(captionText);
            if (rowMatch) {
                targetRow = parseInt(rowMatch[1]);
                captionText = rowMatch[2].trim();
            }
            blocks.push({ type: 'column_break' });
            blocks.push({
                type: 'template_block',
                templateNum: parseInt(tMatch[1]),
                url: tMatch[2].trim(),
                content: captionText,
                targetRow: targetRow,
                dims: _extractImgDimensionsJS(rest)
            });
            blocks.push({ type: 'column_break' });
        } else if (cbMatch || pText.toLowerCase() === 'column-break' || pText.toLowerCase() === 'column_break') {
            blocks.push({ type: 'column_break' });
        } else if (pbMatch || pText.toLowerCase() === 'page-break' || pText.toLowerCase() === 'page_break') {
            blocks.push({ type: 'page_break' });
        } else if (ngMatch) {
            blocks.push({ type: 'no_gap' });
        } else if (hrRegex.test(pText)) {
            blocks.push({ type: 'horizontal_rule' });
        } else if (pText.startsWith('#### ')) {
            blocks.push({ type: 'h4', content: pText.substring(5).trim(), raw: pText });
        } else if (pText.startsWith('### ')) {
            blocks.push({ type: 'h3', content: pText.substring(4).trim(), raw: pText });
        } else if (pText.startsWith('## ')) {
            blocks.push({ type: 'h2', content: pText.substring(3).trim(), raw: pText });
        } else if (pText.startsWith('# ')) {
            blocks.push({ type: 'h1', content: pText.substring(2).trim(), raw: pText });
        } else if (pText.startsWith('* ') || pText.startsWith('- ')) {
            blocks.push({ type: 'bullet', content: pText.substring(2).trim(), raw: pText });
        } else {
            blocks.push({ type: 'text', content: pText, raw: pText });
        }
        currentParagraph = "";
    }

    for (let line of lines) {
        const cleanLine = line.trim();
        if (cleanLine === "") {
            commitParagraph();
        } else if (
            cleanLine.startsWith('# ') ||
            cleanLine.startsWith('## ') ||
            cleanLine.startsWith('### ') ||
            cleanLine.startsWith('#### ') ||
            cleanLine.startsWith('* ') ||
            cleanLine.startsWith('- ') ||
            cleanLine.startsWith('{{') ||
            cleanLine.startsWith('[[') ||
            hrRegex.test(cleanLine)
        ) {
            commitParagraph();
            currentParagraph = cleanLine;
            commitParagraph();
        } else {
            currentParagraph = currentParagraph ? currentParagraph + " " + cleanLine : cleanLine;
        }
    }
    commitParagraph();

    for (let bIdx = 0; bIdx < blocks.length; bIdx++) {
        const block = blocks[bIdx];
        if (block.type === 'no_gap') {
            continue;
        }
        if (block.type === 'column_break') {
            if (currentY > GRID_TOP) {
                advanceToNextColumn();
            }
            continue;
        }
        if (block.type === 'page_break') {
            const isExplicitRepeat = bIdx > 0 && blocks[bIdx - 1].type === 'page_break';
            if (currentY > GRID_TOP || colIndex > 0 || currentPageTextParts.length > 0 || isExplicitRepeat) {
                finalizeCurrentPage();
            }
            continue;
        }
        if (block.type === 'horizontal_rule') {
            if (currentY + ROW_HEIGHT > maxY) {
                advanceToNextColumn();
            }
            const x = columnsX[colIndex];
            const ruleY = currentY + (ROW_HEIGHT / 2);
            ctx.save();
            ctx.beginPath();
            ctx.moveTo(x, ruleY);
            ctx.lineTo(x + colWidth, ruleY);
            ctx.lineWidth = 3;
            ctx.strokeStyle = '#000000';
            ctx.stroke();
            ctx.restore();
            currentY += ROW_HEIGHT;
            currentPageTextParts.push('---');
            continue;
        }

        if (block.type === 'image') {
            const targetUrl = block.url;
            let img = null;
            if (targetUrl && targetUrl.trim().length > 0) {
                img = await loadImage(targetUrl);
            }
            let drawHeight = colWidth / 0.625;
            if (img && img.width > 0 && img.height > 0) {
                drawHeight = colWidth * (img.height / img.width);
            } else if (block.dims && block.dims.aspectRatio && block.dims.aspectRatio > 0) {
                drawHeight = colWidth / block.dims.aspectRatio;
            } else if (block.dims && block.dims.width && block.dims.height && block.dims.width > 0 && block.dims.height > 0) {
                drawHeight = colWidth * (block.dims.height / block.dims.width);
            }
            const rowsNeeded = Math.max(1, Math.ceil(drawHeight / ROW_HEIGHT));
            const totalImageBlockHeight = rowsNeeded * ROW_HEIGHT;

            if (currentY + totalImageBlockHeight > maxY) {
                advanceToNextColumn();
            }
            // Bottom-align image flush against the bottom grid line of its displaced rows
            const drawY = currentY + (totalImageBlockHeight - drawHeight);

            if (img) {
                ctx.drawImage(img, columnsX[colIndex], drawY, colWidth, drawHeight);
            } else {
                ctx.fillStyle = '#f3f4f6';
                ctx.fillRect(columnsX[colIndex], drawY, colWidth, drawHeight);
                ctx.lineWidth = 4;
                ctx.strokeStyle = '#d1d5db';
                ctx.strokeRect(columnsX[colIndex] + 10, drawY + 10, colWidth - 20, drawHeight - 20);
                ctx.lineWidth = 2;
                ctx.beginPath();
                ctx.moveTo(columnsX[colIndex] + 10, drawY + 10);
                ctx.lineTo(columnsX[colIndex] + colWidth - 10, drawY + drawHeight - 10);
                ctx.moveTo(columnsX[colIndex] + colWidth - 10, drawY + 10);
                ctx.lineTo(columnsX[colIndex] + 10, drawY + drawHeight - 10);
                ctx.stroke();
                ctx.font = 'bold 24px "Arimo", sans-serif';
                ctx.fillStyle = '#9ca3af';
                ctx.textAlign = 'center';
                ctx.fillText('Image Asset Placeholder', columnsX[colIndex] + colWidth / 2, drawY + drawHeight / 2);
                ctx.textAlign = 'left';
            }
            currentY += totalImageBlockHeight;
            currentPageTextParts.push(`{{IMAGE: ${targetUrl}}}`);
        } else if (block.type === 'template_block' && block.templateNum === 1) {
            const targetUrl = block.url;
            let img = null;
            if (targetUrl && targetUrl.trim().length > 0) {
                img = await loadImage(targetUrl);
            }
            let imgHeight = colWidth / 0.625;
            if (img && img.width > 0 && img.height > 0) {
                imgHeight = colWidth * (img.height / img.width);
            } else if (block.dims && block.dims.aspectRatio && block.dims.aspectRatio > 0) {
                imgHeight = colWidth / block.dims.aspectRatio;
            } else if (block.dims && block.dims.width && block.dims.height && block.dims.width > 0 && block.dims.height > 0) {
                imgHeight = colWidth * (block.dims.height / block.dims.width);
            }
            const fontSize = 40;
            const fontName = 'Arimo';
            const captionStep = gridStepForFontSize(fontSize);
            const linesToDraw = wrapText(_toVisualDisplayTextJS(block.content), fontSize, fontName, false, false);
            const totalTextHeight = linesToDraw.length * captionStep;

            if (block.targetRow !== null && block.targetRow !== undefined) {
                let targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
                let targetYTop = targetYBottom - imgHeight;
                if (currentY > targetYTop || targetYBottom + totalTextHeight > maxY) {
                    advanceToNextColumn();
                    targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
                    targetYTop = targetYBottom - imgHeight;
                }
                if (img) {
                    ctx.drawImage(img, columnsX[colIndex], targetYTop, colWidth, imgHeight);
                } else {
                    ctx.fillStyle = '#f3f4f6';
                    ctx.fillRect(columnsX[colIndex], targetYTop, colWidth, imgHeight);
                }
                let captionY = targetYBottom;
                ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
                ctx.fillStyle = '#1a1a1a';
                for (let line of linesToDraw) {
                    if (captionY + captionStep > maxY) {
                        advanceToNextColumn();
                        captionY = currentY;
                        ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
                        ctx.fillStyle = '#1a1a1a';
                    }
                    ctx.fillText(line, columnsX[colIndex], captionY + fontSize);
                    captionY += captionStep;
                }
                currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
            } else {
                const imgRowsNeeded = Math.max(1, Math.ceil(imgHeight / ROW_HEIGHT));
                const imgBlockHeight = imgRowsNeeded * ROW_HEIGHT;
                const totalBlockHeight = imgBlockHeight + totalTextHeight;
                if (currentY + totalBlockHeight > maxY) {
                    advanceToNextColumn();
                }
                const imgY = currentY + (imgBlockHeight - imgHeight);
                if (img) {
                    ctx.drawImage(img, columnsX[colIndex], imgY, colWidth, imgHeight);
                } else {
                    ctx.fillStyle = '#f3f4f6';
                    ctx.fillRect(columnsX[colIndex], imgY, colWidth, imgHeight);
                }
                let captionY = currentY + imgBlockHeight;
                ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
                ctx.fillStyle = '#1a1a1a';
                for (let line of linesToDraw) {
                    if (captionY + captionStep > maxY) {
                        advanceToNextColumn();
                        captionY = currentY;
                        ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
                        ctx.fillStyle = '#1a1a1a';
                    }
                    ctx.fillText(line, columnsX[colIndex], captionY + fontSize);
                    captionY += captionStep;
                }
                currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
            }
            currentPageTextParts.push(`{{TEMPLATE_1: ${targetUrl} | ${block.content}}}`);
        } else {
            let fontSize, fontName, bold = false, italic = false;
            if (block.type === 'h1') {
                fontSize = 60; fontName = 'Anton'; bold = false;
            } else if (block.type === 'h2') {
                fontSize = 46; fontName = 'Anton'; bold = false;
            } else if (block.type === 'h3') {
                fontSize = 40; fontName = 'Anton'; bold = false;
            } else if (block.type === 'h4') {
                fontSize = 30; fontName = 'Arimo'; bold = false; italic = true;
            } else {
                fontSize = 40; fontName = 'Arimo'; bold = false;
            }
            const step = gridStepForFontSize(fontSize);

            const isBullet = block.type === 'bullet';
            const visualContent = _toVisualDisplayTextJS(block.content);
            const textToWrap = isBullet ? "    " + visualContent : visualContent;
            const linesToDraw = wrapText(textToWrap, fontSize, fontName, bold, italic);
            const canvasFont = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontName}", Arimo, sans-serif`;
            ctx.font = canvasFont;
            ctx.fillStyle = '#1a1a1a';
            let currentParagraphRenderedLines = [];
            for (let i = 0; i < linesToDraw.length; i++) {
                const line = linesToDraw[i];
                if (currentY + step > maxY) {
                    if (currentParagraphRenderedLines.length > 0) {
                        currentPageTextParts.push(currentParagraphRenderedLines.join(' '));
                        currentParagraphRenderedLines = [];
                    }
                    advanceToNextColumn();
                    ctx.font = canvasFont;
                    ctx.fillStyle = '#1a1a1a';
                }
                const isLastLine = i === linesToDraw.length - 1;
                if (!isLastLine && block.type === 'text' && linesToDraw.length > 1) {
                    const words = line.split(' ');
                    if (words.length > 1) {
                        let wordsWidth = 0;
                        for (let word of words) wordsWidth += ctx.measureText(word).width;
                        const wordSpacing = (colWidth - wordsWidth) / (words.length - 1);
                        let currentX = columnsX[colIndex];
                        for (let word of words) {
                            ctx.fillText(word, currentX, currentY + fontSize);
                            currentX += ctx.measureText(word).width + wordSpacing;
                        }
                    } else {
                        ctx.fillText(line, columnsX[colIndex], currentY + fontSize);
                    }
                } else {
                    ctx.fillText(line, columnsX[colIndex], currentY + fontSize);
                }
                currentY += step;
                currentParagraphRenderedLines.push(line);
            }
            const suppressTrailingRow = (bIdx + 1 < blocks.length && blocks[bIdx + 1].type === 'no_gap');
            if (!suppressTrailingRow) {
                currentY += ROW_HEIGHT;
            }
            if (block.content && block.content.trim()) {
                if (block.type === 'h1') currentPageTextParts.push('# ' + block.content);
                else if (block.type === 'h2') currentPageTextParts.push('## ' + block.content);
                else if (block.type === 'h3') currentPageTextParts.push('### ' + block.content);
                else if (block.type === 'h4') currentPageTextParts.push('#### ' + block.content);
                else if (block.type === 'bullet') currentPageTextParts.push('* ' + block.content);
                else currentPageTextParts.push(block.content);
            }
        }
    }
    if (currentY > GRID_TOP || colIndex > 0) {
        finalizeCurrentPage();
    }
    return JSON.stringify(pagesResults);
};
globalThis.renderPublisherPages = window.renderPublisherPages;
''';
  web.document.head?.append(script);
}

@JS('measurePublisherPages')
external JSNumber? _measurePublisherPages(JSString text);

/// Fast zero-pixel layout measurement returning the exact page count on the baseline grid
/// without allocating canvas plates, requesting image assets, or encoding Base64 strings.
Future<int> measurePublisherPages(String text) async {
  try {
    _ensureRenderPublisherPagesScript();
    final jsRes = _measurePublisherPages(text.toJS);
    if (jsRes != null) {
      return jsRes.toDartInt;
    }
  } catch (e) {
    print('[measurePublisherPages Error] $e');
  }
  return 0;
}

@JS('renderPublisherPages')
external JSPromise? _renderPublisherPages(JSString text);

Future<String> renderPublisherPages(String text) async {
  try {
    _ensureRenderPublisherPagesScript();
    final promise = _renderPublisherPages(text.toJS);
    if (promise != null) {
      final jsRes = await promise.toDart;
      if (jsRes != null) {
        return (jsRes as JSString).toDart;
      }
    }
  } catch (e) {
    print('[renderPublisherPages Call] $e. Falling back to singular renderPublisherPage.');
  }
  try {
    final single = await renderPublisherPage(text);
    return '[$single]';
  } catch (e) {
    print('[renderPublisherPages Fallback Error] $e');
    return '[]';
  }
}

@JS('renderPublisherPage')
external JSPromise? _renderPublisherPage(JSString text);

Future<String> renderPublisherPage(String text) async {
  try {
    _ensureRenderPublisherPagesScript();
    final promise = _renderPublisherPage(text.toJS);
    if (promise != null) {
      final jsRes = await promise.toDart;
      if (jsRes != null) {
        return (jsRes as JSString).toDart;
      }
    }
  } catch (e) {
    print('[renderPublisherPage Error] $e');
    rethrow;
  }
  return '{}';
}

@JS('renderSheetPreviewToCanvas')
external JSPromise? _renderSheetPreviewToCanvas(
  JSString canvasId,
  JSString sheetJson,
);

void _ensureRenderSheetPreviewScript() {
  final jsWin = web.window as JSObject;
  if (jsWin.has('renderSheetPreviewToCanvas')) {
    final fn = jsWin['renderSheetPreviewToCanvas'];
    if (fn != null) return;
  }

  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.id = 'dynamic-render-sheet-preview-polyfill';
  script.text = r'''
window.__bqopdPreviewImageCache = window.__bqopdPreviewImageCache || new Map();

window.renderSheetPreviewToCanvas = async (canvasId, sheetJson) => {
  let canvas = document.getElementById(canvasId);
  if (!canvas || !(canvas instanceof HTMLCanvasElement)) {
    for (let attempt = 0; attempt < 10; attempt++) {
      await new Promise((resolve) => requestAnimationFrame(resolve));
      canvas = document.getElementById(canvasId);
      if (canvas && canvas instanceof HTMLCanvasElement) break;
    }
  }
  if (!canvas || !(canvas instanceof HTMLCanvasElement)) return;

  const sheet = typeof sheetJson === 'string' ? JSON.parse(sheetJson) : sheetJson;
  if (!sheet) return;

  const nextToken = String((parseInt(canvas.dataset.renderToken || '0', 10) || 0) + 1);
  canvas.dataset.renderToken = nextToken;

  const sheetWidth = Number(sheet.width) || 2000;
  const sheetHeight = Number(sheet.height) || 3200;
  const targetWidth = 1000;
  const targetHeight = Math.round((targetWidth / sheetWidth) * sheetHeight);
  if (canvas.width !== targetWidth || canvas.height !== targetHeight) {
    canvas.width = targetWidth;
    canvas.height = targetHeight;
  }

  try {
    if (document.fonts && document.fonts.load) {
      await Promise.race([
        Promise.all([
          document.fonts.load('60px "Anton"'),
          document.fonts.load('40px "Arimo"'),
          document.fonts.load('italic 30px "Arimo"'),
          document.fonts.ready,
        ]),
        new Promise((resolve) => setTimeout(resolve, 1500)),
      ]);
    }
  } catch (_) {}

  if (canvas.dataset.renderToken !== nextToken) return;
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const scaleX = targetWidth / sheetWidth;
  const scaleY = targetHeight / sheetHeight;

  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, targetWidth, targetHeight);
  ctx.scale(scaleX, scaleY);

  const commands = Array.isArray(sheet.commands) ? sheet.commands : [];
  function loadPreviewImage(url) {
    if (!url || typeof url !== 'string' || !url.trim()) return Promise.resolve(null);
    const cache = window.__bqopdPreviewImageCache;
    if (cache.has(url)) return Promise.resolve(cache.get(url));
    return new Promise((resolve) => {
      const img = new Image();
      let settled = false;
      const done = (res) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (res) {
          if (cache.size > 40) cache.delete(cache.keys().next().value);
          cache.set(url, res);
        }
        resolve(res);
      };
      const timer = setTimeout(() => done(null), 3500);
      if (url.startsWith('http://') || url.startsWith('https://')) img.crossOrigin = 'anonymous';
      img.onload = () => done(img);
      img.onerror = () => done(null);
      img.src = url;
    });
  }

  const imageUrls = Array.from(new Set(commands.filter((c) => c && c.type === 'image' && c.url).map((c) => String(c.url))));
  const loadedImages = new Map();
  if (imageUrls.length > 0) {
    const results = await Promise.all(imageUrls.map((u) => loadPreviewImage(u)));
    imageUrls.forEach((u, idx) => { if (results[idx]) loadedImages.set(u, results[idx]); });
  }
  if (canvas.dataset.renderToken !== nextToken) { ctx.restore(); return; }

  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, targetWidth, targetHeight);
  ctx.restore();

  for (const cmd of commands) {
    if (!cmd || !cmd.type) continue;
    if (cmd.type === 'rect') {
      const x = Number(cmd.x) || 0, y = Number(cmd.y) || 0, w = Number(cmd.width) || 0, h = Number(cmd.height) || 0;
      if (cmd.fillColor) { ctx.fillStyle = cmd.fillColor; ctx.fillRect(x, y, w, h); }
      if (cmd.borderColor && Number(cmd.borderWidth) > 0) {
        const bw = Number(cmd.borderWidth);
        ctx.strokeStyle = cmd.borderColor;
        ctx.lineWidth = bw;
        ctx.strokeRect(x + bw / 2, y + bw / 2, w - bw, h - bw);
      }
    } else if (cmd.type === 'rule') {
      ctx.beginPath();
      ctx.strokeStyle = cmd.strokeColor || '#000000';
      ctx.lineWidth = Number(cmd.strokeWidth) || 3;
      ctx.moveTo(Number(cmd.x1) || 0, Number(cmd.y1) || 0);
      ctx.lineTo(Number(cmd.x2) || 0, Number(cmd.y2) || 0);
      ctx.stroke();
    } else if (cmd.type === 'image') {
      const x = Number(cmd.x) || 0, y = Number(cmd.y) || 0, w = Number(cmd.width) || 0, h = Number(cmd.height) || 0;
      const img = loadedImages.get(String(cmd.url || ''));
      if (img && img.naturalWidth > 0 && img.naturalHeight > 0) {
        const imgAspect = img.naturalWidth / img.naturalHeight;
        const boxAspect = w > 0 && h > 0 ? w / h : imgAspect;
        let drawW = w, drawH = h, drawX = x, drawY = y;
        if (cmd.fit === 'contain') {
          if (imgAspect > boxAspect) { drawH = w / imgAspect; drawY = y + (h - drawH); }
          else { drawW = h * imgAspect; drawX = x + (w - drawW) / 2; }
        }
        ctx.drawImage(img, drawX, drawY, drawW, drawH);
      } else {
        ctx.fillStyle = '#f1f5f9'; ctx.fillRect(x, y, w, h);
        ctx.strokeStyle = '#cbd5e1'; ctx.lineWidth = 2; ctx.strokeRect(x, y, w, h);
      }
    } else if (cmd.type === 'text') {
      const text = String(cmd.text || '');
      const x = Number(cmd.x) || 0, y = Number(cmd.y) || 0, fontSize = Number(cmd.fontSize) || 40;
      const fontFamily = cmd.fontFamily || 'Arimo';
      ctx.font = `${cmd.isItalic === true ? 'italic ' : ''}${cmd.isBold === true ? 'bold ' : ''}${fontSize}px "${fontFamily}", Arimo, sans-serif`;
      ctx.fillStyle = cmd.color || '#1a1a1a';
      const baselineY = y + fontSize;
      if (cmd.textAlign === 'justify') {
        const words = text.split(' ').filter((w) => w.length > 0);
        if (words.length > 1) {
          let wordsWidth = 0;
          for (const word of words) wordsWidth += ctx.measureText(word).width;
          const ws = Math.max(0, (608 - wordsWidth) / (words.length - 1));
          let cursorX = x;
          for (const word of words) { ctx.fillText(word, cursorX, baselineY); cursorX += ctx.measureText(word).width + ws; }
        } else { ctx.fillText(text, x, baselineY); }
      } else { ctx.fillText(text, x, baselineY); }
    }
  }
  ctx.restore();
};
globalThis.renderSheetPreviewToCanvas = window.renderSheetPreviewToCanvas;
''';
  web.document.head?.appendChild(script);
}

/// Renders a single [PageLayoutSheet] JSON payload onto the `<canvas>` with [canvasId]
/// strictly in memory (zero WebP encoding, zero Storage uploads).
Future<void> renderSheetPreviewToCanvas(
  String canvasId,
  String sheetJson,
) async {
  try {
    _ensureRenderSheetPreviewScript();
    final promise = _renderSheetPreviewToCanvas(
      canvasId.toJS,
      sheetJson.toJS,
    );
    if (promise != null) {
      await promise.toDart;
    }
  } catch (e) {
    print('[renderSheetPreviewToCanvas Error] $e');
  }
}

@JS('getCurrentUserId')
external JSString? _getCurrentUserId();
String? getCurrentUserId() => _getCurrentUserId()?.toDart;

@JS('getCurrentUserEmail')
external JSString? _getCurrentUserEmail();
String? getCurrentUserEmail() => _getCurrentUserEmail()?.toDart;

@JS('isCurrentUserAnonymous')
external JSBoolean _isCurrentUserAnonymous();
bool isCurrentUserAnonymous() => _isCurrentUserAnonymous().toDart;

@JS('signInAsGuestClone')
external JSPromise _signInAsGuestClone();
Future<String> signInAsGuestClone() async {
  try {
    final res = await _signInAsGuestClone().toDart;
    return (res as JSString?)?.toDart ?? '';
  } catch (e) {
    print('[signInAsGuestClone] $e');
    return '';
  }
}

@JS('isCurrentUserEmailVerified')
external JSBoolean _isCurrentUserEmailVerified();
bool isCurrentUserEmailVerified() => _isCurrentUserEmailVerified().toDart;

@JS('reloadAndCheckEmailVerified')
external JSPromise _reloadAndCheckEmailVerified();
Future<bool> reloadAndCheckEmailVerified() async {
  final res = await _reloadAndCheckEmailVerified().toDart;
  return (res as JSBoolean).toDart;
}

@JS('sendEmailVerificationFirebase')
external JSPromise _sendEmailVerificationFirebase();
Future<String> sendEmailVerificationFirebase() async {
  final res = await _sendEmailVerificationFirebase().toDart;
  return (res as JSString).toDart;
}

@JS('applyEmailActionCodeFirebase')
external JSPromise _applyEmailActionCodeFirebase(JSString oobCode);
Future<String> applyEmailActionCodeFirebase(String oobCode) async {
  final res = await _applyEmailActionCodeFirebase(oobCode.toJS).toDart;
  return (res as JSString).toDart;
}

@JS('verifyPasswordResetCodeFirebase')
external JSPromise _verifyPasswordResetCodeFirebase(JSString oobCode);
Future<String> verifyPasswordResetCodeFirebase(String oobCode) async {
  final res = await _verifyPasswordResetCodeFirebase(oobCode.toJS).toDart;
  return (res as JSString).toDart;
}

@JS('confirmPasswordResetFirebase')
external JSPromise _confirmPasswordResetFirebase(JSString oobCode, JSString newPassword);
Future<String> confirmPasswordResetFirebase(String oobCode, String newPassword) async {
  final res = await _confirmPasswordResetFirebase(oobCode.toJS, newPassword.toJS).toDart;
  return (res as JSString).toDart;
}

@JS('checkAndApplyRecoverEmailFirebase')
external JSPromise _checkAndApplyRecoverEmailFirebase(JSString oobCode);
Future<String> checkAndApplyRecoverEmailFirebase(String oobCode) async {
  final res = await _checkAndApplyRecoverEmailFirebase(oobCode.toJS).toDart;
  return (res as JSString).toDart;
}

@JS('getCurrentUserProviderIds')
external JSString _getCurrentUserProviderIds();
List<String> getCurrentUserProviderIds() {
  try {
    final decoded = jsonDecode(_getCurrentUserProviderIds().toDart);
    if (decoded is List) {
      return decoded.map((e) => e.toString()).toList();
    }
  } catch (_) {}
  return const [];
}

@JS('reauthenticateWithPasswordFirebase')
external JSPromise _reauthenticateWithPasswordFirebase(JSString currentPassword);
Future<void> reauthenticateWithPasswordFirebase(String currentPassword) async {
  await _reauthenticateWithPasswordFirebase(currentPassword.toJS).toDart;
}

@JS('reauthenticateWithGoogleFirebase')
external JSPromise _reauthenticateWithGoogleFirebase();
Future<void> reauthenticateWithGoogleFirebase() async {
  await _reauthenticateWithGoogleFirebase().toDart;
}

@JS('changePasswordWithFirebase')
external JSPromise _changePasswordWithFirebase(
    JSString currentPassword, JSString newPassword);
Future<void> changePasswordWithFirebase(
    String currentPassword, String newPassword) async {
  await _changePasswordWithFirebase(
    currentPassword.toJS,
    newPassword.toJS,
  ).toDart;
}

@JS('deleteMyAccountWithFirebase')
external JSPromise _deleteMyAccountWithFirebase();
Future<String> deleteMyAccountWithFirebase() async {
  final res = await _deleteMyAccountWithFirebase().toDart;
  return (res as JSString).toDart;
}

@JS('logAnalyticsEvent')
external void _logAnalyticsEvent(JSString eventName, JSString? paramsJson);
void logAnalyticsEvent(String eventName, {Map<String, dynamic>? params}) {
  _logAnalyticsEvent(
    eventName.toJS,
    params == null ? null : jsonEncode(params).toJS,
  );
}

@JS('getAuthClaims')
external JSPromise _getAuthClaims(JSBoolean forceRefresh);
Future<Map<String, dynamic>> getAuthClaims({bool forceRefresh = false}) async {
  try {
    final jsRes = await _getAuthClaims(forceRefresh.toJS).toDart;
    final str = (jsRes as JSString).toDart;
    final decoded = jsonDecode(str);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } catch (e) {
    print('[getAuthClaims Error] $e');
  }
  return const {};
}

@JS('onAuthStateChangedListener')
external void _onAuthStateChangedListener(JSFunction callback);
void onAuthStateChangedListener(void Function(String?, String?) callback) {
  _onAuthStateChangedListener(((JSString? uid, JSString? email, JSBoolean? _) {
    callback(uid?.toDart, email?.toDart);
  }).toJS);
}

@JS('loginWithFirebase')
external JSPromise _loginWithFirebase(JSString email, JSString password);
Future<void> loginWithFirebase(String email, String password) async {
  await _loginWithFirebase(email.toJS, password.toJS).toDart;
}

@JS('registerWithFirebase')
external JSPromise _registerWithFirebase(
    JSString email,
    JSString password,
    JSString username,
    );
Future<void> registerWithFirebase(
    String email,
    String password,
    String username,
    ) async {
  await _registerWithFirebase(email.toJS, password.toJS, username.toJS).toDart;
}

@JS('sendPasswordReset')
external JSPromise _sendPasswordReset(JSString email);
Future<void> sendPasswordResetEmail(String email) async {
  await _sendPasswordReset(email.trim().toJS).toDart;
}

@JS('sendPasswordResetWithFirebase')
external JSPromise _sendPasswordResetWithFirebase(JSString email);
Future<void> sendPasswordResetWithFirebase(String email) async {
  await _sendPasswordResetWithFirebase(email.trim().toJS).toDart;
}

@JS('signInWithGoogleFirebase')
external JSPromise _signInWithGoogleFirebase();
Future<Map<String, dynamic>> signInWithGoogleFirebase() async {
  final jsRes = await _signInWithGoogleFirebase().toDart;
  final str = (jsRes as JSString).toDart;
  final decoded = jsonDecode(str);
  if (decoded is Map) {
    return Map<String, dynamic>.from(decoded);
  }
  return const {};
}

@JS('checkGoogleAuthStatusFirebase')
external JSPromise _checkGoogleAuthStatusFirebase(JSBoolean consumeError);
Future<Map<String, dynamic>> checkGoogleAuthStatusFirebase({
  bool consumeError = true,
}) async {
  final jsRes = await _checkGoogleAuthStatusFirebase(consumeError.toJS).toDart;
  final str = (jsRes as JSString).toDart;
  final decoded = jsonDecode(str);
  if (decoded is Map) {
    return Map<String, dynamic>.from(decoded);
  }
  return const {};
}

@JS('claimHandleWithFirebase')
external JSPromise _claimHandleWithFirebase(
    JSString username,
    JSString? displayName,
    JSString? photoUrl,
    );
Future<String> claimHandleWithFirebase(
    String username, {
      String? displayName,
      String? photoUrl,
    }) async {
  final jsRes = await _claimHandleWithFirebase(
    username.toJS,
    displayName?.toJS,
    photoUrl?.toJS,
  ).toDart;
  return (jsRes as JSString).toDart;
}

@JS('logoutFromFirebase')
external JSPromise _logoutFromFirebase();
Future<void> logoutFromFirebase() async {
  await _logoutFromFirebase().toDart;
}

@JS('fnCall')
external JSPromise? _fnCall(JSString name, JSString dataStr);

Future<String> fnCall(String name, String dataStr) async {
  try {
    final promise = _fnCall(name.toJS, dataStr.toJS);
    if (promise != null) {
      final jsRes = await promise.toDart;
      if (jsRes != null) {
        return (jsRes as JSString).toDart;
      }
    }
  } catch (e) {
    print('[fnCall Error on "$name"] $e');
    rethrow;
  }
  return '{}';
}

@JS('fsGetDoc')
external JSPromise _fsGetDoc(JSString path);
Future<String> fsGetDoc(String path) async {
  final jsRes = await _fsGetDoc(path.toJS).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsListenDoc')
external JSFunction _fsListenDoc(
  JSString path,
  JSFunction callback, [
  JSFunction? onError,
]);
FirebaseSubscription fsListenDoc(
  String path,
  void Function(String) callback, {
  void Function(String)? onError,
}) {
  final jsFunc = _fsListenDoc(
    path.toJS,
    ((JSString str) => callback(str.toDart)).toJS,
    onError == null ? null : ((JSString err) => onError(err.toDart)).toJS,
  );
  return WebSubscription(jsFunc);
}

@JS('fsListenPublishedFanzineImages')
external JSFunction _fsListenPublishedFanzineImages(
  JSString fanzineId,
  JSFunction callback,
  JSFunction? onError,
);
FirebaseSubscription fsListenPublishedFanzineImages(
  String fanzineId,
  void Function(String) callback, {
  void Function(String)? onError,
}) {
  final jsFunc = _fsListenPublishedFanzineImages(
    fanzineId.toJS,
    ((JSString str) => callback(str.toDart)).toJS,
    onError == null ? null : ((JSString err) => onError(err.toDart)).toJS,
  );
  return WebSubscription(jsFunc);
}

@JS('fsListenQuery')
external JSFunction _fsListenQuery(
    JSString path,
    JSString? field,
    JSString? op,
    JSString? valueJson,
    JSString? orderBy,
    JSBoolean? desc,
    JSFunction callback,
    JSFunction? onError,
    );
FirebaseSubscription fsListenQuery(
    String path,
    String? field,
    String? op,
    String? valueJson,
    String? orderBy,
    bool? desc,
    void Function(String) callback, {
    void Function(String)? onError,
    }) {
  final jsFunc = _fsListenQuery(
    path.toJS,
    field?.toJS,
    op?.toJS,
    valueJson?.toJS,
    orderBy?.toJS,
    desc?.toJS,
    ((JSString str) => callback(str.toDart)).toJS,
    onError == null ? null : ((JSString err) => onError(err.toDart)).toJS,
  );
  return WebSubscription(jsFunc);
}

@JS('fsListenQueryMulti')
external JSFunction _fsListenQueryMulti(
    JSString path,
    JSString filtersJson,
    JSString? orderBy,
    JSBoolean desc,
    JSFunction callback,
    JSFunction? onError,
    );
FirebaseSubscription fsListenQueryMulti(
    String path,
    List<Map<String, dynamic>> filters,
    void Function(String) callback, {
    String? orderBy,
    bool desc = false,
    void Function(String)? onError,
    }) {
  final jsFunc = _fsListenQueryMulti(
    path.toJS,
    jsonEncode(filters).toJS,
    orderBy?.toJS,
    desc.toJS,
    ((JSString str) => callback(str.toDart)).toJS,
    onError == null ? null : ((JSString err) => onError(err.toDart)).toJS,
  );
  return WebSubscription(jsFunc);
}

@JS('fsListenQueryLimit')
external JSFunction _fsListenQueryLimit(
    JSString path,
    JSString? orderBy,
    JSBoolean desc,
    JSNumber limitCount,
    JSFunction callback,
    JSFunction? onError,
    );
FirebaseSubscription fsListenQueryLimit(
    String path,
    void Function(String) callback, {
    String? orderBy,
    bool desc = false,
    int limit = 50,
    void Function(String)? onError,
    }) {
  final jsFunc = _fsListenQueryLimit(
    path.toJS,
    orderBy?.toJS,
    desc.toJS,
    limit.toJS,
    ((JSString str) => callback(str.toDart)).toJS,
    onError == null ? null : ((JSString err) => onError(err.toDart)).toJS,
  );
  return WebSubscription(jsFunc);
}

@JS('fsListenCommentsForImage')
external JSFunction _fsListenCommentsForImage(
    JSString imageId,
    JSString currentUid,
    JSFunction callback,
    );
FirebaseSubscription fsListenCommentsForImage(
    String imageId,
    String currentUid,
    void Function(String) callback,
    ) {
  final jsFunc = _fsListenCommentsForImage(
    imageId.toJS,
    currentUid.toJS,
    ((JSString str) => callback(str.toDart)).toJS,
  );
  return WebSubscription(jsFunc);
}

@JS('fsQuery')
external JSPromise _fsQuery(
    JSString path,
    JSString field,
    JSString op,
    JSString valueJson,
    JSString orderBy,
    );
Future<String> fsQuery(
    String path,
    String field,
    String op,
    String valueJson,
    String orderBy,
    ) async {
  final jsRes = await _fsQuery(
    path.toJS,
    field.toJS,
    op.toJS,
    valueJson.toJS,
    orderBy.toJS,
  ).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsQueryMulti')
external JSPromise _fsQueryMulti(
    JSString path,
    JSString filtersJson,
    JSString? orderBy,
    JSBoolean desc,
    JSNumber? limitCount,
    );
Future<String> fsQueryMulti(
    String path,
    List<Map<String, dynamic>> filters, {
    String? orderBy,
    bool desc = false,
    int? limit,
    }) async {
  final jsRes = await _fsQueryMulti(
    path.toJS,
    jsonEncode(filters).toJS,
    orderBy?.toJS,
    desc.toJS,
    limit?.toJS,
  ).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsQueryLimit')
external JSPromise _fsQueryLimit(
    JSString path,
    JSString? field,
    JSString? op,
    JSString? valueJson,
    JSString? orderBy,
    JSBoolean? desc,
    JSNumber limitCount,
    );
Future<String> fsQueryLimit(
    String path,
    String? field,
    String? op,
    String? valueJson,
    String? orderBy,
    bool? desc,
    int limitCount,
    ) async {
  final jsRes = await _fsQueryLimit(
    path.toJS,
    field?.toJS,
    op?.toJS,
    valueJson?.toJS,
    orderBy?.toJS,
    desc?.toJS,
    limitCount.toJS,
  ).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsQueryPrefix')
external JSPromise _fsQueryPrefix(
    JSString path,
    JSString field,
    JSString prefix,
    JSNumber limitCount,
    );
Future<String> fsQueryPrefix(
    String path,
    String field,
    String prefix, {
      int limit = 20,
    }) async {
  final jsRes = await _fsQueryPrefix(
    path.toJS,
    field.toJS,
    prefix.toJS,
    limit.toJS,
  ).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsQueryPaged')
external JSPromise _fsQueryPaged(
    JSString path,
    JSString? field,
    JSString? op,
    JSString? valueJson,
    JSString? orderBy,
    JSBoolean? desc,
    JSString? startAfterJson,
    JSNumber limitCount,
    );
Future<String> fsQueryPaged(
    String path, {
      String? field,
      String? op,
      String? valueJson,
      String? orderBy,
      bool desc = false,
      String? startAfterJson,
      int limit = 20,
    }) async {
  final jsRes = await _fsQueryPaged(
    path.toJS,
    field?.toJS,
    op?.toJS,
    valueJson?.toJS,
    orderBy?.toJS,
    desc.toJS,
    startAfterJson?.toJS,
    limit.toJS,
  ).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsUpdateDoc')
external JSPromise _fsUpdateDoc(JSString path, JSString dataStr);
Future<void> fsUpdateDoc(String path, String dataStr) async {
  await _fsUpdateDoc(path.toJS, dataStr.toJS).toDart;
}

@JS('fsSetDoc')
external JSPromise _fsSetDoc(
    JSString path,
    JSString dataStr,
    JSBoolean merge,
    );
Future<void> fsSetDoc(String path, String dataStr, bool merge) async {
  await _fsSetDoc(path.toJS, dataStr.toJS, merge.toJS).toDart;
}

@JS('fsDeleteDoc')
external JSPromise _fsDeleteDoc(JSString path);
Future<void> fsDeleteDoc(String path) async {
  await _fsDeleteDoc(path.toJS).toDart;
}

@JS('fsAddDoc')
external JSPromise _fsAddDoc(JSString path, JSString dataStr);
Future<String> fsAddDoc(String path, String dataStr) async {
  final jsRes = await _fsAddDoc(path.toJS, dataStr.toJS).toDart;
  return (jsRes as JSString).toDart;
}

@JS('fsBatchCommit')
external JSPromise _fsBatchCommit(JSString opsStr);
Future<void> fsBatchCommit(String opsStr) async {
  await _fsBatchCommit(opsStr.toJS).toDart;
}

@JS('stUpload')
external JSPromise _stUpload(
    JSString path,
    JSUint8Array bytes,
    JSString contentType,
    );
Future<String> stUpload(
    String path,
    List<int> bytes,
    String contentType,
    ) async {
  final Uint8List uint8List =
  bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final jsArray = uint8List.toJS;
  final jsRes = await _stUpload(path.toJS, jsArray, contentType.toJS).toDart;
  return (jsRes as JSString).toDart;
}

@JS('pickAndReadFile')
external void _pickAndReadFile(JSString inputId, JSFunction callback);
void pickAndReadFile(
    String inputId,
    void Function(String base64, String fileName, String objectUrl) callback,
    ) {
  _pickAndReadFile(
    inputId.toJS,
    ((JSString base64, JSString fileName, JSString objectUrl) {
      callback(base64.toDart, fileName.toDart, objectUrl.toDart);
    }).toJS,
  );
}

@JS('readInputFile')
external void _readInputFile(JSString inputId, JSFunction callback);
void readInputFile(
    String inputId,
    void Function(String base64, String fileName, String objectUrl) callback,
    ) {
  _readInputFile(
    inputId.toJS,
    ((JSString base64, JSString fileName, JSString objectUrl) {
      callback(base64.toDart, fileName.toDart, objectUrl.toDart);
    }).toJS,
  );
}

@JS('getPlacePredictions')
external JSPromise _getPlacePredictions(JSString input);
Future<String> getPlacePredictions(String input) async {
  try {
    final jsRes = await _getPlacePredictions(input.toJS).toDart;
    return (jsRes as JSString).toDart;
  } catch (e) {
    print('[getPlacePredictions Error] $e');
    return '[]';
  }
}

@JS('geocodeAddress')
external JSPromise? _geocodeAddress(JSString address);
Future<String?> geocodeAddress(String address) async {
  final cleanAddress = address.trim();
  if (cleanAddress.isEmpty) return null;

  // 1. Primary: Route through server-side verified Cloud Function with Firestore caching
  // Only invoke when signed in (the server callable requires Firebase Auth).
  if (getCurrentUserId() != null) {
    try {
      final res = await fnCall('geocode_address', jsonEncode({'address': cleanAddress}));
      if (res.isNotEmpty && res != 'null') {
        final decoded = jsonDecode(res);
        if (decoded is Map && decoded['status'] == 'success') {
          return res;
        }
      }
    } catch (e) {
      print('[geocodeAddress Server Callable] $e. Falling back to client-side geocoding.');
    }
  }

  // 2. Fallback: Query local JS window.geocodeAddress if Cloud Function is offline
  try {
    final jsRes = await _geocodeAddress(cleanAddress.toJS)?.toDart;
    if (jsRes == null) return null;
    return (jsRes as JSString).toDart;
  } catch (e) {
    print('[geocodeAddress Error] $e');
    return null;
  }
}

@JS('renderEntityMap')
external void _renderEntityMap(JSString containerId, JSString markersJson);
void renderEntityMap(String containerId, String markersJson) {
  try {
    _renderEntityMap(containerId.toJS, markersJson.toJS);
  } catch (e) {
    print('[renderEntityMap Error] $e');
  }
}

Future<Map<String, dynamic>?> callSetUserRoles(String uid, Map<String, bool> roles) async {
  try {
    final payload = jsonEncode({'uid': uid, 'roles': roles});
    final resStr = await fnCall('set_user_roles', payload);
    return jsonDecode(resStr) as Map<String, dynamic>?;
  } catch (e) {
    print('[callSetUserRoles error] $e');
    rethrow;
  }
}

Future<Map<String, dynamic>?> callSetUserDisabledStatus(
  String uid,
  bool disabled, {
  String? reason,
}) async {
  try {
    final payload = jsonEncode({
      'uid': uid,
      'disabled': disabled,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
    final resStr = await fnCall('set_user_disabled_status', payload);
    return jsonDecode(resStr) as Map<String, dynamic>?;
  } catch (e) {
    print('[callSetUserDisabledStatus error] $e');
    rethrow;
  }
}

class WebFieldValue {
  static Map<String, dynamic> serverTimestamp() => {'__op': 'serverTimestamp'};
  static Map<String, dynamic> increment(num val) => {
    '__op': 'increment',
    'value': val,
  };
  static Map<String, dynamic> arrayUnion(List<dynamic> elements) => {
    '__op': 'arrayUnion',
    'values': elements,
  };
  static Map<String, dynamic> arrayRemove(List<dynamic> elements) => {
    '__op': 'arrayRemove',
    'values': elements,
  };
  static Map<String, dynamic> delete() => {'__op': 'delete'};
}