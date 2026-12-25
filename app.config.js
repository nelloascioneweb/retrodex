// Everything is in app.json. This file only adds:
// - Google's settings for the notifications, when google-services.json is here
//   (not in the repository; without it the app builds, but gets none);
// - the Google Play changes when the app is built with RETRODEX_STORE=play
//   (see plugins/with-play-store.js):
//   PowerShell:  $env:RETRODEX_STORE="play"; npx expo prebuild --platform android --clean
const { existsSync } = require('fs');
const { join } = require('path');

module.exports = ({ config }) => {
  const android = { ...config.android };
  if (existsSync(join(__dirname, 'google-services.json'))) android.googleServicesFile = './google-services.json';
  if (process.env.RETRODEX_STORE !== 'play') return { ...config, android };
  return {
    ...config,
    android: {
      ...android,
      // Only used by the development menu; not needed by the app.
      blockedPermissions: [...(android.blockedPermissions ?? []), 'android.permission.SYSTEM_ALERT_WINDOW'],
    },
    plugins: [...(config.plugins ?? []), './plugins/with-play-store'],
  };
};
