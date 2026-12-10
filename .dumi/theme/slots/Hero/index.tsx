import { Link, useLocale, useRouteMeta } from 'dumi';
import React from 'react';
import SourceCode from '../../builtins/SourceCode';
import AutofixExample from '../../components/AutofixExample';

export default function Hero() {
  const { frontmatter } = useRouteMeta();
  const isChinese = useLocale().id === 'zh-CN';
  const hero = frontmatter.hero;
  if (
    !hero ||
    typeof hero.title !== 'string' ||
    typeof hero.description !== 'string'
  ) {
    return null;
  }
  const docs = isChinese ? '/zh-CN' : '';

  return (
    <section
      className="dumi-default-hero product-hero"
      aria-labelledby="product-title"
    >
      <div className="product-container product-hero-content">
        <div className="product-hero-copy">
          <h1 id="product-title" tabIndex={-1}>
            {hero.title}
          </h1>
          <p>{hero.description}</p>
          <div className="product-actions">
            <Link
              className="product-button product-button-primary"
              to={`${docs}/quick-start`}
            >
              {isChinese ? '快速开始' : 'Quick Start'}
            </Link>
            <div className="product-install">
              <SourceCode lang="bash" showCopyLabel showLineNumbers={false}>
                npm install -D @utoo/lint
              </SourceCode>
            </div>
          </div>
        </div>
        <AutofixExample />
      </div>
    </section>
  );
}
