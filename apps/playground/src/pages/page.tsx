import Editor, { type OnMount } from '@monaco-editor/react';
import type { LintDiagnostic, LintResult } from '@utoo/lint-wasm';
import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import type {
  CSSProperties,
  KeyboardEvent as ReactKeyboardEvent,
} from 'react';
import utooRabbitUrl from '../../../../assets/utoo-lint-mark.svg';
import { ASTWorkerClient } from '../features/ast/client';
import type { ASTParseResult } from '../features/ast/protocol';
import { ASTTree } from '../features/ast/tree';
import { LintWorkerClient } from '../features/lint/client';
import {
  createPlaygroundShareUrl,
  diagnosticLabel,
  fileNameForLanguage,
  INITIAL_RULES,
  INITIAL_SOURCES,
  LANGUAGES,
  monacoLanguageForLanguage,
  parseRules,
  parsePlaygroundShareUrl,
  RECOMMENDED_RULES,
  removePlaygroundShareState,
  type PlaygroundLanguage,
  type PlaygroundRulesMode,
} from '../features/playground/model';
import { Icon } from '../features/playground/icon';
import '../features/playground/monaco';
import { Splitter } from '../features/playground/splitter';
import {
  initialLintVersion,
  LATEST_LINT_VERSION,
  lintVersionManifestUrl,
  lintVersionUrl,
  loadLintVersionCatalog,
  resolveLintVersion,
  type LintVersionCatalog,
} from '../features/playground/versions';
import '../style.css';

type EditorInstance = Parameters<OnMount>[0];
type MonacoInstance = Parameters<OnMount>[1];
type InspectorMode = 'ast' | 'rules';
type ASTPhase = 'idle' | 'running' | 'ready' | 'error';
type RunPhase = 'idle' | 'running' | 'ready' | 'error';
type ShareState = 'idle' | 'copied' | 'error';

const EDITOR_THEME = 'utoo-dark';
const DEFAULT_EDITOR_RATIO = 58;
const DEFAULT_RULES_RATIO = 42;
const INSPECTOR_MODES = ['rules', 'ast'] as const;

interface RunState {
  phase: RunPhase;
  result?: LintResult;
  message?: string;
}

interface ASTState {
  message?: string;
  phase: ASTPhase;
  result?: ASTParseResult;
  revision: number;
}

const EMPTY_RUN_STATE: RunState = { phase: 'idle' };
const EMPTY_AST_STATE: ASTState = { phase: 'idle', revision: 0 };

function defineEditorTheme(monaco: MonacoInstance): void {
  monaco.editor.defineTheme(EDITOR_THEME, {
    base: 'vs-dark',
    inherit: true,
    rules: [
      { token: 'comment', foreground: 'A1AAC9' },
      { token: 'keyword', foreground: 'C9B3FF' },
      { token: 'number', foreground: '9FC2FF' },
      { token: 'string', foreground: 'ADDFB6' },
      { token: 'type.identifier', foreground: '9FC2FF' },
    ],
    colors: {
      'editor.background': '#15192D',
      'editor.foreground': '#E9ECFF',
      'editorCursor.foreground': '#B5C3FF',
      'editorGutter.background': '#15192D',
      'editorIndentGuide.background1': '#303853',
      'editorIndentGuide.activeBackground1': '#626E9E',
      'editorLineNumber.activeForeground': '#D4DCF9',
      'editorLineNumber.foreground': '#9EA9CB',
      'editor.lineHighlightBackground': '#1C2137',
      'editor.selectionBackground': '#384B83',
      'editor.inactiveSelectionBackground': '#2E3A5E',
      'editorWhitespace.foreground': '#303853',
      'editorError.foreground': '#FF716C',
      'editorWarning.foreground': '#D6A956',
    },
  });
}

function diagnosticButtonLabel(diagnostic: LintDiagnostic): string {
  const fixable = diagnostic.fixes.length > 0 ? ', fixable' : '';
  const location = diagnosticLabel(diagnostic);
  return `${diagnostic.severity}: ${diagnostic.message} ${diagnostic.ruleId} ${location}${fixable}`;
}

function invalidateShareUrl(): void {
  const currentUrl = window.location.href;
  const nextUrl = removePlaygroundShareState(currentUrl);
  if (nextUrl !== currentUrl) {
    window.history.replaceState(null, '', nextUrl);
  }
}

