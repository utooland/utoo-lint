// Cloudflare Pages applies headers only under the path that declares them.
export function verifyPlaygroundHeaders(headers, { standalone = false } = {}) {
  const routes = new Map();
  let block;
  for (const line of headers.split(/\r?\n/)) {
    if (!line.trim() || line.trimStart().startsWith('#')) continue;
    if (/^\S/.test(line)) {
      block = [];
      routes.set(line.trim(), block);
    } else {
      block?.push(line.trim());
    }
  }

  const scope = standalone ? '/*' : '/playground/*';
  const csp = routes
    .get(scope)
    ?.find((line) => line.startsWith('Content-Security-Policy:'));
  const directives = csp
    ?.slice('Content-Security-Policy:'.length)
    .split(';')
    .map((part) => part.trim());
  for (const directive of [
    "default-src 'self'",
    "script-src 'self' 'wasm-unsafe-eval'",
    "connect-src 'self'",
    "frame-ancestors 'none'",
    "object-src 'none'",
  ]) {
    if (!directives?.includes(directive)) {
      throw new Error(`missing ${scope} security directive: ${directive}`);
    }
  }
  for (const header of [
    'X-Content-Type-Options: nosniff',
    'X-Frame-Options: DENY',
  ]) {
    if (!routes.get('/*')?.includes(header)) {
      throw new Error(`missing global header: ${header}`);
    }
  }

  const documents = standalone ? ['/', '/playground/'] : ['/playground/'];
  const policy = 'Cache-Control: public, max-age=0, must-revalidate, no-transform';
  for (const route of documents) {
    if (!routes.get(route)?.includes(policy)) {
      throw new Error(`missing no-transform cache policy for ${route}`);
    }
  }
}
