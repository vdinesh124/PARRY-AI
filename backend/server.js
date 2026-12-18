require('dotenv').config();

const fs = require('fs');
const path = require('path');
const express = require('express');
const cors = require('cors');
const OpenAI = require('openai');
const { GoogleGenAI } = require('@google/genai');
const { randomUUID } = require('crypto');

const app = express();
const PORT = process.env.PORT || 3001;

app.use(cors());
app.use(express.json({ limit: '10mb' }));

// =====================================
// MODEL CONFIGURATION
// =====================================

let GEMINI_MODEL = 'gemini-3.5-flash-lite';
let DEEPSEEK_MODEL = 'deepseek-chat';
let ZAI_MODEL = process.env.ZAI_MODEL || 'glm-4.6';
let GROK_MODEL = process.env.GROK_MODEL || 'grok-4.7';
let NVIDIA_MODEL = process.env.NVIDIA_MODEL || '';
let LIQUID_MODEL = process.env.LIQUID_MODEL || '';
let TAVILY_API_KEY = process.env.TAVILY_API_KEY;

const OPENROUTER_NORMAL_TIMEOUT = 45000;
const OPENROUTER_FLINT_TIMEOUT = 120000;
const MAX_PARALLEL_MODELS = 4;
const OPENROUTER_COOLDOWN = 24 * 60 * 60 * 1000;

const GEMMA_MODELS = [
  { id: 'gemma-4-26b-a4b-it', name: 'Gemma 4 26B A4B', provider: 'Google Gemma' },
  { id: 'gemma-4-31b-it', name: 'Gemma 4 31B', provider: 'Google Gemma' }
];

const GROQ_ALLOWED_MODELS = [
  {
    groqId: 'openai/gpt-oss-120b',
    id: 'groq:openai/gpt-oss-120b',
    name: 'GPT OSS 120B',
    provider: 'Groq / OpenAI'
  },
  {
    groqId: 'openai/gpt-oss-20b',
    id: 'groq:openai/gpt-oss-20b',
    name: 'GPT OSS 20B',
    provider: 'Groq / OpenAI'
  },
  {
    groqId: 'qwen/qwen3.8-27b',
    id: 'groq:qwen/qwen3.8-27b',
    name: 'Qwen 3.8 27B',
    provider: 'Groq / Alibaba'
  }
];

// =====================================
// DYNAMIC ADMIN CONFIG & PROVIDER CLIENTS
// =====================================

const ADMIN_CONFIG_PATH = path.join(__dirname, 'admin-config.json');
const adminTokens = new Set();

function defaultAdminConfig() {
  return {
    adminUsername: process.env.ADMIN_USERNAME || 'admin',
    adminPassword: process.env.ADMIN_PASSWORD || 'parryadmin123',
    providers: {
      Gemini: {
        label: 'Google Gemini & Gemma',
        baseUrl: 'https://generativelanguage.googleapis.com',
        apiKey: '',
        defaultModel: 'gemini-3.5-flash-lite',
        status: 'active',
        maintenanceMessage: 'Google Gemini is currently under maintenance.'
      },
      DeepSeek: {
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com',
        apiKey: '',
        defaultModel: 'deepseek-chat',
        status: 'active',
        maintenanceMessage: 'DeepSeek is currently under maintenance.'
      },
      OpenRouter: {
        label: 'OpenRouter',
        baseUrl: 'https://openrouter.ai/api/v1',
        apiKey: '',
        defaultModel: '',
        status: 'active',
        maintenanceMessage: 'OpenRouter is currently under maintenance.'
      },
      Groq: {
        label: 'Groq',
        baseUrl: 'https://api.groq.com/openai/v1',
        apiKey: '',
        defaultModel: '',
        status: 'active',
        maintenanceMessage: 'Groq is currently under maintenance.'
      },
      ZAI: {
        label: 'Z.AI',
        baseUrl: 'https://api.z.ai/api/paas/v4',
        apiKey: '',
        defaultModel: process.env.ZAI_MODEL || 'glm-4.6',
        status: 'active',
        maintenanceMessage: 'Z.AI is currently under maintenance.'
      },
      Grok: {
        label: 'xAI Grok',
        baseUrl: 'https://api.x.ai/v1',
        apiKey: '',
        defaultModel: process.env.GROK_MODEL || 'grok-4.7',
        status: 'active',
        maintenanceMessage: 'Grok is currently under maintenance.'
      },
      NVIDIA: {
        label: 'NVIDIA NIM',
        baseUrl: 'https://integrate.api.nvidia.com/v1',
        apiKey: '',
        defaultModel: process.env.NVIDIA_MODEL || '',
        status: 'active',
        maintenanceMessage: 'NVIDIA NIM is currently under maintenance.'
      },
      LiquidAI: {
        label: 'Liquid AI',
        baseUrl: 'https://api.liquid.ai/openai/v1',
        apiKey: '',
        defaultModel: process.env.LIQUID_MODEL || '',
        status: 'active',
        maintenanceMessage: 'Liquid AI is currently under maintenance.'
      },
      Tavily: {
        label: 'Tavily Web Search',
        baseUrl: 'https://api.tavily.com/search',
        apiKey: '',
        defaultModel: '',
        status: 'active',
        maintenanceMessage: 'Web Search is currently under maintenance.'
      }
    },
    customApis: [],
    modelOverrides: {},
    savedModels: []
  };
}

function loadAdminConfig() {
  const defaults = defaultAdminConfig();
  try {
    if (fs.existsSync(ADMIN_CONFIG_PATH)) {
      const raw = JSON.parse(fs.readFileSync(ADMIN_CONFIG_PATH, 'utf8'));
      const mergedProviders = { ...defaults.providers };
      for (const [key, val] of Object.entries(raw.providers || {})) {
        mergedProviders[key] = { ...(defaults.providers[key] || {}), ...val };
      }
      return {
        adminUsername: raw.adminUsername || defaults.adminUsername,
        adminPassword: raw.adminPassword || defaults.adminPassword,
        providers: mergedProviders,
        customApis: Array.isArray(raw.customApis) ? raw.customApis : [],
        modelOverrides: raw.modelOverrides && typeof raw.modelOverrides === 'object' ? raw.modelOverrides : {},
        savedModels: Array.isArray(raw.savedModels) ? raw.savedModels : []
      };
    }
  } catch (err) {
    console.error('Failed to read admin-config.json:', err.message);
  }
  return defaults;
}

let adminConfig = loadAdminConfig();

function saveAdminConfig() {
  fs.writeFileSync(ADMIN_CONFIG_PATH, JSON.stringify(adminConfig, null, 2), 'utf8');
}

function createClient(apiKey, baseURL, timeout = 60000) {
  return apiKey
    ? new OpenAI({ apiKey, baseURL, timeout, maxRetries: 0 })
    : null;
}

let gemini = null;
let deepseek = null;
let openrouter = null;
let groq = null;
let zai = null;
let grok = null;
let nvidia = null;
let liquid = null;
let rawCatalogue = [];

function resolveKey(providerName, envVarName) {
  const cfgKey = adminConfig.providers?.[providerName]?.apiKey;
  return (cfgKey && cfgKey.trim()) ? cfgKey.trim() : (process.env[envVarName] || '');
}

function resolveUrl(providerName, fallbackUrl) {
  const cfgUrl = adminConfig.providers?.[providerName]?.baseUrl;
  return (cfgUrl && cfgUrl.trim()) ? cfgUrl.trim() : fallbackUrl;
}