export default function PlaygroundPage() {
  const [initialSharePayload] = useState(() =>
    typeof window === 'undefined'
      ? undefined
      : parsePlaygroundShareUrl(window.location.href),
  );
  const [language, setLanguage] =
    useState<PlaygroundLanguage>(
      initialSharePayload?.language ?? 'typescript',
    );
  const [sources, setSources] = useState<
    Record<PlaygroundLanguage, string>
  >(() =>
    initialSharePayload
      ? {
          ...INITIAL_SOURCES,
          [initialSharePayload.language]: initialSharePayload.source,
        }
      : INITIAL_SOURCES,
  );
  const [inspectorMode, setInspectorMode] =
    useState<InspectorMode>('rules');
  const [rulesMode, setRulesMode] = useState<PlaygroundRulesMode>(
    initialSharePayload?.rulesMode ?? 'custom',
  );
  const [rulesSource, setRulesSource] = useState(
    initialSharePayload?.rulesSource ?? INITIAL_RULES,
  );
  const [versionCatalog, setVersionCatalog] =
    useState<LintVersionCatalog>();
  const [lintVersion, setLintVersion] = useState('');
  const [versionError, setVersionError] = useState<string>();
  const [runState, setRunState] = useState<RunState>(EMPTY_RUN_STATE);
  const [astState, setASTState] = useState<ASTState>(EMPTY_AST_STATE);
  const [shareState, setShareState] = useState<ShareState>('idle');
  const editorRef = useRef<EditorInstance | null>(null);
  const monacoRef = useRef<MonacoInstance | null>(null);
  const astClientRef = useRef<ASTWorkerClient | null>(null);
  const clientRef = useRef<LintWorkerClient | null>(null);
  const siteNavRef = useRef<HTMLElement | null>(null);
  const workspaceRef = useRef<HTMLElement | null>(null);
  const sidePanelRef = useRef<HTMLElement | null>(null);
  const diagnosticsRef = useRef<HTMLElement | null>(null);
  const shareResetTimerRef = useRef<number | undefined>(undefined);
  const latestASTRequestRef = useRef(0);
  const latestRequestRef = useRef(0);
  const [editorRatio, setEditorRatio] = useState(DEFAULT_EDITOR_RATIO);
  const [rulesRatio, setRulesRatio] = useState(DEFAULT_RULES_RATIO);

  if (!clientRef.current) clientRef.current = new LintWorkerClient();
  if (!astClientRef.current) astClientRef.current = new ASTWorkerClient();

  const parsedRules = useMemo(() => parseRules(rulesSource), [rulesSource]);
  const source = sources[language];
  const fileName = fileNameForLanguage(language);
  const monacoLanguage = monacoLanguageForLanguage(language);
  const selectedLintVersion = versionCatalog
    ? resolveLintVersion(versionCatalog, lintVersion)
    : undefined;

  useEffect(() => {
    let active = true;
    const manifestUrl = lintVersionManifestUrl(window.location.href);
    void loadLintVersionCatalog(manifestUrl)
      .then((catalog) => {
        if (!active) return;
        setVersionCatalog(catalog);
        setLintVersion(initialLintVersion(catalog, window.location.href));
        setVersionError(undefined);
      })
      .catch((error: unknown) => {
        if (!active) return;
        const message =
          error instanceof Error
            ? error.message
            : 'Unable to load Playground versions.';
        setVersionError(message);
        setRunState({ phase: 'error', message });
      });
    return () => {
      active = false;
    };
  }, []);

  const execute = useCallback(
    async (
      action: 'lint' | 'fix',
      requestId = ++latestRequestRef.current,
    ) => {
      if (requestId !== latestRequestRef.current) return;

      if (!selectedLintVersion) {
        setRunState({
          phase: 'error',
          message: versionError ?? 'The lint version is not ready.',
        });
        return;
      }

      if (rulesMode === 'custom' && !parsedRules.ok) {
        setRunState({ phase: 'error', message: parsedRules.message });
        return;
      }

      setRunState({ phase: 'running' });

      try {
        const result = await clientRef.current?.run(
          action,
          source,
          {
            filePath: fileName,
            rules:
              rulesMode === 'recommended'
                ? RECOMMENDED_RULES
                : parsedRules.ok
                  ? parsedRules.rules
                  : {},
          },
          selectedLintVersion.wasmUrl,
        );

        if (!result || requestId !== latestRequestRef.current) return;

        if (action === 'fix' && result.mode === 'fix' && result.fixed) {
          invalidateShareUrl();
          setSources((current) => ({
            ...current,
            [language]: result.output,
          }));
        }

        setRunState({
          phase: 'ready',
          result,
        });
      } catch (error) {
        if (requestId !== latestRequestRef.current) return;
        setRunState({
          phase: 'error',
          message: error instanceof Error ? error.message : 'Lint failed.',
        });
      }
    },
    [
      fileName,
      language,
      parsedRules,
      rulesMode,
      selectedLintVersion,
      source,
      versionError,
    ],
  );

  useEffect(() => {
    if (!selectedLintVersion) return;
    const requestId = ++latestRequestRef.current;
    clientRef.current?.cancelQueued();
    setRunState(EMPTY_RUN_STATE);
    const timeout = window.setTimeout(
      () => void execute('lint', requestId),
      220,
    );
    return () => window.clearTimeout(timeout);
  }, [execute]);

  useEffect(() => {
    if (inspectorMode !== 'ast') return;

    const requestId = ++latestASTRequestRef.current;
    astClientRef.current?.cancelQueued();
    setASTState({ phase: 'idle', revision: requestId });
    const timeout = window.setTimeout(() => {
      setASTState({ phase: 'running', revision: requestId });
      void astClientRef.current
        ?.parse(source, fileName)
        .then((result) => {
          if (requestId !== latestASTRequestRef.current) return;
          setASTState({ phase: 'ready', result, revision: requestId });
        })
        .catch((error: unknown) => {
          if (requestId !== latestASTRequestRef.current) return;
          setASTState({
            message: error instanceof Error ? error.message : 'AST parsing failed.',
            phase: 'error',
            revision: requestId,
          });
        });
    }, 220);

    return () => {
      window.clearTimeout(timeout);
      if (latestASTRequestRef.current === requestId) {
        latestASTRequestRef.current += 1;
      }
      astClientRef.current?.cancelQueued();
    };
  }, [fileName, inspectorMode, source]);

  useEffect(() => {
    const navigation = siteNavRef.current;
    const activeLink = navigation?.querySelector<HTMLElement>(
      '[aria-current="page"]',
    );
    if (!navigation || !activeLink) return;

    const keepActiveLinkVisible = () => {
      const navigationRect = navigation.getBoundingClientRect();
      const activeLinkRect = activeLink.getBoundingClientRect();

      if (activeLinkRect.left < navigationRect.left) {
        navigation.scrollLeft -= navigationRect.left - activeLinkRect.left;
      } else if (activeLinkRect.right > navigationRect.right) {
        navigation.scrollLeft += activeLinkRect.right - navigationRect.right;
      }
    };

    keepActiveLinkVisible();
    const resizeObserver = new ResizeObserver(keepActiveLinkVisible);
    resizeObserver.observe(navigation);
    return () => resizeObserver.disconnect();
  }, []);

  useEffect(() => {
    return () => {
      latestASTRequestRef.current += 1;
      latestRequestRef.current += 1;
      window.clearTimeout(shareResetTimerRef.current);
      astClientRef.current?.dispose();
      clientRef.current?.dispose();
    };
  }, []);

  const diagnostics = runState.result?.diagnostics ?? [];
  const suppressedDiagnostics =
    runState.result?.suppressedDiagnostics ?? [];
  const errorCount = diagnostics.filter(
    (diagnostic) => diagnostic.severity === 'error',
  ).length;
  const warningCount = diagnostics.length - errorCount;

  const applyMarkers = useCallback(
    (editor: EditorInstance, monaco: MonacoInstance) => {
      const model = editor.getModel();
      if (!model) return;

      monaco.editor.setModelMarkers(
        model,
        'utoo-lint',
        diagnostics.map((diagnostic) => ({
          code: diagnostic.ruleId,
          message: diagnostic.message,
          severity:
            diagnostic.severity === 'error'
              ? monaco.MarkerSeverity.Error
              : monaco.MarkerSeverity.Warning,
          startLineNumber: diagnostic.line,
          startColumn: diagnostic.column,
          endLineNumber: diagnostic.endLine,
          endColumn:
            diagnostic.endLine === diagnostic.line &&
            diagnostic.endColumn <= diagnostic.column
              ? diagnostic.column + 1
              : diagnostic.endColumn,
          source: 'utoo-lint',
        })),
      );
    },
    [diagnostics],
  );

  useEffect(() => {
    if (editorRef.current && monacoRef.current) {
      applyMarkers(editorRef.current, monacoRef.current);
    }
  }, [applyMarkers]);

  const handleEditorMount: OnMount = (editor, monaco) => {
    editorRef.current = editor;
    monacoRef.current = monaco;
    applyMarkers(editor, monaco);
  };

  const handleEditorBeforeMount = (monaco: MonacoInstance) => {
    defineEditorTheme(monaco);
  };

  const revealDiagnostic = (diagnostic: LintDiagnostic) => {
    const editor = editorRef.current;
    if (!editor) return;
    editor.setPosition({
      lineNumber: diagnostic.line,
      column: diagnostic.column,
    });
    editor.revealPositionInCenter({
      lineNumber: diagnostic.line,
      column: diagnostic.column,
    });
    editor.focus();
  };

  const revealASTNode = (start: number, end: number) => {
    const editor = editorRef.current;
    const model = editor?.getModel();
    if (!editor || !model) return;

    // Yuku exposes UTF-16 offsets here, matching Monaco's model API.
    const startPosition = model.getPositionAt(start);
    const endPosition = model.getPositionAt(end);
    const range = {
      endColumn: endPosition.column,
      endLineNumber: endPosition.lineNumber,
      startColumn: startPosition.column,
      startLineNumber: startPosition.lineNumber,
    };
    editor.setSelection(range);
    editor.revealRangeInCenter(range);
  };

  const selectLanguage = (nextLanguage: PlaygroundLanguage) => {
    invalidateShareUrl();
    setRunState(EMPTY_RUN_STATE);
    setLanguage(nextLanguage);
  };

  const selectLintVersion = (nextVersion: string) => {
    if (!versionCatalog) return;
    const definition = resolveLintVersion(versionCatalog, nextVersion);
    if (!definition || nextVersion === lintVersion) return;

    setRunState(EMPTY_RUN_STATE);
    setLintVersion(nextVersion);
    window.history.replaceState(
      null,
      '',
      lintVersionUrl(window.location.href, nextVersion),
    );
  };

  const sharePlayground = async () => {
    try {
      const shareUrl = createPlaygroundShareUrl(window.location.href, {
        language,
        rulesMode,
        rulesSource,
        source,
        version: 1,
      });
      window.history.replaceState(null, '', shareUrl);

      if (!navigator.clipboard) {
        throw new Error('Clipboard access is unavailable.');
      }
      await navigator.clipboard.writeText(shareUrl);
      setShareState('copied');
    } catch (error) {
      setShareState('error');
    }

    window.clearTimeout(shareResetTimerRef.current);
    shareResetTimerRef.current = window.setTimeout(
      () => setShareState('idle'),
      1800,
    );
  };

  const handleInspectorTabKeyDown = (
    event: ReactKeyboardEvent<HTMLButtonElement>,
    index: number,
  ) => {
    let nextIndex: number;

    switch (event.key) {
      case 'ArrowRight':
        nextIndex = (index + 1) % INSPECTOR_MODES.length;
        break;
      case 'ArrowLeft':
        nextIndex = (index - 1 + INSPECTOR_MODES.length) %
          INSPECTOR_MODES.length;
        break;
      case 'Home':
        nextIndex = 0;
        break;
      case 'End':
        nextIndex = INSPECTOR_MODES.length - 1;
        break;
      default:
        return;
    }

    event.preventDefault();
    setInspectorMode(INSPECTOR_MODES[nextIndex]);
    const tabs = event.currentTarget.parentElement?.querySelectorAll('button');
    tabs?.[nextIndex]?.focus();
  };

  const fixableCount = diagnostics.filter(
    (diagnostic) => diagnostic.fixes.length > 0,
  ).length;
  const canFix = runState.phase === 'ready' && fixableCount > 0;
  const hasValidRules = rulesMode === 'recommended' || parsedRules.ok;
  const isRetry = runState.phase === 'error';
  const hasCustomRulesError = rulesMode === 'custom' && !parsedRules.ok;
  const fixButtonText = isRetry
    ? 'Retry'
    : canFix && fixableCount < diagnostics.length
      ? `Fix ${fixableCount}`
      : 'Fix all';
  const fixButtonLabel = isRetry
    ? 'Retry lint'
    : canFix
      ? fixableCount === diagnostics.length
        ? `Fix all ${fixableCount} diagnostics`
        : `Fix ${fixableCount} of ${diagnostics.length} diagnostics with safe autofixes`
      : 'No safe autofixes available';
  const isChecking = runState.phase === 'idle' || runState.phase === 'running';
  const rulesDescriptionId = hasCustomRulesError
    ? 'rules-config-error'
    : undefined;

  return (
    <main className="playground-shell">
      <header className="site-header">
        <div className="site-header-content">
          <a
            aria-label="Back to the utoo-lint homepage"
            className="brand"
            href="/"
          >
            <span className="brand-mark" aria-hidden="true">
              <img alt="" height={40} src={utooRabbitUrl} width={28} />
            </span>
            <h1>utoo-lint</h1>
          </a>

          <nav
            aria-label="Main navigation"
            className="site-nav"
            ref={siteNavRef}
          >
            <a href="/quick-start">Quick Start</a>
            <a href="/configuration">Configuration</a>
            <a href="/rule-status">Rules</a>
            <a href="/eslint-migration">Migration</a>
            <a aria-current="page" href="/playground/">
              Playground
            </a>
          </nav>

          <div className="site-header-actions">
            <a className="site-language-link" href="/zh-CN/">
              中文
            </a>
            <a
              aria-label="Open utoo-lint on GitHub (opens in a new tab)"
              className="site-github-link"
              href="https://github.com/utooland/utoo-lint"
              target="_blank"
              rel="noreferrer"
            >
              <svg aria-hidden="true" viewBox="0 0 16 16">
                <path d="M8 0a8 8 0 0 0-2.53 15.59c.4.07.55-.17.55-.38v-1.49c-2.23.49-2.7-1.08-2.7-1.08-.36-.93-.89-1.18-.89-1.18-.73-.5.06-.49.06-.49.8.06 1.23.83 1.23.83.72 1.23 1.88.87 2.34.67.07-.52.28-.87.51-1.07-1.78-.2-3.65-.89-3.65-3.96 0-.88.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82A7.63 7.63 0 0 1 8 3.72c.68 0 1.35.09 1.98.27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.08-1.87 3.75-3.66 3.95.29.25.54.74.54 1.5v2.22c0 .21.15.46.55.38A8 8 0 0 0 8 0Z" />
              </svg>
              <span className="visually-hidden">GitHub</span>
            </a>
          </div>
        </div>
      </header>

      <section className="controlbar" aria-label="Playground controls">
        <label className="language-select-control">
          <span className="visually-hidden">Language</span>
          <span className="select-wrap">
            <select
              aria-controls="source-editor-panel"
              onChange={(event) =>
                selectLanguage(event.target.value as PlaygroundLanguage)
              }
              value={language}
            >
              {LANGUAGES.map((item) => (
                <option key={item.id} value={item.id}>
                  {item.label}
                </option>
              ))}
            </select>
          </span>
        </label>

        <label className="version-control">
          <span className="version-control-label">Version</span>
          <span className="select-wrap">
            <select
              aria-label="Utoo Lint version"
              disabled={!versionCatalog}
              onChange={(event) => selectLintVersion(event.target.value)}
              title={versionError}
              value={lintVersion}
            >
              {!versionCatalog && (
                <option value="">
                  {versionError ? 'Unavailable' : 'Loading…'}
                </option>
              )}
              {versionCatalog && (
                <option value={LATEST_LINT_VERSION}>
                  latest (v{versionCatalog.latest})
                </option>
              )}
              {versionCatalog?.versions.map((version) => (
                <option key={version.id} value={version.id}>
                  {version.label}
                </option>
              ))}
            </select>
          </span>
        </label>

        <button
          aria-controls="diagnostics-panel"
          aria-label="View diagnostics"
          className="run-summary"
          onClick={() => {
            const panel = diagnosticsRef.current;
            panel?.focus({ preventScroll: true });
            panel?.scrollIntoView({ block: 'nearest' });
          }}
          type="button"
        >
          <span className="summary-compact" aria-hidden="true">
            Diagnostics
          </span>
          <span className="summary-count error-count" aria-hidden="true">
            <Icon name="error" />
            <strong>{errorCount}</strong>
            {errorCount === 1 ? 'error' : 'errors'}
          </span>
          <span className="summary-count warning-count" aria-hidden="true">
            <Icon name="warning" />
            <strong>{warningCount}</strong>
            {warningCount === 1 ? 'warning' : 'warnings'}
          </span>
        </button>

        <span
          aria-atomic="true"
          className="run-announcement"
          role="status"
        >
          {runState.phase === 'idle' && 'Lint queued.'}
          {runState.phase === 'running' && 'Linting.'}
          {runState.phase === 'ready' &&
            `Lint complete. ${errorCount} ${errorCount === 1 ? 'error' : 'errors'}, ${warningCount} ${warningCount === 1 ? 'warning' : 'warnings'}.`}
          {runState.phase === 'error' &&
            `Lint failed${runState.message ? `: ${runState.message}` : '.'}`}
        </span>

        <div className="control-actions">
          <button
            aria-label="Share this playground"
            className="share-button"
            onClick={() => void sharePlayground()}
            type="button"
          >
            <Icon name={shareState === 'copied' ? 'check' : 'link'} />
            <span aria-live="polite">
              {shareState === 'idle' && 'Share'}
              {shareState === 'copied' && 'Copied'}
              {shareState === 'error' && 'Copy failed'}
            </span>
          </button>

          <button
            aria-label={fixButtonLabel}
            className="fix-button"
            disabled={
              !selectedLintVersion || (isRetry ? !hasValidRules : !canFix)
            }
            onClick={() => void execute(isRetry ? 'lint' : 'fix')}
            title={fixButtonLabel}
            type="button"
          >
            <Icon name="fix" />
            {fixButtonText}
          </button>
        </div>
      </section>

      <section
        className="workspace"
        ref={workspaceRef}
        style={{ '--editor-ratio': `${editorRatio}%` } as CSSProperties}
      >
        <div
          aria-label={`${fileName} source editor panel`}
          className="editor-panel"
          id="source-editor-panel"
        >
          <div className="panel-heading">
            <div className="panel-heading-copy">
              <Icon name="code" />
              <span className="panel-title file-name">{fileName}</span>
            </div>
            <span
              aria-hidden="true"
              className={`editor-status status-${runState.phase}`}
            >
              <span className="status-dot" />
              {isChecking
                ? 'Checking…'
                : runState.phase === 'error'
                  ? 'Check failed'
                  : 'Checks as you type'}
            </span>
          </div>
          <div className="editor-frame">
            <Editor
              beforeMount={handleEditorBeforeMount}
              height="100%"
              loading={
                <div className="empty-state">
                  <span className="loading-spinner" />
                  <strong>Loading editor…</strong>
                </div>
              }
              language={monacoLanguage}
              onChange={(value) => {
                invalidateShareUrl();
                setRunState(EMPTY_RUN_STATE);
                setSources((current) => ({
                  ...current,
                  [language]: value ?? '',
                }));
              }}
              onMount={handleEditorMount}
              path={fileName}
              theme={EDITOR_THEME}
              value={source}
              options={{
                ariaLabel: `${fileName} source editor`,
                automaticLayout: true,
                bracketPairColorization: { enabled: true },
                fontFamily:
                  "'SFMono-Regular', Menlo, Consolas, 'Liberation Mono', monospace",
                fontLigatures: false,
                fontWeight: '400',
                fontSize: 16,
                lineHeight: 27,
                lineNumbersMinChars: 3,
                minimap: { enabled: false },
                padding: { top: 20, bottom: 20 },
                renderLineHighlight: 'gutter',
                scrollBeyondLastLine: false,
                smoothScrolling:
                  typeof window !== 'undefined' &&
                  !window.matchMedia('(prefers-reduced-motion: reduce)').matches,
                tabSize: 2,
                wordWrap: 'on',
              }}
            />
          </div>
        </div>

        <Splitter
          ariaControls="source-editor-panel lint-side-panel"
          ariaLabel="Resize source editor and lint sidebar"
          containerRef={workspaceRef}
          minPrimaryPx={440}
          minSecondaryPx={360}
          onChange={setEditorRatio}
          onReset={() => setEditorRatio(DEFAULT_EDITOR_RATIO)}
          orientation="vertical"
          value={editorRatio}
        />

        <aside
          aria-label="Lint configuration and diagnostics"
          className="side-panel"
          id="lint-side-panel"
          ref={sidePanelRef}
          style={{ '--rules-ratio': `${rulesRatio}%` } as CSSProperties}
        >
          <section
            aria-label="Source inspector"
            className="rules-section"
            id="rules-panel"
          >
            <div className="panel-heading rules-heading">
              <div
                aria-label="Inspector view"
                className="inspector-tabs"
                role="tablist"
              >
                <button
                  aria-controls="rules-config-panel"
                  aria-selected={inspectorMode === 'rules'}
                  className={inspectorMode === 'rules' ? 'is-active' : undefined}
                  id="inspector-tab-rules"
                  onClick={() => setInspectorMode('rules')}
                  onKeyDown={(event) => handleInspectorTabKeyDown(event, 0)}
                  role="tab"
                  tabIndex={inspectorMode === 'rules' ? 0 : -1}
                  type="button"
                >
                  <Icon name="config" />
                  utlint.json
                </button>
                <button
                  aria-controls="ast-panel"
                  aria-selected={inspectorMode === 'ast'}
                  className={inspectorMode === 'ast' ? 'is-active' : undefined}
                  id="inspector-tab-ast"
                  onClick={() => setInspectorMode('ast')}
                  onKeyDown={(event) => handleInspectorTabKeyDown(event, 1)}
                  role="tab"
                  tabIndex={inspectorMode === 'ast' ? 0 : -1}
                  type="button"
                >
                  <Icon name="tree" />
                  AST
                </button>
              </div>
            </div>

            {inspectorMode === 'rules' ? (
              <div
                aria-labelledby="inspector-tab-rules"
                className="rules-config-panel"
                id="rules-config-panel"
                role="tabpanel"
              >
                <div className="rules-toolbar">
                  <span className="rules-toolbar-label">Ruleset</span>
                  <div
                    aria-label="Ruleset"
                    className="segmented-control"
                    role="group"
                  >
                    <button
                      aria-pressed={rulesMode === 'recommended'}
                      className={
                        rulesMode === 'recommended' ? 'is-active' : undefined
                      }
                      onClick={() => {
                        invalidateShareUrl();
                        setRunState(EMPTY_RUN_STATE);
                        setRulesMode('recommended');
                      }}
                      type="button"
                    >
                      Recommended
                    </button>
                    <button
                      aria-pressed={rulesMode === 'custom'}
                      className={rulesMode === 'custom' ? 'is-active' : undefined}
                      onClick={() => {
                        invalidateShareUrl();
                        setRunState(EMPTY_RUN_STATE);
                        setRulesMode('custom');
                      }}
                      type="button"
                    >
                      Custom
                    </button>
                  </div>
                </div>
                <textarea
                  aria-describedby={rulesDescriptionId}
                  aria-invalid={hasCustomRulesError || undefined}
                  aria-label="utlint.json configuration"
                  className={`rules-editor ${hasCustomRulesError ? 'has-error' : ''}`}
                  onChange={(event) => {
                    invalidateShareUrl();
                    setRunState(EMPTY_RUN_STATE);
                    setRulesSource(event.target.value);
                  }}
                  readOnly={rulesMode === 'recommended'}
                  spellCheck={false}
                  value={
                    rulesMode === 'recommended' ? INITIAL_RULES : rulesSource
                  }
                />
                {hasCustomRulesError && (
                  <p
                    className="config-error"
                    id="rules-config-error"
                    role="alert"
                  >
                    {parsedRules.message}
                  </p>
                )}
              </div>
            ) : (
              <div
                aria-busy={
                  astState.phase === 'idle' || astState.phase === 'running'
                }
                aria-labelledby="inspector-tab-ast"
                className="ast-panel"
                id="ast-panel"
                role="tabpanel"
              >
                {astState.phase === 'error' && (
                  <div className="empty-state error-state" role="alert">
                    <strong>Unable to parse AST</strong>
                    <span>{astState.message}</span>
                  </div>
                )}
                {(astState.phase === 'idle' ||
                  astState.phase === 'running') && (
                  <div className="empty-state ast-loading-state">
                    <span className="loading-spinner" />
                    <strong>Parsing syntax tree…</strong>
                  </div>
                )}
                {astState.phase === 'ready' && astState.result && (
                  <>
                    {astState.result.diagnostics.length > 0 && (
                      <div className="ast-diagnostic-note">
                        {astState.result.diagnostics.length} parser diagnostic
                        {astState.result.diagnostics.length === 1 ? '' : 's'}
                      </div>
                    )}
                    <ASTTree
                      key={astState.revision}
                      onSelect={revealASTNode}
                      program={astState.result.program}
                    />
                  </>
                )}
              </div>
            )}
          </section>

          <Splitter
            ariaControls="rules-panel diagnostics-panel"
            ariaLabel="Resize rules and diagnostics panels"
            containerRef={sidePanelRef}
            minPrimaryPx={180}
            minSecondaryPx={220}
            onChange={setRulesRatio}
            onReset={() => setRulesRatio(DEFAULT_RULES_RATIO)}
            orientation="horizontal"
            value={rulesRatio}
          />

          <section
            aria-busy={runState.phase === 'idle' || runState.phase === 'running'}
            aria-labelledby="diagnostics-panel-title"
            className="diagnostics-section"
            id="diagnostics-panel"
            ref={diagnosticsRef}
            tabIndex={-1}
          >
            <div className="panel-heading">
              <div className="panel-heading-copy">
                <h2 className="panel-title" id="diagnostics-panel-title">
                  Diagnostics
                </h2>
              </div>
              <span className="diagnostic-total">
                {isChecking ? '…' : diagnostics.length}
              </span>
            </div>

            <div className="diagnostic-list">
              {runState.phase === 'error' && (
                <div className="empty-state error-state" role="alert">
                  <strong>Unable to lint</strong>
                  <span>{runState.message}</span>
                </div>
              )}

              {(runState.phase === 'idle' || runState.phase === 'running') && (
                <div className="empty-state">
                  <span className="loading-spinner" />
                  <strong>Checking your code…</strong>
                </div>
              )}

              {runState.phase === 'ready' && diagnostics.length === 0 && (
                <div className="empty-state success-state">
                  <span className="success-icon">
                    <Icon name="check" />
                  </span>
                  <strong>No problems found</strong>
                  <span>Your code is clear of diagnostics for this ruleset.</span>
                </div>
              )}

              {diagnostics.map((diagnostic, index) => (
                <button
                  aria-label={diagnosticButtonLabel(diagnostic)}
                  className={`diagnostic-card severity-${diagnostic.severity}`}
                  key={`${diagnostic.ruleId}-${diagnostic.range[0]}-${index}`}
                  onClick={() => revealDiagnostic(diagnostic)}
                  type="button"
                >
                  <span className="severity-symbol" aria-hidden="true">
                    <Icon
                      name={diagnostic.severity === 'error' ? 'error' : 'warning'}
                    />
                  </span>
                  <span className="diagnostic-content">
                    <span className="diagnostic-message">
                      {diagnostic.message}
                    </span>
                    <span className="diagnostic-meta">
                      <code>{diagnostic.ruleId}</code>
                      <span className="diagnostic-location">
                        {diagnosticLabel(diagnostic)}
                      </span>
                      {diagnostic.fixes.length > 0 && (
                        <span className="fixable-badge">fixable</span>
                      )}
                    </span>
                  </span>
                </button>
              ))}
            </div>

            {suppressedDiagnostics.length > 0 && (
              <div className="notice-row">
                {suppressedDiagnostics.length} suppressed diagnostic
                {suppressedDiagnostics.length === 1 ? '' : 's'}
              </div>
            )}

            {(runState.result?.skippedRules.length ?? 0) > 0 && (
              <div className="notice-row warning-notice">
                <strong>Project context unavailable</strong>
                <span>
                  Skipped: {runState.result?.skippedRules.join(', ')}
                </span>
              </div>
            )}
          </section>
        </aside>
      </section>

    </main>
  );
}
