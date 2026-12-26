#!/usr/bin/env node
// Seed OpenDesign's server-side state on first start so the UI skips
// onboarding with LiteLLM DeepSeek Flash + max reasoning selected and the
// Custom Image API pointed at LiteLLM's image model. Existing values on the
// volume win, so later UI choices survive pod restarts.

import fs from "node:fs";
import path from "node:path";

const DATA_DIR = process.env.OD_DATA_DIR || "/data";
const LITELLM_BASE_URL = (process.env.LITELLM_BASE_URL || "").replace(/\/+$/, "");
const DEFAULT_AGENT_MODEL = "litellm/deepseek-v4.1-flash";
const DEFAULT_REASONING = "max";
const DEFAULT_IMAGE_MODEL = "openrouter/google/gemini-3.1-flash-image";

if (!LITELLM_BASE_URL) {
  console.error("LITELLM_BASE_URL is required");
  process.exit(1);
}

function readJson(file) {
  try {
    const parsed = JSON.parse(fs.readFileSync(file, "utf8"));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

function writeJson(file, value) {
  fs.writeFileSync(`${file}.tmp`, `${JSON.stringify(value, null, 2)}\n`);
  fs.renameSync(`${file}.tmp`, file);
}

const appConfigFile = path.join(DATA_DIR, "app-config.json");
const appConfig = readJson(appConfigFile);
if (appConfig.onboardingCompleted === undefined) appConfig.onboardingCompleted = true;
if (appConfig.agentId == null) appConfig.agentId = "opencode";
appConfig.agentModels = appConfig.agentModels ?? {};
const currentAgent = appConfig.agentModels.opencode ?? {};
appConfig.agentModels.opencode = {
  ...currentAgent,
  model: currentAgent.model ?? DEFAULT_AGENT_MODEL,
  reasoning: currentAgent.reasoning ?? DEFAULT_REASONING,
};
if (appConfig.designSystemId === undefined) appConfig.designSystemId = "default";
fs.mkdirSync(path.join(DATA_DIR, "opencode-home"), { recursive: true });
writeJson(appConfigFile, appConfig);

const mediaFile = path.join(DATA_DIR, "media-config.json");
const media = readJson(mediaFile);
media.providers = media.providers ?? {};
const customImage = media.providers["custom-image"] ?? {};
media.providers["custom-image"] = {
  ...customImage,
  baseUrl: customImage.baseUrl ?? LITELLM_BASE_URL,
  model: customImage.model ?? DEFAULT_IMAGE_MODEL,
};
writeJson(mediaFile, media);