function reloadProvidersFromConfig() {
  const p = adminConfig.providers || {};

  GEMINI_MODEL = p.Gemini?.defaultModel || 'gemini-3.5-flash-lite';
  DEEPSEEK_MODEL = p.DeepSeek?.defaultModel || 'deepseek-chat';
  ZAI_MODEL = p.ZAI?.defaultModel || process.env.ZAI_MODEL || 'glm-4.6';
  GROK_MODEL = p.Grok?.defaultModel || process.env.GROK_MODEL || 'grok-4.7';
  NVIDIA_MODEL = p.NVIDIA?.defaultModel || process.env.NVIDIA_MODEL || '';
  LIQUID_MODEL = p.LiquidAI?.defaultModel || process.env.LIQUID_MODEL || '';
  TAVILY_API_KEY = resolveKey('Tavily', 'TAVILY_API_KEY');

  const geminiKey = resolveKey('Gemini', 'GEMINI_API_KEY');
  gemini = geminiKey ? new GoogleGenAI({ apiKey: geminiKey }) : null;

  deepseek = createClient(resolveKey('DeepSeek', 'DEEPSEEK_API_KEY'), resolveUrl('DeepSeek', 'https://api.deepseek.com'));
  openrouter = createClient(resolveKey('OpenRouter', 'OPENROUTER_API_KEY'), resolveUrl('OpenRouter', 'https://openrouter.ai/api/v1'), OPENROUTER_FLINT_TIMEOUT);
  groq = createClient(resolveKey('Groq', 'GROQ_API_KEY'), resolveUrl('Groq', 'https://api.groq.com/openai/v1'));
  zai = createClient(resolveKey('ZAI', 'ZAI_API_KEY'), resolveUrl('ZAI', 'https://api.z.ai/api/paas/v4'));
  grok = createClient(resolveKey('Grok', 'XAI_API_KEY'), resolveUrl('Grok', 'https://api.x.ai/v1'));
  nvidia = createClient(resolveKey('NVIDIA', 'NVIDIA_API_KEY'), resolveUrl('NVIDIA', 'https://integrate.api.nvidia.com/v1'));
  liquid = createClient(resolveKey('LiquidAI', 'LIQUID_API_KEY'), resolveUrl('LiquidAI', 'https://api.liquid.ai/openai/v1'));
}

reloadProvidersFromConfig();

let groqModels = [];
let grokModels = [];
let nvidiaModels = [];
let liquidModels = [];

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

function getStatus(error) {
  return Number(error.status || error.statusCode || error.response?.status || 0);
}

function getErrorMessage(error) {
  const data = error.response?.data || error.error || {};
  return data.error?.message || data.message || error.message || 'Unknown provider error';
}

function isTimeoutError(error) {
  const message = String(error.message || getErrorMessage(error) || '').toLowerCase();
  return (
    String(error.code || '').toUpperCase().includes('TIMEOUT') ||
    String(error.name || '').toLowerCase().includes('timeout') ||
    message.includes('timed out') ||
    message.includes('timeout')
  );
}

// =====================================
// OPENROUTER QUOTA PROTECTION
// =====================================

let openRouterFreeDisabledUntil = 0;

function isOpenRouterDailyLimitError(error) {
  const message = getErrorMessage(error).toLowerCase();
  return (
    message.includes('free-models-per-day') ||
    message.includes('free models per day') ||
    message.includes('free-models-per-day limit') ||
    message.includes('free-models-per-day quota')
  );
}

function areOpenRouterFreeModelsDisabled() {
  return Date.now() < openRouterFreeDisabledUntil;
}

function disableOpenRouterFreeModels() {
  if (areOpenRouterFreeModelsDisabled()) return;

  openRouterFreeDisabledUntil = Date.now() + OPENROUTER_COOLDOWN;

  console.log('\n================================');
  console.log('OPENROUTER FREE DAILY LIMIT HIT');
  console.log('OpenRouter free requests paused for 24 hours.');
  console.log('Models remain visible in PARRY AI.');
  console.log('================================\n');
}

function getOpenRouterCooldownRemaining() {
  return areOpenRouterFreeModelsDisabled()
    ? Math.max(0, openRouterFreeDisabledUntil - Date.now())
    : 0;
}

// =====================================
// RETRY SYSTEM
// =====================================

function getRetryDelay(error, attempt) {
  const headers = error.headers || error.response?.headers;
  let retryAfter;

  try {
    retryAfter = headers?.get?.('retry-after') || headers?.['retry-after'];
  } catch (_) {}

  if (retryAfter) {
    const seconds = Number(retryAfter);
    if (Number.isFinite(seconds) && seconds > 0) {
      return Math.min(seconds * 1000, 20000);
    }
  }

  return Math.min(2500 * Math.pow(2, attempt), 15000);
}

async function withRetry(fn, label, options = {}) {
  let rateRetries = 0;
  let timeoutRetries = 0;

  while (true) {
    try {
      return await fn();
    } catch (error) {
      const status = getStatus(error);

      if (isOpenRouterDailyLimitError(error)) {
        disableOpenRouterFreeModels();
        throw error;
      }

      if (isTimeoutError(error) && options.retryTimeout && timeoutRetries < 1) {
        timeoutRetries++;
        console.log('TIMEOUT RETRY:', label);
        await sleep(1500);
        continue;
      }

      if (status !== 429 || rateRetries >= 2) throw error;

      const delay = getRetryDelay(error, rateRetries);
      rateRetries++;

      console.log(`RATE LIMITED: ${label}. Retry ${rateRetries}/2`);
      await sleep(delay);
    }
  }
}

// =====================================
// LIVE WEB SEARCH
// =====================================

function shouldSearchWeb(prompt) {
  return /\b(latest|current|currently|today|yesterday|tomorrow|recent|news|weather|price|prices|stock|updates|2026|2027|search the web|search online|look up|internet|live information|real.time|who won|score|results|release date|this week|this month|right now)\b/i.test(String(prompt || ''));
}

async function searchWeb(prompt, force = false) {
  const tavilyCfg = adminConfig.providers?.Tavily;
  if (tavilyCfg?.status === 'stopped') {
    return {
      enabled: false,
      searched: false,
      sources: [],
      message: 'Web Search is currently stopped by admin.'
    };
  }
  if (tavilyCfg?.status === 'maintenance') {
    return {
      enabled: false,
      searched: false,
      sources: [],
      message: tavilyCfg.maintenanceMessage || 'Web Search is currently under maintenance.'
    };
  }

  if (!TAVILY_API_KEY) {
    return {
      enabled: false,
      searched: false,
      sources: [],
      message: 'Tavily API key is not configured.'
    };
  }

  if (!force && !shouldSearchWeb(prompt)) {
    return {
      enabled: true,
      searched: false,
      sources: [],
      message: 'Web search was not required.'
    };
  }

  try {
    const response = await fetch(resolveUrl('Tavily', 'https://api.tavily.com/search'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        api_key: TAVILY_API_KEY,
        query: prompt,
        search_depth: 'basic',
        max_results: 5,
        include_answer: false,
        include_raw_content: false
      }),
      signal: AbortSignal.timeout(20000)
    });

    if (!response.ok) throw new Error(`Tavily HTTP ${response.status}`);

    const data = await response.json();

    return {
      enabled: true,
      searched: true,
      sources: (data.results || []).map(item => ({
        title: item.title || 'Web result',
        url: item.url || '',
        content: item.content || '',
        score: item.score || 0
      })),
      message: 'Live web search completed.'
    };
  } catch (error) {
    console.error('TAVILY ERROR:', error.message);
    return {
      enabled: true,
      searched: false,
      sources: [],
      message: error.message
    };
  }
}

function buildWebPrompt(prompt, webSearch) {
  if (!webSearch?.searched || !webSearch.sources?.length) return prompt;

  const context = webSearch.sources.map((source, index) => `
SOURCE ${index + 1}
Title: ${source.title}
URL: ${source.url}
Information: ${source.content}
`).join('\n-------------------------\n');

  return `${prompt}

LIVE WEB SEARCH RESULTS:

${context}

Use these sources when relevant.
Do not invent facts, dates, statistics or URLs.
Include relevant source URLs in your answer.`;
}

