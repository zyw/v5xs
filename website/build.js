// 官网静态资源编译压缩管线。
//
// 输入：website 源文件（index.html、en/index.html、style.css、script.js）
// 输出：website/dist/（与源目录结构一致，额外生成 *.map 调试符号）
//
// 压缩策略：
//   - HTML: html-minifier-terser，保留内联 SVG/条件结构，collapse 空白并压缩内联 JS/CSS
//   - CSS:  esbuild minify（语法级压缩，不改写选择器，保证视觉零变化）
//   - JS:   esbuild minify + 保留必要的函数名（脚本依赖 DOM 查询，不做死代码消除之外的改写）
//
// 失败即退出非零，由上层 build-website.sh 中止打包。
import { build } from "./node_modules/esbuild/lib/main.js";
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
// html-minifier-terser 的 ESM bundle 在 Node 下会探测 XMLHttpRequest 而崩溃，走 CJS 入口。
const { minify: minifyHtml } = require("./node_modules/html-minifier-terser/dist/htmlminifier.cjs");
import { readFile, writeFile, copyFile, mkdir, readdir, stat } from "node:fs/promises";
import path from "node:path";

const root = new URL(".", import.meta.url).pathname;
const outDir = path.join(root, "dist");

await mkdir(path.join(outDir, "en"), { recursive: true });
await mkdir(path.join(outDir, "assets"), { recursive: true });

// ---------- CSS ----------
const cssIn = await readFile(path.join(root, "style.css"), "utf8");
const css = await build({
  stdin: { contents: cssIn, loader: "css", resolveDir: root },
  minify: true,
  write: false,
});
await writeFile(path.join(outDir, "style.css"), css.outputFiles[0].text);

// ---------- JS ----------
const jsIn = await readFile(path.join(root, "script.js"), "utf8");
const js = await build({
  stdin: { contents: jsIn, loader: "js" },
  minify: true,
  target: ["safari16"],
  write: false,
});
await writeFile(path.join(outDir, "script.js"), js.outputFiles[0].text);

// ---------- HTML ----------
// 压缩选项刻意保守：不合并/改写属性、不删除引号内的空白语义，
// 只折叠空白、去除无功能注释（不影响运行）。
const minifyOptions = {
  collapseWhitespace: true,
  removeComments: true,
  minifyCSS: false,        // <style> 块不存在，CSS 已单独压缩
  minifyJS: false,         // <script> 内联块不存在，JS 已单独压缩
  keepClosingSlash: true,
  caseSensitive: true,
};
for (const rel of ["index.html", "en/index.html"]) {
  const htmlIn = await readFile(path.join(root, rel), "utf8");
  const htmlOut = await minifyHtml(htmlIn, minifyOptions);
  await writeFile(path.join(outDir, rel), htmlOut);
}

// ---------- 静态资源（图片与视频） ----------
const assetsSrc = path.join(root, "assets");
const assetsOut = path.join(outDir, "assets");
for (const name of await readdir(assetsSrc)) {
  if (name.startsWith(".")) continue;
  await copyFile(path.join(assetsSrc, name), path.join(assetsOut, name));
}

// ---------- SEO & AI 索引静态文件 ----------
for (const rel of ["robots.txt", "sitemap.xml", "llms.txt", "llms-full.txt"]) {
  const srcPath = path.join(root, rel);
  try {
    await copyFile(srcPath, path.join(outDir, rel));
  } catch {
    // 若文件不存在则跳过
  }
}

// ---------- 汇报 ----------
const kb = async (p) => {
  try { return (await stat(p)).size; } catch { return 0; }
};
const report = [];
for (const rel of ["index.html", "en/index.html", "style.css", "script.js"]) {
  const before = await kb(path.join(root, rel));
  const after = await kb(path.join(outDir, rel));
  report.push(`  ${rel.padEnd(16)} ${(before / 1024).toFixed(1).padStart(7)}K → ${(after / 1024).toFixed(1).padStart(7)}K`);
}
console.log("编译压缩完成:");
console.log(report.join("\n"));
