#!/usr/bin/env node
/**
 * Generate crisp, dark/light-adaptive SVG language switcher pills and Website CTA
 * buttons for HogWatch's 8-language README files.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");
const LANG_DIR = path.join(ROOT, "docs", "images", "languages");
const SITE_DIR = path.join(ROOT, "docs", "images", "website");

const LANGUAGES = [
  { code: "zh-CN", label: "简体中文", cta: "访问官网 & 在线交互体验 →" },
  { code: "zh-TW", label: "繁體中文", cta: "造訪官網 & 線上互動體驗 →" },
  { code: "en", label: "English", cta: "Website & Interactive Demo →" },
  { code: "ja", label: "日本語", cta: "公式サイト＆インタラクティブ体験 →" },
  { code: "ko", label: "한국어", cta: "공식 웹사이트 & 인터랙티브 데모 →" },
  { code: "es", label: "Español", cta: "Sitio web y demo interactiva →" },
  { code: "de", label: "Deutsch", cta: "Website & Interaktive Demo →" },
  { code: "fr", label: "Français", cta: "Site web & démo interactive →" },
];

const FONT_FAMILY =
  "-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,'PingFang SC','Microsoft YaHei','Hiragino Sans','Noto Sans CJK SC',sans-serif";

function escapeXml(str) {
  return str
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function measureTextPx(text, scale = 1) {
  let width = 0;
  for (const ch of text) {
    const cp = ch.codePointAt(0) ?? 0;
    if (cp >= 0x1100) {
      width += 13.5;
    } else if (cp >= 0x41 && cp <= 0x5a) {
      width += 8.6;
    } else {
      width += 7.5;
    }
  }
  return width * scale;
}

function renderLangPillSvg({ label, active, theme }) {
  const width = Math.max(76, Math.ceil(measureTextPx(label) + 28));
  const height = 32;
  const cx = (width / 2).toFixed(1);
  const safeLabel = escapeXml(label);

  let fill = "#F6F8FA";
  let stroke = "#D0D7DE";
  let textFill = "#24292F";
  let fontWeight = "500";
  let defs = "";

  if (active) {
    fontWeight = "700";
    textFill = "#FFFFFF";
    if (theme === "dark") {
      fill = "url(#pillGrad)";
      stroke = "#38BDF8";
      defs = `  <defs>
    <linearGradient id="pillGrad" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#0284C7"/>
      <stop offset="100%" stop-color="#0EA5E9"/>
    </linearGradient>
  </defs>\n`;
    } else {
      fill = "url(#pillGrad)";
      stroke = "#0284C7";
      defs = `  <defs>
    <linearGradient id="pillGrad" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#0369A1"/>
      <stop offset="100%" stop-color="#0284C7"/>
    </linearGradient>
  </defs>\n`;
    }
  } else if (theme === "dark") {
    fill = "#161B22";
    stroke = "#30363D";
    textFill = "#C9D1D9";
  }

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" role="img" aria-label="${safeLabel}">
${defs}  <rect x="0.75" y="0.75" width="${(width - 1.5).toFixed(2)}" height="${(height - 1.5).toFixed(2)}" rx="15.25" fill="${fill}" stroke="${stroke}" stroke-width="1.25"/>
  <text x="${cx}" y="20.5" text-anchor="middle" font-family="${FONT_FAMILY}" font-size="13" font-weight="${fontWeight}" fill="${textFill}">${safeLabel}</text>
</svg>\n`;
}

function renderWebsiteCtaSvg({ cta, theme }) {
  const textWidth = measureTextPx(cta, 1.06);
  const width = Math.max(240, Math.ceil(textWidth + 68));
  const height = 40;
  const safeCta = escapeXml(cta);
  const isDark = theme === "dark";
  const bg = isDark ? "#0D1117" : "#F0F9FF";
  const textFill = isDark ? "#F0F6FC" : "#0F172A";
  const accentA = isDark ? "#0EA5E9" : "#0284C7";
  const accentB = isDark ? "#818CF8" : "#4F46E5";
  const iconStroke = isDark ? "#38BDF8" : "#0284C7";

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" role="img" aria-label="${safeCta}">
  <defs>
    <linearGradient id="ctaBorder" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="${accentA}"/>
      <stop offset="100%" stop-color="${accentB}"/>
    </linearGradient>
    <linearGradient id="ctaGlow" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="${accentA}" stop-opacity="${isDark ? "0.18" : "0.10"}"/>
      <stop offset="100%" stop-color="${accentB}" stop-opacity="${isDark ? "0.14" : "0.06"}"/>
    </linearGradient>
  </defs>
  <rect x="1" y="1" width="${width - 2}" height="${height - 2}" rx="19" fill="${bg}" stroke="url(#ctaBorder)" stroke-width="1.5"/>
  <rect x="1.75" y="1.75" width="${width - 3.5}" height="${height - 3.5}" rx="18.25" fill="url(#ctaGlow)"/>
  <g transform="translate(18, 12)" fill="none" stroke="${iconStroke}" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">
    <circle cx="8" cy="8" r="7"/>
    <ellipse cx="8" cy="8" rx="3.2" ry="7"/>
    <line x1="1.5" y1="8" x2="14.5" y2="8"/>
  </g>
  <text x="44" y="24.5" font-family="${FONT_FAMILY}" font-size="14" font-weight="600" fill="${textFill}">${safeCta}</text>
</svg>\n`;
}

fs.mkdirSync(LANG_DIR, { recursive: true });
fs.mkdirSync(SITE_DIR, { recursive: true });

let count = 0;
for (const lang of LANGUAGES) {
  for (const active of [true, false]) {
    const state = active ? "active" : "inactive";
    for (const theme of ["dark", "light"]) {
      const file = path.join(LANG_DIR, `${lang.code}-${state}-${theme}.svg`);
      fs.writeFileSync(file, renderLangPillSvg({ label: lang.label, active, theme }), "utf8");
      count += 1;
    }
  }
  for (const theme of ["dark", "light"]) {
    const file = path.join(SITE_DIR, `${lang.code}-${theme}.svg`);
    fs.writeFileSync(file, renderWebsiteCtaSvg({ cta: lang.cta, theme }), "utf8");
    count += 1;
  }
}

console.log(`Generated ${count} SVG assets (${LANG_DIR}, ${SITE_DIR}).`);
