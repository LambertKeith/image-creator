const STANDARD_GEMINI_RATIOS = ['1:1', '2:3', '3:2', '3:4', '4:3', '4:5', '5:4', '9:16', '16:9', '21:9'];
const FLASH_31_RATIOS = ['1:1', '1:4', '1:8', '2:3', '3:2', '3:4', '4:1', '4:3', '4:5', '5:4', '8:1', '9:16', '16:9', '21:9'];

const PARAMETER_FORMS = {
  gpt: {
    defaults: { size: '1024x1024', quality: 'medium', background: 'auto', moderation: 'auto' },
    canvas: [
      ['1024x1024', '方形'], ['1024x1536', '竖版'], ['1536x1024', '横版'],
      ['2048x2048', '2K 方形'], ['2048x1152', '2K 横版'], ['3840x2160', '4K 横版'], ['2160x3840', '4K 竖版']
    ],
    supportsMask: true
  },
  gemini: { defaults: { aspectRatio: '1:1' }, supportsMask: false }
};

const MODEL_CONFIG = {
  'gpt-image-2': {
    family: 'gpt', familyLabel: 'GPT Image 2 · 生成与编辑',
    note: '使用自由画布尺寸、质量、背景与内容审核；PNG 为当前供应商实测输出格式。',
    capability: '自由画布、质量、背景、审核、参考图与遮罩编辑',
    constraints: { referenceLimit: 1 }
  },
  'gemini-2.5-flash-image': {
    family: 'gemini', familyLabel: 'Gemini 2.5 Flash Image · 高速生成与编辑',
    note: '固定输出 1K；仅选择画面比例，不提供虚假的 2K 选项。',
    capability: '10 种比例、固定 1K、最多 3 张参考图（当前界面单张）',
    constraints: { ratios: STANDARD_GEMINI_RATIOS, fixedImageSize: '1K', referenceLimit: 3 }
  },
  'gemini-3-pro-image': {
    family: 'gemini', familyLabel: 'Gemini 3 Pro Image · 专业生成与编辑',
    note: '专业图像模型，按比例和 1K / 2K / 4K 分辨率独立传参。',
    capability: '10 种比例、1K/2K/4K、复杂参考图编辑',
    defaults: { imageSize: '2K' },
    constraints: { ratios: STANDARD_GEMINI_RATIOS, imageSizes: ['1K', '2K', '4K'], referenceLimit: 14 }
  },
  'gemini-3.1-flash-image': {
    family: 'gemini', familyLabel: 'Gemini 3.1 Flash Image · 高速生成与编辑',
    note: '支持扩展超宽比例与 0.5K / 1K / 2K / 4K；不暴露思考档位。',
    capability: '14 种比例、0.5K/1K/2K/4K、复杂参考图编辑',
    defaults: { imageSize: '1K' },
    constraints: { ratios: FLASH_31_RATIOS, imageSizes: ['0.5K', '1K', '2K', '4K'], referenceLimit: 14 }
  }
};

const state = {
  connection: { configured: false, endpoint: '' },
  models: [],
  records: [],
  jobs: [],
  currentRecord: null,
  referenceData: '',
  maskData: '',
  selectedModel: 'gpt-image-2',
  options: {},
  zoom: { x: 0, y: 0, scale: 1, baseScale: 1 }
};