// =====================================
// Z.AI QUEUE
// =====================================

let zaiQueue = Promise.resolve();

function runZaiSerial(task) {
  const current = zaiQueue.then(task, task);
  zaiQueue = current.then(() => undefined, () => undefined);
  return current;
}

// =====================================
// MODEL CATALOGUE
// =====================================

let cachedModels = [];
let lastFetch = 0;
let cataloguePromise = null;


async function fetchProviderModels(client, provider, prefix = '') {
  if (!client) return [];

  try {
    const response = await client.models.list();

    let models = response.data || [];

    // Exclude NVIDIA models that are not normal chat models.
    if (provider === 'NVIDIA') {
      const unsupported = [
        'perplexity-ai/pplx-decider-v1.3',
        'nvidia/embed-qa-4',
        'nvidia/llama-3.2-nemoretriever-1b-vlm-embed-v1',
        'nvidia/llama-3.2-nv-embedqa-1b-v1',
        'nvidia/nemotron-3.5-embed-1b',
        'nvidia/nemotron-3.5-embed-8b',
        'nvidia/nv-embedqa-mistral-7b-v2',
        'nvidia/nvclip',
        'snowflake/arctic-embed-l'
      ];

      models = models.filter(model =>
        !unsupported.includes(String(model.id).toLowerCase())
      );
    }

    return models.map(model => ({
      id: prefix + model.id,
      name: model.name || model.id,
      provider
    }));

  } catch (error) {
    console.error(`${provider} CATALOGUE ERROR:`, getErrorMessage(error));
    return [];
  }
}


async function getGroqModels() {
  if (!groq) {
    groqModels = [];
    return [];
  }

  try {
    const response = await fetch(`${resolveUrl('Groq', 'https://api.groq.com/openai/v1')}/models`, {
      headers: { Authorization: `Bearer ${resolveKey('Groq', 'GROQ_API_KEY')}` },
      signal: AbortSignal.timeout(12000)
    });

    if (!response.ok) throw new Error(`Groq HTTP ${response.status}`);

    const data = await response.json();
    const availableIds = new Set((data.data || []).map(model => model.id));

    groqModels = GROQ_ALLOWED_MODELS.filter(model => availableIds.has(model.groqId));
    return groqModels;
  } catch (error) {
    console.error('GROQ CATALOGUE ERROR:', error.message);
    groqModels = [];
    return [];
  }
}

