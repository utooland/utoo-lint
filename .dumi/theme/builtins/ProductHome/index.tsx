import { Link, useLocale } from 'dumi';
import React from 'react';
import BenchmarkChart from '../../components/BenchmarkChart';
import './index.css';

const workflows = [
  {
    path: '/rule-status',
    symbol: '{ }',
    en: {
      title: 'Rule coverage',
      description: 'JavaScript, TypeScript, React, accessibility, and imports.',
    },
    zh: {
      title: '规则覆盖',
      description: '涵盖 JavaScript、TypeScript、React、无障碍和导入规则。',
    },
  },
  {
    path: '/configuration',
    symbol: '≡',
    en: {
      title: 'Typed configuration',
      description:
        'Use TypeScript or JSON config, suppression comments, and JSON diagnostics.',
    },
    zh: {
      title: '类型化配置',
      description: '使用 TypeScript 或 JSON 配置、抑制注释和 JSON 诊断。',
    },
  },
  {
    path: '/eslint-migration',
    symbol: '⇥',
    en: {
      title: 'Migrate from ESLint',
      description:
        'Preview converted config and see which rules still need ESLint.',
    },
    zh: {
      title: '从 ESLint 迁移',
      description: '预览配置转换结果，确认哪些规则仍需留在 ESLint。',
    },
  },
  {
    path: '/wasm',
    symbol: '>_',
    en: {
      title: 'CLI, JavaScript API, and WebAssembly',
      description:
        'Run natively on macOS, Linux, and Windows, or lint in the browser with WASM.',
    },
    zh: {
      title: 'CLI、JavaScript API 和 WebAssembly',
      description:
        '在 macOS、Linux 和 Windows 原生运行，或通过 WASM 在浏览器中检查代码。',
    },
  },
];

const messages = {
  en: {
    benchmarkTitle: 'Get feedback faster.',
    benchmarkDescription:
      'A native Zig engine lints your files in parallel. This comparison uses the same TypeScript files and rules, and includes CLI startup time.',
    report: 'Read the benchmark report',
    methodology: 'Reproduce the benchmark',
    raw: 'Download raw results',
    workflowTitle: 'Fits the way you work.',
    workflowDescription:
      'Keep familiar rule IDs and severities, then choose the configuration and runtime that fit your project.',
    ctaTitle: 'Lint your first file.',
    ctaDescription: 'Add utoo-lint to an existing project and run it locally.',
    start: 'Quick Start',
  },
  zh: {
    benchmarkTitle: '更快拿到检查结果。',
    benchmarkDescription:
      'Zig 原生引擎并行检查项目文件。这次对比使用相同的 TypeScript 文件和规则，计时包含 CLI 启动开销。',
    report: '查看基准测试报告',
    methodology: '复现基准测试',
    raw: '下载原始数据',
    workflowTitle: '融入现有工作流。',
    workflowDescription:
      '沿用熟悉的规则 ID 和级别，按项目需要选择配置和运行方式。',
    ctaTitle: '检查你的第一个文件。',
    ctaDescription: '安装 utoo-lint，并在现有项目中运行。',
    start: '快速开始',
  },
};

export default function ProductHome() {
  const chinese = useLocale().id === 'zh-CN';
  const language = chinese ? 'zh' : 'en';
  const t = messages[language];
  const base = chinese ? '/zh-CN' : '';

  return (
    <div className="product-home">
      <section
        id="performance"
        className="product-container product-benchmark"
        aria-labelledby="benchmark-title"
      >
        <div className="product-section-copy">
          <h2 id="benchmark-title">{t.benchmarkTitle}</h2>
          <p>{t.benchmarkDescription}</p>
          <Link className="product-benchmark-report" to={`${base}/benchmarks`}>
            {t.report} <span aria-hidden="true">↗</span>
          </Link>
          <div className="product-benchmark-resources">
            <a href="https://github.com/utooland/utoo-lint/tree/main/benchmarks">
              {t.methodology}
            </a>
            <a href="/benchmarks/2026-08-30.json" download>
              {t.raw}
            </a>
          </div>
        </div>
        <BenchmarkChart chinese={chinese} />
      </section>

      <section className="product-workflow" aria-labelledby="workflow-title">
        <div className="product-container product-workflow-inner">
          <div className="product-section-copy">
            <h2 id="workflow-title">{t.workflowTitle}</h2>
            <p>{t.workflowDescription}</p>
          </div>
          <ul className="product-workflow-list">
            {workflows.map(({ path, symbol, [language]: copy }) => (
              <li key={path}>
                <Link to={base + path}>
                  <span className="product-workflow-symbol" aria-hidden="true">
                    {symbol}
                  </span>
                  <span>
                    <strong>{copy.title}</strong>
                    <span className="product-workflow-detail">
                      {copy.description}
                    </span>
                  </span>
                  <span className="product-workflow-arrow" aria-hidden="true">
                    ↗
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </div>
      </section>

      <section className="product-cta" aria-labelledby="cta-title">
        <div className="product-container product-cta-inner">
          <div>
            <h2 id="cta-title">{t.ctaTitle}</h2>
            <p>{t.ctaDescription}</p>
          </div>
          <Link
            className="product-button product-button-light"
            to={`${base}/quick-start`}
          >
            {t.start}
          </Link>
        </div>
      </section>
    </div>
  );
}