const element = (id) => document.getElementById(id);
const elements = {
  modelSelect: element('model-select'), prompt: element('prompt'), wordCount: element('word-count'), parameterPanel: element('parameter-panel'),
  modelFamily: element('model-family'), modelNote: element('model-note'), parameterHint: element('parameter-hint'), connectionState: element('connection-state'),
  resultStage: element('result-stage'), resultImage: element('result-image'), resultTime: element('result-time'), resultPrompt: element('result-prompt'), resultSpec: element('result-spec'), resultInfo: element('result-info'),
  generationProgress: element('generation-progress'), generationState: element('generation-state'), generationModel: element('generation-model'), generationPrompt: element('generation-prompt'),
  download: element('download-button'), expand: element('expand-button'), historyGrid: element('history-grid'), historyEmpty: element('history-empty'),
  recordCount: element('record-count'), historyCount: element('history-count'), taskCount: element('task-count'), taskList: element('task-list'), taskEmpty: element('task-empty'),
  taskDrawer: element('task-drawer'), drawerMask: element('drawer-mask'), endpoint: element('endpoint-input'), apiKey: element('key-input'), formStatus: element('form-status'),
  summaryConnection: element('summary-connection'), summaryRecords: element('summary-records'), modelCapabilities: element('model-capabilities'), storageLabel: element('storage-label'), storageProgress: element('storage-progress'),
  referencePreview: element('reference-preview'), referenceStatus: element('reference-status'),
  referenceTitle: element('reference-title'), maskBox: element('mask-box'), maskPreview: element('mask-preview'), maskStatus: element('mask-status'),
  imageModal: element('image-modal'), zoomCanvas: element('zoom-canvas'), zoomImage: element('zoom-image'), toast: element('toast')
};

let toastTimer;
let dragOrigin = null;

function notify(message) {
  elements.toast.textContent = message;
  elements.toast.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => elements.toast.classList.remove('show'), 2800);
}

function escapeText(value) {
  return String(value).replace(/[&<>'"]/g, (character) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', "'": '&#39;', '"': '&quot;' })[character]);
}