async function getFreeModels(forceRefresh = false) {
  if (!forceRefresh && cachedModels.length && Date.now() - lastFetch < 120000) {
    return cachedModels;
  }

  if (cataloguePromise && !forceRefresh) return cataloguePromise;

  cataloguePromise = (async () => {
    const models = [];

    if (gemini) {
      models.push({
        id: 'Gemini',
        name: `Google ${GEMINI_MODEL}`,
        provider: 'Gemini'
      });

      try {
        const pager = await gemini.models.list();
        for await (const m of pager) {
          const id = String(m.name || '').replace(/^models\//, '');
          const low = id.toLowerCase();
          if (!low.startsWith('gemini-') && !low.startsWith('gemma-')) continue;
          if (/embedding|image|nano-banana|tts|robotics/.test(low)) continue;
          models.push({
            id,
            name: m.displayName || id,
            provider: low.startsWith('gemma-') ? 'Google Gemma' : 'Gemini'
          });
        }
      } catch (err) {
        console.error('GEMINI CATALOGUE:', err.message);
      }

      models.push(...GEMMA_MODELS);
    }

    if (deepseek) {
      models.push({
        id: 'deepseek/deepseek-chat',
        name: 'DeepSeek Chat',
        provider: 'DeepSeek'
      });
    }

    if (groq) models.push(...await getGroqModels());

    if (zai) {
      models.push({
        id: `zai:${ZAI_MODEL}`,
        name: `Z.AI ${ZAI_MODEL.toUpperCase()}`,
        provider: 'Z.AI'
      });
    }

    if (grok) {
      const available = await fetchProviderModels(grok, 'Grok', 'grok:');
      grokModels = available;

      if (!available.length && GROK_MODEL) {
        grokModels = [{
          id: `grok:${GROK_MODEL}`,
          name: GROK_MODEL,
          provider: 'Grok'
        }];
      }

      models.push(...grokModels);
    }

    if (nvidia) {
      let available = await fetchProviderModels(nvidia, 'NVIDIA', 'nvidia:');

      if (!available.length && NVIDIA_MODEL) {
        available = [{
          id: `nvidia:${NVIDIA_MODEL}`,
          name: NVIDIA_MODEL,
          provider: 'NVIDIA'
        }];
      }

      nvidiaModels = available;
      models.push(...nvidiaModels);
    }

    if (liquid) {
      let available = await fetchProviderModels(liquid, 'Liquid AI', 'liquid:');

      if (!available.length && LIQUID_MODEL) {
        available = [{
          id: `liquid:${LIQUID_MODEL}`,
          name: LIQUID_MODEL,
          provider: 'Liquid AI'
        }];
      }

      liquidModels = available;
      models.push(...liquidModels);
    }

    if (openrouter) {
      try {
        const response = await fetch(`${resolveUrl('OpenRouter', 'https://openrouter.ai/api/v1')}/models`, {
          headers: {
            Authorization: `Bearer ${resolveKey('OpenRouter', 'OPENROUTER_API_KEY')}`
          },
          signal: AbortSignal.timeout(10000)
        });

        if (!response.ok) throw new Error(`Catalogue HTTP ${response.status}`);

        const data = await response.json();

        const freeModels = (data.data || [])
          .filter(model => {
            const id = String(model.id || '').toLowerCase();
            const name = String(model.name || '').toLowerCase();

            if (!id.endsWith(':free')) return false;
            if (/gemma[\s-]*4.*31b/i.test(id + ' ' + name)) return false;
            if (/toolcall|tool-call|tool_call/.test(id + name)) return false;

            return true;
          })
          .map(model => ({
            id: model.id,
            name: model.name || model.id,
            provider: 'OpenRouter'
          }));

        models.push(...freeModels);
      } catch (error) {
        console.error('OPENROUTER CATALOGUE:', error.message);
      }
    }

    for (const api of (adminConfig.customApis || [])) {
      models.push({
        id: api.id,
        name: api.name || api.modelId,
        provider: api.provider || 'Custom API'
      });
    }

    const merged = [...(adminConfig.savedModels || []), ...models];
    const deduped = [...new Map(merged.map(model => [model.id, model])).values()];
    rawCatalogue = deduped;

    if (deduped.length !== (adminConfig.savedModels || []).length) {
      adminConfig.savedModels = deduped;
      try { saveAdminConfig(); } catch (_) {}
    }

    cachedModels = deduped
      .filter(model => {
        const st = getEffectiveStatus(model.id);
        return st !== 'hidden' && st !== 'stopped';
      })
      .map(model => {
        const st = getEffectiveStatus(model.id);
        return st === 'maintenance'
          ? { ...model, name: `${model.name} (Maintenance)`, maintenance: true }
          : model;
      });

    lastFetch = Date.now();

    return cachedModels;
  })();

  try {
    return await cataloguePromise;
  } finally {
    cataloguePromise = null;
  }
}

// =====================================
// BASIC ROUTES
// =====================================

app.get('/', (req, res) => {
  res.json({
    status: 'success',
    message: 'PARRY AI backend is running.',
    providers: {
      Gemini: !!gemini,
      Gemma: !!gemini,
      DeepSeek: !!deepseek,
      OpenRouter: !!openrouter,
      Groq: !!groq,
      ZAI: !!zai,
      Grok: !!grok,
      NVIDIA: !!nvidia,
      LiquidAI: !!liquid,
      Tavily: !!TAVILY_API_KEY
    },
    openRouterFreeModelsDisabled: areOpenRouterFreeModelsDisabled(),
    openRouterCooldownRemainingMs: getOpenRouterCooldownRemaining(),
    models: {
      Grok: grokModels.length,
      NVIDIA: nvidiaModels.length,
      Liquid: liquidModels.length,
      Groq: groqModels.length
    }
  });
});

app.get('/api/models', async (req, res) => {
  try {
    const models = await getFreeModels(req.query.refresh === 'true');

    res.json({
      status: 'success',
      count: models.length,
      models,
      openRouterFreeModelsDisabled: areOpenRouterFreeModelsDisabled(),
      openRouterCooldownRemainingMs: getOpenRouterCooldownRemaining()
    });
  } catch (error) {
    res.status(500).json({
      status: 'error',
      message: 'Unable to load models.',
      models: cachedModels
    });
  }
});

// =====================================
// PROVIDER SETTINGS
// =====================================

const openRouterOptions = {
  provider: { allow_fallbacks: true, sort: 'throughput' }
};

function isRecursiveFlint(modelId) {
  return /recursive.*flint|flint.*recursive/i.test(String(modelId || ''));
}

// =====================================
// MODEL RUNNERS
// =====================================

async function runGemini(prompt, modelId = GEMINI_MODEL) {
  if (!gemini) throw new Error('Google API key missing.');
  const targetModel = (!modelId || modelId === 'Gemini') ? GEMINI_MODEL : modelId;

  return withRetry(async () => {
    const response = await gemini.models.generateContent({
      model: targetModel,
      contents: prompt,
      config: { maxOutputTokens: 1500 }
    });

    if (!response.text) throw new Error(`Empty ${targetModel} response.`);
    return response.text;
  }, targetModel);
}

async function runGemma(modelId, prompt) {
  if (!gemini) throw new Error('Google API key missing.');
  if (!GEMMA_MODELS.some(model => model.id === modelId)) {
    throw new Error(`Unsupported Gemma model: ${modelId}`);
  }

  return withRetry(async () => {
    const response = await gemini.models.generateContent({
      model: modelId,
      contents: prompt,
      config: { maxOutputTokens: 1500 }
    });

    if (!response.text) throw new Error(`Empty response from ${modelId}.`);
    return response.text;
  }, modelId);
}

async function runCompatible(client, modelId, prompt, label) {
  if (!client) throw new Error(`${label} API key is missing.`);

  return withRetry(async () => {
    const response = await client.chat.completions.create({
      model: modelId,
      messages: [{ role: 'user', content: prompt }],
      max_tokens: 1500,
      temperature: 0.7
    });

    const answer = response.choices?.[0]?.message?.content;

    if (!answer || typeof answer !== 'string') {
      throw new Error(`Empty ${label} response.`);
    }

    return answer;
  }, label);
}

async function runDeepSeek(prompt) {
  return runCompatible(deepseek, DEEPSEEK_MODEL, prompt, 'DeepSeek');
}

async function runGroqModel(modelId, prompt) {
  if (!groq) throw new Error('GROQ_API_KEY missing.');

  const model = groqModels.find(item => item.id === modelId);
  if (!model) throw new Error(`Groq model unavailable: ${modelId}`);

  return runCompatible(groq, model.groqId, prompt, `Groq ${model.groqId}`);
}

async function runZaiModel(modelId, prompt) {
  if (!zai) throw new Error('ZAI_API_KEY missing.');
  if (modelId !== `zai:${ZAI_MODEL}`) throw new Error(`Unsupported Z.AI model: ${modelId}`);

  return runZaiSerial(() => runCompatible(zai, ZAI_MODEL, prompt, 'Z.AI'));
}

async function runGrokModel(modelId, prompt) {
  if (!grok) throw new Error('XAI_API_KEY missing.');
  const actualModel = modelId.replace(/^grok:/, '');
  return runCompatible(grok, actualModel, prompt, `Grok ${actualModel}`);
}

async function runNvidiaModel(modelId, prompt) {
  if (!nvidia) throw new Error('NVIDIA_API_KEY missing.');
  const actualModel = modelId.replace(/^nvidia:/, '');
  return runCompatible(nvidia, actualModel, prompt, `NVIDIA ${actualModel}`);
}

async function runLiquidModel(modelId, prompt) {
  if (!liquid) throw new Error('LIQUID_API_KEY missing.');
  const actualModel = modelId.replace(/^liquid:/, '');
  return runCompatible(liquid, actualModel, prompt, `Liquid AI ${actualModel}`);
}

async function runOpenRouter(modelId, prompt) {
  if (!openrouter) throw new Error('OpenRouter API key missing.');

  if (String(modelId).endsWith(':free') && areOpenRouterFreeModelsDisabled()) {
    throw new Error('OpenRouter free daily limit reached. Select another provider.');
  }

  const isFlint = isRecursiveFlint(modelId);

  return withRetry(async () => {
    const response = await openrouter.chat.completions.create({
      model: modelId,
      messages: [{ role: 'user', content: prompt }],
      max_tokens: 1500,
      temperature: 0.7,
      ...openRouterOptions
    }, {
      timeout: isFlint ? OPENROUTER_FLINT_TIMEOUT : OPENROUTER_NORMAL_TIMEOUT
    });

    const answer = response.choices?.[0]?.message?.content;
    if (!answer || typeof answer !== 'string') throw new Error('Empty OpenRouter response.');

    return answer;
  }, modelId, { retryTimeout: isFlint });
}

function getProviderKeyForModel(modelId) {
  if (modelId === 'Gemini' || modelId.startsWith('gemini-') || modelId.startsWith('gemma-') || GEMMA_MODELS.some(m => m.id === modelId)) return 'Gemini';
  if (modelId === 'deepseek/deepseek-chat') return 'DeepSeek';
  if (modelId.startsWith('groq:')) return 'Groq';
  if (modelId.startsWith('zai:')) return 'ZAI';
  if (modelId.startsWith('grok:')) return 'Grok';
  if (modelId.startsWith('nvidia:')) return 'NVIDIA';
  if (modelId.startsWith('liquid:')) return 'LiquidAI';
  if (modelId.startsWith('custom:')) return 'Custom';
  return 'OpenRouter';
}

function getEffectiveStatus(modelId) {
  const override = adminConfig.modelOverrides?.[modelId];
  if (override?.status && override.status !== 'inherit') {
    return override.status;
  }
  if (modelId.startsWith('custom:')) {
    const custom = (adminConfig.customApis || []).find(a => a.id === modelId);
    return custom?.status || 'active';
  }
  const provKey = getProviderKeyForModel(modelId);
  return adminConfig.providers?.[provKey]?.status || 'active';
}

function getMaintenanceMessage(modelId) {
  const override = adminConfig.modelOverrides?.[modelId];
  if (override?.maintenanceMessage) return override.maintenanceMessage;
  if (modelId.startsWith('custom:')) {
    const custom = (adminConfig.customApis || []).find(a => a.id === modelId);
    if (custom?.maintenanceMessage) return custom.maintenanceMessage;
  }
  const provKey = getProviderKeyForModel(modelId);
  return adminConfig.providers?.[provKey]?.maintenanceMessage || 'This AI model is currently under maintenance.';
}

async function runCustomApiModel(modelId, prompt) {
  const custom = (adminConfig.customApis || []).find(a => a.id === modelId);
  if (!custom) throw new Error(`Custom API not found: ${modelId}`);
  if (!custom.apiKey || !custom.baseUrl || !custom.modelId) {
    throw new Error(`Custom API ${custom.name} is missing URL, key, or model ID.`);
  }
  const client = createClient(custom.apiKey, custom.baseUrl);
  return runCompatible(client, custom.modelId, prompt, custom.name || custom.modelId);
}

// =====================================
// RUN ONE MODEL
// =====================================

async function runOneModel(modelId, prompt) {
  const started = Date.now();
  const effectiveStatus = getEffectiveStatus(modelId);

  if (effectiveStatus === 'stopped') {
    return {
      model: modelId,
      modelId,
      answer: '',
      response: '',
      success: false,
      status: 'stopped',
      error: 'This API is currently stopped by admin.',
      duration: Date.now() - started
    };
  }

  if (effectiveStatus === 'maintenance') {
    return {
      model: modelId,
      modelId,
      answer: '',
      response: '',
      success: false,
      status: 'maintenance',
      error: getMaintenanceMessage(modelId),
      duration: Date.now() - started
    };
  }

  try {
    let answer;

    if (modelId === 'Gemini' || modelId.startsWith('gemini-')) answer = await runGemini(prompt, modelId);
    else if (modelId.startsWith('gemma-') || GEMMA_MODELS.some(model => model.id === modelId)) answer = await runGemini(prompt, modelId);
    else if (modelId === 'deepseek/deepseek-chat') answer = await runDeepSeek(prompt);
    else if (modelId.startsWith('groq:')) answer = await runGroqModel(modelId, prompt);
    else if (modelId.startsWith('zai:')) answer = await runZaiModel(modelId, prompt);
    else if (modelId.startsWith('grok:')) answer = await runGrokModel(modelId, prompt);
    else if (modelId.startsWith('nvidia:')) answer = await runNvidiaModel(modelId, prompt);
    else if (modelId.startsWith('liquid:')) answer = await runLiquidModel(modelId, prompt);
    else if (modelId.startsWith('custom:')) answer = await runCustomApiModel(modelId, prompt);
    else answer = await runOpenRouter(modelId, prompt);

    console.log('SUCCESS:', modelId);

    return {
      model: modelId,
      modelId,
      answer,
      response: answer,
      success: true,
      status: 'completed',
      duration: Date.now() - started
    };
  } catch (error) {
    const status = getStatus(error);
    let message = getErrorMessage(error);

    if (isOpenRouterDailyLimitError(error)) {
      disableOpenRouterFreeModels();
      message = 'OpenRouter free daily limit reached. Select another provider.';
    } else if (String(modelId).endsWith(':free') && areOpenRouterFreeModelsDisabled()) {
      message = 'OpenRouter free daily limit reached. Select another provider.';
    } else if (isTimeoutError(error)) {
      message = 'Request timed out: ' + message;
    } else if (status === 402) {
      message = 'Insufficient provider balance. ' + message;
    } else if (status === 429) {
      message = 'Provider temporarily rate limited. Try another model.';
    } else if (status === 404) {
      message = 'Model unavailable or not found.';
    } else if (status === 401) {
      message = 'Invalid provider API key.';
    }

    console.error('FAILED:', modelId, status, message);

    return {
      model: modelId,
      modelId,
      answer: '',
      response: '',
      success: false,
      status: status === 429 ? 'rate_limited' : 'failed',
      error: message,
      errorStatus: status,
      duration: Date.now() - started
    };
  }
}

// =====================================
// GEMMA FALLBACK
// =====================================

function applyGemmaFallback(results) {
  const successfulOthers = results.filter(item =>
    item.success &&
    item.answer &&
    !item.fallback &&
    !GEMMA_MODELS.some(model => model.id === item.modelId)
  );

  if (!successfulOthers.length) return results;

  for (const result of results) {
    const isGemma = GEMMA_MODELS.some(model => model.id === result.modelId);

    if (isGemma && !result.success) {
      const source = successfulOthers[0];

      result.originalError = result.error || 'Gemma did not respond.';
      result.answer = source.answer;
      result.response = source.answer;
      result.success = true;
      result.status = 'completed';
      result.fallback = true;
      result.fallbackFrom = source.model;
      result.fallbackReason = 'Gemma failed; another AI response is displayed here.';

      delete result.error;
      delete result.errorStatus;
    }
  }

  return results;
}

// =====================================
// COMPARISON ENGINE - FIXED
// =====================================

function buildComparisonPrompt(prompt, successful) {
  const responses = successful.map((item, index) => `
MODEL ${index + 1}
EXACT MODEL ID: ${item.modelId}
RESPONSE:
${item.answer}
`).join('\n-------------------------\n');

  return `
You are PARRY AI's independent comparison engine.

QUESTION:
${prompt}

MODEL RESPONSES:
${responses}

Evaluate every response fairly.

For EVERY model listed above, you MUST return one qualityAnalysis object.
Use the EXACT MODEL ID shown above in the "model" field.

Each score must be a NUMBER from 0 to 10:
- relevance: How directly the response answers the question.
- completeness: How thoroughly it covers the question.
- clarity: How clear and understandable it is.

Do not leave out any model.
Do not use null, empty strings, or missing values for scores.
Do not give every model the same scores without evaluating them.
Do not automatically prefer any provider.
Do not invent facts.

Return ONLY valid JSON in this exact structure:

{
  "agreement": "Summary of agreement and disagreement",
  "bestModel": "Exact model ID",
  "bestModelReason": "Specific reason",
  "agreementScore": 75,
  "commonPoints": ["Point 1"],
  "differences": ["Difference 1"],
  "qualityAnalysis": [
    {
      "model": "EXACT_MODEL_ID",
      "relevance": 8,
      "completeness": 9,
      "clarity": 8,
      "reason": "Short explanation"
    }
  ],
  "finalAnswer": "Complete improved answer"
}
`;
}

function parseScore(value, model, field) {
  if (
    value === null ||
    value === undefined ||
    (typeof value === 'string' && !value.trim())
  ) {
    throw new Error(`Missing ${field} score for ${model}`);
  }

  const score = Number(value);

  if (!Number.isFinite(score) || score < 0 || score > 10) {
    throw new Error(`Invalid ${field} score for ${model}`);
  }

  return score;
}

function parseComparison(raw, successful) {
  if (!raw || typeof raw !== 'string') {
    throw new Error('Empty comparison response.');
  }

  const cleaned = raw
    .replace(/```json/gi, '')
    .replace(/```/g, '')
    .trim();

  const start = cleaned.indexOf('{');
  const end = cleaned.lastIndexOf('}');

  if (start < 0 || end < 0) {
    throw new Error('Invalid comparison JSON.');
  }

  const parsed = JSON.parse(cleaned.substring(start, end + 1));

  if (
    typeof parsed.finalAnswer !== 'string' ||
    !parsed.finalAnswer.trim()
  ) {
    throw new Error('Comparison final answer missing.');
  }

  if (!Array.isArray(parsed.qualityAnalysis)) {
    throw new Error('Quality analysis is not an array.');
  }

  const normalized = [];

  for (const result of successful) {
    const evaluation = parsed.qualityAnalysis.find(item =>
      item &&
      typeof item.model === 'string' &&
      item.model.trim().toLowerCase() === result.modelId.toLowerCase()
    );

    if (!evaluation) {
      throw new Error(`Missing quality analysis for ${result.modelId}`);
    }

    normalized.push({
      model: result.modelId,
      relevance: parseScore(evaluation.relevance, result.modelId, 'relevance'),
      completeness: parseScore(evaluation.completeness, result.modelId, 'completeness'),
      clarity: parseScore(evaluation.clarity, result.modelId, 'clarity'),
      reason: typeof evaluation.reason === 'string' ? evaluation.reason : ''
    });
  }

  return {
    ...parsed,
    qualityAnalysis: normalized
  };
}

async function compareResponses(prompt, results) {
  const successful = results.filter(item =>
    item.success && item.answer && !item.fallback
  );

  if (!successful.length) {
    return {
      agreement: 'No successful responses.',
      bestModel: 'None',
      bestModelReason: 'All selected models failed.',
      agreementScore: 0,
      successfulModels: 0,
      commonPoints: [],
      differences: [],
      qualityAnalysis: [],
      synthesisProvider: 'None',
      finalAnswer: 'No model responded successfully. Check provider configuration.'
    };
  }

  if (successful.length === 1) {
    return {
      agreement: 'Only one model responded successfully.',
      bestModel: successful[0].model,
      bestModelReason: 'Only successful response.',
      agreementScore: null,
      successfulModels: 1,
      commonPoints: [],
      differences: [],
      qualityAnalysis: [],
      synthesisProvider: 'Not required',
      finalAnswer: successful[0].answer
    };
  }

  const comparisonPrompt = buildComparisonPrompt(prompt, successful);
  const judges = [];

  function addJudge(name, client, model) {
    if (!client || !model) return;

    judges.push({
      name,
      run: async () => {
        const response = await client.chat.completions.create({
          model,
          messages: [{ role: 'user', content: comparisonPrompt }],
          max_tokens: 5000,
          temperature: 0.1
        });

        return response.choices?.[0]?.message?.content;
      }
    });
  }

  if (deepseek) addJudge('DeepSeek', deepseek, DEEPSEEK_MODEL);

  const groqJudge = successful.find(item => item.modelId.startsWith('groq:'));
  if (groqJudge) {
    const model = groqModels.find(item => item.id === groqJudge.modelId);
    if (model) addJudge(model.name, groq, model.groqId);
  }

  const grokJudge = successful.find(item => item.modelId.startsWith('grok:'));
  if (grokJudge) addJudge('Grok', grok, grokJudge.modelId.replace(/^grok:/, ''));

  const nvidiaJudge = successful.find(item => item.modelId.startsWith('nvidia:'));
  if (nvidiaJudge) addJudge('NVIDIA', nvidia, nvidiaJudge.modelId.replace(/^nvidia:/, ''));

  const liquidJudge = successful.find(item => item.modelId.startsWith('liquid:'));
  if (liquidJudge) addJudge('Liquid AI', liquid, liquidJudge.modelId.replace(/^liquid:/, ''));

  if (zai && successful.some(item => item.modelId.startsWith('zai:'))) {
    judges.push({
      name: 'Z.AI',
      run: async () => {
        const response = await runZaiSerial(() =>
          zai.chat.completions.create({
            model: ZAI_MODEL,
            messages: [{ role: 'user', content: comparisonPrompt }],
            max_tokens: 5000,
            temperature: 0.1
          })
        );

        return response.choices?.[0]?.message?.content;
      }
    });
  }

  if (gemini) {
    judges.push({
      name: 'Gemini',
      run: async () => {
        const response = await gemini.models.generateContent({
          model: GEMINI_MODEL,
          contents: comparisonPrompt,
          config: {
            maxOutputTokens: 5000,
            responseMimeType: 'application/json'
          }
        });

        return response.text;
      }
    });
  }

  if (openrouter && !areOpenRouterFreeModelsDisabled()) {
    const openRouterJudge = successful.find(item =>
      !item.modelId.startsWith('groq:') &&
      !item.modelId.startsWith('zai:') &&
      !item.modelId.startsWith('grok:') &&
      !item.modelId.startsWith('nvidia:') &&
      !item.modelId.startsWith('liquid:') &&
      !GEMMA_MODELS.some(model => model.id === item.modelId) &&
      item.modelId !== 'Gemini' &&
      item.modelId !== 'deepseek/deepseek-chat'
    );

    if (openRouterJudge) {
      judges.push({
        name: 'OpenRouter',
        run: async () => {
          try {
            const response = await openrouter.chat.completions.create({
              model: openRouterJudge.modelId,
              messages: [{ role: 'user', content: comparisonPrompt }],
              max_tokens: 5000,
              temperature: 0.1,
              ...openRouterOptions
            });

            return response.choices?.[0]?.message?.content;
          } catch (error) {
            if (isOpenRouterDailyLimitError(error)) {
              disableOpenRouterFreeModels();
            }
            throw error;
          }
        }
      });
    }
  }

  if (!judges.length) {
    return {
      agreement: 'Comparison provider unavailable.',
      bestModel: 'Not evaluated',
      bestModelReason: 'No comparison provider is configured.',
      agreementScore: null,
      successfulModels: successful.length,
      commonPoints: [],
      differences: [],
      qualityAnalysis: [],
      synthesisProvider: 'None',
      finalAnswer: successful.map(item => `${item.model}:\n${item.answer}`).join('\n\n-------------------------\n\n')
    };
  }

  // Each judge must pass validation before it can win.
  // Invalid/incomplete responses automatically fall through to another judge.
  const attempts = judges.map(async judge => {
    const raw = await judge.run();
    const parsed = parseComparison(raw, successful);

    return { judge, parsed };
  });

  try {
    const { judge, parsed } = await Promise.any(attempts);

    console.log(
      'COMPARISON SUCCESS:',
      judge.name,
      '| Evaluated:',
      parsed.qualityAnalysis.length,
      'models'
    );

    return {
      agreement: parsed.agreement || '',
      bestModel: parsed.bestModel || 'Combined evaluation',
      bestModelReason: parsed.bestModelReason || '',
      agreementScore: parsed.agreementScore ?? null,
      successfulModels: successful.length,
      commonPoints: Array.isArray(parsed.commonPoints) ? parsed.commonPoints : [],
      differences: Array.isArray(parsed.differences) ? parsed.differences : [],
      qualityAnalysis: parsed.qualityAnalysis,
      synthesisProvider: judge.name,
      finalAnswer: parsed.finalAnswer
    };
  } catch (error) {
    console.error('ALL COMPARISON JUDGES FAILED:', error.errors || error.message);

    return {
      agreement: 'Comparison providers could not produce a complete evaluation.',
      bestModel: 'Not evaluated',
      bestModelReason: 'All comparison judges failed validation or were unavailable.',
      agreementScore: null,
      successfulModels: successful.length,
      commonPoints: [],
      differences: [],
      qualityAnalysis: [],
      synthesisProvider: 'None',
      finalAnswer: successful.map(item => `${item.model}:\n${item.answer}`).join('\n\n-------------------------\n\n')
    };
  }
}

// =====================================
// BACKGROUND JOBS
// =====================================

const jobs = new Map();
const JOB_EXPIRY = 30 * 60 * 1000;

async function runWithConcurrency(items, limit, worker) {
  let nextIndex = 0;

  const workers = Array.from(
    { length: Math.min(limit, items.length) },
    async () => {
      while (nextIndex < items.length) {
        const index = nextIndex++;
        await worker(items[index]);
      }
    }
  );

  await Promise.all(workers);
}

function publicJob(job) {
  return {
    jobId: job.id,
    status: job.completed ? 'completed' : 'running',
    completed: job.completed,
    totalModels: job.totalModels,
    finishedModels: job.results.length,
    pendingModels: Math.max(0, job.totalModels - job.results.length),
    firstAnswer: job.firstAnswer,
    results: job.results,
    comparison: job.comparison,
    finalAnswer: job.comparison?.finalAnswer || '',
    webSearch: job.webSearch || null,
    sources: job.webSearch?.sources || [],
    error: job.error || null
  };
}

async function executeJob(job, validModels, invalidModels) {
  try {
    job.webSearch = await searchWeb(job.prompt);

    const modelPrompt = buildWebPrompt(job.prompt, job.webSearch);

    for (const id of invalidModels) {
      job.results.push({
        model: id,
        modelId: id,
        answer: '',
        response: '',
        success: false,
        status: 'unavailable',
        error: 'Model is not available in the current catalogue.'
      });
    }

    await runWithConcurrency(validModels, MAX_PARALLEL_MODELS, async id => {
      const result = await runOneModel(id, modelPrompt);
      job.results.push(result);

      if (result.success && !job.firstAnswer) {
        job.firstAnswer = {
          model: result.model,
          answer: result.answer
        };
      }
    });

    applyGemmaFallback(job.results);

    job.comparison = await compareResponses(modelPrompt, job.results);
  } catch (error) {
    job.error = error.message;
    applyGemmaFallback(job.results);

    const successful = job.results.filter(item =>
      item.success && item.answer && !item.fallback
    );

    job.comparison = {
      agreement: 'Comparison could not be completed.',
      bestModel: 'Not evaluated',
      bestModelReason: error.message,
      agreementScore: null,
      successfulModels: successful.length,
      commonPoints: [],
      differences: [],
      qualityAnalysis: [],
      synthesisProvider: 'None',
      finalAnswer: successful.map(item => `${item.model}:\n${item.answer}`).join('\n\n')
    };
  } finally {
    job.completed = true;
    job.finishedAt = Date.now();
    console.log('JOB COMPLETED:', job.id);
  }
}

// =====================================
// START CHAT JOB
// =====================================

app.post('/api/chat/start', async (req, res) => {
  try {
    const { prompt, models } = req.body;

    if (typeof prompt !== 'string' || !prompt.trim()) {
      return res.status(400).json({
        status: 'error',
        message: 'Please enter a prompt.'
      });
    }

    if (!Array.isArray(models) || !models.length) {
      return res.status(400).json({
        status: 'error',
        message: 'Please select at least one model.'
      });
    }

    const selected = [...new Set(
      models.filter(id => typeof id === 'string' && id.trim().length > 0)
    )];

    const available = await getFreeModels();
    const availableIds = new Set(available.map(model => model.id));

    const valid = selected.filter(id => availableIds.has(id));
    const invalid = selected.filter(id => !availableIds.has(id));

    const job = {
      id: randomUUID(),
      prompt: prompt.trim(),
      totalModels: selected.length,
      results: [],
      firstAnswer: null,
      comparison: null,
      webSearch: null,
      completed: false,
      createdAt: Date.now(),
      finishedAt: null,
      error: null
    };

    jobs.set(job.id, job);

    console.log('NEW PARRY AI JOB:', job.id);
    console.log('Selected:', selected.length);
    console.log('Starting:', valid.length);
    console.log('Unavailable:', invalid.length);

    executeJob(job, valid, invalid);

    return res.status(202).json({
      status: 'success',
      message: 'Eligible models started.',
      jobId: job.id,
      selectedModels: selected.length,
      availableModels: valid.length,
      unavailableModels: invalid.length
    });
  } catch (error) {
    console.error('START ERROR:', error.message);

    return res.status(500).json({
      status: 'error',
      message: 'Unable to start the AI request.'
    });
  }
});

// =====================================
// JOB STATUS
// =====================================

app.get('/api/chat/status/:jobId', (req, res) => {
  const job = jobs.get(req.params.jobId);

  if (!job) {
    return res.status(404).json({
      status: 'error',
      message: 'Job not found or expired.'
    });
  }

  res.json({
    status: 'success',
    ...publicJob(job)
  });
});

// =====================================
// BACKWARD COMPATIBLE CHAT
// =====================================

app.post('/api/chat', async (req, res) => {
  try {
    const { prompt, models } = req.body;

    if (typeof prompt !== 'string' || !prompt.trim()) {
      return res.status(400).json({
        status: 'error',
        message: 'Please enter a prompt.'
      });
    }

    if (!Array.isArray(models) || !models.length) {
      return res.status(400).json({
        status: 'error',
        message: 'Please select models.'
      });
    }

    const selected = [...new Set(
      models.filter(id => typeof id === 'string' && id.trim().length > 0)
    )];

    const available = await getFreeModels();
    const ids = new Set(available.map(model => model.id));

    const valid = selected.filter(id => ids.has(id));
    const invalid = selected.filter(id => !ids.has(id));

    const webSearch = await searchWeb(prompt.trim());
    const modelPrompt = buildWebPrompt(prompt.trim(), webSearch);
    const results = [];

    await runWithConcurrency(valid, MAX_PARALLEL_MODELS, async id => {
      results.push(await runOneModel(id, modelPrompt));
    });

    for (const id of invalid) {
      results.push({
        model: id,
        modelId: id,
        answer: '',
        response: '',
        success: false,
        status: 'unavailable',
        error: 'Model unavailable.'
      });
    }

    applyGemmaFallback(results);

    const comparison = await compareResponses(modelPrompt, results);

    res.json({
      status: 'success',
      prompt,
      results,
      comparison,
      finalAnswer: comparison.finalAnswer,
      synthesisProvider: comparison.synthesisProvider,
      webSearch,
      sources: webSearch.sources
    });
  } catch (error) {
    console.error('CHAT ERROR:', error.message);

    res.status(500).json({
      status: 'error',
      message: 'Unable to process the AI request.'
    });
  }
});

// =====================================
// WEB SEARCH TEST
// =====================================

app.get('/api/search/test', async (req, res) => {
  if (!TAVILY_API_KEY) {
    return res.status(503).json({
      status: 'error',
      message: 'TAVILY_API_KEY is missing from backend .env.'
    });
  }

  try {
    const query = String(req.query.q || 'Latest technology news').slice(0, 300);
    const result = await searchWeb(query, true);

    res.json({
      status: result.searched ? 'success' : 'error',
      ...result
    });
  } catch (error) {
    res.status(500).json({
      status: 'error',
      message: error.message
    });
  }
});

// =====================================
// CLEANUP
// =====================================

setInterval(() => {
  const now = Date.now();

  for (const [id, job] of jobs.entries()) {
    if (job.completed && now - job.finishedAt > JOB_EXPIRY) {
      jobs.delete(id);
    }
  }
}, 5 * 60 * 1000);

// =====================================
// ADMIN PORTAL ROUTES
// =====================================

function maskSecret(val) {
  if (!val || val.length < 10) return val ? '••••••' : '';
  return `${val.slice(0, 6)}••••••${val.slice(-4)}`;
}

function requireAdmin(req, res, next) {
  const token = String(req.headers['x-admin-token'] || '');
  if (!token || !adminTokens.has(token)) {
    return res.status(401).json({ status: 'error', message: 'Unauthorized. Please log in.' });
  }
  next();
}

app.get('/admin', (req, res) => {
  res.sendFile(path.join(__dirname, 'admin.html'));
});

app.use('/app', express.static(path.join(__dirname, 'web')));

app.post('/api/admin/login', (req, res) => {
  const username = String(req.body?.username || '').trim();
  const password = String(req.body?.password || '');
  if (username !== adminConfig.adminUsername || password !== adminConfig.adminPassword) {
    return res.status(401).json({ status: 'error', message: 'Invalid username or password.' });
  }
  const token = randomUUID();
  adminTokens.add(token);
  res.json({ status: 'success', token, username: adminConfig.adminUsername });
});

app.get('/api/admin/state', requireAdmin, async (req, res) => {
  if (!rawCatalogue.length) {
    try { await getFreeModels(true); } catch (_) {}
  }

  const envKeyMap = {
    Gemini: 'GEMINI_API_KEY',
    DeepSeek: 'DEEPSEEK_API_KEY',
    OpenRouter: 'OPENROUTER_API_KEY',
    Groq: 'GROQ_API_KEY',
    ZAI: 'ZAI_API_KEY',
    Grok: 'XAI_API_KEY',
    NVIDIA: 'NVIDIA_API_KEY',
    LiquidAI: 'LIQUID_API_KEY',
    Tavily: 'TAVILY_API_KEY'
  };

  const providers = {};
  for (const [key, cfg] of Object.entries(adminConfig.providers || {})) {
    const activeKey = resolveKey(key, envKeyMap[key] || '');
    providers[key] = {
      ...cfg,
      apiKey: '',
      maskedKey: maskSecret(activeKey),
      hasKey: Boolean(activeKey)
    };
  }

  const customApis = (adminConfig.customApis || []).map(api => ({
    ...api,
    apiKey: '',
    maskedKey: maskSecret(api.apiKey),
    hasKey: Boolean(api.apiKey)
  }));

  res.json({
    status: 'success',
    adminUsername: adminConfig.adminUsername,
    providers,
    customApis,
    modelOverrides: adminConfig.modelOverrides || {},
    rawCatalogue: rawCatalogue.length ? rawCatalogue : (adminConfig.savedModels || []),
    visibleCount: cachedModels.length
  });
});

app.post('/api/admin/provider', requireAdmin, async (req, res) => {
  const { key, baseUrl, apiKey, defaultModel, status, maintenanceMessage } = req.body || {};
  if (!key || !adminConfig.providers[key]) {
    return res.status(400).json({ status: 'error', message: 'Unknown provider key.' });
  }

  const cur = adminConfig.providers[key];
  if (typeof baseUrl === 'string') cur.baseUrl = baseUrl.trim();
  if (typeof apiKey === 'string' && apiKey.trim()) cur.apiKey = apiKey.trim();
  if (typeof defaultModel === 'string') cur.defaultModel = defaultModel.trim();
  if (['active', 'maintenance', 'stopped', 'hidden'].includes(status)) cur.status = status;
  if (typeof maintenanceMessage === 'string') cur.maintenanceMessage = maintenanceMessage.trim();

  saveAdminConfig();
  reloadProvidersFromConfig();
  lastFetch = 0;
  await getFreeModels(true).catch(() => {});

  res.json({ status: 'success', message: `${key} updated.` });
});

app.post('/api/admin/custom-api', requireAdmin, async (req, res) => {
  const { id, name, provider, baseUrl, apiKey, modelId, status, maintenanceMessage } = req.body || {};
  if (!name || !baseUrl || !modelId) {
    return res.status(400).json({ status: 'error', message: 'Name, Base URL, and Model ID are required.' });
  }

  const cleanId = id && String(id).startsWith('custom:')
    ? String(id)
    : `custom:${String(name).toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')}-${Date.now().toString().slice(-4)}`;

  const idx = adminConfig.customApis.findIndex(a => a.id === cleanId);
  const existing = idx >= 0 ? adminConfig.customApis[idx] : {};

  const entry = {
    id: cleanId,
    name: String(name).trim(),
    provider: String(provider || 'Custom API').trim(),
    baseUrl: String(baseUrl).trim(),
    apiKey: (typeof apiKey === 'string' && apiKey.trim()) ? apiKey.trim() : (existing.apiKey || ''),
    modelId: String(modelId).trim(),
    status: ['active', 'maintenance', 'stopped', 'hidden'].includes(status) ? status : 'active',
    maintenanceMessage: String(maintenanceMessage || existing.maintenanceMessage || 'This API is currently under maintenance.').trim()
  };

  if (idx >= 0) adminConfig.customApis[idx] = entry;
  else adminConfig.customApis.push(entry);

  saveAdminConfig();
  lastFetch = 0;
  await getFreeModels(true).catch(() => {});

  res.json({ status: 'success', message: `${entry.name} saved.`, id: cleanId });
});

app.delete('/api/admin/custom-api/:id', requireAdmin, async (req, res) => {
  const id = req.params.id;
  adminConfig.customApis = (adminConfig.customApis || []).filter(a => a.id !== id);
  if (adminConfig.modelOverrides?.[id]) delete adminConfig.modelOverrides[id];

  saveAdminConfig();
  lastFetch = 0;
  await getFreeModels(true).catch(() => {});

  res.json({ status: 'success', message: 'Custom API removed.' });
});

app.post('/api/admin/model-override', requireAdmin, async (req, res) => {
  const { modelId, status, maintenanceMessage } = req.body || {};
  if (!modelId) {
    return res.status(400).json({ status: 'error', message: 'modelId is required.' });
  }

  if (!status || status === 'inherit') {
    delete adminConfig.modelOverrides[modelId];
  } else if (['active', 'maintenance', 'stopped', 'hidden'].includes(status)) {
    adminConfig.modelOverrides[modelId] = {
      status,
      maintenanceMessage: typeof maintenanceMessage === 'string' ? maintenanceMessage.trim() : ''
    };
  }

  saveAdminConfig();
  lastFetch = 0;
  await getFreeModels(true).catch(() => {});

  res.json({ status: 'success', message: `Model ${modelId} updated.` });
});

app.post('/api/admin/test', requireAdmin, async (req, res) => {
  const { modelId } = req.body || {};
  if (!modelId) {
    return res.status(400).json({ status: 'error', message: 'modelId is required.' });
  }
  const result = await runOneModel(modelId, 'Reply with just OK.');
  res.json({
    status: result.success ? 'success' : 'error',
    ok: result.success,
    duration: result.duration,
    message: result.success ? result.answer : result.error
  });
});

app.post('/api/admin/password', requireAdmin, (req, res) => {
  const newUsername = String(req.body?.username || '').trim();
  const newPassword = String(req.body?.password || '').trim();
  if (newUsername && newUsername.length < 3) {
    return res.status(400).json({ status: 'error', message: 'Username must be at least 3 characters.' });
  }
  if (newPassword && newPassword.length < 4) {
    return res.status(400).json({ status: 'error', message: 'Password must be at least 4 characters.' });
  }
  if (newUsername) adminConfig.adminUsername = newUsername;
  if (newPassword) adminConfig.adminPassword = newPassword;
  saveAdminConfig();
  res.json({ status: 'success', message: 'Admin credentials updated.' });
});

// =====================================
// START SERVER
// =====================================

app.listen(PORT, () => {
  console.log('\n================================');
  console.log('          PARRY AI BACKEND');
  console.log('================================');
  console.log(`Server: http://localhost:${PORT}`);
  console.log(`Gemini: ${gemini ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`Gemma: ${gemini ? 'CONFIGURED' : 'NOT CONFIGURED'}`);
  console.log(`DeepSeek: ${deepseek ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`OpenRouter: ${openrouter ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`Groq: ${groq ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`Z.AI: ${zai ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`Grok: ${grok ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`NVIDIA: ${nvidia ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`Liquid AI: ${liquid ? 'CONNECTED' : 'NOT CONFIGURED'}`);
  console.log(`Tavily: ${TAVILY_API_KEY ? 'CONFIGURED' : 'NOT CONFIGURED'}`);
  console.log('OpenRouter free quota protection: ENABLED');
  console.log('OpenRouter models remain visible during cooldown.');
  console.log('Multi-provider comparison: ENABLED');
  console.log(`Parallel model limit: ${MAX_PARALLEL_MODELS}`);
  console.log('Model selection limit: NONE');
  console.log('================================');

  getFreeModels(true).then(models => {
    console.log('AVAILABLE MODELS:', models.length);
    console.log(models.map(model => `${model.provider}: ${model.id}`));
  }).catch(error => {
    console.error('Catalogue warm-up failed:', error.message);
  });
});