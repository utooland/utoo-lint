import { useLocale } from 'dumi';
import React, { useId, useState } from 'react';
import SourceCode from '../../builtins/SourceCode';
import NativeLink from '../NativeLink';

const before = `function greet(name: string) {
  let message = \`Hello, \${name}\`;;
  const messages = new Array(message, 'Welcome');
  return { messages: messages };
}`;
const after = `function greet(name: string) {
  const message = \`Hello, \${name}\`;
  const messages = [message, 'Welcome'];
  return { messages };
}`;
const diagnostics = [
  { rule: 'prefer-const', line: 2 },
  { rule: 'no-extra-semi', line: 2 },
  { rule: 'no-array-constructor', line: 3 },
  { rule: 'object-shorthand', line: 4 },
];

export default function AutofixExample() {
  const isChinese = useLocale().id === 'zh-CN';
  const [fixed, setFixed] = useState(false);
  const contentId = useId();

  return (
    <div className="product-demo-frame">
      <div className="product-demo" data-fixed={fixed}>
        <div className="product-demo-title">
          <span className="product-demo-file">
            <span className="product-code-symbol" aria-hidden="true">
              TS
            </span>
            <span>greet.ts</span>
          </span>
          <div className="product-demo-tools">
            <span className="product-demo-label">
              {isChinese ? '自动修复示例' : 'Autofix example'}
            </span>
            <button
              type="button"
              aria-controls={contentId}
              onClick={() => setFixed(!fixed)}
            >
              <span aria-hidden="true">⌁</span>
              {fixed
                ? isChinese
                  ? '重置演示'
                  : 'Reset demo'
                : isChinese
                  ? '应用修复'
                  : 'Apply fixes'}
            </button>
          </div>
        </div>
        <div className="product-demo-content" id={contentId}>
          <SourceCode
            lang="typescript"
            showLineNumbers
            highlightLines={[2, 3, 4]}
          >
            {fixed ? after : before}
          </SourceCode>
          <aside
            className="product-demo-result"
            aria-label={isChinese ? '检查结果' : 'Lint results'}
          >
            <div className="product-demo-summary" role="status">
              <span className="product-demo-status" aria-hidden="true">
                {fixed ? '✓' : '!'}
              </span>
              <strong>
                {fixed
                  ? isChinese
                    ? '4 个问题已修复'
                    : '4 issues fixed'
                  : isChinese
                    ? '4 个可修复问题'
                    : '4 fixable issues'}
              </strong>
            </div>
            {fixed ? (
              <p>
                {isChinese
                  ? '示例代码已通过这四项规则检查。'
                  : 'The example now passes all four rules.'}
              </p>
            ) : (
              <ul>
                {diagnostics.map(({ rule, line }) => (
                  <li key={rule}>
                    <code>{rule}</code>
                    <span
                      aria-label={isChinese ? `第 ${line} 行` : `Line ${line}`}
                    >
                      L{line}
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </aside>
        </div>
        <div className="product-demo-footer">
          <span>{isChinese ? 'TypeScript 示例' : 'TypeScript example'}</span>
          <NativeLink href="/playground/">
            {isChinese ? '在 Playground 中试用' : 'Try it in Playground'}{' '}
            <span aria-hidden="true">↗</span>
          </NativeLink>
        </div>
      </div>
    </div>
  );
}
