'use strict';
const { execFileSync } = require('node:child_process');

// Finder does not inherit shell proxy variables. Read the active manual proxy once,
// before starting the bundled Node server so native fetch and the downloaders agree.
module.exports = function configureMacProxy(env) {
  if (process.platform !== 'darwin') return;
  if (!env.HTTPS_PROXY && !env.https_proxy && !env.HTTP_PROXY && !env.http_proxy) {
    let settings;
    try {
      settings = execFileSync('/usr/sbin/scutil', ['--proxy'], {
        encoding: 'utf8', timeout: 1500, stdio: ['ignore', 'pipe', 'ignore'],
      });
    } catch { return; }
    const values = Object.fromEntries([...settings.matchAll(/^\s*(HTTPS?\w+) : (\S+)/gm)]
      .map(([, key, value]) => [key, value]));
    for (const scheme of ['HTTPS', 'HTTP']) {
      const host = values[scheme + 'Proxy'];
      const port = Number(values[scheme + 'Port']);
      if (values[scheme + 'Enable'] === '1' && /^[a-z0-9.-]+$/i.test(host || '') &&
          Number.isInteger(port) && port > 0 && port <= 65535) {
        env.HTTPS_PROXY = 'http://' + host + ':' + port;
        break;
      }
    }
  }
  if (env.HTTPS_PROXY || env.https_proxy || env.HTTP_PROXY || env.http_proxy) {
    const bypass = [env.no_proxy || env.NO_PROXY, 'localhost', '127.0.0.1', '::1'].filter(Boolean).join(',');
    env.NO_PROXY = env.no_proxy = bypass;
    env.NODE_USE_ENV_PROXY = '1';
  }
};
