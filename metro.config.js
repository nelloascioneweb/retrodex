// The engine's preload (win32_wrap.rb) travels inside the JS bundle, as
// modules/retrodex-engine/src/preload.generated.ts. That copy is not kept in
// the repository (two branches that both touched the preload always clashed
// there): it is made here, before anything is bundled, whoever asks for the
// bundle: expo export, eas update, Gradle, Xcode, the dev server.
const { execFileSync } = require('node:child_process');
const { join } = require('node:path');
const { getDefaultConfig } = require('expo/metro-config');

execFileSync(process.execPath, [join(__dirname, 'scripts', 'gen-preload.mjs'), '--quiet'], { cwd: __dirname, stdio: 'inherit' });

const config = getDefaultConfig(__dirname);
// Only for desktop/test/every-button.mjs: pages that write down what is touched.
if (process.env.RETRODEX_TOUCHES) {
  config.transformer.babelTransformerPath = join(__dirname, 'scripts', 'touches.cjs');
  config.cacheVersion = 'touches';
}
module.exports = config;