function formatTime(value) {
  return new Intl.DateTimeFormat('zh-CN', { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' }).format(new Date(value));
}

function activeModelConfig() {
  return MODEL_CONFIG[state.selectedModel];
}

function modelLabel(modelId) {
  return state.models.find((model) => model.id === modelId)?.label || modelId;
}

function modelDefaults(modelId) {
  const config = MODEL_CONFIG[modelId];
  return { ...PARAMETER_FORMS[config.family].defaults, ...(config.defaults || {}) };
}

function ensureOptions(modelId) {
  const config = MODEL_CONFIG[modelId];
  const constraints = config.constraints || {};
  const defaults = modelDefaults(modelId);
  if (!state.options[modelId]) state.options[modelId] = { ...defaults };
  state.options[modelId] = { ...defaults, ...state.options[modelId] };
  if (constraints.ratios && !constraints.ratios.includes(state.options[modelId].aspectRatio)) state.options[modelId].aspectRatio = defaults.aspectRatio;
  if (constraints.imageSizes && !constraints.imageSizes.includes(state.options[modelId].imageSize)) state.options[modelId].imageSize = defaults.imageSize;
  return state.options[modelId];
}

function setView(view) {
  document.querySelectorAll('.view').forEach((node) => node.classList.toggle('active', node.id === view));
  document.querySelectorAll('.nav-item').forEach((node) => node.classList.toggle('active', node.dataset.view === view));
  element('crumb-title').textContent = { create: '开始创作', history: '所有作品', settings: '模型与连接' }[view];
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

function renderModelSelect() {
  elements.modelSelect.innerHTML = state.models.map((model) => `<option value="${model.id}">${model.label}</option>`).join('');
  if (!MODEL_CONFIG[state.selectedModel]) state.selectedModel = state.models[0]?.id || 'gpt-image-2';
  elements.modelSelect.value = state.selectedModel;
}

function ratioButton(value, title, selected, option = 'aspectRatio') {
  const [width, height] = value.split(':').map(Number);
  const ratio = width / height;
  const shapeWidth = Math.round(Math.max(9, Math.min(34, 26 * ratio)));
  const shapeHeight = Math.round(Math.max(9, Math.min(30, 26 / ratio)));
  return `<button class="ratio-option ${selected ? 'selected' : ''}" data-option="${option}" data-value="${value}"><i class="ratio-shape" style="--ratio-width:${shapeWidth}px;--ratio-height:${shapeHeight}px"></i><span>${title}</span></button>`;
}

function optionButton(property, value, label, selected) {
  return `<button class="option-button ${selected ? 'selected' : ''}" data-option="${property}" data-value="${value}">${label}</button>`;
}

function renderParameters() {
  const config = activeModelConfig();
  const form = PARAMETER_FORMS[config.family];
  const constraints = config.constraints || {};
  const options = ensureOptions(state.selectedModel);
  elements.modelFamily.textContent = config.familyLabel;
  elements.modelNote.textContent = config.note;
  elements.referenceTitle.textContent = form.supportsMask ? '编辑图 / 参考图' : '参考图 / 编辑图';
  if (!state.referenceData) elements.referenceStatus.textContent = `可选择 1 张图片${constraints.referenceLimit > 1 ? `（模型最多支持 ${constraints.referenceLimit} 张）` : ''}，用于二次创作`;
  elements.maskBox.hidden = !form.supportsMask || !state.referenceData;

  if (config.family === 'gpt') {
    elements.parameterHint.textContent = 'GPT 按具体宽 × 高画布传参';
    elements.parameterPanel.innerHTML = `
      <div class="parameter-group"><label>画布规格</label><div class="ratio-picker canvas-picker">${form.canvas.map(([value, name]) => ratioButton(value.replace('x', ':'), `${name}<small>${value}</small>`, options.size === value, 'size').replace(`data-value="${value.replace('x', ':')}"`, `data-value="${value}"`)).join('')}</div></div>
      <div class="parameter-group"><label>自定义画布</label><div class="dimension-inputs"><input data-number-option="customWidth" type="number" min="512" max="3840" step="16" value="${escapeText(options.customWidth || options.size.split('x')[0])}" aria-label="画布宽度" /><span>×</span><input data-number-option="customHeight" type="number" min="512" max="3840" step="16" value="${escapeText(options.customHeight || options.size.split('x')[1])}" aria-label="画布高度" /><button class="ghost-button compact-size-button" data-custom-size>使用自定义</button></div><small class="parameter-help">边长不超过 3840，必须为 16 的倍数，比例不超过 3:1。</small></div>
      <div class="parameter-group"><label>图像质量</label><div class="parameter-options quality-options">${optionButton('quality', 'auto', '自动', options.quality === 'auto')}${optionButton('quality', 'low', '快速', options.quality === 'low')}${optionButton('quality', 'medium', '高质量', options.quality === 'medium')}${optionButton('quality', 'high', '最佳', options.quality === 'high')}</div></div>
      <div class="parameter-group"><label>背景</label><div class="parameter-options two-options">${optionButton('background', 'auto', '自动', options.background === 'auto')}${optionButton('background', 'opaque', '不透明', options.background === 'opaque')}</div></div>
      <div class="parameter-group"><label>内容审核</label><div class="parameter-options two-options">${optionButton('moderation', 'auto', '标准', options.moderation === 'auto')}${optionButton('moderation', 'low', '较低限制', options.moderation === 'low')}</div></div>
      <div class="parameter-callout"><b>输出格式</b><span>当前供应商实测固定返回 PNG；JPEG / WebP 选项不会被可靠执行。</span></div>`;
    return;
  }

  elements.parameterHint.textContent = constraints.fixedImageSize ? 'Gemini 2.5 固定 1K 输出' : 'Gemini 按比例与图像尺寸传参';
  elements.parameterPanel.innerHTML = `
    <div class="parameter-group"><label>画面比例</label><div class="ratio-picker ratio-picker-wide">${constraints.ratios.map((ratio) => ratioButton(ratio, ratio, options.aspectRatio === ratio)).join('')}</div></div>
    ${constraints.fixedImageSize ? `<div class="parameter-callout"><b>输出分辨率</b><span>${constraints.fixedImageSize} 固定输出。网关传入 2K 仍只返回 1024px，因此不提供选择。</span></div>` : `<div class="parameter-group"><label>输出分辨率</label><div class="parameter-options ${constraints.imageSizes.length === 4 ? 'four-options' : ''}">${constraints.imageSizes.map((size) => optionButton('imageSize', size, size, options.imageSize === size)).join('')}</div></div>`}`;
}

function renderConnection() {
  const configured = state.connection.configured;
  elements.connectionState.classList.toggle('offline', !configured);
  elements.connectionState.lastElementChild.textContent = configured ? '本地连接已配置' : '尚未配置 API 连接';
  elements.summaryConnection.textContent = configured ? '● 已配置' : '未配置';
  elements.summaryConnection.classList.toggle('ready', configured);
  elements.endpoint.value = state.connection.endpoint || '';
}

function formatRecordOptions(record) {
  if (record.model === 'gpt-image-2') return `${record.options.size || '默认'} · ${record.options.quality || '自动'}`;
  const config = MODEL_CONFIG[record.model];
  return `${record.options.imageSize || config?.constraints.fixedImageSize || '1K'} · ${record.options.aspectRatio || '1:1'}`;
}

function renderResult() {
  const activeJobs = state.jobs.filter((job) => job.state === 'queued' || job.state === 'running');
  const activeJob = activeJobs.at(-1);
  const record = state.currentRecord || state.records[0];
  elements.generationProgress.hidden = !activeJob;
  elements.resultStage.classList.toggle('generating', Boolean(activeJob));
  if (activeJob) {
    elements.generationState.textContent = activeJob.state === 'queued' ? '任务已排队，等待开始' : '正在生成图像';
    elements.generationModel.textContent = modelLabel(activeJob.model);
    elements.generationPrompt.textContent = activeJob.prompt;
  }
  if (!record) {
    elements.resultStage.classList.add('empty');
    elements.resultStage.disabled = true;
    elements.resultImage.removeAttribute('src');
    elements.resultTime.textContent = activeJob ? stateLabel(activeJob.state) : '等待第一个任务';
    elements.download.disabled = true;
    elements.expand.disabled = true;
    elements.resultInfo.querySelector('div').innerHTML = activeJob
      ? `<b>${escapeText(stateLabel(activeJob.state))} · ${escapeText(modelLabel(activeJob.model))}</b><span>任务会在完成后自动显示结果并归档；你可以继续提交其他任务。</span>`
      : '<b>还没有本地作品</b><span>首次生成后，提示词、模型和参数会自动归档。</span>';
    return;
  }
  elements.resultStage.classList.remove('empty');
  elements.resultStage.disabled = false;
  elements.resultImage.src = record.imageUrl;
  elements.resultTime.textContent = formatTime(record.createdAt);
  elements.resultPrompt.textContent = record.prompt;
  elements.resultSpec.textContent = formatRecordOptions(record);
  elements.download.disabled = false;
  elements.expand.disabled = false;
  elements.resultInfo.querySelector('div').innerHTML = activeJob
    ? `<b>${escapeText(stateLabel(activeJob.state))} · ${escapeText(modelLabel(activeJob.model))}</b><span>新任务完成前保留上一张结果；生成状态显示在图片区域。</span>`
    : `<b>${escapeText(modelLabel(record.model))} · ${record.mode === 'edit' ? '图像编辑' : '文生图'}</b><span>点击图片可拖拽和缩放查看；提示词与参数已保存。</span>`;
}

function renderHistory() {
  const records = state.records;
  elements.recordCount.textContent = records.length;
  elements.historyCount.textContent = records.length;
  elements.summaryRecords.textContent = `${records.length} 个作品`;
  elements.storageLabel.textContent = `${records.length} 张图片`;
  elements.storageProgress.style.width = `${Math.min(100, Math.max(5, records.length * 4))}%`;
  elements.historyGrid.innerHTML = '';
  elements.historyEmpty.style.display = records.length ? 'none' : 'grid';
  records.forEach((record) => {
    const card = document.createElement('button');
    card.className = 'history-card';
    card.dataset.recordId = record.id;
    const image = document.createElement('img');
    image.className = 'history-image'; image.src = record.imageUrl; image.alt = record.prompt;
    const prompt = document.createElement('p'); prompt.textContent = record.prompt;
    const detail = document.createElement('small');
    detail.innerHTML = `<span>${escapeText(modelLabel(record.model))}</span><span>${formatTime(record.createdAt)}</span>`;
    card.append(image, prompt, detail);
    elements.historyGrid.append(card);
  });
}

function stateLabel(value) {
  return { queued: '排队中', running: '生成中', completed: '已完成', failed: '失败' }[value] || value;
}

function renderTasks() {
  const running = state.jobs.filter((job) => job.state === 'queued' || job.state === 'running');
  elements.taskCount.textContent = running.length;
  elements.taskList.innerHTML = '';
  elements.taskEmpty.style.display = state.jobs.length ? 'none' : 'block';
  state.jobs.slice().reverse().forEach((job) => {
    const card = document.createElement('div');
    card.className = 'task-card';
    const title = document.createElement('b'); title.textContent = modelLabel(job.model);
    const prompt = document.createElement('span'); prompt.textContent = job.prompt;
    const details = document.createElement('small');
    const time = document.createElement('span'); time.textContent = formatTime(job.createdAt);
    const status = document.createElement('b'); status.className = `task-state ${job.state}`; status.textContent = job.state === 'failed' ? job.error : stateLabel(job.state);
    details.append(time, status); card.append(title, prompt, details); elements.taskList.append(card);
  });
}

function renderCapabilities() {
  elements.modelCapabilities.innerHTML = state.models.map((model) => {
    const config = MODEL_CONFIG[model.id];
    return `<div class="model-capability"><b>${model.label}</b><span>${config.capability}</span><b>已接入</b></div>`;
  }).join('');
}

function renderAll() {
  renderConnection(); renderParameters(); renderResult(); renderHistory(); renderTasks(); renderCapabilities();
}

function openTasks() {
  elements.taskDrawer.classList.add('open'); elements.drawerMask.classList.add('open');
}

function closeTasks() {
  elements.taskDrawer.classList.remove('open'); elements.drawerMask.classList.remove('open');
}

function resetZoom() {
  const canvas = elements.zoomCanvas;
  const image = elements.zoomImage;
  if (!image.naturalWidth || !canvas.clientWidth) return;
  state.zoom.baseScale = Math.min((canvas.clientWidth * .94) / image.naturalWidth, (canvas.clientHeight * .94) / image.naturalHeight, 1);
  state.zoom.scale = state.zoom.baseScale; state.zoom.x = 0; state.zoom.y = 0;
  applyZoom();
}

function applyZoom() {
  const { x, y, scale } = state.zoom;
  elements.zoomImage.style.transform = `translate(-50%, -50%) translate(${x}px, ${y}px) scale(${scale})`;
}

function openPreview(record = state.currentRecord || state.records[0]) {
  if (!record?.imageUrl) return;
  elements.zoomImage.src = record.imageUrl;
  elements.imageModal.classList.add('open');
  if (elements.zoomImage.complete) resetZoom();
}

function closePreview() { elements.imageModal.classList.remove('open'); }

function hydrateComposer(record) {
  state.selectedModel = record.model;
  ensureOptions(record.model);
  state.options[record.model] = { ...modelDefaults(record.model), ...record.options };
  elements.modelSelect.value = record.model;
  elements.prompt.value = record.prompt;
  elements.wordCount.textContent = `${record.prompt.length} / 4,000`;
  state.currentRecord = record;
  renderParameters(); renderResult();
}

function useImageData(file, kind) {
  if (!file?.data) return;
  const preview = kind === 'mask' ? elements.maskPreview : elements.referencePreview;
  preview.innerHTML = '';
  const image = document.createElement('img'); image.src = file.data; image.alt = kind === 'mask' ? '已选择的编辑遮罩' : '已选择的参考图'; preview.append(image);
  if (kind === 'mask') {
    state.maskData = file.data;
    elements.maskStatus.textContent = file.name;
    element('choose-mask').textContent = '更换遮罩';
  } else {
    state.referenceData = file.data;
    elements.referenceStatus.textContent = file.name;
    element('choose-reference').textContent = '更换图片';
    renderParameters();
  }
}

async function chooseImage(kind) {
  try {
    const file = await window.pardx.chooseImage(kind);
    if (!file?.canceled) useImageData(file, kind);
  } catch (error) { notify(error.message || '无法读取所选图片。'); }
}

function customCanvasSize() {
  const width = Number(ensureOptions(state.selectedModel).customWidth);
  const height = Number(ensureOptions(state.selectedModel).customHeight);
  if (!Number.isInteger(width) || !Number.isInteger(height) || width > 3840 || height > 3840 || width % 16 || height % 16 || Math.max(width, height) / Math.min(width, height) > 3 || width * height < 655360 || width * height > 8294400) {
    notify('自定义画布需为 16 的倍数，边长不超过 3840，比例不超过 3:1。');
    return null;
  }
  return `${width}x${height}`;
}

async function startGeneration() {
  const prompt = elements.prompt.value.trim();
  if (!state.connection.configured) { setView('settings'); notify('请先保存 API 连接，再开始生成。'); return; }
  if (!prompt) { elements.prompt.focus(); notify('先写下你想生成的画面。'); return; }
  const options = { ...ensureOptions(state.selectedModel) };
  if (activeModelConfig().family === 'gpt' && options.useCustomSize) {
    const size = customCanvasSize();
    if (!size) return;
    options.size = size;
  }
  try {
    const job = await window.pardx.startJob({ model: state.selectedModel, prompt, options, referenceData: state.referenceData, maskData: state.maskData });
    state.jobs.push(job); renderTasks(); renderResult(); notify('已加入独立任务队列；可以立即开始下一张。');
  } catch (error) { notify(error.message || '无法创建任务。'); }
}

async function saveConnection() {
  elements.formStatus.classList.remove('error'); elements.formStatus.textContent = '正在保存…';
  try {
    state.connection = await window.pardx.saveConnection({ endpoint: elements.endpoint.value, apiKey: elements.apiKey.value });
    elements.apiKey.value = '';
    elements.apiKey.placeholder = '已安全保存；如需更新，请重新输入';
    elements.formStatus.textContent = '已加密保存到本机。'; renderConnection(); notify('本地连接已保存。');
  } catch (error) { elements.formStatus.classList.add('error'); elements.formStatus.textContent = error.message || '保存失败。'; }
}

async function testConnection() {
  elements.formStatus.classList.remove('error'); elements.formStatus.textContent = '正在测试连接…';
  try {
    const result = await window.pardx.testConnection({ endpoint: elements.endpoint.value, apiKey: elements.apiKey.value });
    elements.formStatus.textContent = result.message;
  } catch (error) { elements.formStatus.classList.add('error'); elements.formStatus.textContent = error.message || '连接失败。'; }
}

function listenForEvents() {
  document.querySelectorAll('[data-view]').forEach((button) => button.addEventListener('click', () => setView(button.dataset.view)));
  elements.modelSelect.addEventListener('change', () => { state.selectedModel = elements.modelSelect.value; ensureOptions(state.selectedModel); renderParameters(); });
  elements.prompt.addEventListener('input', () => { elements.wordCount.textContent = `${elements.prompt.value.length} / 4,000`; });
  document.querySelectorAll('[data-suggestion]').forEach((button) => button.addEventListener('click', () => { elements.prompt.value = elements.prompt.value ? `${elements.prompt.value}，${button.dataset.suggestion}` : button.dataset.suggestion; elements.prompt.dispatchEvent(new Event('input')); elements.prompt.focus(); }));
  elements.parameterPanel.addEventListener('click', (event) => {
    const target = event.target.closest('[data-option]'); if (!target) return;
    const options = ensureOptions(state.selectedModel);
    options[target.dataset.option] = target.dataset.value;
    if (target.dataset.option === 'size') options.useCustomSize = false;
    renderParameters();
  });
  elements.parameterPanel.addEventListener('click', (event) => {
    const target = event.target.closest('[data-custom-size]'); if (!target) return;
    const size = customCanvasSize();
    if (!size) return;
    const options = ensureOptions(state.selectedModel); options.size = size; options.useCustomSize = true; renderParameters();
  });
  elements.parameterPanel.addEventListener('input', (event) => {
    const target = event.target.closest('[data-number-option]'); if (!target) return;
    ensureOptions(state.selectedModel)[target.dataset.numberOption] = target.value;
  });
  element('choose-reference').addEventListener('click', () => chooseImage('reference'));
  element('choose-mask').addEventListener('click', () => chooseImage('mask'));
  element('generate-button').addEventListener('click', startGeneration);
  element('open-tasks').addEventListener('click', openTasks); element('close-tasks').addEventListener('click', closeTasks); elements.drawerMask.addEventListener('click', closeTasks);
  elements.resultStage.addEventListener('click', () => openPreview()); elements.expand.addEventListener('click', () => openPreview());
  elements.download.addEventListener('click', async () => { try { await window.pardx.exportImage(state.currentRecord || state.records[0]); } catch (error) { notify(error.message || '导出失败。'); } });
  elements.historyGrid.addEventListener('click', (event) => {
    const card = event.target.closest('[data-record-id]'); if (!card) return;
    const record = state.records.find((item) => item.id === card.dataset.recordId); if (!record) return;
    hydrateComposer(record); setView('create'); notify('已载入作品设置，可修改后再次生成。');
  });
  element('toggle-key').addEventListener('click', () => { elements.apiKey.type = elements.apiKey.type === 'password' ? 'text' : 'password'; element('toggle-key').textContent = elements.apiKey.type === 'password' ? '显示' : '隐藏'; });
  element('save-connection').addEventListener('click', saveConnection); element('test-connection').addEventListener('click', testConnection);
  element('close-preview').addEventListener('click', closePreview); elements.imageModal.addEventListener('click', (event) => { if (event.target === elements.imageModal) closePreview(); });
  elements.zoomImage.addEventListener('load', resetZoom); elements.zoomCanvas.addEventListener('dblclick', resetZoom);
  elements.zoomCanvas.addEventListener('wheel', (event) => { event.preventDefault(); state.zoom.scale = Math.min(5, Math.max(state.zoom.baseScale * .5, state.zoom.scale * (event.deltaY < 0 ? 1.12 : .89))); applyZoom(); }, { passive: false });
  elements.zoomCanvas.addEventListener('pointerdown', (event) => { dragOrigin = { x: event.clientX - state.zoom.x, y: event.clientY - state.zoom.y }; elements.zoomCanvas.setPointerCapture(event.pointerId); elements.zoomCanvas.classList.add('dragging'); });
  elements.zoomCanvas.addEventListener('pointermove', (event) => { if (!dragOrigin) return; state.zoom.x = event.clientX - dragOrigin.x; state.zoom.y = event.clientY - dragOrigin.y; applyZoom(); });
  elements.zoomCanvas.addEventListener('pointerup', () => { dragOrigin = null; elements.zoomCanvas.classList.remove('dragging'); });
  document.addEventListener('keydown', (event) => { if (event.key === 'Escape') { closePreview(); closeTasks(); } });
}

async function initialize() {
  try {
    const bootstrap = await window.pardx.getBootstrap();
    state.connection = bootstrap.connection; state.models = bootstrap.models; state.records = bootstrap.records; state.currentRecord = state.records[0] || null;
    state.models.forEach((model) => ensureOptions(model.id));
    renderModelSelect(); renderAll(); listenForEvents();
    window.pardx.onJobsChanged((jobs) => {
      state.jobs = jobs;
      const completed = jobs.filter((job) => job.state === 'completed' && job.result && !state.records.some((record) => record.id === job.result.id));
      if (completed.length) { completed.forEach((job) => state.records.unshift(job.result)); state.currentRecord = completed.at(-1).result; renderResult(); renderHistory(); notify('图片已生成，并归档到本地作品库。'); }
      renderTasks(); renderResult();
    });
  } catch (error) {
    notify(`应用初始化失败：${error.message || '未知错误'}`);
  }
}

initialize();
